import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:rexon_home/src/core/services/image_cache_service.dart';
import 'package:rexon_home/src/core/theme/app_theme.dart';
import 'package:rexon_home/src/features/blogs/models/blog_models.dart';
import 'package:rexon_home/src/features/blogs/providers/blogs_provider.dart';
import 'package:rexon_home/src/features/blogs/screens/blog_reader_screen.dart';
import 'package:url_launcher/url_launcher.dart';

class BlogsScreen extends ConsumerStatefulWidget {
  const BlogsScreen({super.key});

  @override
  ConsumerState<BlogsScreen> createState() => _BlogsScreenState();
}

class _BlogsScreenState extends ConsumerState<BlogsScreen> {
  final _searchCtrl = TextEditingController();
  bool _showSearch = false;

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  void _openPost(BlogPostItem post, BlogPostItem? nextPost) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => BlogReaderScreen(post: post, nextPost: nextPost),
      ),
    );
  }

  void _copyPostLink(BlogPostItem post) {
    Clipboard.setData(ClipboardData(text: post.webUrl));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Copied ${post.webUrl}')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final blogs = ref.watch(blogsProvider);
    final filtered = blogs.filteredPosts;
    final topics = blogs.availableTopics;
    final rx = context.rx;

    return Scaffold(
      backgroundColor: rx.bg,
      body: SafeArea(
        bottom: false,
        child: RefreshIndicator(
          onRefresh: () => ref.read(blogsProvider.notifier).fetchBlogs(),
          color: rx.accent,
          backgroundColor: rx.surface,
          child: CustomScrollView(
            slivers: [
              // Spacious One UI Editorial Header
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 14, 16, 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Blogs',
                                  style: AppTheme.headerStyle(
                                    fontSize: 29,
                                    color: rx.textPrimary,
                                    letterSpacing: -0.65,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  blogs.posts.isEmpty
                                      ? 'rexonspace.in'
                                      : '${blogs.posts.length} articles • rexonspace.in',
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w500,
                                    color: rx.textSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          _HeaderCircleButton(
                            icon: _showSearch
                                ? Icons.close_rounded
                                : Icons.search_rounded,
                            tooltip:
                                _showSearch ? 'Close search' : 'Search blogs',
                            active: _showSearch || blogs.query.isNotEmpty,
                            onTap: () {
                              setState(() {
                                _showSearch = !_showSearch;
                                if (!_showSearch && blogs.query.isNotEmpty) {
                                  _searchCtrl.clear();
                                  ref.read(blogsProvider.notifier).setQuery('');
                                }
                              });
                            },
                          ),
                          const SizedBox(width: 8),
                          _HeaderCircleButton(
                            icon: Icons.public_rounded,
                            tooltip: 'Open web feed',
                            onTap: () => launchUrl(
                              Uri.parse('https://www.rexonspace.in/blogs'),
                              mode: LaunchMode.externalApplication,
                            ),
                          ),
                          const SizedBox(width: 8),
                          _HeaderCircleButton(
                            icon: Icons.refresh_rounded,
                            tooltip: 'Refresh feed',
                            loading: blogs.isLoading && blogs.posts.isNotEmpty,
                            onTap: () =>
                                ref.read(blogsProvider.notifier).fetchBlogs(),
                          ),
                        ],
                      ),
                      AnimatedSize(
                        duration: const Duration(milliseconds: 220),
                        curve: Curves.easeOutCubic,
                        child: _showSearch
                            ? Padding(
                                padding: const EdgeInsets.only(top: 12),
                                child: TextField(
                                  controller: _searchCtrl,
                                  autofocus: true,
                                  onChanged: (v) => ref
                                      .read(blogsProvider.notifier)
                                      .setQuery(v),
                                  style: TextStyle(
                                    fontSize: 14,
                                    color: rx.textPrimary,
                                  ),
                                  decoration: InputDecoration(
                                    hintText: 'Search titles, topics, or tags...',
                                    prefixIcon: const Icon(
                                      Icons.search_rounded,
                                      size: 19,
                                    ),
                                    suffixIcon: blogs.query.isNotEmpty
                                        ? IconButton(
                                            icon: const Icon(
                                              Icons.clear_rounded,
                                              size: 17,
                                            ),
                                            onPressed: () {
                                              _searchCtrl.clear();
                                              ref
                                                  .read(blogsProvider.notifier)
                                                  .setQuery('');
                                            },
                                          )
                                        : null,
                                  ),
                                ),
                              )
                            : const SizedBox.shrink(),
                      ),
                    ],
                  ),
                ),
              ),

              if (topics.length > 1)
                SliverToBoxAdapter(
                  child: SizedBox(
                    height: 46,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 6),
                      itemCount: topics.length,
                      separatorBuilder: (_, _) => const SizedBox(width: 8),
                      itemBuilder: (_, idx) {
                        final tag = topics[idx];
                        final selected = blogs.selectedTag == tag;
                        final label = tag == 'ALL'
                            ? 'All'
                            : formatBlogBadgeLabel(tag);
                        return GestureDetector(
                          onTap: () => ref
                              .read(blogsProvider.notifier)
                              .setSelectedTag(tag),
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 180),
                            curve: Curves.easeOutCubic,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 8,
                            ),
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: selected ? rx.accent : rx.surface,
                              borderRadius: BorderRadius.circular(999),
                              border: selected
                                  ? null
                                  : Border.all(color: rx.border, width: 0.8),
                            ),
                            child: Text(
                              label,
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: selected
                                    ? FontWeight.w700
                                    : FontWeight.w500,
                                color:
                                    selected ? rx.onAccent : rx.textSecondary,
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ),

              if (blogs.isLoading && blogs.posts.isEmpty)
                SliverFillRemaining(
                  child: Center(
                    child: CircularProgressIndicator(color: rx.accent),
                  ),
                )
              else if (blogs.error != null && blogs.posts.isEmpty)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: OneUiCard(
                      padding: const EdgeInsets.all(22),
                      child: Column(
                        children: [
                          Icon(
                            Icons.cloud_off_rounded,
                            size: 32,
                            color: rx.danger,
                          ),
                          const SizedBox(height: 10),
                          Text(
                            blogs.error!,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 13.5,
                              color: rx.textSecondary,
                            ),
                          ),
                          const SizedBox(height: 14),
                          ElevatedButton(
                            onPressed: () =>
                                ref.read(blogsProvider.notifier).fetchBlogs(),
                            child: const Text('Retry'),
                          ),
                        ],
                      ),
                    ),
                  ),
                )
              else if (filtered.isEmpty)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 20, 16, 20),
                    child: OneUiCard(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 20,
                        vertical: 28,
                      ),
                      child: Column(
                        children: [
                          Icon(
                            Icons.article_outlined,
                            size: 32,
                            color: rx.textMuted,
                          ),
                          const SizedBox(height: 10),
                          Text(
                            'No matching articles',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                              color: rx.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                )
              else
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(16, 6, 16, 28),
                  sliver: SliverList.separated(
                    itemCount: filtered.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 12),
                    itemBuilder: (context, index) {
                      final post = filtered[index];
                      final nextPost = index + 1 < filtered.length
                          ? filtered[index + 1]
                          : null;
                      final isFeatured = index == 0 &&
                          blogs.selectedTag == 'ALL' &&
                          blogs.query.isEmpty;

                      if (isFeatured) {
                        return _FeaturedStoryCard(
                          post: post,
                          onOpen: () => _openPost(post, nextPost),
                          onCopyLink: () => _copyPostLink(post),
                        );
                      }
                      return _EditorialCompactCard(
                        post: post,
                        onOpen: () => _openPost(post, nextPost),
                        onCopyLink: () => _copyPostLink(post),
                      );
                    },
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _HeaderCircleButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final bool active;
  final bool loading;
  final VoidCallback onTap;

  const _HeaderCircleButton({
    required this.icon,
    required this.tooltip,
    this.active = false,
    this.loading = false,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final rx = context.rx;
    return Tooltip(
      message: tooltip,
      child: Material(
        color: active ? rx.accentSoft : rx.surface,
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(
                color: active ? rx.accent.withValues(alpha: 0.45) : rx.border,
                width: 0.8,
              ),
            ),
            alignment: Alignment.center,
            child: loading
                ? SizedBox(
                    width: 17,
                    height: 17,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: rx.accent,
                    ),
                  )
                : Icon(
                    icon,
                    size: 19,
                    color: active ? rx.accent : rx.textPrimary,
                  ),
          ),
        ),
      ),
    );
  }
}

