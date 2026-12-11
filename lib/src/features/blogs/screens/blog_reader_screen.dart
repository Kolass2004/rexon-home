import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:rexon_home/src/core/services/image_cache_service.dart';
import 'package:rexon_home/src/core/theme/app_theme.dart';
import 'package:rexon_home/src/core/widgets/markdown_blocks_view.dart';
import 'package:rexon_home/src/features/blogs/models/blog_models.dart';
import 'package:url_launcher/url_launcher.dart';

class BlogReaderScreen extends StatelessWidget {
  final BlogPostItem post;

  const BlogReaderScreen({super.key, required this.post});

  @override
  Widget build(BuildContext context) {
    final rx = context.rx;
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: Icon(Icons.arrow_back_rounded, color: rx.textPrimary),
          onPressed: () => Navigator.of(context).pop(),
        ),
        titleSpacing: 0,
        title: Text(
          post.category,
          style: TextStyle(
            fontFamily: AppTheme.headerFont,
            fontSize: 15,
            fontWeight: FontWeight.w600,
            color: rx.textSecondary,
          ),
          overflow: TextOverflow.ellipsis,
        ),
        actions: [
          IconButton(
            tooltip: 'Copy link',
            icon: Icon(Icons.link_rounded, color: rx.accent),
            onPressed: () {
              Clipboard.setData(ClipboardData(text: post.webUrl));
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text('Copied ${post.webUrl}')),
              );
            },
          ),
          IconButton(
            tooltip: 'Open on web',
            icon: Icon(Icons.open_in_new_rounded, color: rx.textPrimary),
            onPressed: () => launchUrl(
              Uri.parse(post.webUrl),
              mode: LaunchMode.externalApplication,
            ),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(18, 10, 18, 40),
        children: [
          if (post.coverImage != null) ...[
            ClipRRect(
              borderRadius: BorderRadius.circular(24),
              child: SizedBox(
                height: 200,
                width: double.infinity,
                child: CachedNetImage(
                  url: post.coverImage!,
                  width: double.infinity,
                  height: 200,
                  fit: BoxFit.cover,
                  errorBuilder: (_) => Container(
                    color: rx.card,
                    alignment: Alignment.center,
                    child: Icon(Icons.article_outlined,
                        size: 36, color: rx.textMuted),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 16),
          ],
          Row(
            children: [
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: rx.success.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  post.category,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: rx.success,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: rx.card,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  post.readTime,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: rx.textSecondary,
                  ),
                ),
              ),
              const Spacer(),
              if (post.formattedDate.isNotEmpty)
                Text(
                  post.formattedDate,
                  style: TextStyle(fontSize: 12, color: rx.textMuted),
                ),
            ],
          ),
          const SizedBox(height: 14),
          Text(
            post.title,
            style: AppTheme.headerStyle(fontSize: 24, color: rx.textPrimary),
          ),
          const SizedBox(height: 14),
          OneUiCard(
            radius: 20,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
            child: Row(
              children: [
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: rx.accentSoft,
                    shape: BoxShape.circle,
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    post.authorName.isNotEmpty
                        ? post.authorName[0].toUpperCase()
                        : 'R',
                    style: AppTheme.headerStyle(fontSize: 14, color: rx.accent),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        post.authorName,
                        style: TextStyle(
                          fontSize: 13.5,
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
                            fontSize: 11.5,
                            color: rx.textSecondary,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          if (post.tags.isNotEmpty) ...[
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: post.tags
                  .map(
                    (t) => Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 5),
                      decoration: BoxDecoration(
                        color: rx.card,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        '#$t',
                        style: TextStyle(
                          fontSize: 11.5,
                          color: rx.textSecondary,
                        ),
                      ),
                    ),
                  )
                  .toList(),
            ),
          ],
          Divider(height: 28, color: rx.border),
          MarkdownBlocksView(content: post.content),
        ],
      ),
    );
  }
}
