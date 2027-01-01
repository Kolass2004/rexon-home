import 'dart:async';
import 'dart:io';
import 'package:dio/dio.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:rexon_home/src/core/theme/app_theme.dart';

enum ImageFetchStatus {
  hit,
  notFound,
  transientError,
}

class ImageFetchResult {
  final File? file;
  final ImageFetchStatus status;

  const ImageFetchResult({
    this.file,
    required this.status,
  });
}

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

  static const int _maxMemoryEntries = 120;
  static const int _maxDiskFiles = 220;
  static const Duration _diskTtl = Duration(days: 7);

  static final Map<String, File> _memoryFiles = {};
  static final Map<String, Future<ImageFetchResult>> _inFlight = {};
  static Directory? _cacheDir;
  static bool _prunedThisSession = false;

  static void _rememberMemoryFile(String url, File file) {
    _memoryFiles.remove(url);
    _memoryFiles[url] = file;
    while (_memoryFiles.length > _maxMemoryEntries) {
      _memoryFiles.remove(_memoryFiles.keys.first);
    }
  }

  static Future<void> _pruneDiskCacheOnce(Directory dir) async {
    if (_prunedThisSession) return;
    _prunedThisSession = true;
    try {
      final entities = await dir.list(followLinks: false).toList();
      final files = <({File file, DateTime modified})>[];
      final cutoff = DateTime.now().subtract(_diskTtl);
      for (final entity in entities) {
        if (entity is! File) continue;
        final stat = await entity.stat();
        if (stat.modified.isBefore(cutoff) || entity.path.endsWith('.tmp')) {
          try {
            await entity.delete();
          } catch (_) {}
        } else {
          files.add((file: entity, modified: stat.modified));
        }
      }
      if (files.length > _maxDiskFiles) {
        files.sort((a, b) => a.modified.compareTo(b.modified));
        final overflow = files.length - _maxDiskFiles;
        for (var i = 0; i < overflow; i++) {
          try {
            await files[i].file.delete();
          } catch (_) {}
        }
      }
    } catch (_) {}
  }

  /// Checks leading magic bytes for PNG, JPEG, GIF, WebP, BMP, or ICO.
  static bool isValidRasterImageBytes(List<int> bytes) {
    if (bytes.length < 12) return false;
    // PNG: 89 50 4E 47 0D 0A 1A 0A
    if (bytes[0] == 0x89 &&
        bytes[1] == 0x50 &&
        bytes[2] == 0x4E &&
        bytes[3] == 0x47) {
      return true;
    }
    // JPEG: FF D8 FF
    if (bytes[0] == 0xFF && bytes[1] == 0xD8 && bytes[2] == 0xFF) {
      return true;
    }
    // GIF: GIF87a / GIF89a
    if (bytes[0] == 0x47 &&
        bytes[1] == 0x49 &&
        bytes[2] == 0x46 &&
        bytes[3] == 0x38) {
      return true;
    }
    // WebP: RIFF....WEBP
    if (bytes[0] == 0x52 &&
        bytes[1] == 0x49 &&
        bytes[2] == 0x46 &&
        bytes[3] == 0x46 &&
        bytes[8] == 0x57 &&
        bytes[9] == 0x45 &&
        bytes[10] == 0x42 &&
        bytes[11] == 0x50) {
      return true;
    }
    // BMP: BM
    if (bytes[0] == 0x42 && bytes[1] == 0x4D) {
      return true;
    }
    // ICO / CUR: 00 00 01 00 or 00 00 02 00
    if (bytes[0] == 0x00 &&
        bytes[1] == 0x00 &&
        (bytes[2] == 0x01 || bytes[2] == 0x02) &&
        bytes[3] == 0x00) {
      return true;
    }
    return false;
  }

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

  static Future<void> invalidateUrl(String url) async {
    _memoryFiles.remove(url);
    try {
      final dir = _cacheDir ?? await _getCacheDir();
      final key = cacheKeyForUrl(url);
      final file = File('${dir.path}/$key.img');
      if (await file.exists()) await file.delete();
    } catch (_) {}
  }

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
    final res = await getOrFetchWithStatus(url);
    return res.file;
  }

  static Future<ImageFetchResult> getOrFetchWithStatus(String url) async {
    if (!url.startsWith('http')) {
      return const ImageFetchResult(status: ImageFetchStatus.notFound);
    }

    final mem = _memoryFiles[url];
    if (mem != null && await mem.exists()) {
      return ImageFetchResult(file: mem, status: ImageFetchStatus.hit);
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

  static Future<ImageFetchResult> _resolveFromDiskOrNetwork(String url) async {
    try {
      final dir = await _getCacheDir();
      final key = cacheKeyForUrl(url);
      final file = File('${dir.path}/$key.img');

      if (await file.exists() && await file.length() > 0) {
        final header = await file
            .openRead(0, 12)
            .expand((chunk) => chunk)
            .take(12)
            .toList();
        if (isValidRasterImageBytes(header)) {
          _rememberMemoryFile(url, file);
          unawaited(_pruneDiskCacheOnce(dir));
          return ImageFetchResult(file: file, status: ImageFetchStatus.hit);
        }
        // Purge corrupt / HTML non-image files cached previously.
        await file.delete();
      }

      final res = await _dio.get<List<int>>(url);
      final bytes = res.data;
      final contentType =
          (res.headers.value('content-type') ?? '').toLowerCase();
      if (bytes == null ||
          bytes.isEmpty ||
          contentType.contains('text/html') ||
          contentType.contains('application/json') ||
          !isValidRasterImageBytes(bytes)) {
        return const ImageFetchResult(status: ImageFetchStatus.notFound);
      }

      final tmpFile = File('${dir.path}/$key.tmp');
      await tmpFile.writeAsBytes(bytes, flush: true);
      if (await file.exists()) await file.delete();
      await tmpFile.rename(file.path);

      _rememberMemoryFile(url, file);
      unawaited(_pruneDiskCacheOnce(dir));
      return ImageFetchResult(file: file, status: ImageFetchStatus.hit);
    } on DioException catch (e) {
      final code = e.response?.statusCode;
      if (code == 404 || code == 410) {
        return const ImageFetchResult(status: ImageFetchStatus.notFound);
      }
      return const ImageFetchResult(status: ImageFetchStatus.transientError);
    } catch (_) {
      return const ImageFetchResult(status: ImageFetchStatus.transientError);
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

