import 'package:material_ui/material_ui.dart';
import 'package:rexon_home/src/core/theme/app_theme.dart';

class PathBreadcrumbs extends StatefulWidget {
  final String path;
  final ValueChanged<String> onPathSelected;

  const PathBreadcrumbs({
    super.key,
    required this.path,
    required this.onPathSelected,
  });

  @override
  State<PathBreadcrumbs> createState() => _PathBreadcrumbsState();
}

class _PathBreadcrumbsState extends State<PathBreadcrumbs> {
  final ScrollController _scrollController = ScrollController();

  @override
  void initState() {
    super.initState();
    _scrollToEnd();
  }

  @override
  void didUpdateWidget(covariant PathBreadcrumbs oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.path != widget.path) {
      _scrollToEnd();
    }
  }

  void _scrollToEnd() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOut,
        );
      }
    });
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final rx = context.rx;
    final cleanPath = widget.path.replaceAll('\\', '/');
    final rawParts = cleanPath.split('/').where((p) => p.isNotEmpty).toList();

    return Container(
      height: 50,
      width: double.infinity,
      decoration: BoxDecoration(
        color: rx.bg,
        border: Border(bottom: BorderSide(color: rx.border, width: 0.8)),
      ),
      child: SingleChildScrollView(
        controller: _scrollController,
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            InkWell(
              borderRadius: BorderRadius.circular(999),
              onTap: () => widget.onPathSelected('/'),
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(
                  color: rawParts.isEmpty ? rx.accentSoft : rx.surface,
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(
                    color: rawParts.isEmpty ? rx.accent : rx.border,
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.home_rounded,
                      size: 16,
                      color: rawParts.isEmpty ? rx.accent : rx.textSecondary,
                    ),
                    if (rawParts.isEmpty) ...[
                      const SizedBox(width: 6),
                      Text(
                        'Root',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: rx.accent,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            for (int i = 0; i < rawParts.length; i++) ...[
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: Icon(
                  Icons.chevron_right_rounded,
                  size: 16,
                  color: rx.textMuted,
                ),
              ),
              Builder(
                builder: (context) {
                  final isLast = i == rawParts.length - 1;
                  final targetPath = '/${rawParts.sublist(0, i + 1).join('/')}';

                  return InkWell(
                    borderRadius: BorderRadius.circular(999),
                    onTap: () => widget.onPathSelected(targetPath),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 6),
                      decoration: BoxDecoration(
                        color: isLast ? rx.accentSoft : rx.surface,
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(
                          color: isLast ? rx.accent : rx.border,
                        ),
                      ),
                      child: Text(
                        rawParts[i],
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight:
                              isLast ? FontWeight.w700 : FontWeight.w500,
                          color: isLast ? rx.accent : rx.textSecondary,
                        ),
                      ),
                    ),
                  );
                },
              ),
            ],
          ],
        ),
      ),
    );
  }
}
