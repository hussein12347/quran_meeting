import 'package:flutter/material.dart';

import '../../l10n/l10n.dart';
import '../../maglis/maglis.dart';
import '../../meeting/meeting_store.dart';
import '../design/ui_style.dart';
import '../widgets/dialogs/dialog_base.dart';
import 'zoom_palette.dart';

/// The name others see: given once, before the first meeting, then kept on this
/// device. Changed on the home page or in the list of people of a meeting.
const int meetingNameLength = 30;

/// Asks only somebody who has no name yet. For meetings that begin at one tap,
/// without a page that could ask. Returns whether there is a name now.
Future<bool> ensureMeetingName(BuildContext context) async {
  final store = MeetingStore.instance;
  await store.load();
  if (store.displayName.isNotEmpty) return true;
  return context.mounted && await showMeetingNameDialog(context);
}

/// Returns whether a name was saved. Those in the meeting see it at once.
Future<bool> showMeetingNameDialog(BuildContext context) async {
  final store = MeetingStore.instance;
  await store.load();
  if (!context.mounted) return false;
  final saved = await showNameDialog(
    context,
    title: context.l10n.homeYourName,
    name: store.displayName,
    help: context.l10n.homeNameHint,
  );
  if (saved == null) return false;
  await store.setDisplayName(saved);
  MaglisController.instance.setLocalDisplayName(saved);
  return true;
}

/// Returns null if they changed their mind. Empty only if it [isOptional].
Future<String?> showNameDialog(
  BuildContext context, {
  required String title,
  required String name,
  required String help,
  String? hint,
  bool isOptional = false,
}) => showDialog<String>(
  context: context,
  barrierColor: DialogTokens.barrierColor,
  builder: (_) => _NameDialog(
    title: title,
    name: name,
    help: help,
    hint: hint,
    isOptional: isOptional,
  ),
);

class _NameDialog extends StatefulWidget {
  final String title, name, help;
  final String? hint;
  final bool isOptional;

  const _NameDialog({
    required this.title,
    required this.name,
    required this.help,
    required this.hint,
    required this.isOptional,
  });

  @override
  State<_NameDialog> createState() => _NameDialogState();
}

class _NameDialogState extends State<_NameDialog> {
  late final _name = TextEditingController(text: widget.name);

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  bool get _canSave => widget.isOptional || _name.text.trim().isNotEmpty;

  void _save() {
    if (_canSave) Navigator.pop(context, _name.text.trim());
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return AlertDialog(
      title: Text(widget.title),
      content: TextField(
        controller: _name,
        autofocus: true,
        maxLength: meetingNameLength,
        textCapitalization: TextCapitalization.words,
        textInputAction: TextInputAction.done,
        onEditingComplete: _save,
        decoration: InputDecoration(
          counterText: '',
          hintText: widget.hint,
          helperText: widget.help,
          helperMaxLines: 2,
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(l10n.cancel),
        ),
        ValueListenableBuilder(
          valueListenable: _name,
          builder: (context, _, _) => ZoomSolidButton(
            backgroundColor: context.colors.primary,
            foregroundColor: context.colors.onPrimary,
            borderRadius: BorderRadius.circular(10),
            minHeight: 40,
            onPressed: _canSave ? _save : null,
            child: Text(
              l10n.save,
              style: UiType.button(context.colors.onPrimary, size: 14),
            ),
          ),
        ),
      ],
    );
  }
}
