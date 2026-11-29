import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/localization.dart';
import '../../core/models.dart';
import '../../core/settings.dart';
import '../../engine/source_manager.dart';
import '../../subscriptions/subscription_store.dart';
import '../../subscriptions/updater.dart';
import '../kit/adaptive_sheet.dart';
import '../nav.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/content_translation.dart';
import '../widgets/metadata_text_row.dart';
import '../widgets/text_translation.dart';

/// Shown above the description when the work matches the content filter.
class BlockedNotice extends StatelessWidget {
  const BlockedNotice({super.key, required this.tags, this.onReveal});
  final List<String> tags;
  final VoidCallback? onReveal;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: Gap.page,
        vertical: Gap.s,
      ),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: c.surfaceContainer,
          borderRadius: Radii.small,
        ),
        child: Padding(
          padding: const EdgeInsets.all(Gap.m),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    Icons.visibility_off_outlined,
                    color: c.onSurfaceVariant,
                    size: 18,
                  ),
                  const SizedBox(width: Gap.s),
                  Expanded(
                    child: Text(
                      tr('包含已屏蔽的内容：{tags}', {'tags': tags.join(tr('、'))}),
                      style: context.text.bodyMedium?.copyWith(
                        color: c.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ),
              if (onReveal != null) ...[
                const SizedBox(height: Gap.s),
                TextButton.icon(
                  onPressed: onReveal,
                  icon: const Icon(Icons.visibility_outlined),
                  label: Text(tr('显示已屏蔽内容')),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Tag groups by namespace. Tap searches the tag on this site; long-press offers copy,
/// translate, subscribe and block.
class TagSection extends StatefulWidget {
  const TagSection({super.key, required this.detail, required this.source});
  final WorkDetail detail;
  final String source;

  @override
  State<TagSection> createState() => _TagSectionState();
}

class _TagSectionState extends State<TagSection> {
  WorkDetail get detail => widget.detail;
  String get source => widget.source;
  bool _selecting = false;
  final _terms = <String>{};

  @override
  void didUpdateWidget(TagSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (source != oldWidget.source || detail.id != oldWidget.detail.id) {
      _terms.clear();
      _selecting = false;
    } else if (detail != oldWidget.detail) {
      final available = _availableTerms;
      _terms.retainAll(available);
      if (available.length < 2) _selecting = false;
    }
  }

  Set<String> get _availableTerms => {
    for (final group in detail.tagGroups)
      for (final tag in group.tags)
        if (tag.searchTerm?.isNotEmpty == true) tag.searchTerm!,
  };

  bool _canAdd(String term) {
    final count = detail.tagSearchMaxTerms;
    final length = detail.tagSearchMaxLength;
    return (count == null || _terms.length < count) &&
        (length == null || [..._terms, term].join(' ').length <= length);
  }

  void _search(BuildContext context, TagRef t) {
    Nav.openSourceSearch(
      context,
      source,
      keyword: t.keyword,
      filters: t.filters.isEmpty ? null : t.filters.cast<String, Object?>(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final groups = [...detail.tagGroups];
    final hasAuthorGroup = groups.any(
      (g) => g.tags.any((t) => detail.authors.contains(t.name)),
    );
    final authorSearch = detail.authorSearch;
    final copy =
        SourceManager.instance.manifest(source)?.copy ?? PluginCopy.none;
    final labels = {
      if (!_selecting && !hasAuthorGroup && detail.authors.isNotEmpty) tr('作者'),
      for (final group in groups)
        if (!_selecting ||
            group.tags.any((t) => t.searchTerm?.isNotEmpty == true))
          copy.text(group.label),
    };
    final style = context.text.labelMedium?.copyWith(
      color: context.colors.onSurfaceVariant,
    );
    var labelWidth = 48.0;
    for (final label in labels) {
      final width =
          TextPainter.computeWidth(
            text: TextSpan(text: label, style: style),
            textDirection: Directionality.of(context),
            textScaler: MediaQuery.textScalerOf(context),
          ).ceilToDouble() +
          Gap.m;
      if (width > labelWidth) labelWidth = width;
    }
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: Gap.page),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (_availableTerms.length >= 2)
            Padding(
              padding: const EdgeInsets.only(bottom: Gap.s),
              child: Wrap(
                spacing: Gap.s,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (_selecting)
                    FilledButton.tonalIcon(
                      onPressed: _terms.length < 2
                          ? null
                          : () {
                              final tag = groups
                                  .expand((g) => g.tags)
                                  .firstWhere(
                                    (t) => t.searchTerm == _terms.first,
                                  );
                              Nav.openSourceSearch(
                                context,
                                source,
                                keyword: _terms.join(' '),
                                filters: tag.filters,
                              );
                            },
                      icon: const Icon(Icons.search),
                      label: Text(tr('搜索（{count}）', {'count': _terms.length})),
                    ),
                  TextButton.icon(
                    onPressed: () => setState(() {
                      _selecting = !_selecting;
                      _terms.clear();
                    }),
                    icon: Icon(
                      _selecting ? Icons.close : Icons.checklist_rounded,
                    ),
                    label: Text(tr(_selecting ? '取消' : '多选标签')),
                  ),
                ],
              ),
            ),
          if (!_selecting && !hasAuthorGroup && detail.authors.isNotEmpty)
            _row(tr('作者'), style, labelWidth, [
              for (final a in detail.authors)
                _TagChip(
                  label: a,
                  source: source,
                  machineTranslation: false,
                  onTap: () => authorSearch?['url'] is String
                      ? Nav.openContentLink(
                          context,
                          source,
                          authorSearch!['url'] as String,
                          playlistAuthor: a,
                        )
                      : Nav.openSourceSearch(
                          context,
                          source,
                          keyword: (authorSearch?['keyword'] ?? a).toString(),
                          filters: (authorSearch?['filters'] as Map?)
                              ?.cast<String, Object?>(),
                        ),
                  subscriptionTag: TagRef(
                    a,
                    (authorSearch?['keyword'] ?? a).toString(),
                    (authorSearch?['filters'] as Map? ?? {})
                        .cast<String, dynamic>(),
                    null,
                  ),
                ),
            ]),
          for (final g in groups)
            if (!_selecting ||
                g.tags.any((t) => t.searchTerm?.isNotEmpty == true))
              _row(copy.text(g.label), style, labelWidth, [
                for (final t in g.tags)
                  if (!_selecting || t.searchTerm?.isNotEmpty == true)
                    _TagChip(
                      selected: _selecting
                          ? _terms.contains(t.searchTerm)
                          : null,
                      onSelect:
                          !_selecting ||
                              (!_terms.contains(t.searchTerm) &&
                                  !_canAdd(t.searchTerm!))
                          ? null
                          : (selected) => setState(() {
                              if (selected) {
                                _terms.add(t.searchTerm!);
                              } else {
                                _terms.remove(t.searchTerm);
                              }
                            }),
                      label: t.name,
                      source: source,
                      onTap: () => _search(context, t),
                      count: t.count,
                      namespace: g.namespace,
                      machineTranslation: !const {
                        'artist',
                        'author',
                        'actor',
                        'character',
                        'group',
                        'circle',
                        'creator',
                        'studio',
                        'publisher',
                        'director',
                        'uploader',
                        'model',
                        'cosplayer',
                        'performer',
                      }.contains(g.namespace.toLowerCase()),
                      subscriptionTag: t,
                    ),
              ]),
          if (detail.uploader.isNotEmpty)
            MetadataTextRow(label: tr('上传者'), value: detail.uploader),
        ],
      ),
    );
  }

  Widget _row(
    String label,
    TextStyle? style,
    double labelWidth,
    List<Widget> chips,
  ) {
    final heading = Text(label, style: style);
    final tags = Wrap(spacing: Gap.xs, runSpacing: Gap.xs, children: chips);
    return Padding(
      padding: const EdgeInsets.only(bottom: Gap.xs),
      child: LayoutBuilder(
        builder: (context, bounds) {
          if (labelWidth > bounds.maxWidth / 3) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                heading,
                const SizedBox(height: Gap.xs),
                tags,
              ],
            );
          }
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: labelWidth,
                child: Padding(
                  padding: const EdgeInsetsDirectional.only(
                    top: Gap.xs,
                    end: Gap.s,
                  ),
                  child: heading,
                ),
              ),
              Expanded(child: tags),
            ],
          );
        },
      ),
    );
  }
}