class _FeaturedStoryCard extends StatelessWidget {
  final BlogPostItem post;
  final VoidCallback onOpen;
  final VoidCallback onCopyLink;

  const _FeaturedStoryCard({
    required this.post,
    required this.onOpen,
    required this.onCopyLink,
  });

  @override
  Widget build(BuildContext context) {
    final rx = context.rx;
    final category = formatBlogBadgeLabel(post.category);
    final readTime = formatBlogReadTime(post.readTime);
    final heroTag = 'blog-cover-${post.id.isNotEmpty ? post.id : post.slug}';

    return OneUiCard(
      radius: 28,
      onTap: onOpen,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (post.coverImage != null)
            ClipRRect(
              borderRadius:
                  const BorderRadius.vertical(top: Radius.circular(28)),
              child: Stack(
                children: [
                  Hero(
                    tag: heroTag,
                    child: SizedBox(
                      height: 196,
                      width: double.infinity,
                      child: CachedNetImage(
                        url: post.coverImage!,
                        width: double.infinity,
                        height: 196,
                        fit: BoxFit.cover,
                        errorBuilder: (_) => Container(
                          color: rx.card,
                          alignment: Alignment.center,
                          child: Icon(
                            Icons.article_outlined,
                            size: 34,
                            color: rx.textMuted,
                          ),
                        ),
                      ),
                    ),
                  ),
                  Positioned.fill(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            Colors.black.withValues(alpha: 0.25),
                            Colors.transparent,
                            Colors.black.withValues(alpha: 0.55),
                          ],
                          stops: const [0.0, 0.5, 1.0],
                        ),
                      ),
                    ),
                  ),
                  Positioned(
                    top: 14,
                    left: 14,
                    child: Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 4.5,
                          ),
                          decoration: BoxDecoration(
                            color: rx.accent,
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: const Text(
                            'Featured',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: Colors.white,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 4.5,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.55),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            category,
                            style: const TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Positioned(
                    top: 14,
                    right: 14,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4.5,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.55),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        readTime,
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (post.coverImage == null) ...[
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: rx.accentSoft,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          'Featured • $category',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: rx.accent,
                          ),
                        ),
                      ),
                      const Spacer(),
                      Text(
                        readTime,
                        style: TextStyle(fontSize: 12, color: rx.textMuted),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                ],
                Text(
                  post.title,
                  style: AppTheme.headerStyle(
                    fontSize: 20,
                    color: rx.textPrimary,
                    letterSpacing: -0.4,
                  ).copyWith(height: 1.24),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                if (post.excerpt.isNotEmpty) ...[
                  const SizedBox(height: 7),
                  Text(
                    post.excerpt,
                    style: TextStyle(
                      fontSize: 13.5,
                      height: 1.48,
                      color: rx.textSecondary,
                    ),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
                const SizedBox(height: 14),
                _PostFooterRow(
                  post: post,
                  onCopyLink: onCopyLink,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _EditorialCompactCard extends StatelessWidget {
  final BlogPostItem post;
  final VoidCallback onOpen;
  final VoidCallback onCopyLink;

  const _EditorialCompactCard({
    required this.post,
    required this.onOpen,
    required this.onCopyLink,
  });

  @override
  Widget build(BuildContext context) {
    final rx = context.rx;
    final category = formatBlogBadgeLabel(post.category);
    final readTime = formatBlogReadTime(post.readTime);
    final heroTag = 'blog-cover-${post.id.isNotEmpty ? post.id : post.slug}';

    return OneUiCard(
      radius: 24,
      onTap: onOpen,
      padding: const EdgeInsets.fromLTRB(16, 15, 16, 13),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 9,
                            vertical: 3.5,
                          ),
                          decoration: BoxDecoration(
                            color: rx.accentSoft,
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            category,
                            style: TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w700,
                              color: rx.accent,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          readTime,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w500,
                            color: rx.textMuted,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 9),
                    Text(
                      post.title,
                      style: AppTheme.headerStyle(
                        fontSize: 16.5,
                        color: rx.textPrimary,
                        letterSpacing: -0.3,
                      ).copyWith(height: 1.25),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    if (post.excerpt.isNotEmpty) ...[
                      const SizedBox(height: 5),
                      Text(
                        post.excerpt,
                        style: TextStyle(
                          fontSize: 12.8,
                          height: 1.42,
                          color: rx.textSecondary,
                        ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ],
                ),
              ),
              if (post.coverImage != null) ...[
                const SizedBox(width: 14),
                Hero(
                  tag: heroTag,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(18),
                    child: SizedBox(
                      width: 92,
                      height: 92,
                      child: CachedNetImage(
                        url: post.coverImage!,
                        width: 92,
                        height: 92,
                        fit: BoxFit.cover,
                        errorBuilder: (_) => Container(
                          color: rx.card,
                          alignment: Alignment.center,
                          child: Icon(
                            Icons.article_outlined,
                            size: 24,
                            color: rx.textMuted,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 12),
          _PostFooterRow(
            post: post,
            onCopyLink: onCopyLink,
          ),
        ],
      ),
    );
  }
}

class _PostFooterRow extends StatelessWidget {
  final BlogPostItem post;
  final VoidCallback onCopyLink;

  const _PostFooterRow({
    required this.post,
    required this.onCopyLink,
  });

  @override
  Widget build(BuildContext context) {
    final rx = context.rx;
    final firstTag = post.tags.isNotEmpty ? post.tags.first : null;

    return Row(
      children: [
        Container(
          width: 24,
          height: 24,
          decoration: BoxDecoration(
            color: rx.accentSoft,
            shape: BoxShape.circle,
          ),
          alignment: Alignment.center,
          child: Text(
            post.authorName.isNotEmpty ? post.authorName[0].toUpperCase() : 'R',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: rx.accent,
            ),
          ),
        ),
        const SizedBox(width: 8),
        Flexible(
          child: Text(
            post.compactDate.isNotEmpty
                ? '${post.authorName} • ${post.compactDate}'
                : post.authorName,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w500,
              color: rx.textSecondary,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        if (firstTag != null) ...[
          const SizedBox(width: 8),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 108),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: rx.card,
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                '#$firstTag',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w500,
                  color: rx.textSecondary,
                ),
              ),
            ),
          ),
        ],
        const Spacer(),
        InkWell(
          borderRadius: BorderRadius.circular(999),
          onTap: onCopyLink,
          child: Padding(
            padding: const EdgeInsets.all(6),
            child: Icon(
              Icons.link_rounded,
              size: 17,
              color: rx.textMuted,
            ),
          ),
        ),
      ],
    );
  }
}
