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
  final saved = await showDialog<String>(
    context: context,
    barrierColor: DialogTokens.barrierColor,
    builder: (_) => _NameDialog(store.displayName),
  );
  if (saved == null) return false;
  await store.setDisplayName(saved);
  MaglisController.instance.setLocalDisplayName(saved);
  return true;
}

class _NameDialog extends StatefulWidget {
  final String name;

  const _NameDialog(this.name);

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

  void _save() {
    final name = _name.text.trim();
    if (name.isNotEmpty) Navigator.pop(context, name);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return AlertDialog(
      title: Text(l10n.homeYourName),
      content: TextField(
        controller: _name,
        autofocus: true,
        maxLength: meetingNameLength,
        textCapitalization: TextCapitalization.words,
        textInputAction: TextInputAction.done,
        onEditingComplete: _save,
        decoration: InputDecoration(
          counterText: '',
          helperText: l10n.homeNameHint,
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
          builder: (context, value, _) => ZoomSolidButton(
            backgroundColor: ZoomPalette.blue,
            borderRadius: BorderRadius.circular(10),
            minHeight: 40,
            onPressed: value.text.trim().isEmpty ? null : _save,
            child: Text(
              l10n.save,
              style: UiType.button(Colors.white, size: 14),
            ),
          ),
        ),
      ],
    );
  }
}
