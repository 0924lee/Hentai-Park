import 'package:dio/dio.dart';
import 'package:flutter/material.dart';

import '../../core/localization.dart';
import '../../core/models.dart';
import '../../core/settings.dart';
import '../../core/tag_blocklist.dart';
import '../../engine/source_manager.dart';
import '../../library/author_playlists.dart';
import '../../library/library.dart';
import '../kit/adaptive_sheet.dart';
import '../nav.dart';
import '../theme.dart';
import 'video_page.dart';

class AuthorPlaylistsPage extends StatelessWidget {
  const AuthorPlaylistsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final store = AuthorPlaylists.instance;
    return Scaffold(
      appBar: AppBar(title: Text(tr('播放列表'))),
      body: FutureBuilder(
        future: store.load(),
        builder: (context, snapshot) {
          if (snapshot.hasError) return Center(child: Text(tr('加载失败')));
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          return ListenableBuilder(
            listenable: Listenable.merge([store, TagBlocklist.changes]),
            builder: (context, _) {
              final lists = store.lists.toList();
              if (lists.isEmpty) return Center(child: Text(tr('没有播放列表')));
              return ListView.builder(
                itemCount: lists.length,
                itemBuilder: (context, index) {
                  final list = lists[index];
                  return ListTile(
                    leading: const Icon(Icons.playlist_play),
                    title: Text(list.author),
                    subtitle: PlaylistPosition(list: list),
                    onTap: () =>
                        Nav.push(context, AuthorPlaylistPage(list: list)),
                  );
                },
              );
            },
          );
        },
      ),
    );
  }
}

class PlaylistPosition extends StatelessWidget {
  const PlaylistPosition({super.key, required this.list});
  final AuthorPlaylist list;

  @override
  Widget build(BuildContext context) {
    final uid = list.items[list.index].uid;
    final library = Library.instance;
    return ListenableBuilder(
      listenable: library.work(uid),
      builder: (context, _) => Text(
        tr('第 {current} 条 / 共 {total} 条 · {time}', {
          'current': list.index + 1,
          'total': list.items.length,
          'time': Duration(seconds: library.historyOf(uid)?.position ?? 0)
              .toString()
              .split('.')
              .first,
        }),
      ),
    );
  }
}

class AuthorPlaylistPage extends StatelessWidget {
  const AuthorPlaylistPage({super.key, required this.list});
  final AuthorPlaylist list;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: TagBlocklist.changes,
    builder: (context, _) {
      final visible = list.visible();
      if (visible == null) {
        return Scaffold(
          appBar: AppBar(),
          body: Center(child: Text(tr('没有视频'))),
        );
      }
      return _PlaylistPlayer(list: visible);
    },
  );
}

class _PlaylistPlayer extends StatefulWidget {
  const _PlaylistPlayer({required this.list});
  final AuthorPlaylist list;

  @override
  State<_PlaylistPlayer> createState() => _PlaylistPlayerState();
}

class _PlaylistPlayerState extends State<_PlaylistPlayer> {
  late AuthorPlaylist _list = widget.list;
  final _privacy = AppSettings.instance.watch({'incognito'});
  bool _privateSession = AppSettings.instance.incognito;

  @override
  void initState() {
    super.initState();
    _privacy.addListener(_privacyChanged);
  }

  void _privacyChanged() {
    if (AppSettings.instance.incognito) _privateSession = true;
  }

  @override
  void didUpdateWidget(_PlaylistPlayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    final current = _list.currentId;
    if (widget.list.items.any((item) => item.id == current)) {
      _list = widget.list.at(current);
    } else {
      _token.cancel();
      _list = widget.list;
      _token = CancelToken();
      _work = _load();
    }
  }

  CancelToken _token = CancelToken();
  late Future<WorkDetail> _work = _load();
  bool _switching = false;

  Future<WorkDetail> _load() async {
    final item = _list.items[_list.index];
    final work = await SourceManager.instance.detail(
      item.source,
      item.id,
      preview: item,
      cancelToken: _token,
    );
    final blocked = TagBlocklist.current().matchDetail(work).firstOrNull;
    if (blocked != null) throw SourceError('BLOCKED', blocked);
    return work;
  }

