import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:rexon_home/src/core/theme/app_theme.dart';
import 'package:rexon_home/src/core/utils/formatters.dart';
import 'package:rexon_home/src/features/cloud/providers/cloud_provider.dart';
import 'package:rexon_home/src/features/drive/widgets/drive_transfer_banner.dart';

Future<void> showCloudUploadDialog(
  BuildContext context,
  WidgetRef ref, {
  File? initialFile,
  String? initialFilename,
}) async {
  return showDialog<void>(
    context: context,
    builder: (ctx) => _CloudUploadDialog(
      initialFile: initialFile,
      initialFilename: initialFilename,
    ),
  );
}

class _CloudUploadDialog extends ConsumerStatefulWidget {
  final File? initialFile;
  final String? initialFilename;

  const _CloudUploadDialog({this.initialFile, this.initialFilename});

  @override
  ConsumerState<_CloudUploadDialog> createState() => _CloudUploadDialogState();
}

class _CloudUploadDialogState extends ConsumerState<_CloudUploadDialog> {
  File? _selectedFile;
  String? _filename;
  int _size = 0;
  bool _isPublic = false;
  final _slugCtrl = TextEditingController();
  bool _uploading = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    if (widget.initialFile != null) {
      _selectedFile = widget.initialFile;
      _filename = widget.initialFilename ??
          widget.initialFile!.path.split(Platform.pathSeparator).last;
      _loadSize();
    }
  }

  Future<void> _loadSize() async {
    if (_selectedFile == null) return;
    final len = await _selectedFile!.length();
    if (mounted) setState(() => _size = len);
  }

  Future<void> _pickFile() async {
    final files = await FilePicker.pickFiles();
    if (files.isNotEmpty && files.first.path != null) {
      final picked = files.first;
      final f = File(picked.path!);
      final len = await f.length();
      if (mounted) {
        setState(() {
          _selectedFile = f;
          _filename = picked.name;
          _size = len;
          _error = null;
        });
      }
    }
  }

  Future<void> _upload() async {
    if (_selectedFile == null || _filename == null) {
      setState(() => _error = 'Please choose a file first.');
      return;
    }

    setState(() {
      _uploading = true;
      _error = null;
    });

    try {
      final created = await ref.read(cloudProvider.notifier).uploadLocalFile(
            file: _selectedFile!,
            filename: _filename!,
            isPublic: _isPublic,
            customSlug: _slugCtrl.text.trim(),
          );
      if (mounted) {
        Navigator.of(context).pop();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              content: Text('Uploaded "${created.filename}" (/${created.slug})')),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _uploading = false;
          _error = e.toString();
        });
      }
    }
  }

  @override
  void dispose() {
    _slugCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final rx = context.rx;
    final activeUpload = ref.watch(cloudProvider).activeUpload;

    return AlertDialog(
      title: const Text('Upload to Rexon Cloud'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            OutlinedButton.icon(
              onPressed: _uploading ? null : _pickFile,
              icon: const Icon(Icons.attach_file_rounded),
              label: Text(
                _filename ?? 'Choose file from device',
                overflow: TextOverflow.ellipsis,
              ),
            ),
            if (_filename != null) ...[
              const SizedBox(height: 6),
              Text(
                'Size: ${Formatters.formatBytes(_size)}',
                style: TextStyle(fontSize: 12, color: rx.textSecondary),
              ),
            ],
            const SizedBox(height: 12),
            TextField(
              controller: _slugCtrl,
              enabled: !_uploading,
              decoration: const InputDecoration(
                labelText: 'Custom short slug (optional)',
                hintText: 'e.g. build-v1',
              ),
            ),
            const SizedBox(height: 8),
            SwitchListTile.adaptive(
              contentPadding: EdgeInsets.zero,
              activeTrackColor: rx.accent,
              title: Text(
                'Public short link',
                style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: rx.textPrimary),
              ),
              subtitle: Text(
                _isPublic
                    ? 'Anyone with the link can access'
                    : 'Requires your account or API key',
                style: TextStyle(fontSize: 12, color: rx.textSecondary),
              ),
              value: _isPublic,
              onChanged:
                  _uploading ? null : (v) => setState(() => _isPublic = v),
            ),
            if (_uploading) ...[
              const SizedBox(height: 12),
              OneUiTransferBanner(
                label: activeUpload != null
                    ? 'Uploading ${activeUpload.filename}'
                    : 'Uploading ${_filename ?? 'file'}...',
                progress: activeUpload?.progress,
                bytesSent: activeUpload?.sentBytes ?? 0,
                bytesTotal: activeUpload?.size ?? _size,
                accentColor: rx.accent,
                embedded: true,
              ),
            ],
            if (_error != null) ...[
              const SizedBox(height: 8),
              Text(_error!, style: TextStyle(color: rx.danger, fontSize: 12.5)),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(_uploading ? 'Background' : 'Cancel'),
        ),
        ElevatedButton.icon(
          onPressed: _uploading ? null : _upload,
          icon: _uploading
              ? SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(
                      strokeWidth: 2, color: rx.onAccent),
                )
              : const Icon(Icons.cloud_upload_rounded, size: 18),
          label: Text(_uploading ? 'Uploading...' : 'Upload'),
        ),
      ],
    );
  }
}
