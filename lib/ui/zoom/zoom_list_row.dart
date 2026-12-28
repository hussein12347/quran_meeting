import 'package:flutter/material.dart';

import '../../l10n/l10n.dart';
import '../design/ui_style.dart';
import 'zoom_palette.dart';

/// A meeting or a friend on the home page: one main button, and a menu.
class ZoomListRow extends StatelessWidget {
  final Widget leading;
  final String title;
  final String subtitle;

  /// The usual quiet one where it is not given.
  final Color? subtitleColor;
  final String buttonLabel;
  final bool isPrimary;
  final VoidCallback onPressed;
  final Map<String, VoidCallback> menu;
  final String? deleteLabel;
  final VoidCallback onDelete;

  /// Whether a tap anywhere does what the button says.
  final bool isTappable;
  final int titleLines;

  const ZoomListRow({
    super.key,
    required this.leading,
    required this.title,
    required this.subtitle,
    this.subtitleColor,
    required this.buttonLabel,
    this.isPrimary = false,
    required this.onPressed,
    required this.menu,
    this.deleteLabel,
    required this.onDelete,
    this.isTappable = true,
    this.titleLines = 1,
  });

  @override
  Widget build(BuildContext context) {
    final c = ZoomSurfaceColors.of(context);
    final l10n = context.l10n;
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: c.hairline, width: 0.7)),
      ),
      child: Row(
        children: [
          Expanded(
            // Read out as one.
            child: MergeSemantics(
              child: InkWell(
                onTap: isTappable ? onPressed : null,
                child: Padding(
                  padding: const EdgeInsetsDirectional.fromSTEB(2, 10, 6, 10),
                  child: Row(
                    children: [
                      leading,
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              title,
                              maxLines: titleLines,
                              overflow: TextOverflow.ellipsis,
                              style: UiType.rowTitle(c.text),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              subtitle,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: UiType.body(
                                subtitleColor ?? c.sub,
                                size: 13,
                                height: 1.3,
                                weight: subtitleColor == null
                                    ? FontWeight.w400
                                    : FontWeight.w500,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 92),
                        child: Semantics(
                          button: true,
                          child: ZoomSolidButton(
                            backgroundColor: isPrimary ? c.accent : c.tint,
                            foregroundColor: isPrimary ? c.onAccent : c.accent,
                            borderRadius: BorderRadius.circular(UiRadius.xs),
                            minHeight: 40,
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                            onPressed: onPressed,
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                buttonLabel,
                                maxLines: 1,
                                style: UiType.button(
                                  isPrimary ? c.onAccent : c.accent,
                                  size: 13,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsetsDirectional.only(end: 2),
            child: PopupMenuButton<VoidCallback>(
              tooltip: l10n.homeMore,
              padding: EdgeInsets.zero,
              iconSize: 19,
              icon: Icon(Icons.more_vert_rounded, color: c.sub),
              onSelected: (action) => action(),
              itemBuilder: (_) => [
                for (final MapEntry(:key, :value) in menu.entries)
                  PopupMenuItem(value: value, child: Text(key)),
                PopupMenuItem(
                  value: onDelete,
                  child: Text(
                    deleteLabel ?? l10n.homeDelete,
                    style: TextStyle(color: c.red),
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

/// Says why a page of the home screen is empty.
class ZoomEmptyPage extends StatelessWidget {
  final IconData icon;
  final String title;
  final String body;

  const ZoomEmptyPage({
    super.key,
    required this.icon,
    required this.title,
    required this.body,
  });

  @override
  Widget build(BuildContext context) {
    final c = ZoomSurfaceColors.of(context);
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          children: [
            Container(
              width: 60,
              height: 60,
              decoration: BoxDecoration(
                color: c.card,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: c.hairline),
              ),
              child: Icon(icon, size: 28, color: c.sub),
            ),
            const SizedBox(height: 14),
            Text(
              title,
              textAlign: TextAlign.center,
              style: UiType.display(c.text, size: 16),
            ),
            const SizedBox(height: 4),
            Text(
              body,
              textAlign: TextAlign.center,
              style: UiType.body(c.sub, size: 14, height: 1.45),
            ),
          ],
        ),
      ),
    );
  }
}
