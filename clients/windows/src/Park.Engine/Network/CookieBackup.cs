using System.Globalization;
using System.Text.Json;
using System.Text.Json.Nodes;

namespace Park.Engine.Network;

internal static class CookieBackup
{
    public static JsonObject Encode(IEnumerable<StoredCookie> cookies)
    {
        var hosts = new JsonObject();
        var domains = new JsonObject();
        var now = DateTimeOffset.UtcNow;
        foreach (var c in cookies)
        {
            if (c.ExpiresAtMs <= now.ToUnixTimeMilliseconds()) continue;
            var group = c.HostOnly ? hosts : domains;
            var host = c.Domain.TrimStart('.');
            var paths = (group[host] ??= new JsonObject()).AsObject();
            var names = (paths[c.Path] ??= new JsonObject()).AsObject();
            var value = $"{c.Name}={c.Value}; Path={c.Path}";
            if (!c.HostOnly) value += $"; Domain={host}";
            if (c.Secure) value += "; Secure";
            if (c.HttpOnly) value += "; HttpOnly";
            if (c.SameSite is not null) value += $"; SameSite={c.SameSite}";
            if (c.ExpiresAtMs is long expiry)
                value += "; Expires=" + DateTimeOffset.FromUnixTimeMilliseconds(expiry).ToString("R", CultureInfo.InvariantCulture);
            names[c.Name] = value + ";_crt=" + now.ToUnixTimeSeconds();
        }
        var snapshot = new JsonObject();
        foreach (var (host, paths) in hosts) snapshot["ie0_ps1/" + host] = paths!.ToJsonString();
        snapshot["ie0_ps1/.index"] = JsonSerializer.Serialize(hosts.Select(pair => pair.Key));
        snapshot["ie0_ps1/.domains"] = domains.ToJsonString();
        return snapshot;
    }

    public static List<StoredCookie> Decode(JsonNode snapshot, IReadOnlyList<string>? domains)
    {
        var result = new List<StoredCookie>();
        void Accept(StoredCookie c)
        {
            var host = c.Domain.TrimStart('.');
            if (Uri.CheckHostName(host) != UriHostNameType.Dns || !host.Contains('.') || host.EndsWith(".localhost",StringComparison.OrdinalIgnoreCase) || host.EndsWith(".local",StringComparison.OrdinalIgnoreCase) ||
                (domains != null && !PublicAddressValidator.HostInDomains(host, domains)) ||
                !c.Path.StartsWith('/') || c.Name.Length == 0 || c.Name.Any(x => char.IsControl(x) || " ;=,".Contains(x)) ||
                new[] { c.Value, c.Path, c.SameSite ?? "" }.Any(s => s.Any(x => char.IsControl(x) || x == ';')))
                throw new FormatException("Invalid cookie partition");
            if (c.ExpiresAtMs is null || c.ExpiresAtMs > DateTimeOffset.UtcNow.ToUnixTimeMilliseconds())
                result.Add(c with { Domain = host });
        }
        if (snapshot is JsonArray legacy)
        {
            foreach (var node in legacy)
            {
                var cookie = node!.Deserialize<StoredCookie>(new JsonSerializerOptions { PropertyNameCaseInsensitive = true })!;
                if (cookie.Domain.StartsWith('.') && !node!.AsObject().Any(p => p.Key.Equals("HostOnly", StringComparison.OrdinalIgnoreCase)))
                    cookie = cookie with { HostOnly = false };
                Accept(cookie);
            }
            return result;
        }
        void ReadPaths(string host, JsonNode paths, bool shared)
        {
            foreach (var (path, fields) in paths.AsObject())
            foreach (var (name, raw) in fields!.AsObject())
            {
                var parts = raw!.GetValue<string>().Split(';').Select(s => s.Trim()).ToArray();
                var first = parts[0].Split('=', 2);
                var attrs = parts.Skip(1).Select(s => s.Split('=', 2))
                    .ToDictionary(p => p[0], p => p.ElementAtOrDefault(1), StringComparer.OrdinalIgnoreCase);
                var domain = attrs.GetValueOrDefault("Domain")?.TrimStart('.');
                if (first.Length != 2 || name != first[0] || (attrs.GetValueOrDefault("Path") ?? "/") != path ||
                    (shared ? !string.Equals(domain, host.TrimStart('.'), StringComparison.OrdinalIgnoreCase) : domain != null))
                    throw new FormatException("Invalid cookie identity");
                var created = long.Parse(attrs["_crt"]!, CultureInfo.InvariantCulture);
                long? expiry = attrs.TryGetValue("Expires", out var date)
                    ? DateTimeOffset.Parse(date!, CultureInfo.InvariantCulture, DateTimeStyles.AssumeUniversal).ToUnixTimeMilliseconds() : null;
                if (attrs.TryGetValue("Max-Age", out var maxAge))
                    expiry = Math.Min(expiry ?? long.MaxValue, checked((created + long.Parse(maxAge!, CultureInfo.InvariantCulture)) * 1000));
                Accept(new(name, first[1], host, path, attrs.ContainsKey("Secure"), attrs.ContainsKey("HttpOnly"),
                    expiry, !shared, attrs.GetValueOrDefault("SameSite")));
            }
        }
        foreach (var (file, raw) in snapshot.AsObject())
        {
            var parts = file.Split('/');
            if (parts.Length != 2 || parts[0] != "ie0_ps1") throw new FormatException("Invalid cookie snapshot");
            var data = JsonNode.Parse(raw!.GetValue<string>())!;
            if (parts[1] == ".index") {
                foreach (var host in data.AsArray())
                    if (!snapshot.AsObject().ContainsKey("ie0_ps1/" + host!.GetValue<string>())) throw new FormatException("Invalid cookie index");
            } else if (parts[1] == ".domains") {
                foreach (var (host, paths) in data.AsObject()) ReadPaths(host, paths!, true);
            } else ReadPaths(parts[1], data, false);
        }
        return result;
    }
}
