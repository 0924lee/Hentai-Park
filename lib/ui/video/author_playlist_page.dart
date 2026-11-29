import 'package:dio/dio.dart';
import 'package:flutter/material.dart';

import '../../core/localization.dart';
import '../../core/models.dart';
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
            listenable: store,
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

class AuthorPlaylistPage extends StatefulWidget {
  const AuthorPlaylistPage({super.key, required this.list});
  final AuthorPlaylist list;

  @override
  State<AuthorPlaylistPage> createState() => _AuthorPlaylistPageState();
}

class _AuthorPlaylistPageState extends State<AuthorPlaylistPage> {
  late AuthorPlaylist _list = widget.list;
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
    final blocked = TagBlocklist.current().matchItem(work);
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
      await AuthorPlaylists.instance.save(selected);
      if (!mounted) return;
      _token.cancel();
      setState(() {
        _list = selected;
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
              child: ListView.builder(
                itemExtent: 64,
                controller: scroll,
                itemCount: _list.items.length,
                itemBuilder: (context, index) {
                  final item = _list.items[index];
                  final position = Library.instance
                      .historyOf(item.uid)
                      ?.position;
                  return ListTile(
                    selected: index == _list.index,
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
                    onTap: () => Navigator.pop(context, index),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
    final wide = MediaQuery.sizeOf(context).width >= 720;
    int? index;
    try {
      index = wide
          ? await showDialog<int>(
              context: context,
              useRootNavigator: false,
              builder: (context) => Dialog(
                alignment: AlignmentDirectional.centerEnd,
                child: SizedBox(width: 360, child: content(context)),
              ),
            )
          : await showAdaptiveSheet<int>(
              context: context,
              isScrollControlled: true,
              builder: content,
            );
    } finally {
      scroll.dispose();
    }
    if (index != null) await _select(index);
  }

  @override
  void dispose() {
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
