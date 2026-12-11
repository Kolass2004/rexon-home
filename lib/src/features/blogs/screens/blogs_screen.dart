import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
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

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final blogs = ref.watch(blogsProvider);
    final filtered = blogs.filteredPosts;
    final topics = blogs.availableTopics;
    final rx = context.rx;

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 20,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Blogs',
              style: AppTheme.headerStyle(fontSize: 22, color: rx.textPrimary),
            ),
            Text(
              '${blogs.posts.length} articles • rexonspace.in',
              style: TextStyle(fontSize: 11.5, color: rx.textSecondary),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Open Web Feed',
            icon: Icon(Icons.open_in_new_rounded,
                size: 20, color: rx.textSecondary),
            onPressed: () => launchUrl(
              Uri.parse('https://www.rexonspace.in/blogs'),
              mode: LaunchMode.externalApplication,
            ),
          ),
          IconButton(
            tooltip: 'Refresh Feed',
            icon: Icon(Icons.refresh_rounded, color: rx.textPrimary),
            onPressed: () => ref.read(blogsProvider.notifier).fetchBlogs(),
          ),
          const SizedBox(width: 6),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () => ref.read(blogsProvider.notifier).fetchBlogs(),
        color: rx.accent,
        backgroundColor: rx.surface,
        child: CustomScrollView(
          slivers: [
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 6, 16, 12),
                child: Column(
                  children: [
                    TextField(
                      controller: _searchCtrl,
                      onChanged: (v) =>
                          ref.read(blogsProvider.notifier).setQuery(v),
                      style: TextStyle(fontSize: 13.5, color: rx.textPrimary),
                      decoration: InputDecoration(
                        hintText: 'Search articles or tags...',
                        prefixIcon: const Icon(Icons.search_rounded, size: 19),
                        suffixIcon: blogs.query.isNotEmpty
                            ? IconButton(
                                icon: const Icon(Icons.clear_rounded, size: 17),
                                onPressed: () {
                                  _searchCtrl.clear();
                                  ref.read(blogsProvider.notifier).setQuery('');
                                },
                              )
                            : null,
                      ),
                    ),
                    if (topics.length > 1) ...[
                      const SizedBox(height: 10),
                      SizedBox(
                        height: 34,
                        child: ListView.separated(
                          scrollDirection: Axis.horizontal,
                          itemCount: topics.length,
                          separatorBuilder: (_, _) => const SizedBox(width: 8),
                          itemBuilder: (_, idx) {
                            final tag = topics[idx];
                            final selected = blogs.selectedTag == tag;
                            return GestureDetector(
                              onTap: () => ref
                                  .read(blogsProvider.notifier)
                                  .setSelectedTag(tag),
                              child: AnimatedContainer(
                                duration: const Duration(milliseconds: 160),
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 14, vertical: 7),
                                decoration: BoxDecoration(
                                  color: selected ? rx.accent : rx.surface,
                                  borderRadius: BorderRadius.circular(999),
                                  border: Border.all(
                                    color: selected ? rx.accent : rx.border,
                                  ),
                                ),
                                child: Text(
                                  tag == 'ALL' ? 'All topics' : tag,
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: selected
                                        ? FontWeight.w700
                                        : FontWeight.w500,
                                    color: selected
                                        ? rx.onAccent
                                        : rx.textSecondary,
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                    ],
                  ],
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
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      children: [
                        Text(
                          blogs.error!,
                          textAlign: TextAlign.center,
                          style: TextStyle(fontSize: 13, color: rx.danger),
                        ),
                        const SizedBox(height: 12),
                        OutlinedButton(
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
                  padding: const EdgeInsets.all(40),
                  child: Center(
                    child: Text(
                      'No matching articles',
                      style: TextStyle(fontSize: 13.5, color: rx.textMuted),
                    ),
                  ),
                ),
              )
            else
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 2, 16, 28),
                sliver: SliverList.separated(
                  itemCount: filtered.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 14),
                  itemBuilder: (context, index) {
                    final post = filtered[index];
                    final isLatest = index == 0 &&
                        blogs.selectedTag == 'ALL' &&
                        blogs.query.isEmpty;
                    return _BlogFeedCard(
                      post: post,
                      isLatest: isLatest,
                      onOpen: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => BlogReaderScreen(post: post),
                        ),
                      ),
                      onCopyLink: () {
                        Clipboard.setData(ClipboardData(text: post.webUrl));
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text('Copied ${post.webUrl}')),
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
  }
}

class _BlogFeedCard extends StatelessWidget {
  final BlogPostItem post;
  final bool isLatest;
  final VoidCallback onOpen;
  final VoidCallback onCopyLink;

  const _BlogFeedCard({
    required this.post,
    required this.isLatest,
    required this.onOpen,
    required this.onCopyLink,
  });

  @override
  Widget build(BuildContext context) {
    final rx = context.rx;
    return OneUiCard(
      radius: 26,
      onTap: onOpen,
      border: isLatest ? BorderSide(color: rx.accent, width: 1.4) : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (post.coverImage != null)
            ClipRRect(
              borderRadius:
                  const BorderRadius.vertical(top: Radius.circular(25)),
              child: Stack(
                children: [
                  SizedBox(
                    height: 158,
                    width: double.infinity,
                    child: CachedNetImage(
                      url: post.coverImage!,
                      width: double.infinity,
                      height: 158,
                      fit: BoxFit.cover,
                      errorBuilder: (_) => Container(
                        color: rx.card,
                        alignment: Alignment.center,
                        child: Icon(Icons.article_outlined,
                            size: 30, color: rx.textMuted),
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
                            Colors.black.withValues(alpha: 0.35),
                            Colors.transparent,
                            Colors.black.withValues(alpha: 0.4),
                          ],
                        ),
                      ),
                    ),
                  ),
                  Positioned(
                    top: 12,
                    left: 12,
                    child: Row(
                      children: [
                        if (isLatest) ...[
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 9, vertical: 4),
                            decoration: BoxDecoration(
                              color: rx.success,
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: const Text(
                              'Latest',
                              style: TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w700,
                                color: Colors.white,
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                        ],
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 9, vertical: 4),
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.68),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            post.category,
                            style: const TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w600,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Positioned(
                    top: 12,
                    right: 12,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 9, vertical: 4),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.68),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        post.readTime,
                        style: const TextStyle(
                          fontSize: 10.5,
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
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (post.coverImage == null) ...[
                  Row(
                    children: [
                      if (isLatest) ...[
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 9, vertical: 3),
                          decoration: BoxDecoration(
                            color: rx.success.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            'Latest',
                            style: TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w700,
                              color: rx.success,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                      ],
                      Text(
                        post.category,
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: rx.accent,
                        ),
                      ),
                      const Spacer(),
                      Text(
                        post.readTime,
                        style: TextStyle(fontSize: 11.5, color: rx.textMuted),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                ],
                Row(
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
                        post.authorName.isNotEmpty
                            ? post.authorName[0].toUpperCase()
                            : 'R',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: rx.accent,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        post.authorName,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                          color: rx.textSecondary,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (post.compactDate.isNotEmpty)
                      Text(
                        post.compactDate,
                        style: TextStyle(fontSize: 11.5, color: rx.textMuted),
                      ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(
                  post.title,
                  style: AppTheme.headerStyle(
                    fontSize: 17.5,
                    color: rx.textPrimary,
                  ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                if (post.excerpt.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text(
                    post.excerpt,
                    style: TextStyle(
                      fontSize: 13,
                      height: 1.45,
                      color: rx.textSecondary,
                    ),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: post.tags
                            .take(3)
                            .map(
                              (t) => Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 9, vertical: 4),
                                decoration: BoxDecoration(
                                  color: rx.card,
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: Text(
                                  '#$t',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w500,
                                    color: rx.textSecondary,
                                  ),
                                ),
                              ),
                            )
                            .toList(),
                      ),
                    ),
                    IconButton(
                      onPressed: onCopyLink,
                      icon: Icon(Icons.link_rounded,
                          size: 18, color: rx.textMuted),
                      visualDensity: VisualDensity.compact,
                      tooltip: 'Copy link',
                    ),
                    const SizedBox(width: 2),
                    Text(
                      'Read →',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: rx.accent,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
