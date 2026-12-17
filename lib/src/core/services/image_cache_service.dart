import 'dart:async';
import 'dart:io';
import 'package:dio/dio.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:rexon_home/src/core/theme/app_theme.dart';

class ImageCacheService {
  static final Dio _dio = Dio(BaseOptions(
    connectTimeout: const Duration(seconds: 10),
    receiveTimeout: const Duration(seconds: 15),
    followRedirects: true,
    maxRedirects: 5,
    responseType: ResponseType.bytes,
    headers: const {
      'User-Agent': 'RexonHome/1.0 (Android)',
    },
  ));

  static final Map<String, File> _memoryFiles = {};
  static final Map<String, Future<File?>> _inFlight = {};
  static Directory? _cacheDir;

  static Future<Directory> _getCacheDir() async {
    if (_cacheDir != null) return _cacheDir!;
    final tmp = await getTemporaryDirectory();
    final dir = Directory('${tmp.path}/blog_images_cache');
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    _cacheDir = dir;
    return dir;
  }

  /// Stable 64-bit FNV-1a hex hash for URL cache keys.
  static String cacheKeyForUrl(String url) {
    var hash = BigInt.parse('cbf29ce484222325', radix: 16);
    final prime = BigInt.parse('100000001b3', radix: 16);
    final mask = BigInt.parse('ffffffffffffffff', radix: 16);
    for (final unit in url.codeUnits) {
      hash = (hash ^ BigInt.from(unit)) & mask;
      hash = (hash * prime) & mask;
    }
    return hash.toRadixString(16).padLeft(16, '0');
  }

  static File? getMemoryCached(String url) => _memoryFiles[url];

  /// Clears both in-memory image caches and the on-disk image cache directory.
  static Future<void> clearAll() async {
    _memoryFiles.clear();
    _inFlight.clear();
    try {
      PaintingBinding.instance.imageCache.clear();
      PaintingBinding.instance.imageCache.clearLiveImages();
    } catch (_) {}
    try {
      final dir = _cacheDir ?? await _getCacheDir();
      if (await dir.exists()) {
        await dir.delete(recursive: true);
      }
      _cacheDir = null;
    } catch (_) {}
  }

  static Future<File?> getOrFetch(String url) async {
    if (!url.startsWith('http')) return null;

    final mem = _memoryFiles[url];
    if (mem != null && await mem.exists()) {
      return mem;
    }

    final existingFuture = _inFlight[url];
    if (existingFuture != null) return existingFuture;

    final future = _resolveFromDiskOrNetwork(url);
    _inFlight[url] = future;
    try {
      return await future;
    } finally {
      _inFlight.remove(url);
    }
  }

  static Future<File?> _resolveFromDiskOrNetwork(String url) async {
    try {
      final dir = await _getCacheDir();
      final key = cacheKeyForUrl(url);
      final file = File('${dir.path}/$key.img');

      if (await file.exists() && await file.length() > 0) {
        _memoryFiles[url] = file;
        return file;
      }

      final res = await _dio.get<List<int>>(url);
      final bytes = res.data;
      if (bytes == null || bytes.isEmpty) return null;

      final tmpFile = File('${dir.path}/$key.tmp');
      await tmpFile.writeAsBytes(bytes, flush: true);
      if (await file.exists()) await file.delete();
      await tmpFile.rename(file.path);

      _memoryFiles[url] = file;
      return file;
    } catch (_) {
      return null;
    }
  }

  static Future<void> prefetchUrls(Iterable<String> urls) async {
    final unique = urls.where((u) => u.startsWith('http')).take(20).toList();
    const concurrency = 3;
    for (var i = 0; i < unique.length; i += concurrency) {
      final chunk = unique.skip(i).take(concurrency);
      await Future.wait(chunk.map(getOrFetch));
    }
  }
}

class CachedNetImage extends StatefulWidget {
  final String url;
  final double? width;
  final double? height;
  final BoxFit fit;
  final WidgetBuilder? errorBuilder;

  const CachedNetImage({
    super.key,
    required this.url,
    this.width,
    this.height,
    this.fit = BoxFit.cover,
    this.errorBuilder,
  });

  @override
  State<CachedNetImage> createState() => _CachedNetImageState();
}

class _CachedNetImageState extends State<CachedNetImage> {
  File? _file;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant CachedNetImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.url != widget.url) {
      _failed = false;
      _load();
    }
  }

  Future<void> _load() async {
    final mem = ImageCacheService.getMemoryCached(widget.url);
    if (mem != null && mem.existsSync()) {
      if (mounted) setState(() => _file = mem);
      return;
    }

    final file = await ImageCacheService.getOrFetch(widget.url);
    if (!mounted) return;
    if (file != null) {
      setState(() {
        _file = file;
        _failed = false;
      });
    } else {
      setState(() => _failed = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_file != null) {
      return Image.file(
        _file!,
        width: widget.width,
        height: widget.height,
        fit: widget.fit,
        errorBuilder: (_, _, _) => _fallback(context),
      );
    }

    if (_failed) {
      return _fallback(context);
    }

    return Container(
      width: widget.width,
      height: widget.height,
      color: context.rx.card,
      alignment: Alignment.center,
      child: SizedBox(
        width: 16,
        height: 16,
        child: CircularProgressIndicator(
          strokeWidth: 1.8,
          color: context.rx.textMuted,
        ),
      ),
    );
  }

  Widget _fallback(BuildContext context) {
    if (widget.errorBuilder != null) return widget.errorBuilder!(context);
    return Container(
      width: widget.width,
      height: widget.height,
      color: context.rx.card,
      alignment: Alignment.center,
      child: Icon(Icons.article_outlined, color: context.rx.textMuted),
    );
  }
}

