import 'dart:convert';
import 'dart:io' show SameSite;

import 'package:cookie_jar/cookie_jar.dart';

import 'domains.dart';

/// 外部文件只能描述 Cookie，不能携带任意文件路径或扩大站点权限。
void validateCookieSnapshot(Object? snapshot, {List<String>? domains}) {
  Never invalid() => throw const FormatException('备份数据无效');
  if (snapshot is! Map) invalid();
  bool hostAllowed(Object? value) =>
      value is String &&
      publicDomainHost(value.replaceFirst(RegExp(r'^\.'), '')) &&
      (domains == null ||
          hostInDomains(value.replaceFirst(RegExp(r'^\.'), ''), domains));

  void paths(Object? data, String host, {required bool shared}) {
    if (data is! Map) invalid();
    for (final path in data.entries) {
      if (path.key is! String ||
          !(path.key as String).startsWith('/') ||
          path.value is! Map) {
        invalid();
      }
      for (final entry in (path.value as Map).entries) {
        if (entry.key is! String || entry.value is! String) invalid();
        try {
          final stored = SerializableCookie.fromJson(entry.value as String);
          final cookie = stored.cookie;
          final domain = cookie.domain?.replaceFirst(RegExp(r'^\.'), '');
          if (stored.createTimeStamp < 0 ||
              cookie.name != entry.key ||
              (cookie.path ?? '/') != path.key ||
              (shared
                  ? domain != host.replaceFirst(RegExp(r'^\.'), '')
                  : domain != null)) {
            invalid();
          }
        } catch (_) {
          invalid();
        }
      }
    }
  }

  for (final entry in snapshot.entries) {
    if (entry.key is! String || entry.value is! String) invalid();
    // FileStorage 的固定目录；统一分隔符以便跨平台恢复。
    final segments = (entry.key as String).split('/');
    if (segments.length != 2 || segments.first != 'ie0_ps1') invalid();
    final name = segments.last;
    Object? data;
    try {
      data = jsonDecode(entry.value as String);
    } catch (_) {
      invalid();
    }
    if (name == '.index') {
      if (data is! List || data.any((host) => !hostAllowed(host))) invalid();
      for (final host in data) {
        if (!snapshot.containsKey('ie0_ps1/$host')) invalid();
      }
    } else if (name == '.domains') {
      if (data is! Map) invalid();
      for (final domain in data.entries) {
        if (!hostAllowed(domain.key)) invalid();
        paths(domain.value, domain.key as String, shared: true);
      }
    } else {
      if (!hostAllowed(name)) invalid();
      paths(data, name, shared: false);
    }
  }
}

/// Older Windows backups store records instead of cookie_jar file snapshots.
Map<String, String> normalizeCookieSnapshot(Object? input) {
  if (input is Map) {
    validateCookieSnapshot(input);
    return input.cast<String, String>();
  }
  if (input is! List) throw const FormatException('备份数据无效');
  final hosts = <String, Map<String, Map<String, String>>>{};
  final domains = <String, Map<String, Map<String, String>>>{};
  for (final raw in input) {
    if (raw is! Map) throw const FormatException('备份数据无效');
    final domain = raw['Domain'],
        path = raw['Path'],
        expiry = raw['ExpiresAtMs'];
    if (domain is! String ||
        path is! String ||
        raw['Name'] is! String ||
        raw['Value'] is! String ||
        expiry != null && expiry is! int) {
      throw const FormatException('备份数据无效');
    }
    if (expiry is int && expiry <= DateTime.now().millisecondsSinceEpoch) {
      continue;
    }
    final host = domain.replaceFirst(RegExp(r'^\.'), '').toLowerCase();
    final shared = raw['HostOnly'] is bool
        ? raw['HostOnly'] == false
        : domain.startsWith('.');
    final cookie = Cookie(raw['Name'], raw['Value'])
      ..path = path
      ..domain = shared ? host : null
      ..secure = raw['Secure'] as bool
      ..httpOnly = raw['HttpOnly'] as bool;
    if (raw['SameSite'] is String) {
      cookie.sameSite = SameSite.values
          .where(
            (s) =>
                s.name.toLowerCase() ==
                raw['SameSite'].toString().toLowerCase(),
          )
          .firstOrNull;
    }
    if (expiry is int) {
      cookie.expires = DateTime.fromMillisecondsSinceEpoch(expiry, isUtc: true);
    }
    final entries = (shared ? domains : hosts)
        .putIfAbsent(host, () => {})
        .putIfAbsent(path, () => {});
    entries[cookie.name] = SerializableCookie(cookie).toJson();
  }
  final snapshot = {
    for (final entry in hosts.entries)
      'ie0_ps1/${entry.key}': jsonEncode(entry.value),
    'ie0_ps1/.index': jsonEncode(hosts.keys.toList()),
    'ie0_ps1/.domains': jsonEncode(domains),
  };
  validateCookieSnapshot(snapshot);
  return snapshot;
}
