import 'package:dio/dio.dart';
import 'package:flutter/material.dart';

import '../../core/localization.dart';
import '../../core/models.dart';
import '../../engine/source_manager.dart';
import '../../library/author_playlists.dart';
import '../nav.dart';
import '../theme.dart';
import '../video/author_playlist_page.dart';
import '../voice/voice_work_filters.dart';
import '../widgets/content_translation.dart';
import '../widgets/paged_grid.dart';

/// 保留原站查询中的全部筛选语义，不把链接强行转换为应用的筛选表单。
class SourceLinkSearchPage extends StatefulWidget {
  const SourceLinkSearchPage({
    super.key,
    required this.source,
    required this.url,
    required this.manager,
    this.playlistAuthor,
  });
  final String source, url;
  final SourceManager manager;
  final String? playlistAuthor;
  @override
  State<SourceLinkSearchPage> createState() => _SourceLinkSearchPageState();
}

class _SourceLinkSearchPageState extends State<SourceLinkSearchPage> {
  final token = CancelToken();
  final _playlists = AuthorPlaylists.instance;
  CancelToken? _collection;
  final _collected = <String, WorkItem>{};
  final _cursors = <String>{};
  String? _cursor;
  int _page = 1;
  bool _startPlayback = true;
  bool _complete = false;
  bool _failed = false;
  bool get _hasPlaylist =>
      Theme.of(context).platform == TargetPlatform.android &&
      widget.playlistAuthor != null;
  late final _kind =
      widget.manager.manifest(widget.source)?.kind ?? MediaKind.comic;
  late final controller = PagedController(
    (page, cursor) => widget.manager.searchLink(
      widget.source,
      widget.url,
      page: page,
      cursor: cursor,
      cancelToken: token,
    ),
    source: widget.source,
  );
  @override
  void initState() {
    super.initState();
    controller.loadMore();
  }

  @override
  void dispose() {
    token.cancel();
    _collection?.cancel();
    controller.dispose();
    super.dispose();
  }

  Future<void> _collect({required bool play, bool retry = false}) async {
    if (_collection != null) return;
    if (!retry) {
      _collected.clear();
      _cursors.clear();
      _cursor = null;
      _page = 1;
      _complete = false;
      _startPlayback = play;
    }
    final request = CancelToken();
    setState(() {
      _failed = false;
      _collection = request;
    });
    try {
      while (!_complete) {
        final result = await widget.manager.searchLink(
          widget.source,
          widget.url,
          page: _page,
          cursor: _cursor,
          cancelToken: request,
        );
        if (!mounted || request.isCancelled) return;
        final additions = {
          for (final item in result.items)
            if (!_collected.containsKey(item.id)) item.id: item,
        };
        final cursor = result.cursor;
        if ((additions.isEmpty && (_page > 1 || result.hasNext)) ||
            (result.hasNext && cursor != null && !_cursors.add(cursor))) {
          throw SourceError('PARSE', '媒体数据无效');
        }
        setState(() => _collected.addAll(additions));
        _page++;
        _cursor = cursor;
        _complete = !result.hasNext;
      }
      if (_collected.isEmpty) {
        context.toast(tr('没有视频'));
        return;
      }
      await _playlists.load();
      if (!mounted || request.isCancelled) return;
      final old = _playlists.get(widget.source, widget.url);
      final saved = AuthorPlaylist(
        widget.source,
        widget.url,
        widget.playlistAuthor!,
        List.unmodifiable(_collected.values),
        _collected.containsKey(old?.currentId)
            ? old!.currentId
            : _collected.keys.first,
      );
      final committed = await _playlists.save(
        saved,
        canCommit: () => mounted && !request.isCancelled,
      );
      if (committed && mounted && !request.isCancelled && _startPlayback) {
        setState(() => _collection = null);
        await Nav.push(context, AuthorPlaylistPage(list: saved));
      }
    } catch (_) {
      if (mounted && !request.isCancelled) setState(() => _failed = true);
    } finally {
      if (mounted && identical(_collection, request)) {
        setState(() => _collection = null);
      }
    }
  }

  Widget _playlistHeader() => FutureBuilder(
    future: _playlists.load(),
    builder: (context, snapshot) => ListenableBuilder(
      listenable: _playlists,
      builder: (context, _) {
        final saved = _playlists.get(widget.source, widget.url);
        final collecting = _collection != null;
        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                widget.playlistAuthor!,
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              if (saved != null) PlaylistPosition(list: saved),
              if (collecting || _failed)
                Text(tr('已找到 {count} 条视频', {'count': _collected.length})),
              if (_failed) Text(tr('加载失败')),
              if (snapshot.hasError) Text(tr('加载失败')),
              Wrap(
                spacing: 8,
                children: [
                  if (collecting)
                    OutlinedButton(
                      onPressed: () => setState(() {
                        _collection?.cancel();
                        _collection = null;
                      }),
                      child: Text(tr('取消')),
                    )
                  else if (_failed) ...[
                    FilledButton(
                      onPressed: () =>
                          _collect(play: _startPlayback, retry: true),
                      child: Text(tr('重试')),
                    ),
                    if (saved != null)
                      OutlinedButton(
                        onPressed: () =>
                            Nav.push(context, AuthorPlaylistPage(list: saved)),
                        child: Text(tr('继续播放')),
                      ),
                  ] else if (saved == null)
                    FilledButton.icon(
                      onPressed:
                          snapshot.connectionState == ConnectionState.done &&
                              !snapshot.hasError
                          ? () => _collect(play: true)
                          : null,
                      icon: const Icon(Icons.play_arrow),
                      label: Text(tr('播放全部')),
                    )
                  else ...[
                    FilledButton.icon(
                      onPressed: () =>
                          Nav.push(context, AuthorPlaylistPage(list: saved)),
                      icon: const Icon(Icons.play_arrow),
                      label: Text(tr('继续播放')),
                    ),
                    OutlinedButton(
                      onPressed: () => _collect(play: false),
                      child: Text(tr('更新列表')),
                    ),
                  ],
                ],
              ),
              if (collecting) const LinearProgressIndicator(),
            ],
          ),
        );
      },
    ),
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(tr(_hasPlaylist ? '作者视频' : '原站链接搜索')),
      actions: const [TranslationControls()],
    ),
    body: RefreshIndicator(
      onRefresh: () => controller.refresh(retainItems: true),
      child: CustomScrollView(
        slivers: [
          if (_hasPlaylist) SliverToBoxAdapter(child: _playlistHeader()),
          if (widget.manager.manifest(widget.source)?.category ==
              SourceCategory.asmr)
            SliverToBoxAdapter(child: VoiceWorkFilters(controller: controller)),
          PagedSliverGrid(controller: controller, kind: _kind),
        ],
      ),
    ),
  );
}
