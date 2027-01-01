import 'package:material_ui/material_ui.dart';

Future<String?> showCreateFolderDialog(BuildContext context) {
  return showDialog<String>(
    context: context,
    builder: (context) => const _TextPromptDialog(
      title: 'Create new folder',
      labelText: 'Folder name',
      hintText: 'New Folder',
      confirmLabel: 'Create',
    ),
  );
}

Future<String?> showRenameDialog(BuildContext context, String currentName) {
  return showDialog<String>(
    context: context,
    builder: (context) => _TextPromptDialog(
      title: 'Rename',
      labelText: 'New name',
      initialValue: currentName,
      disallowValue: currentName,
      confirmLabel: 'Rename',
    ),
  );
}

class _TextPromptDialog extends StatefulWidget {
  final String title;
  final String labelText;
  final String? hintText;
  final String initialValue;
  final String? disallowValue;
  final String confirmLabel;

  const _TextPromptDialog({
    required this.title,
    required this.labelText,
    this.hintText,
    this.initialValue = '',
    this.disallowValue,
    required this.confirmLabel,
  });

  @override
  State<_TextPromptDialog> createState() => _TextPromptDialogState();
}

class _TextPromptDialogState extends State<_TextPromptDialog> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialValue);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: TextField(
        controller: _controller,
        autofocus: true,
        decoration: InputDecoration(
          labelText: widget.labelText,
          hintText: widget.hintText,
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        ElevatedButton(
          onPressed: () {
            final text = _controller.text.trim();
            if (text.isNotEmpty && text != widget.disallowValue) {
              Navigator.of(context).pop(text);
            }
          },
          child: Text(widget.confirmLabel),
        ),
      ],
    );
  }
}