class _TagChip extends StatelessWidget {
  const _TagChip({
    required this.label,
    required this.source,
    required this.onTap,
    this.count,
    this.selected,
    this.onSelect,
    this.namespace = '',
    this.subscriptionTag,
    this.machineTranslation = true,
  });
  final String label;
  final String source;
  final VoidCallback onTap;
  final int? count;
  final bool? selected;
  final ValueChanged<bool>? onSelect;
  final String namespace;
  final TagRef? subscriptionTag;
  final bool machineTranslation;

  Future<void> _menu(BuildContext context) async {
    final scoped = namespace.isEmpty ? null : '$namespace:$label';
    final canSubscribe =
        SourceManager.instance.manifest(source)?.canSubscribeTo('filter') ==
            true &&
        subscriptionTag != null;
    final action = await showAdaptiveSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              title: SelectionContainer.disabled(
                child: Text(scoped ?? label, style: ctx.text.titleMedium),
              ),
            ),
            ListTile(
              leading: const Icon(Icons.copy_rounded),
              title: SelectionContainer.disabled(child: Text(tr('复制'))),
              onTap: () => Navigator.pop(ctx, 'copy'),
            ),
            ListTile(
              leading: const Icon(Icons.translate),
              title: SelectionContainer.disabled(child: Text(tr('翻译'))),
              onTap: () => Navigator.pop(ctx, 'translate'),
            ),
            if (canSubscribe)
              ListTile(
                leading: const Icon(Icons.notifications_none_rounded),
                title: SelectionContainer.disabled(child: Text(tr('订阅此标签更新'))),
                onTap: () => Navigator.pop(ctx, 'subscribe'),
              ),
            ListTile(
              leading: const Icon(Icons.block_rounded),
              title: SelectionContainer.disabled(
                child: Text(tr('屏蔽「{label}」', {'label': label})),
              ),
              onTap: () => Navigator.pop(ctx, 'block'),
            ),
            if (scoped != null)
              ListTile(
                leading: const Icon(Icons.block_outlined),
                title: SelectionContainer.disabled(
                  child: Text(tr('仅屏蔽「{label}」', {'label': scoped})),
                ),
                onTap: () => Navigator.pop(ctx, 'blockScoped'),
              ),
          ],
        ),
      ),
    );
    if (!context.mounted || action == null) return;
    switch (action) {
      case 'subscribe':
        final tag = subscriptionTag!;
        await SubscriptionStore.instance.load();
        await SubscriptionStore.instance.add(
          source: source,
          target: jsonEncode({'keyword': tag.keyword, 'filters': tag.filters}),
          label: label,
          dimension: 'filter',
        );
        unawaited(SubscriptionUpdater.instance.run(force: true));
        if (context.mounted) context.toast(tr('已添加更新订阅'));
      case 'translate':
        await showTextTranslation(
          context,
          label,
          source: source,
          namespace: namespace,
          tag: true,
        );
      case 'copy':
        await Clipboard.setData(ClipboardData(text: label));
        if (context.mounted) {
          context.toast(tr('已复制「{label}」', {'label': label}));
        }
      case 'block':
      case 'blockScoped':
        final entry = action == 'block' ? label : scoped!;
        AppSettings.instance.addBlockedTag(entry);
        context.toast(tr('已屏蔽「{label}」，列表中将隐藏带有该标签的作品', {'label': entry}));
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final content = ContentTranslation(
      text: label,
      source: source,
      namespace: namespace,
      tag: true,
      machineTranslation: machineTranslation,
      builder: (value) => Text.rich(
        TextSpan(
          children: [
            TextSpan(text: value),
            if (count != null)
              TextSpan(
                text: '  ${formatCount(count)}',
                style: context.text.labelSmall?.copyWith(
                  color: c.onSurfaceVariant,
                ),
              ),
          ],
        ),
        style: selected == null ? context.text.labelMedium : null,
      ),
    );
    if (selected != null) {
      return FilterChip(
        label: SelectionContainer.disabled(child: content),
        selected: selected!,
        showCheckmark: false,
        onSelected: onSelect,
      );
    }
    return ActionTag(
      onTap: onTap,
      onLongPress: () => _menu(context),
      child: content,
    );
  }
}
