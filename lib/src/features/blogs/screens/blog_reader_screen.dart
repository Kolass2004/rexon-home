import 'dart:math' as math;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rexon_home/src/core/services/image_cache_service.dart';
import 'package:rexon_home/src/core/theme/app_theme.dart';
import 'package:rexon_home/src/core/utils/formatters.dart';
import 'package:rexon_home/src/core/widgets/markdown_blocks_view.dart';
import 'package:rexon_home/src/features/blogs/models/blog_models.dart';
import 'package:rexon_home/src/features/blogs/providers/blogs_provider.dart';

String formatBlogBadgeLabel(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return trimmed;
  final words = trimmed.split(RegExp(r'\s+'));
  return words.map((w) {
    final upper = w.toUpperCase();
    // Preserve well-known technical acronyms; format normal words cleanly.
    if (upper.length <= 4 &&
        const {
          'AI',
          'API',
          'CCNA',
          'CPU',
          'DNS',
          'GPU',
          'HTTP',
          'IP',
          'LAN',
          'R2',
          'SFTP',
          'SSH',
          'TCP',
          'UI',
          'WAN',
        }.contains(upper)) {
      return upper;
    }
    if (w.length == 1) return w.toUpperCase();
    return '${w[0].toUpperCase()}${w.substring(1).toLowerCase()}';
  }).join(' ');
}

String formatBlogReadTime(String raw) {
  final lower = raw.trim().toLowerCase();
  if (lower.isEmpty) return '3 min read';
  return lower;
}

class BlogReaderScreen extends ConsumerStatefulWidget {
  final BlogPostItem post;
  final BlogPostItem? nextPost;

  const BlogReaderScreen({
    super.key,
    required this.post,
    this.nextPost,
  });

  @override
  ConsumerState<BlogReaderScreen> createState() => _BlogReaderScreenState();
}

