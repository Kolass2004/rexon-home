import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:rexon_home/src/core/theme/app_theme.dart';
import 'package:rexon_home/src/features/authenticator/models/totp_models.dart';
import 'package:rexon_home/src/features/authenticator/services/totp_engine.dart';

class TotpQrScannerScreen extends StatefulWidget {
  const TotpQrScannerScreen({super.key});

  @override
  State<TotpQrScannerScreen> createState() => _TotpQrScannerScreenState();
}

class _TotpQrScannerScreenState extends State<TotpQrScannerScreen> {
  final MobileScannerController _controller = MobileScannerController(
    detectionSpeed: DetectionSpeed.normal,
    facing: CameraFacing.back,
  );
  bool _handled = false;
  bool _torchOn = false;
  String? _errorText;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _onDetect(BarcodeCapture capture) {
    if (_handled) return;
    for (final barcode in capture.barcodes) {
      final raw = barcode.rawValue?.trim();
      if (raw == null || raw.isEmpty) continue;

      if (raw.toLowerCase().startsWith('otpauth-migration://')) {
        final migration = TotpAccount.tryParseMigrationUri(raw);
        if (migration != null &&
            (migration.accounts.isNotEmpty || migration.skippedHotpCount > 0)) {
          _handled = true;
          Navigator.of(context).pop<TotpMigrationParseResult>(migration);
          return;
        }
        if (mounted) {
          setState(() {
            _errorText = 'Could not decode Google Authenticator export QR.';
          });
        }
        continue;
      }

      final parsed = TotpAccount.tryParseOtpAuthUri(raw);
      if (parsed != null && TotpEngine.isValidBase32(parsed.secret)) {
        _handled = true;
        Navigator.of(context).pop<TotpAccount>(parsed);
        return;
      }

      if (mounted) {
        setState(() {
          _errorText = 'QR code is not a valid TOTP (otpauth://) key.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final rx = context.rx;
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        fit: StackFit.expand,
        children: [
          MobileScanner(
            controller: _controller,
            onDetect: _onDetect,
            errorBuilder: (context, error) => Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.videocam_off_rounded,
                      size: 48,
                      color: Colors.white70,
                    ),
                    const SizedBox(height: 12),
                    Text(
                      'Camera unavailable (${error.errorCode.name})',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 16),
                    FilledButton(
                      onPressed: () => Navigator.of(context).pop(),
                      child: const Text('Go Back'),
                    ),
                  ],
                ),
              ),
            ),
          ),

          // Darkened vignette around center scan box
          IgnorePointer(
            child: CustomPaint(
              painter: _ScannerOverlayPainter(accentColor: rx.accent),
            ),
          ),

          // Top bar controls
          SafeArea(
            child: Column(
              children: [
                Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  child: Row(
                    children: [
                      _CircleScannerBtn(
                        icon: Icons.arrow_back_rounded,
                        onTap: () => Navigator.of(context).pop(),
                      ),
                      const SizedBox(width: 12),
                      const Expanded(
                        child: Text(
                          'Scan Authenticator QR',
                          style: TextStyle(
                            fontFamily: AppTheme.headerFont,
                            color: Colors.white,
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      _CircleScannerBtn(
                        icon: _torchOn
                            ? Icons.flash_on_rounded
                            : Icons.flash_off_rounded,
                        onTap: () async {
                          await _controller.toggleTorch();
                          if (mounted) {
                            setState(() => _torchOn = !_torchOn);
                          }
                        },
                      ),
                      const SizedBox(width: 8),
                      _CircleScannerBtn(
                        icon: Icons.cameraswitch_rounded,
                        onTap: () => _controller.switchCamera(),
                      ),
                    ],
                  ),
                ),
                const Spacer(),
                Padding(
                  padding: const EdgeInsets.fromLTRB(24, 0, 24, 28),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (_errorText != null) ...[
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 10,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.red.shade900.withValues(alpha: 0.88),
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: Text(
                            _errorText!,
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 12.5,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),
                      ],
                      Text(
                        'Align the 2FA QR code inside the frame',
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.88),
                          fontSize: 13.5,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      const SizedBox(height: 14),
                      TextButton.icon(
                        onPressed: () =>
                            Navigator.of(context).pop<String>('manual'),
                        style: TextButton.styleFrom(
                          foregroundColor: Colors.white,
                          backgroundColor:
                              Colors.white.withValues(alpha: 0.16),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 18,
                            vertical: 11,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(24),
                          ),
                        ),
                        icon: const Icon(Icons.keyboard_rounded, size: 18),
                        label: const Text(
                          'Enter setup key manually',
                          style: TextStyle(fontWeight: FontWeight.w600),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _CircleScannerBtn extends StatelessWidget {
  final IconData icon;
  final VoidCallback onTap;

  const _CircleScannerBtn({required this.icon, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.black.withValues(alpha: 0.45),
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Icon(icon, color: Colors.white, size: 22),
        ),
      ),
    );
  }
}

class _ScannerOverlayPainter extends CustomPainter {
  final Color accentColor;

  _ScannerOverlayPainter({required this.accentColor});

  @override
  void paint(Canvas canvas, Size size) {
    final scanSize = (size.width * 0.68).clamp(210.0, 290.0);
    final left = (size.width - scanSize) / 2;
    final top = (size.height - scanSize) / 2 - 20;
    final rect = RRect.fromRectAndRadius(
      Rect.fromLTWH(left, top, scanSize, scanSize),
      const Radius.circular(24),
    );

    final bgPath = Path()..addRect(Offset.zero & size);
    final holePath = Path()..addRRect(rect);
    final cutout = Path.combine(PathOperation.difference, bgPath, holePath);

    canvas.drawPath(
      cutout,
      Paint()..color = Colors.black.withValues(alpha: 0.58),
    );

    canvas.drawRRect(
      rect,
      Paint()
        ..color = accentColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5,
    );
  }

  @override
  bool shouldRepaint(covariant _ScannerOverlayPainter oldDelegate) =>
      oldDelegate.accentColor != accentColor;
}

