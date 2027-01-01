import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rexon_home/src/core/theme/app_theme.dart';
import 'package:rexon_home/src/core/utils/formatters.dart';
import 'package:rexon_home/src/core/widgets/markdown_blocks_view.dart';
import 'package:webview_flutter/webview_flutter.dart';

/// Strips active script/frame/handler payloads from untrusted email HTML while preserving layout.
String sanitizeEmailHtml(String rawHtml) {
  var s = rawHtml.trim();
  // Remove active embedded tags and their contents.
  s = s.replaceAll(
    RegExp(
      r'<(script|iframe|object|embed|applet|base)\b[^>]*>[\s\S]*?</\1>',
      caseSensitive: false,
    ),
    '',
  );
  // Remove self-closing/unclosed active tags and meta-refresh redirects.
  s = s.replaceAll(
    RegExp(
      r'<(script|iframe|object|embed|applet|base|meta\b[^>]*http-equiv\s*=\s*["\x27]?refresh["\x27]?)[^>]*>',
      caseSensitive: false,
    ),
    '',
  );
  // Strip inline DOM event handlers (onload=..., onclick=..., etc.).
  s = s.replaceAll(
    RegExp(
      r'''\s+on[a-z]+\s*=\s*(?:"[^"]*"|'[^']*'|[^\s>]+)''',
      caseSensitive: false,
    ),
    '',
  );
  // Neutralize javascript:/vbscript:/data:text/html schemes in href/src attributes.
  s = s.replaceAllMapped(
    RegExp(
      r'''(href|src)\s*=\s*(["\x27])\s*(?:javascript|vbscript|data\s*:\s*text/html):[^"\x27]*\2''',
      caseSensitive: false,
    ),
    (m) => '${m.group(1)}=${m.group(2)}#${m.group(2)}',
  );
  return s;
}

/// Builds a clean full-width Gmail-style HTML document that scales wide
/// fixed-width tables proportionally without crushing layouts.
String buildEmailWebDocument({
  required String rawHtml,
  required bool darkMode,
}) {
  final cleanedHtml = sanitizeEmailHtml(rawHtml).replaceAll(
        RegExp(
          r'<meta\b[^>]*name=["\x27]viewport["\x27][^>]*>',
          caseSensitive: false,
        ),
        '',
      );

  const viewportMeta =
      '<meta name="viewport" content="width=device-width, initial-scale=1.0, maximum-scale=1.0, user-scalable=no">';

  final darkCss = darkMode
      ? '''
  html {
    background-color: #17171B !important;
  }
  body {
    filter: invert(0.90) hue-rotate(180deg);
    background-color: #FFFFFF !important;
  }
  img, video, picture, svg {
    filter: invert(1) hue-rotate(180deg) !important;
  }
'''
      : '''
  html, body {
    background-color: #FFFFFF;
    color: #111418;
  }
''';

  final injectedHead = '''
$viewportMeta
<style>
  html, body {
    margin: 0;
    padding: 0;
    overflow: hidden;
    -webkit-text-size-adjust: 100%;
  }
  body {
    padding: 10px 12px;
    font-family: -apple-system, BlinkMacSystemFont, "Roboto", "Google Sans", Arial, sans-serif;
    box-sizing: border-box;
    width: 100%;
  }
  #rexon-stage {
    transform-origin: top left;
    width: 100%;
  }
  $darkCss
</style>
<script>
  (function() {
    var lastSentH = 0;
    function measureAndFit() {
      var docEl = document.documentElement;
      var body = document.body;
      var stage = document.getElementById('rexon-stage');
      if (!docEl || !body) return;

      if (stage) {
        stage.style.transform = '';
        stage.style.width = '100%';
      }

      var availW = Math.max(window.innerWidth || docEl.clientWidth || 360, 1);
      var naturalW = Math.max(stage ? stage.scrollWidth : 0, body.scrollWidth || 0, docEl.scrollWidth || 0);
      var naturalH = Math.max(stage ? stage.scrollHeight : 0, body.scrollHeight || 0, docEl.scrollHeight || 0, 80);
      var visualH = naturalH;

      // Proportionally fit wide fixed-width newsletters edge-to-edge without crushing tables.
      if (stage && naturalW > availW + 2) {
        var scale = availW / naturalW;
        stage.style.width = naturalW + 'px';
        stage.style.transformOrigin = 'top left';
        stage.style.transform = 'scale(' + scale + ')';
        visualH = Math.ceil(naturalH * scale) + 12;
      } else {
        visualH = naturalH + 12;
      }

      if (window.RexonHeight && Math.abs(visualH - lastSentH) > 4) {
        lastSentH = visualH;
        window.RexonHeight.postMessage(JSON.stringify({h: visualH}));
      }
    }
    window.measureAndFit = measureAndFit;
    window.addEventListener('DOMContentLoaded', measureAndFit);
    window.addEventListener('load', function() {
      measureAndFit();
      setTimeout(measureAndFit, 320);
    });
  })();
</script>
''';

  final bodyMatch = RegExp(
    r'(<body\b[^>]*>)([\s\S]*)(</body>)',
    caseSensitive: false,
  ).firstMatch(cleanedHtml);

  String docHtml;
  if (bodyMatch != null) {
    docHtml = cleanedHtml.replaceRange(
      bodyMatch.start,
      bodyMatch.end,
      '${bodyMatch.group(1)}<div id="rexon-stage">${bodyMatch.group(2)}</div>${bodyMatch.group(3)}',
    );
  } else {
    docHtml = '<div id="rexon-stage">$cleanedHtml</div>';
  }

  if (docHtml.toLowerCase().contains('</head>')) {
    return docHtml.replaceFirst(
      RegExp(r'</head>', caseSensitive: false),
      '$injectedHead</head>',
    );
  }
  if (RegExp(r'<html\b[^>]*>', caseSensitive: false).hasMatch(docHtml)) {
    return docHtml.replaceFirstMapped(
      RegExp(r'(<html\b[^>]*>)', caseSensitive: false),
      (m) => '${m.group(1)}<head>$injectedHead</head>',
    );
  }
  return '<!DOCTYPE html><html><head>$injectedHead</head><body>$docHtml</body></html>';
}