  Future<void> _select(int index) async {
    if (!mounted ||
        _switching ||
        index < 0 ||
        index >= _list.items.length ||
        index == _list.index) {
      return;
    }
    _switching = true;
    try {
      final selected = _list.at(_list.items[index].id);
      await AuthorPlaylists.instance.savePosition(
        selected,
        canCommit: () => mounted && !_privateSession,
      );
      if (!mounted ||
          !_list.items.any((item) => item.id == selected.currentId)) {
        return;
      }
      _token.cancel();
      setState(() {
        _list = _list.at(selected.currentId);
        _token = CancelToken();
        _work = _load();
      });
    } catch (_) {
      if (mounted) context.toast(tr('保存失败'));
    } finally {
      _switching = false;
    }
  }

  Future<void> _pick() async {
    final scroll = ScrollController(initialScrollOffset: _list.index * 64.0);
    Widget content(BuildContext context) => SafeArea(
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * .7,
        child: Column(
          children: [
            ListTile(title: Text(tr('播放列表')), subtitle: Text(_list.author)),
            Expanded(
              child: ListenableBuilder(
                listenable: TagBlocklist.changes,
                builder: (context, _) {
                  final items =
                      widget.list.visible()?.items ?? const <WorkItem>[];
                  return ListView.builder(
                    itemExtent: 64,
                    controller: scroll,
                    itemCount: items.length,
                    itemBuilder: (context, index) {
                      final item = items[index];
                      final position = Library.instance
                          .historyOf(item.uid)
                          ?.position;
                      return ListTile(
                        selected: item.id == _list.currentId,
                        leading: Text('${index + 1}'),
                        title: Text(
                          item.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: position == null
                            ? null
                            : Text(
                                Duration(seconds: position)
                                    .toString()
                                    .split('.')
                                    .first,
                              ),
                        onTap: () => Navigator.pop(context, item.id),
                      );
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
    final wide = MediaQuery.sizeOf(context).width >= 720;
    String? id;
    try {
      id = wide
          ? await showDialog<String>(
              context: context,
              useRootNavigator: false,
              builder: (context) => Dialog(
                alignment: AlignmentDirectional.centerEnd,
                child: SizedBox(width: 360, child: content(context)),
              ),
            )
          : await showAdaptiveSheet<String>(
              context: context,
              isScrollControlled: true,
              builder: content,
            );
    } finally {
      scroll.dispose();
    }
    if (id != null && mounted) {
      await _select(_list.items.indexWhere((item) => item.id == id));
    }
  }

  @override
  void dispose() {
    _privacy.removeListener(_privacyChanged);
    _token.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final index = _list.index;
    final VoidCallback? next = index + 1 < _list.items.length
        ? () => _select(index + 1)
        : null;
    final action = TextButton(
      onPressed: _pick,
      child: Text(
        tr('列表 {current} / {total}', {
          'current': index + 1,
          'total': _list.items.length,
        }),
      ),
    );
    return FutureBuilder(
      future: _work,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.done &&
            snapshot.hasData) {
          return VideoPage(
            key: ValueKey(_list.currentId),
            work: snapshot.data!,
            queueAction: action,
            onQueueList: _pick,
            onQueuePrevious: index > 0 ? () => _select(index - 1) : null,
            onQueueNext: next,
            onWorkCompleted: next,
          );
        }
        return Scaffold(
          appBar: AppBar(
            title: Text(_list.items[index].title),
            actions: [action],
          ),
          body: Center(
            child: snapshot.hasError
                ? Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(tr('加载失败')),
                      TextButton(
                        onPressed: () => setState(() => _work = _load()),
                        child: Text(tr('重试')),
                      ),
                      if (next != null)
                        TextButton(onPressed: next, child: Text(tr('跳过'))),
                    ],
                  )
                : const CircularProgressIndicator(),
          ),
        );
      },
    );
  }
}
