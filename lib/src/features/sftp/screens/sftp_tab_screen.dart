import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:rexon_home/src/features/sftp/providers/sftp_provider.dart';
import 'package:rexon_home/src/features/sftp/screens/discovery_screen.dart';
import 'package:rexon_home/src/features/sftp/screens/file_browser_screen.dart';
import 'package:rexon_home/src/rust/api/file_system.dart';

class SftpTabScreen extends ConsumerWidget {
  final String? prefillHost;
  final String? prefillLabel;
  final VoidCallback? onPrefillConsumed;
  final ValueChanged<FileNode>? onUploadLocalToCloud;

  const SftpTabScreen({
    super.key,
    this.prefillHost,
    this.prefillLabel,
    this.onPrefillConsumed,
    this.onUploadLocalToCloud,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final connected = ref.watch(
      sftpProvider.select((s) => s.status == ConnectionStatus.connected),
    );

    if (connected) {
      return FileBrowserScreen(
        onDisconnect: () {},
        onUploadLocalToCloud: onUploadLocalToCloud,
      );
    }

    return DiscoveryScreen(
      prefillHost: prefillHost,
      prefillLabel: prefillLabel,
      onPrefillConsumed: onPrefillConsumed,
      onConnected: () {},
    );
  }
}