class HtmlEmailView extends StatefulWidget {
  final String html;
  final String markdownFallback;
  final bool darkSurface;

  const HtmlEmailView({
    super.key,
    required this.html,
    required this.markdownFallback,
    this.darkSurface = false,
  });

  @override
  State<HtmlEmailView> createState() => _HtmlEmailViewState();
}

class _HtmlEmailViewState extends State<HtmlEmailView> {
  WebViewController? _controller;
  double _height = 220;
  bool _loaded = false;

  bool get _supportsWebView => Platform.isAndroid || Platform.isIOS;

  @override
  void initState() {
    super.initState();
    if (_supportsWebView) {
      _initWebView();
    }
  }

  @override
  void didUpdateWidget(covariant HtmlEmailView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_supportsWebView &&
        (oldWidget.html != widget.html ||
            oldWidget.darkSurface != widget.darkSurface)) {
      _loaded = false;
      _loadHtml();
    }
  }

  @override
  void dispose() {
    unawaited(_controller?.clearLocalStorage());
    _controller = null;
    super.dispose();
  }

  void _initWebView() {
    final ctrl = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..enableZoom(false)
      ..setBackgroundColor(Colors.transparent)
      ..addJavaScriptChannel(
        'RexonHeight',
        onMessageReceived: (msg) {
          try {
            final decoded = jsonDecode(msg.message);
            if (decoded is Map) {
              final h = (decoded['h'] as num?)?.toDouble() ?? 0;
              if (h > 24 && mounted) {
                final next = h.clamp(100.0, 14000.0);
                if ((next - _height).abs() > 8) {
                  setState(() => _height = next);
                }
              }
            }
          } catch (_) {}
        },
      )
      ..setNavigationDelegate(
        NavigationDelegate(
          onPageFinished: (_) async {
            if (!mounted) return;
            setState(() => _loaded = true);
            await _controller?.runJavaScript(
              'if (window.measureAndFit) window.measureAndFit();',
            );
          },
          onNavigationRequest: (req) {
            final url = req.url.trim();
            final lower = url.toLowerCase();
            if (!_loaded && lower == 'about:blank') {
              return NavigationDecision.navigate;
            }
            final uri = Uri.tryParse(url);
            if (Formatters.isSafeExternalUri(uri)) {
              Formatters.safeLaunchExternalUrl(url);
            }
            return NavigationDecision.prevent;
          },
        ),
      );
    _controller = ctrl;
    _loadHtml();
  }

  void _loadHtml() {
    final doc = buildEmailWebDocument(
      rawHtml: widget.html,
      darkMode: widget.darkSurface,
    );
    _controller?.loadHtmlString(doc);
  }

  @override
  Widget build(BuildContext context) {
    final rx = context.rx;
    if (!_supportsWebView || _controller == null) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: MarkdownBlocksView(
          content: widget.markdownFallback,
          baseFontSize: 14.5,
        ),
      );
    }

    // Static SizedBox + empty gestureRecognizers so outer ListView handles 120Hz scrolling smoothly without fighting WebView or PlatformView resize animation.
    return SizedBox(
      height: _height,
      width: double.infinity,
      child: ColoredBox(
        color: widget.darkSurface ? const Color(0xFF17171B) : Colors.white,
        child: Stack(
          children: [
            WebViewWidget(
              controller: _controller!,
              gestureRecognizers: const <Factory<OneSequenceGestureRecognizer>>{},
            ),
            if (!_loaded)
              Center(
                child: SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(
                    strokeWidth: 2.2,
                    color: rx.accent,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
