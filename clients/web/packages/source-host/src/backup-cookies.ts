import { Cookie, CookieJar } from 'tough-cookie';
import { hostAllowed } from './transport-policy.js';

type Paths = Record<string, Record<string, string>>;
type Hosts = Record<string, Paths>;

export function toNativeCookieSnapshot(input: unknown): Record<string, string> {
  const jar = CookieJar.deserializeSync(input as Parameters<typeof CookieJar.deserializeSync>[0]);
  const hosts: Hosts = Object.create(null),
    domains: Hosts = Object.create(null);
  for (const raw of jar.serializeSync()!.cookies) {
    const cookie = Cookie.fromJSON(raw);
    if (
      !cookie?.domain ||
      (cookie.expiryTime(cookie.creation instanceof Date ? cookie.creation : undefined) ?? Infinity) <= Date.now()
    )
      continue;
    const group = cookie.hostOnly ? hosts : domains;
    const paths = (group[cookie.domain] ??= Object.create(null));
    const path = cookie.path ?? '/';
    const names = (paths[path] ??= Object.create(null));
    const created = cookie.creation instanceof Date ? cookie.creation.getTime() : Date.now();
    if (cookie.hostOnly) cookie.domain = null;
    cookie.path = path;
    names[cookie.key] = cookie.toString() + ';_crt=' + Math.floor(created / 1000);
  }
  return Object.fromEntries([
    ['ie0_ps1/.index', JSON.stringify(Object.keys(hosts))],
    ['ie0_ps1/.domains', JSON.stringify(domains)],
    ...Object.entries(hosts).map(([host, paths]) => ['ie0_ps1/' + host, JSON.stringify(paths)]),
  ]);
}

export function fromNativeCookieSnapshot(snapshot: Record<string, unknown>, allowed: string[]) {
  const jar = new CookieJar();
  const read = (host: string, paths: Paths, shared: boolean) => {
    host = host.replace(/^\./, '').toLowerCase();
    if (!hostAllowed(host, allowed) || !/^[a-z0-9.-]+$/.test(host)) throw new Error('Invalid cookie domain');
    for (const [path, names] of Object.entries(paths))
      for (const [name, raw] of Object.entries(names)) {
        const split = raw.lastIndexOf(';_crt=');
        if (split < 0 || !/^\d+$/.test(raw.slice(split + 6))) throw new Error('Invalid cookie creation time');
        const created = new Date(Number(raw.slice(split + 6)) * 1000);
        if (!Number.isFinite(created.getTime())) throw new Error('Invalid cookie creation time');
        const cookie = Cookie.parse(raw.slice(0, split));
        if (
          !cookie ||
          !path.startsWith('/') ||
          (cookie.path ?? '/') !== path ||
          cookie.key !== name ||
          (shared ? cookie.domain !== host : cookie.domain != null)
        )
          throw new Error('Invalid cookie identity');
        const expires = cookie.expiryTime(created) ?? Infinity;
        if (expires <= Date.now()) continue;
        if (Number.isFinite(expires)) {
          cookie.maxAge = null;
          cookie.expires = new Date(expires);
        }
        cookie.path = path;
        jar.setCookieSync(cookie, 'https://' + host + path);
      }
  };
  for (const [file, value] of Object.entries(snapshot)) {
    const [dir, name, ...rest] = file.split('/');
    if (dir !== 'ie0_ps1' || !name || rest.length || typeof value !== 'string')
      throw new Error('Invalid cookie snapshot');
    const data = JSON.parse(value);
    if (name === '.domains')
      for (const [domain, paths] of Object.entries(data as Hosts)) read(domain, paths, true);
    else if (name === '.index') {
      if (
        !Array.isArray(data) ||
        data.some(
          (host) =>
            typeof host !== 'string' || !hostAllowed(host, allowed) || !Object.hasOwn(snapshot, 'ie0_ps1/' + host),
        )
      )
        throw new Error('Invalid cookie index');
    } else read(name, data, false);
  }
  return jar.serializeSync();
}
