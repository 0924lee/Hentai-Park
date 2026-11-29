import { isDeepStrictEqual } from 'node:util';
import { createHash } from 'node:crypto';
import type { DatabaseSync } from 'node:sqlite';
import { subscriptionResourceKey, preferenceDefinitions, validatePreferences } from '@hentai-park/domain-model';
import { fromNativeCookieSnapshot, toNativeCookieSnapshot } from '@hentai-park/source-host';
import { tavernSettings } from './tavern-prompt.js';
import { parseTavernAsset } from './special-content.js';

type Row = Record<string, unknown>;
const rows = (list: unknown): Row[] => (list == null ? [] : Array.isArray(list) ? list : invalid());
function invalid(): never {
  throw Object.assign(new Error('Invalid native backup'), { statusCode: 400 });
}
const hash = (value: string) => createHash('sha256').update(value).digest('hex').slice(0, 32);
const iso = (value: unknown) => new Date(Number(value)).toISOString();
const epoch = (value: unknown) => Date.parse(String(value));
const uid = (asset: Row) => asset.source + ':' + String(asset.work_id);
const themes = ['system', 'light', 'dark'];
const modes = ['vertical', 'leftToRight', 'rightToLeft'];
// These preferences have the same value domain in both clients.
const shared = new Set([
  'language',
  'seedColor',
  'gridColumns',
  'albumColumns',
  'albumCollapsed',
  'preloadPages',
  'readerDual',
  'readerTapLayout',
  'readerOrientation',
  'readerSplitWide',
  'readerDim',
  'readerWarm',
  'readerGap',
  'readerCrop',
  'readerGrayscale',
  'readerInvert',
  'novelFont',
  'novelFontSize',
  'novelLineHeight',
  'novelMargin',
  'novelBold',
  'novelJustify',
  'novelTheme',
  'novelMode',
  'librarySort',
  'libraryDisplay',
  'librarySortAsc',
  'historyDisplay',
  'downloadDisplay',
  'autoDownloadNew',
  'deleteAfterRead',
  'autoSourceUpdates',
  'badgeUnread',
  'badgeDownloaded',
  'badgeSource',
  'voiceBackgroundPlayback',
  'homeMedia',
  'homeCategories',
  'homeExpandedDomains',
  'dataSavingMode',
  'danmakuArea',
  'askCategoryOnFavorite',
  'libraryFilterDownloaded',
  'libraryFilterUnread',
  'libraryFilterSources',
  'libraryUpdateHours',
  'updateOnlyMultiChapter',
  'updateSkipUnread',
  'updateSkipNotStarted',
  'autoBackupHours',
  'autoBackupKeep',
  'tagDownloadIgnoredSources',
  'tagDownloadReminders',
  'aggregateExcluded',
  'autoTranslateContent',
  'shortVideoPreloadCount',
  'shortVideoRetainedCount',
  'readerTapInvertH',
  'readerTapInvertV',
  'readerCoverSingle',
  'readerBackground',
  'readerShowPageNumber',
  'readerAnimate',
  'tapToPage',
  'keepScreenOn',
  'novelLetterSpacing',
  'novelParagraphGap',
  'novelIndent',
  'novelDim',
  'novelAnimate',
  'novelAutoScroll',
  'novelShowStatus',
  'novelTapToPage',
  'novelOrientation',
  'novelKeepScreenOn',
  'imageConcurrency',
  'pdfPagesPerFile',
  'blockedTagAliases',
  'blockPresets',
  'incognito',
]);

