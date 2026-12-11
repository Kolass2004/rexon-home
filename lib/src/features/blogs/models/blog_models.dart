import 'package:intl/intl.dart';

class BlogPostItem {
  final String id;
  final String title;
  final String slug;
  final String excerpt;
  final String content;
  final String? coverImage;
  final String category;
  final List<String> tags;
  final String authorName;
  final String? authorRole;
  final DateTime? publishedAt;
  final String readTime;
  final int? views;

  const BlogPostItem({
    required this.id,
    required this.title,
    required this.slug,
    required this.excerpt,
    required this.content,
    this.coverImage,
    this.category = 'BLOG',
    this.tags = const [],
    this.authorName = 'Kolassrexon J',
    this.authorRole,
    this.publishedAt,
    this.readTime = '3 MIN READ',
    this.views,
  });

  String get webUrl => 'https://www.rexonspace.in/blogs/$slug';

  String get formattedDate {
    final dt = publishedAt;
    if (dt == null) return '';
    return DateFormat('MMM d, y').format(dt.toLocal());
  }

  String get compactDate {
    final dt = publishedAt;
    if (dt == null) return '';
    return DateFormat('MMM d').format(dt.toLocal());
  }

  factory BlogPostItem.fromJson(Map<String, dynamic> json) {
    final authorRaw = json['author'];
    String authorName = 'Kolassrexon J';
    String? authorRole;
    if (authorRaw is Map<String, dynamic>) {
      final n = authorRaw['name'] as String?;
      if (n != null && n.trim().isNotEmpty) authorName = n.trim();
      authorRole = authorRaw['role'] as String?;
    } else if (json['authorName'] is String) {
      authorName = json['authorName'] as String;
      authorRole = json['authorRole'] as String?;
    }

    final rawTags = json['tags'];
    final tags = rawTags is List
        ? rawTags
            .map((e) => e.toString().trim())
            .where((e) => e.isNotEmpty)
            .toList()
        : <String>[];

    final pubStr =
        (json['publishedAt'] as String?) ?? (json['updatedAt'] as String?);
    final rawCover = (json['coverImage'] as String?)?.trim();
    final coverImage =
        (rawCover != null && rawCover.startsWith('http')) ? rawCover : null;

    return BlogPostItem(
      id: (json['id'] as String?) ?? (json['slug'] as String?) ?? '',
      title: (json['title'] as String?) ?? '(Untitled)',
      slug: (json['slug'] as String?) ?? (json['id'] as String?) ?? '',
      excerpt: (json['excerpt'] as String?) ?? '',
      content: (json['content'] as String?) ?? '',
      coverImage: coverImage,
      category:
          ((json['category'] as String?) ?? 'GENERAL').trim().toUpperCase(),
      tags: tags,
      authorName: authorName,
      authorRole: authorRole,
      publishedAt: pubStr != null ? DateTime.tryParse(pubStr) : null,
      readTime:
          ((json['readTime'] as String?) ?? '3 MIN READ').trim().toUpperCase(),
      views: (json['views'] as num?)?.toInt(),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'slug': slug,
        'excerpt': excerpt,
        'content': content,
        'coverImage': coverImage,
        'category': category,
        'tags': tags,
        'authorName': authorName,
        'authorRole': authorRole,
        'publishedAt': publishedAt?.toIso8601String(),
        'readTime': readTime,
        'views': views,
      };
}

