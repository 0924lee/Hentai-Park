import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../core/async_tasks.dart';
import '../core/models.dart';
import '../core/settings.dart';
import '../core/storage.dart';
import '../core/tag_blocklist.dart';

class AuthorPlaylist {
  const AuthorPlaylist(
    this.source,
    this.url,
    this.author,
    this.items,
    this.currentId,
  );

  final String source, url, author, currentId;
  final List<WorkItem> items;
  String get key => '$source:$url';
  int get index => items.indexWhere((item) => item.id == currentId);

  AuthorPlaylist at(String id) =>
      AuthorPlaylist(source, url, author, items, id);

  AuthorPlaylist? visible() {
    final rules = TagBlocklist.current();
    if (AppSettings.instance.blockedAuthors.containsKey(
      '$source:${author.toLowerCase()}',
    )) {
      return null;
    }
    final visible = items
        .where((item) => rules.matchItem(item) == null)
        .toList();
    if (visible.isEmpty) return null;
    if (visible.length == items.length) return this;
    return AuthorPlaylist(
      source,
      url,
      author,
      visible,
      visible.any((item) => item.id == currentId)
          ? currentId
          : visible.first.id,
    );
  }

  Map<String, Object?> toJson() => {
    'source': source,
    'url': url,
    'author': author,
    'current': currentId,
    'items': [
      for (final item in items)
        {
          'id': item.id,
          'title': item.title,
          if (item.tags.isNotEmpty) 'tags': item.tags,
          if (TagBlocklist.authorsOf(item).isNotEmpty)
            'authors': TagBlocklist.authorsOf(item),
        },
    ],
  };

  factory AuthorPlaylist.fromJson(Map<String, dynamic> json) {
    final source = json['source'] as String;
    final items = [
      for (final item in json['items'] as List)
        WorkItem(Map<String, dynamic>.from(item as Map), source),
    ];
    final playlist = AuthorPlaylist(
      source,
      json['url'] as String,
      json['author'] as String,
      items,
      json['current'] as String,
    );
    if (playlist.index < 0) throw const FormatException('Invalid playlist');
    return playlist;
  }
}

class AuthorPlaylistCollector {
  final items = <String, WorkItem>{};
  final _cursors = <String>{};
  int page = 1;
  String? cursor;
  bool complete = false;

  void append(WorkPage result) {
    final additions = {
      for (final item in result.items)
        if (!items.containsKey(item.id)) item.id: item,
    };
    final next = result.cursor;
    if (result.hasNext &&
        (next == null ? additions.isEmpty : !_cursors.add(next))) {
      throw SourceError('PARSE', '媒体数据无效');
    }
    items.addAll(additions);
    page++;
    cursor = next;
    complete = !result.hasNext;
  }
}

class AuthorPlaylists extends ChangeNotifier {
  AuthorPlaylists._();
  static final instance = AuthorPlaylists._();
  final _writes = SerialExecutor();
  Map<String, AuthorPlaylist> _lists = {};
  Future<void>? _loading;

  Iterable<AuthorPlaylist> get lists =>
      _lists.values.map((list) => list.visible()).whereType<AuthorPlaylist>();
  AuthorPlaylist? get(String source, String url) => _lists['$source:$url'];

  Future<void> load() => _loading ??= _load();

  Future<void> _load() async {
    try {
      final file = AppPaths.dataFile('author_playlists.json');
      if (!await file.exists()) return;
      final data = jsonDecode(await file.readAsString()) as List;
      final playlists = data.map(
        (json) => AuthorPlaylist.fromJson(json as Map<String, dynamic>),
      );
      _lists = {for (final playlist in playlists) playlist.key: playlist};
    } catch (_) {
      _loading = null;
      rethrow;
    }
  }

  Future<bool> save(AuthorPlaylist playlist, {bool Function()? canCommit}) =>
      _writes.run(() async {
        await load();
        return _save(playlist, canCommit);
      });

  Future<void> savePosition(
    AuthorPlaylist selected, {
    required bool Function() canCommit,
  }) => _writes.run(() async {
    if (!canCommit() || AppSettings.instance.incognito) return;
    await load();
    final stored = _lists[selected.key];
    if (stored == null ||
        !stored.items.any((item) => item.id == selected.currentId)) {
      return;
    }
    await _save(
      stored.at(selected.currentId),
      () => canCommit() && !AppSettings.instance.incognito,
    );
  });

  Future<bool> _save(
    AuthorPlaylist playlist,
    bool Function()? canCommit,
  ) async {
    final updated = {..._lists, playlist.key: playlist};
    final committed = await writeFileAtomic(
      AppPaths.dataFile('author_playlists.json'),
      utf8.encode(jsonEncode(updated.values.toList())),
      canCommit: canCommit,
    );
    if (!committed) return false;
    _lists = updated;
    notifyListeners();
    return true;
  }
}