export function nativeSections(web: Row) {
  const extra: Row = {},
    skipped = new Set<string>();
  const settings: Row = {};
  for (const row of rows(web.settings)) {
    const key = String(row.key),
      value = JSON.parse(String(row.value_json));
    if (shared.has(key)) settings[key] = value;
    else if (key === 'readerMode') settings.readerMode = modes.indexOf(value);
    else if (key === 'theme') settings.themeMode = themes.indexOf(value);
    else skipped.add('settings');
  }
  if (web.settings) extra.settings = settings;
  if (web.novelNotes)
    extra.readingNotes = rows(web.novelNotes)
      .filter((n) => {
        if (n.source !== '_local') return true;
        skipped.add('novelNotes.local');
        return false;
      })
      .map((n) => ({
        id: n.id,
        uid: uid(n),
        chapterId: n.chapter_id,
        offset: n.offset,
        quote: n.quote,
        note: n.note,
        time: epoch(n.updated_at),
      }));
  if (web.subscriptions)
    extra.subscriptions = {
      items: rows(web.subscriptions)
        .filter((s) => !s.deleted_at)
        .map((s) => ({
          source: s.source,
          dimension: s.dimension,
          target: s.target,
          label: s.label ?? s.target,
          enabled: !!s.enabled,
          notify: !!s.notify,
        })),
    };
  const sources: Row = {};
  if (web.sourceRegistry)
    sources.sources = rows(web.sourceRegistry).map((s, order) => ({ key: s.source, enabled: !!s.enabled, order }));
  if (web.sourceSettings || web.accounts) {
    const settings: Record<string, Row> = Object.create(null),
      data: Record<string, Row> = Object.create(null);
    for (const row of rows(web.sourceSettings))
      settings[String(row.source)] = JSON.parse(String(row.settings_json));
    for (const row of rows(web.accounts)) {
      const state = JSON.parse(String(row.account_json));
      if (state.data) data[String(row.source)] = state.data;
      if (state.settings) settings[String(row.source)] = { ...settings[String(row.source)], ...state.settings };
    }
    sources.settings = settings;
    if (web.accounts) sources.data = data;
  }
  if (web.cookies)
    sources.cookies = Object.fromEntries(
      rows(web.cookies).map((r) => [r.source, toNativeCookieSnapshot(r.cookies)]),
    );
  if (Object.keys(sources).length) extra.sources = sources;
  const assets = new Map(rows(web.tavernAssets).map((a) => [String(a.asset_id), a]));
  const card = (a: Row) => {
    const data = JSON.parse(String(a.data_json));
    delete data.originalPng;
    return data;
  };
  if (web.tavernAssets || web.tavernEdits || web.tavernConversations) {
    const resources = [...assets.values()].map((a) => ({
      item: {
        id: a.work_id,
        source: a.source,
        title: card(a).data?.name ?? card(a).name ?? a.work_id,
        mediaKind: 'tavern',
      },
      kind: a.kind,
      format: a.format,
      original:
        a.format === 'png'
          ? JSON.parse(String(a.data_json)).originalPng
          : Buffer.from(String(a.data_json)).toString('base64'),
      savedAt: epoch(a.updated_at),
    }));
    const edits = rows(web.tavernEdits).flatMap((e) => {
      const a = assets.get(String(e.asset_id));
      if (!a) {
        skipped.add('tavernEdits');
        return [];
      }
      return [
        {
          revision: /^[a-f0-9]{32}$/.test(String(e.revision)) ? e.revision : hash(String(e.revision)),
          uid: uid(a),
          savedAt: epoch(e.updated_at),
          content: JSON.parse(String(e.content_json)),
        },
      ];
    });
    const sessions = rows(web.tavernConversations).flatMap((s) => {
      const a = assets.get(String(s.asset_id));
      if (!a || a.kind !== 'character') {
        skipped.add('tavernConversations');
        return [];
      }
      const prefs = JSON.parse(String(s.settings_json)),
        alternatives: Row = {};
      const messages = rows(JSON.parse(String(s.messages_json))).flatMap((m) => {
        if (!['assistant', 'user'].includes(String(m.role))) {
          skipped.add('tavernConversations.messages');
          return [];
        }
        return [{ ...m }];
      });
      messages.forEach((m, i) => {
        if (m.alternatives) {
          alternatives[i] = m.alternatives;
          delete m.alternatives;
        }
      });
      const books = (prefs.worldbookIds ?? []).flatMap((id: string) => {
        const b = assets.get(id);
        if (b?.kind === 'lorebook') return [uid(b)];
        skipped.add('tavernConversations.books');
        return [];
      });
      const cast = Object.fromEntries(
        (prefs.castIds ?? []).flatMap((id: string) => {
          const c = assets.get(id);
          return c ? [[id, card(c)]] : [];
        }),
      );
      return [
        {
          id: s.conversation_id,
          resourceUid: uid(a),
          title: prefs.title ?? card(a).data?.name ?? card(a).name,
          card: card(a),
          books,
          messages,
          alternatives,
          cast,
          speaker: prefs.speakerId,
          updatedAt: epoch(s.updated_at),
          ...Object.fromEntries(
            ['parentId', 'userName', 'persona', 'memory', 'notes', 'tags']
              .filter((k) => prefs[k] !== undefined)
              .map((k) => [k, prefs[k]]),
          ),
        },
      ];
    });
    extra.tavern = { resources, edits, sessions };
  }
  for (const name of ['worldbookTerms', 'subscriptionSeen', 'subscriptionEvents', 'eventReadStates', 'downloads'])
    if (rows(web[name]).length) skipped.add(name);
  if (
    rows(web.chapters).some((c) => c.source === '_local') ||
    rows(web.history).some((c) => c.source === '_local')
  )
    skipped.add('library.local');
  if (rows(web.novelNotes).some((n) => Number(n.end_offset) !== Number(n.offset) + String(n.quote).length))
    skipped.add('novelNotes.range');
  if (rows(web.novelNotes).some((n) => Boolean(n.bookmark) !== (n.quote === '')))
    skipped.add('novelNotes.bookmark');
  if (rows(web.tavernConversations).some((s) => JSON.parse(String(s.settings_json)).systemPrompt))
    skipped.add('tavernConversations.systemPrompt');
  if (rows(web.works).some((w) => w.source === '_local')) skipped.add('works.local');
  const workKeys = new Set(rows(web.works).map(uid));
  const categoryIds = new Set(rows(web.categories).map((c) => c.id));
  for (const collection of rows(web.library)) {
    if (!workKeys.has(uid(collection))) skipped.add('library.works');
    if (JSON.parse(String(collection.category_ids_json)).some((id: string) => !categoryIds.has(id)))
      skipped.add('library.categories');
  }
  if (rows(web.history).some((h) => !workKeys.has(uid(h)))) skipped.add('history.works');
  if (new Set(rows(web.history).map(uid)).size < rows(web.history).length) skipped.add('history.chapters');
  if (rows(web.subscriptionEventTargets).length) skipped.add('subscriptionEventTargets');
  return { ...extra, unmappedForNative: [...skipped] };
}

