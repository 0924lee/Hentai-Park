using System.Buffers.Binary;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json.Nodes;
using Microsoft.Data.Sqlite;

namespace Park.Library;

public static class ReadingAndTavernBackup
{
    private static string Str(JsonNode row, string key) => row[key]?.GetValue<string>() ?? throw new FormatException(key);
    private static long Number(JsonNode row, string key) => row[key]?.GetValue<long>() ?? throw new FormatException(key);
    private static string Fingerprint(string text) => Convert.ToHexStringLower(SHA256.HashData(Encoding.UTF8.GetBytes(text)))[..32];

    internal static JsonArray Rows(SqliteConnection db, string sql, params object[] args)
    {
        using var cmd = db.CreateCommand();
        cmd.CommandText = sql;
        for (int i = 0; i < args.Length; i++) cmd.Parameters.AddWithValue($"$p{i}", args[i]);
        var result = new JsonArray();
        using var reader = cmd.ExecuteReader();
        while (reader.Read()) result.Add(JsonNode.Parse(reader.GetString(0)));
        return result;
    }

    internal static JsonObject Export(SqliteConnection db) => new()
    {
        ["resources"] = Resources(db),
        ["sessions"] = Rows(db, "SELECT data_json FROM tavern_sessions ORDER BY id"),
        ["edits"] = Rows(db, "SELECT json_object('revision',revision,'uid',uid,'savedAt',saved_at,'content',json(content)) FROM tavern_edits ORDER BY saved_at DESC")
    };

    private static JsonArray Resources(SqliteConnection db)
    {
        using var cmd = db.CreateCommand();
        cmd.CommandText = "SELECT item_json,kind,format,original,saved_at FROM tavern_resources ORDER BY uid";
        using var r = cmd.ExecuteReader();
        var result = new JsonArray();
        while (r.Read()) result.Add(new JsonObject {
            ["item"] = JsonNode.Parse(r.GetString(0)), ["kind"] = r.GetString(1), ["format"] = r.GetString(2),
            ["original"] = Convert.ToBase64String((byte[])r[3]), ["savedAt"] = r.GetInt64(4)
        });
        return result;
    }

    // Character PNGs carry the JSON card in a base64 tEXt chunk.
    public static JsonObject DecodeCard(string format, byte[] bytes)
    {
        if (bytes.Length > 12 * 1024 * 1024) throw new FormatException("original");
        if (format == "json") return JsonNode.Parse(bytes)!.AsObject();
        if (format != "png" || bytes.Length < 8 || !bytes.AsSpan(0,8).SequenceEqual(new byte[]{137,80,78,71,13,10,26,10}))
            throw new FormatException("original");
        string? card = null;
        for (int offset = 8; offset <= bytes.Length - 12;)
        {
            int length = BinaryPrimitives.ReadInt32BigEndian(bytes.AsSpan(offset));
            if (length < 0 || length > bytes.Length - offset - 12) throw new FormatException("PNG");
            if (bytes.AsSpan(offset + 4, 4).SequenceEqual("tEXt"u8))
            {
                var fields = Encoding.ASCII.GetString(bytes, offset + 8, length).Split('\0', 2);
                if (fields.Length == 2 && (fields[0] == "ccv3" || fields[0] == "chara" && card == null))
                    card = fields[1];
            }
            offset += length + 12;
        }
        return JsonNode.Parse(Convert.FromBase64String(card ?? throw new FormatException("PNG card")))!.AsObject();
    }