class _BlogReaderScreenState extends ConsumerState<BlogReaderScreen> {
  final ScrollController _scroll = ScrollController();
  final ValueNotifier<double> _progressNotifier = ValueNotifier<double>(0.0);
  final ValueNotifier<bool> _showBarTitleNotifier = ValueNotifier<bool>(false);
  final ValueNotifier<bool> _showBackToTopNotifier = ValueNotifier<bool>(false);
  double _fontSize = 15.5;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
  }

  @override
  void dispose() {
    _scroll.removeListener(_onScroll);
    _scroll.dispose();
    _progressNotifier.dispose();
    _showBarTitleNotifier.dispose();
    _showBackToTopNotifier.dispose();
    super.dispose();
  }

  static String _slugify(String value) {
    return value
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
        .replaceAll(RegExp(r'^-+|-+$'), '');
  }

  static String? _extractInternalBlogTarget(String rawHref) {
    final trimmed = rawHref.trim();
    if (trimmed.startsWith('blogs://')) {
      final target = Uri.decodeComponent(trimmed.substring('blogs://'.length))
          .split('#')
          .first
          .split('?')
          .first
          .replaceAll(RegExp(r'^/+|/+$'), '');
      return target.isEmpty ? null : target;
    }

    final normalized =
        trimmed.startsWith('rexonspace.in/') ? 'https://$trimmed' : trimmed;
    final uri = Uri.tryParse(normalized);
    if (uri == null) return null;

    final isRexonHost = uri.host.isEmpty ||
        uri.host == 'rexonspace.in' ||
        uri.host == 'www.rexonspace.in';
    if (!isRexonHost) return null;

    final segments = uri.pathSegments.where((s) => s.isNotEmpty).toList();
    if (segments.length >= 2 && segments.first.toLowerCase() == 'blogs') {
      return Uri.decodeComponent(segments[1]);
    }
    return null;
  }

  Future<void> _handleMarkdownLink(String rawHref) async {
    final href = rawHref.trim();
    if (href.isEmpty) return;

    final internalTarget = _extractInternalBlogTarget(href);
    if (internalTarget != null) {
      await _openInternalBlog(internalTarget);
      return;
    }

    if (href.startsWith('#')) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Section anchor not found in this post')),
      );
      return;
    }

    final resolved =
        href.startsWith('/') ? 'https://www.rexonspace.in$href' : href;
    await _launchExternalUrl(resolved);
  }

  Future<void> _openInternalBlog(String target) async {
    var posts = ref.read(blogsProvider).posts;
    if (posts.isEmpty) {
      await ref.read(blogsProvider.notifier).fetchBlogs();
      if (!mounted) return;
      posts = ref.read(blogsProvider).posts;
    }

    final lowerTarget = target.toLowerCase();
    final slugTarget = _slugify(target);
    BlogPostItem? matched;
    var matchedIndex = -1;

    for (var i = 0; i < posts.length; i++) {
      final candidate = posts[i];
      if (candidate.slug.toLowerCase() == lowerTarget ||
          candidate.id.toLowerCase() == lowerTarget ||
          (slugTarget.isNotEmpty &&
              (_slugify(candidate.slug) == slugTarget ||
                  _slugify(candidate.title) == slugTarget))) {
        matched = candidate;
        matchedIndex = i;
        break;
      }
    }

    if (matched == null) {
      final safeSlug = slugTarget.isNotEmpty
          ? slugTarget
          : Uri.encodeComponent(target);
      await _launchExternalUrl('https://www.rexonspace.in/blogs/$safeSlug');
      return;
    }

    if (matched.slug == widget.post.slug && matched.id == widget.post.id) {
      if (_scroll.hasClients) {
        await _scroll.animateTo(
          0,
          duration: const Duration(milliseconds: 280),
          curve: Curves.easeOutCubic,
        );
      }
      return;
    }

    final nextPost =
        matchedIndex + 1 < posts.length ? posts[matchedIndex + 1] : null;
    if (!mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => BlogReaderScreen(
          post: matched!,
          nextPost: nextPost,
        ),
      ),
    );
  }

  Future<void> _launchExternalUrl(String rawUrl) async {
    final opened = await Formatters.safeLaunchExternalUrl(rawUrl);
    if (!opened && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not open ${rawUrl.trim()}')),
      );
    }
  }

  void _onScroll() {
    if (!_scroll.hasClients) return;
    final max = _scroll.position.maxScrollExtent;
    final px = _scroll.position.pixels;
    final nextProgress = max <= 0 ? 0.0 : (px / max).clamp(0.0, 1.0);
    final nextBarTitle = px > 220;
    final nextTop = px > 420;
    if ((nextProgress - _progressNotifier.value).abs() >= 0.015) {
      _progressNotifier.value = nextProgress;
    }
    if (nextBarTitle != _showBarTitleNotifier.value) {
      _showBarTitleNotifier.value = nextBarTitle;
    }
    if (nextTop != _showBackToTopNotifier.value) {
      _showBackToTopNotifier.value = nextTop;
    }
  }

  void _openFontSizeSheet(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      showDragHandle: true,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            final rx = ctx.rx;
            final options = [
              (label: 'Compact', size: 14.0),
              (label: 'Comfort', size: 15.5),
              (label: 'Large', size: 17.5),
            ];
            return Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Reading size',
                    style: AppTheme.headerStyle(
                      fontSize: 19,
                      color: rx.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Adjust article body text size for comfortable reading.',
                    style: TextStyle(fontSize: 13, color: rx.textSecondary),
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: options.map((opt) {
                      final active = (_fontSize - opt.size).abs() < 0.1;
                      return Expanded(
                        child: Padding(
                          padding: EdgeInsets.only(
                            right: opt.label == 'Large' ? 0 : 8,
                          ),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(18),
                            onTap: () {
                              setState(() => _fontSize = opt.size);
                              setSheetState(() {});
                            },
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 160),
                              padding: const EdgeInsets.symmetric(vertical: 14),
                              decoration: BoxDecoration(
                                color: active ? rx.accentSoft : rx.card,
                                borderRadius: BorderRadius.circular(18),
                                border: active
                                    ? Border.all(color: rx.accent, width: 1.4)
                                    : null,
                              ),
                              child: Column(
                                children: [
                                  Text(
                                    'Aa',
                                    style: TextStyle(
                                      fontFamily: AppTheme.headerFont,
                                      fontSize: opt.size + 3,
                                      fontWeight: FontWeight.w700,
                                      color:
                                          active ? rx.accent : rx.textPrimary,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    opt.label,
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: active
                                          ? FontWeight.w700
                                          : FontWeight.w500,
                                      color: active
                                          ? rx.accent
                                          : rx.textSecondary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final rx = context.rx;
    final post = widget.post;
    final categoryLabel = formatBlogBadgeLabel(post.category);
    final readTimeLabel = formatBlogReadTime(post.readTime);

    return Scaffold(
      backgroundColor: rx.bg,
      floatingActionButton: ValueListenableBuilder<bool>(
        valueListenable: _showBackToTopNotifier,
        builder: (context, showBackToTop, child) {
          return AnimatedScale(
            scale: showBackToTop ? 1.0 : 0.0,
            duration: const Duration(milliseconds: 180),
            curve: Curves.easeOutCubic,
            child: child,
          );
        },
        child: FloatingActionButton.small(
          onPressed: () {
            _scroll.animateTo(
              0,
              duration: const Duration(milliseconds: 340),
              curve: Curves.easeOutCubic,
            );
          },
          backgroundColor: rx.surface,
          foregroundColor: rx.accent,
          elevation: 3,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(999),
            side: BorderSide(color: rx.border),
          ),
          tooltip: 'Back to top',
          child: const Icon(Icons.keyboard_arrow_up_rounded),
        ),
      ),
      body: CustomScrollView(
        controller: _scroll,
        slivers: [
          SliverAppBar(
            pinned: true,
            backgroundColor: rx.bg,
            surfaceTintColor: Colors.transparent,
            leading: Padding(
              padding: const EdgeInsets.only(left: 8),
              child: Center(
                child: _CircleActionIcon(
                  icon: Icons.arrow_back_rounded,
                  tooltip: 'Back',
                  onTap: () => Navigator.of(context).pop(),
                ),
              ),
            ),
            titleSpacing: 6,
            title: ValueListenableBuilder<bool>(
              valueListenable: _showBarTitleNotifier,
              builder: (context, showBarTitle, child) {
                return AnimatedOpacity(
                  duration: const Duration(milliseconds: 180),
                  opacity: showBarTitle ? 1.0 : 0.0,
                  child: child,
                );
              },
              child: Text(
                post.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTheme.headerStyle(
                  fontSize: 16.5,
                  color: rx.textPrimary,
                ),
              ),
            ),
            actions: [
              _CircleActionIcon(
                icon: Icons.text_fields_rounded,
                tooltip: 'Reading size',
                onTap: () => _openFontSizeSheet(context),
              ),
              const SizedBox(width: 6),
              _CircleActionIcon(
                icon: Icons.link_rounded,
                tooltip: 'Copy link',
                onTap: () {
                  Clipboard.setData(ClipboardData(text: post.webUrl));
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text('Copied ${post.webUrl}')),
                  );
                },
              ),
              const SizedBox(width: 6),
              _CircleActionIcon(
                icon: Icons.open_in_new_rounded,
                tooltip: 'Open on web',
                onTap: () => Formatters.safeLaunchExternalUrl(post.webUrl),
              ),
              const SizedBox(width: 12),
            ],
            bottom: PreferredSize(
              preferredSize: const Size.fromHeight(3),
              child: SizedBox(
                height: 2.5,
                child: ValueListenableBuilder<double>(
                  valueListenable: _progressNotifier,
                  builder: (context, progress, _) {
                    return LinearProgressIndicator(
                      value: math.max(0.02, progress),
                      backgroundColor: rx.border.withValues(alpha: 0.45),
                      valueColor: AlwaysStoppedAnimation<Color>(rx.accent),
                    );
                  },
                ),
              ),
            ),
          ),
          SliverPadding(
            padding: EdgeInsets.fromLTRB(
              18,
              14,
              18,
              48 + MediaQuery.of(context).padding.bottom,
            ),
            sliver: SliverList(
              delegate: SliverChildListDelegate([
                if (post.coverImage != null) ...[
                  Hero(
                    tag: 'blog-cover-${post.id.isNotEmpty ? post.id : post.slug}',
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(28),
                      child: SizedBox(
                        height: 220,
                        width: double.infinity,
                        child: CachedNetImage(
                          url: post.coverImage!,
                          width: double.infinity,
                          height: 220,
                          fit: BoxFit.cover,
                          errorBuilder: (_) => Container(
                            color: rx.card,
                            alignment: Alignment.center,
                            child: Icon(
                              Icons.article_outlined,
                              size: 38,
                              color: rx.textMuted,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 18),
                ],
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 11,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: rx.accentSoft,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        categoryLabel,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: rx.accent,
                        ),
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 11,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: rx.card,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.schedule_rounded,
                            size: 13,
                            color: rx.textSecondary,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            readTimeLabel,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: rx.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (post.views != null)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: rx.card,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          '${post.views} views',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w500,
                            color: rx.textMuted,
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 14),
                Text(
                  post.title,
                  style: AppTheme.headerStyle(
                    fontSize: 26,
                    color: rx.textPrimary,
                    letterSpacing: -0.55,
                  ).copyWith(height: 1.2),
                ),
                if (post.excerpt.trim().isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Text(
                    post.excerpt.trim(),
                    style: TextStyle(
                      fontSize: 15,
                      height: 1.5,
                      color: rx.textSecondary,
                    ),
                  ),
                ],
                const SizedBox(height: 16),
                OneUiCard(
                  radius: 22,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 12,
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 38,
                        height: 38,
                        decoration: BoxDecoration(
                          color: rx.accentSoft,
                          shape: BoxShape.circle,
                        ),
                        alignment: Alignment.center,
                        child: Text(
                          post.authorName.isNotEmpty
                              ? post.authorName[0].toUpperCase()
                              : 'R',
                          style: AppTheme.headerStyle(
                            fontSize: 15,
                            color: rx.accent,
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              post.authorName,
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w700,
                                color: rx.textPrimary,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                            if (post.authorRole != null &&
                                post.authorRole!.isNotEmpty)
                              Text(
                                post.authorRole!,
                                style: TextStyle(
                                  fontSize: 12,
                                  color: rx.textSecondary,
                                ),
                                overflow: TextOverflow.ellipsis,
                              ),
                          ],
                        ),
                      ),
                      if (post.formattedDate.isNotEmpty)
                        Text(
                          post.formattedDate,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                            color: rx.textMuted,
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 18),
                OneUiCard(
                  radius: 26,
                  padding: const EdgeInsets.fromLTRB(18, 18, 18, 22),
                  child: MarkdownBlocksView(
                    content: post.content,
                    baseFontSize: _fontSize,
                    onLinkTap: _handleMarkdownLink,
                  ),
                ),
                if (post.tags.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: post.tags
                        .map(
                          (t) => Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 6,
                            ),
                            decoration: BoxDecoration(
                              color: rx.surface,
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(color: rx.border),
                            ),
                            child: Text(
                              '#$t',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w500,
                                color: rx.textSecondary,
                              ),
                            ),
                          ),
                        )
                        .toList(),
                  ),
                ],
                if (widget.nextPost != null) ...[
                  const SizedBox(height: 20),
                  OneUiCard(
                    radius: 24,
                    onTap: () => Navigator.of(context).pushReplacement(
                      MaterialPageRoute<void>(
                        builder: (_) =>
                            BlogReaderScreen(post: widget.nextPost!),
                      ),
                    ),
                    padding: const EdgeInsets.all(16),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Up next',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                  color: rx.accent,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                widget.nextPost!.title,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: AppTheme.headerStyle(
                                  fontSize: 15.5,
                                  color: rx.textPrimary,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 12),
                        Container(
                          width: 38,
                          height: 38,
                          decoration: BoxDecoration(
                            color: rx.accentSoft,
                            shape: BoxShape.circle,
                          ),
                          child: Icon(
                            Icons.arrow_forward_rounded,
                            size: 18,
                            color: rx.accent,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ]),
            ),
          ),
        ],
      ),
    );
  }
}

class _CircleActionIcon extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  const _CircleActionIcon({
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final rx = context.rx;
    return Tooltip(
      message: tooltip,
      child: Material(
        color: rx.surface,
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: rx.border, width: 0.8),
            ),
            alignment: Alignment.center,
            child: Icon(icon, size: 19, color: rx.textPrimary),
          ),
        ),
      ),
    );
  }
}