export function webSections(
  raw: Row,
  db: DatabaseSync | undefined,
  now: string,
  skipped: Set<string>,
): Record<string, Row[]> {
  const out: Record<string, Row[]> = {};
  const settings: Row[] = [];
  for (const [key, v] of Object.entries((raw.settings ?? {}) as Row)) {
    const k = key === 'themeMode' ? 'theme' : key;
    const value = key === 'themeMode' ? themes[Number(v)] : key === 'readerMode' ? modes[Number(v)] : v;
    if (!shared.has(k) && k !== 'theme' && k !== 'readerMode') {
      skipped.add('settings');
      continue;
    }
    try {
      if (Object.hasOwn(preferenceDefinitions, k)) validatePreferences({ [k]: value });
      else if (k !== 'incognito') invalid();
    } catch {
      skipped.add('settings');
      continue;
    }
    settings.push({ key: k, value_json: JSON.stringify(value), updated_at: now });
  }
  if (settings.length) out.settings = settings;
  const manifest = (source: unknown) => {
    const r = db?.prepare('SELECT manifest_json FROM source_registry WHERE source=?').get(String(source));
    return r ? JSON.parse(String(r.manifest_json)) : undefined;
  };
  if (raw.subscriptions)
    out.subscriptions = rows((raw.subscriptions as Row).items).flatMap((s) => {
      if (!manifest(s.source)) {
        skipped.add('subscriptions');
        return [];
      }
      const key = subscriptionResourceKey(String(s.source), String(s.dimension ?? 'posts'), String(s.target));
      const prior = db?.prepare('SELECT subscription_id FROM subscriptions WHERE resource_key=?').get(key);
      if (prior) return [];
      return [
        {
          subscription_id: hash(key),
          source: s.source,
          dimension: s.dimension ?? 'posts',
          target: s.target,
          label: s.label ?? s.target,
          resource_key: key,
          enabled: s.enabled !== false,
          notify: s.notify !== false,
          baseline: null,
          last_success: null,
          next_due: null,
          failures: 0,
          context_hash: null,
          deleted_at: null,
          updated_at: now,
          version: 1,
        },
      ];
    });
  const sources = (raw.sources ?? {}) as Row;
  if (rows(sources.sources).length || (sources.removedOfficial as unknown[])?.length)
    skipped.add('sources.registry');
  for (const [section, partition] of [
    ['settings', 'sourceSettings'],
    ['data', 'accounts'],
    ['cookies', 'cookies'],
  ] as const) {
    if (!sources[section]) continue;
    out[partition] = Object.entries(sources[section] as Row).flatMap(([source, value]) => {
      const m = manifest(source);
      if (!m) {
        skipped.add('sources.' + section);
        return [];
      }
      const base = { source, updated_at: now };
      if (section === 'cookies') {
        try {
          return [{ ...base, cookies: fromNativeCookieSnapshot(value as Row, m.domains) } as Row];
        } catch {
          return invalid();
        }
      }
      if (section === 'data') {
        const privateSettings = Object.fromEntries(
          Object.entries(((sources.settings as Row)?.[source] ?? {}) as Row).filter(([key]) =>
            m.settings?.some(
              (d: Row) =>
                d.key === key && (d.type === 'password' || /token|secret|password|managedAccount/i.test(key)),
            ),
          ),
        );
        return [
          {
            ...base,
            account_json: JSON.stringify({
              source,
              data: value,
              ...(Object.keys(privateSettings).length ? { settings: privateSettings } : {}),
            }),
          },
        ];
      }
      const entries = Object.entries(value as Row).filter(
        ([key]) =>
          m.settings?.some((d: Row) => d.key === key && d.type !== 'password') &&
          !/cookie|token|secret|password|managedAccount/i.test(key),
      );
      if (
        Object.keys(value as Row).some((key) => !m.settings?.some((d: Row) => d.key === key)) ||
        (entries.length !== Object.keys(value as Row).length &&
          !Object.hasOwn((sources.data ?? {}) as Row, source))
      )
        skipped.add('sources.settings');
      return [{ ...base, settings_json: JSON.stringify(Object.fromEntries(entries)) }];
    });
  }
  const tavern = raw.tavern as Row | undefined;
  if (tavern) {
    const ids = new Map<string, string>();
    out.tavernAssets = rows(tavern.resources).map((r) => {
      const item = r.item as Row,
        original = Buffer.from(String(r.original), 'base64');
      const asset = parseTavernAsset(
        {
          kind: r.kind,
          format: r.format,
          data: r.format === 'json' ? JSON.parse(original.toString()) : undefined,
        },
        original,
      );
      const data =
        r.format === 'json'
          ? original.toString('utf8')
          : JSON.stringify({ ...asset.data, originalPng: r.original });
      const source = String(item.source),
        id = String(item.id);
      let workId = id,
        assetId = hash(JSON.stringify([source, id]));
      for (let i = 0; db; i++) {
        const prior = db
          .prepare('SELECT * FROM tavern_assets WHERE (source=? AND work_id=?) OR asset_id=?')
          .get(source, workId, assetId);
        if (!prior) break;
        if (
          prior.source === source &&
          prior.work_id === workId &&
          prior.kind === r.kind &&
          prior.format === r.format &&
          prior.data_json === data
        ) {
          assetId = String(prior.asset_id);
          break;
        }
        workId = 'local-' + hash(id + data + i);
        assetId = hash(JSON.stringify([source, workId]));
      }
      ids.set(source + ':' + id, assetId);
      return {
        asset_id: assetId,
        source,
        work_id: workId,
        kind: r.kind,
        format: r.format,
        data_json: data,
        updated_at: iso(r.savedAt),
        version: 1,
      };
    });
    out.tavernEdits = rows(tavern.edits).map((e) => {
      const asset = ids.get(String(e.uid)),
        content = JSON.stringify(e.content),
        time = iso(e.savedAt);
      let revision = String(e.revision);
      for (let i = 0; db; i++) {
        const prior = db.prepare('SELECT * FROM tavern_edits WHERE revision=?').get(revision);
        if (
          !prior ||
          (prior.asset_id === asset &&
            prior.updated_at === time &&
            isDeepStrictEqual(JSON.parse(String(prior.content_json)), e.content))
        )
          break;
        revision = hash(JSON.stringify([e.revision, asset, time, content, i]));
      }
      return { revision, asset_id: asset, updated_at: time, content_json: content };
    });
    const sessionIds = new Map<string, string>();
    const sessions = rows(tavern.sessions);
    const byId = new Map(sessions.map((s) => [s.id, s]));
    if (byId.size !== sessions.length) invalid();
    const children = new Map<unknown, Row[]>(),
      pending: Row[] = [];
    for (const s of sessions) {
      if (!byId.has(s.parentId)) {
        pending.push(s);
        continue;
      }
      const siblings = children.get(s.parentId) ?? [];
      siblings.push(s);
      children.set(s.parentId, siblings);
    }
    out.tavernConversations = [];
    while (pending.length) {
      const s = pending.pop()!,
        id = String(s.id);
      const prefs: Row = { title: s.title, worldbookIds: (s.books as string[]).map((b) => ids.get(b)) };
      for (const key of ['userName', 'persona', 'memory', 'notes', 'tags'])
        if (s[key] !== undefined) prefs[key] = s[key];
      if (s.parentId) prefs.parentId = sessionIds.get(String(s.parentId)) ?? s.parentId;
      const currentCard = out.tavernAssets.find((a) => a.asset_id === ids.get(String(s.resourceUid)));
      if (!currentCard) invalid();
      const cardData = JSON.parse(String(currentCard.data_json));
      delete cardData.originalPng;
      if (
        s.inputDraft ||
        s.pendingReply ||
        Object.keys((s.cast ?? {}) as Row).length ||
        !isDeepStrictEqual(cardData, s.card)
      )
        skipped.add('tavern.sessions');
      const messages = rows(s.messages).map((m, i) => ({
        ...m,
        ...((s.alternatives as Row)?.[i] ? { alternatives: (s.alternatives as Row)[i] } : {}),
      }));
      const asset = ids.get(String(s.resourceUid)),
        messagesJson = JSON.stringify(messages),
        settingsJson = JSON.stringify(prefs);
      let target = id;
      for (let i = 0; db; i++) {
        const prior = db.prepare('SELECT * FROM tavern_conversations WHERE conversation_id=?').get(target);
        if (!prior) break;
        const priorSettings = JSON.parse(String(prior.settings_json));
        for (const key of ['temperature', 'maxTokens', 'contextTokens']) delete priorSettings[key];
        if (
          prior.asset_id === asset &&
          isDeepStrictEqual(JSON.parse(String(prior.messages_json)), messages) &&
          isDeepStrictEqual(priorSettings, tavernSettings(prefs))
        )
          break;
        target = hash(id + asset + messagesJson + settingsJson + i);
      }
      sessionIds.set(id, target);
      out.tavernConversations.push({
        conversation_id: target,
        asset_id: asset,
        messages_json: messagesJson,
        settings_json: settingsJson,
        updated_at: iso(s.updatedAt),
        version: 1,
      });
      for (const child of children.get(id) ?? []) pending.push(child);
    }
    if (out.tavernConversations.length !== sessions.length) invalid();
  }
  return out;
}
