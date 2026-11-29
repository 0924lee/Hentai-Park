import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../core/async_tasks.dart';
import '../core/models.dart';
import '../core/storage.dart';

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

  Map<String, Object?> toJson() => {
    'source': source,
    'url': url,
    'author': author,
    'current': currentId,
    'items': [
      for (final item in items) {'id': item.id, 'title': item.title},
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

class AuthorPlaylists extends ChangeNotifier {
  AuthorPlaylists._();
  static final instance = AuthorPlaylists._();
  final _writes = SerialExecutor();
  Map<String, AuthorPlaylist> _lists = {};
  Future<void>? _loading;

  Iterable<AuthorPlaylist> get lists => _lists.values.toList();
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
      });
}
