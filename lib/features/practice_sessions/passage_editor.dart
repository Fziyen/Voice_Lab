import 'package:material_ui/material_ui.dart';

import '../../app/design_tokens.dart';
import 'passages.dart';

/// Writes or edits a passage of your own. Returns the passage when saved,
/// null when left.
class PassageEditor extends StatefulWidget {
  const PassageEditor({super.key, this.passage, required this.id});

  /// The passage being edited; null for a new one.
  final OwnPassage? passage;

  /// The id a new passage gets.
  final String id;

  @override
  State<PassageEditor> createState() => _PassageEditorState();
}

class _PassageEditorState extends State<PassageEditor> {
  late final title = TextEditingController(text: widget.passage?.title);
  late final text = TextEditingController(text: widget.passage?.text);
  String? error;

  void save() {
    if (text.text.trim().isEmpty) {
      setState(() => error = 'Write or paste the text to read first.');
      return;
    }
    Navigator.pop(
      context,
      OwnPassage(
        id: widget.passage?.id ?? widget.id,
        title: OwnPassage.cleanTitle(title.text),
        text: text.text.trim(),
      ),
    );
  }

  @override
  void dispose() {
    title.dispose();
    text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(widget.passage == null ? 'New passage' : 'Edit passage'),
    ),
    body: SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: Padding(
            padding: LabSpace.page,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  controller: title,
                  maxLength: OwnPassage.maxTitle,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: const InputDecoration(
                    labelText: 'Title',
                    hintText: 'My passage',
                  ),
                ),
                const SizedBox(height: LabSpace.sm),
                Expanded(
                  child: TextField(
                    controller: text,
                    expands: true,
                    maxLines: null,
                    textAlignVertical: TextAlignVertical.top,
                    textCapitalization: TextCapitalization.sentences,
                    onChanged: (_) {
                      if (error != null) setState(() => error = null);
                    },
                    decoration: InputDecoration(
                      labelText: 'Text to read',
                      alignLabelWithHint: true,
                      errorText: error,
                    ),
                  ),
                ),
                const SizedBox(height: LabSpace.lg),
                Wrap(
                  spacing: LabSpace.sm,
                  runSpacing: LabSpace.sm,
                  children: [
                    FilledButton(
                      onPressed: save,
                      child: const Text('Save passage'),
                    ),
                    TextButton(
                      onPressed: () => Navigator.pop(context),
                      child: const Text('Cancel'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