    internal static void Merge(SqliteConnection db, SqliteTransaction tx, JsonObject backup)
    {
        SqliteCommand Command(string sql, params object[] args)
        {
            var cmd = db.CreateCommand();
            cmd.Transaction = tx;
            cmd.CommandText = sql;
            for (int i=0; i<args.Length; i++) cmd.Parameters.AddWithValue($"$p{i}", args[i]);
            return cmd;
        }
        void Write(string sql, params object[] args) { using var cmd = Command(sql,args); cmd.ExecuteNonQuery(); }
        object? Find(string sql, string key) { using var cmd = Command(sql,key); return cmd.ExecuteScalar(); }

        foreach (var note in backup["readingNotes"]?.AsArray() ?? [])
        {
            foreach (var field in new[] { "id","uid","chapterId","quote","note" }) Str(note!,field);
            if (Number(note!,"offset") < 0) throw new FormatException("offset");
            Write("INSERT INTO reading_notes(id,uid,data_json,time) VALUES($p0,$p1,$p2,$p3) ON CONFLICT(id) DO UPDATE SET uid=excluded.uid,data_json=excluded.data_json,time=excluded.time WHERE excluded.time>reading_notes.time",
                Str(note!,"id"), Str(note!,"uid"), note!.ToJsonString(),Number(note,"time"));
        }
        if (backup["tavern"] is null) return;
        var tavern = backup["tavern"]!.AsObject();
        var resources = new Dictionary<string,string>();
        foreach (var resource in tavern["resources"]!.AsArray())
        {
            var item = resource!["item"]!.DeepClone();
            var source = Str(item,"source");
            var uid = source + ":" + Str(item,"id");
            var kind = Str(resource,"kind");
            var format = Str(resource,"format");
            var bytes = Convert.FromBase64String(Str(resource,"original"));
            var card = DecodeCard(format,bytes);
            if (kind is not ("character" or "lorebook")) throw new FormatException("kind");
            var target = uid;
            for (int n=0; Find("SELECT original FROM tavern_resources WHERE uid=$p0",target) is byte[] old; n++)
            {
                if (bytes.SequenceEqual(old) && Equals(Find("SELECT kind || ':' || format FROM tavern_resources WHERE uid=$p0",target),kind+":"+format)) break;
                item["id"] = "local-" + Fingerprint(uid + kind + format + Convert.ToHexString(SHA256.HashData(bytes)) + n);
                target = source + ":" + Str(item,"id");
            }
            resources.Add(uid,target);
            Write("INSERT OR IGNORE INTO tavern_resources(uid,item_json,kind,format,card_json,original,saved_at) VALUES($p0,$p1,$p2,$p3,$p4,$p5,$p6)",
                target,item.ToJsonString(),kind,format,card.ToJsonString(),bytes,Number(resource,"savedAt"));
        }
        foreach (var edit in tavern["edits"]?.AsArray() ?? [])
        {
            var uid = resources[Str(edit!,"uid")];
            var revision = Str(edit!,"revision");
            var content = edit!["content"]!.AsObject().ToJsonString();
            var saved = Number(edit,"savedAt");
            for (int n=0; Find("SELECT content FROM tavern_edits WHERE revision=$p0",revision) is string old; n++)
            {
                if (Equals(Find("SELECT uid FROM tavern_edits WHERE revision=$p0",revision),uid) &&
                    Equals(Find("SELECT saved_at FROM tavern_edits WHERE revision=$p0",revision),saved) &&
                    JsonNode.DeepEquals(JsonNode.Parse(old),edit["content"])) break;
                revision = Fingerprint(Str(edit,"revision")+uid+saved+content+n);
            }
            Write("INSERT OR IGNORE INTO tavern_edits(revision,uid,saved_at,content) VALUES($p0,$p1,$p2,$p3)",revision,uid,saved,content);
        }
        var sessions = tavern["sessions"]!.AsArray().Select(row => row!.DeepClone()).ToDictionary(s => Str(s,"id"));
        var mapped = new Dictionary<string,string>();
        var children = sessions.Values.Where(s => s["parentId"] != null)
            .ToLookup(s => Str(s,"parentId"),s => Str(s,"id"));
        var pending = new Queue<string>(sessions.Keys.Where(id =>
            sessions[id]["parentId"]?.GetValue<string>() is not string parent || !sessions.ContainsKey(parent)));
        while (pending.TryDequeue(out var id))
        {
            var s = sessions[id];
            var uid = resources[Str(s,"resourceUid")];
            s["resourceUid"] = uid;
            Str(s,"title");
            _ = s["card"]!.AsObject();
            _ = s["messages"]!.AsArray();
            var books = s["books"]!.AsArray();
            for (int i=0; i<books.Count; i++) books[i] = resources[books[i]!.GetValue<string>()];
            if (s["parentId"]?.GetValue<string>() is string parent && mapped.TryGetValue(parent,out var mappedParent)) s["parentId"] = mappedParent;
            var fingerprint = Fingerprint(s.ToJsonString());
            var target = id;
            for (int n=0; Find("SELECT data_json FROM tavern_sessions WHERE id=$p0",target) is string old; n++)
            {
                if (JsonNode.DeepEquals(JsonNode.Parse(old),s)) break;
                target = Fingerprint(id+fingerprint+n);
                s["id"] = target;
            }
            Write("INSERT OR IGNORE INTO tavern_sessions(id,resource_uid,data_json,updated_at) VALUES($p0,$p1,$p2,$p3)",
                target,uid,s.ToJsonString(),Number(s,"updatedAt"));
            mapped[id] = target;
            foreach (var child in children[id]) pending.Enqueue(child);
        }
        if (mapped.Count != sessions.Count) throw new FormatException("parentId");
    }
}
