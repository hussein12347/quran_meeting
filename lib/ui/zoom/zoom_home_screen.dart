import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/app_state.dart';
import '../../core/maglis_link_service.dart';
import '../../l10n/l10n.dart';
import '../../maglis/maglis.dart';
import '../../meeting/meeting_store.dart';
import '../design/ui_style.dart';
import '../widgets/dialogs/dialog_service.dart';
import 'meeting_name.dart';
import 'zoom_palette.dart';
import 'zoom_prejoin_sheets.dart';

/// Minimal Zoom Meeting home screen for Quran Meeting:
/// - Clean flat header (brand + title + profile avatar)
/// - 4 Zoom quick actions (New meeting, Join, Schedule, Mushaf)
/// - Slim Personal Meeting ID card, Upcoming & Recent meetings
/// - 3-tab bottom bar (Meetings, History, Settings)
class ZoomHomeScreen extends StatefulWidget {
  final VoidCallback onOpenMushaf;
  final VoidCallback onOpenActiveSession;
  final String? pendingJoinCode;
  final VoidCallback? onPendingJoinConsumed;

  const ZoomHomeScreen({
    super.key,
    required this.onOpenMushaf,
    required this.onOpenActiveSession,
    this.pendingJoinCode,
    this.onPendingJoinConsumed,
  });

  @override
  State<ZoomHomeScreen> createState() => _ZoomHomeScreenState();
}

class _ZoomHomeScreenState extends State<ZoomHomeScreen> {
  int _tab = 0; // 0 = Meetings, 1 = History
  bool _busy = false;
  final TextEditingController _historyQuery = TextEditingController();

  @override
  void dispose() {
    _historyQuery.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    unawaited(
      MeetingStore.instance.load().then((_) {
        final name = MeetingStore.instance.displayName;
        if (name.isNotEmpty) {
          MaglisController.instance.setLocalDisplayName(name);
        }
      }),
    );
    if (widget.pendingJoinCode != null) _openPendingJoin();
  }

  @override
  void didUpdateWidget(covariant ZoomHomeScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.pendingJoinCode != null &&
        widget.pendingJoinCode != oldWidget.pendingJoinCode) {
      _openPendingJoin();
    }
  }

  void _openPendingJoin() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(_openJoin(initialCode: widget.pendingJoinCode));
      widget.onPendingJoinConsumed?.call();
    });
  }

  // ── Actions ────────────────────────────────────────────────────────────────

  Future<void> _startNewMeeting({
    String? title,
    String? customCode,
    bool? videoOn,
    bool? startMuted,
    bool asksBeforeJoin = false,
  }) async {
    if (_busy) return;
    if (!await ensureMeetingName(context) || !mounted || _busy) return;
    setState(() => _busy = true);
    final maglis = MaglisController.instance;
    final store = MeetingStore.instance;
    final app = AppState.instance;
    final ok = await maglis.startSession(
      page: app.currentMushafPage.value,
      surah: app.lastSurah,
      ayah: app.resumeAyahOf(app.lastSurah),
      customCode: customCode,
      title: title,
      displayName: store.displayName,
      startWithVideo: videoOn ?? store.joinWithCamera,
      startMuted: startMuted ?? store.joinMuted,
    );
    // Even if this page is gone by now.
    if (ok && asksBeforeJoin) maglis.setAskBeforeJoin(true);
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok) {
      unawaited(
        store.recordMeeting(
          code: maglis.roomCode,
          title: maglis.meetingTitle,
          isHost: true,
        ),
      );
      widget.onOpenActiveSession();
    } else {
      _toast(context.l10n.meetingStartFailed);
    }
  }

  Future<void> _onTapNewMeeting() async {
    final store = MeetingStore.instance;
    await store.load();
    if (!mounted) return;
    final res = await ZoomNewMeetingSheet.show(
      context,
      pmiCode: store.personalMeetingId,
    );
    if (res == null || !mounted) return;
    await _startNewMeeting(
      title: res.title,
      customCode: res.usePmi ? store.personalMeetingId : null,
      videoOn: res.videoOn,
      startMuted: res.startMuted,
      asksBeforeJoin: res.asksBeforeJoin,
    );
  }

  /// Whether they are in a meeting already: in this one, then it opens, or in
  /// another one, which must not end at one tap.
  bool _isInMeeting(String code) {
    final maglis = MaglisController.instance;
    if (!maglis.inSession) return false;
    if (maglis.roomCode == code) {
      widget.onOpenActiveSession();
    } else {
      _toast(context.l10n.meetingAlreadyInOther);
    }
    return true;
  }

  Future<void> _startAgain(MeetingHistoryItem item) async {
    if (_isInMeeting(item.code)) return;
    await _startNewMeeting(title: item.title, customCode: item.code);
  }

  Future<void> _startScheduled(MeetingScheduleItem item) async {
    if (_isInMeeting(item.code)) return;
    await _startNewMeeting(
      title: item.title,
      customCode: item.code,
      videoOn: item.hostVideoOn,
    );
  }

  Future<void> _openJoin({String? initialCode}) async {
    final maglis = MaglisController.instance;
    if (maglis.inSession && maglis.roomCode == initialCode) {
      return widget.onOpenActiveSession();
    }
    final store = MeetingStore.instance;
    final app = AppState.instance;
    // A link may open the app before the saved name has been read.
    await store.load();
    if (!mounted) return;
    final joined = await ZoomJoinSheet.show(
      context,
      initialCode: initialCode,
      initialName: store.displayName,
      onJoin: ({
        required String code,
        required String displayName,
        required bool videoOn,
        required bool startMuted,
      }) async {
        if (displayName.isNotEmpty) {
          unawaited(store.setDisplayName(displayName));
        }
        final result = await MaglisController.instance.verifyAndJoinRoom(
          code: code,
          page: app.currentMushafPage.value,
          surah: app.lastSurah,
          ayah: app.resumeAyahOf(app.lastSurah),
          displayName: displayName,
          startWithVideo: videoOn,
          startMuted: startMuted,
        );
        if (result == MaglisJoinResult.success) {
          unawaited(
            store.recordMeeting(
              code: code,
              title: MaglisController.instance.meetingTitle,
              isHost: false,
            ),
          );
        }
        return result;
      },
    );
    if (joined && mounted) widget.onOpenActiveSession();
  }

  Future<void> _onTapSchedule() async {
    final item = await ZoomScheduleSheet.show(context);
    if (item == null || !mounted) return;
    await MeetingStore.instance.addSchedule(item);
    if (!mounted) return;
    final invite = MeetingStore.buildInviteText(
      code: item.code,
      title: item.title,
      timeLabel: scheduleLabel(context, item, item.nextStart(DateTime.now())),
    );
    unawaited(Clipboard.setData(ClipboardData(text: invite)));
    _toast(context.l10n.homeScheduled);
  }

  Future<void> _editSchedule(MeetingScheduleItem item) async {
    final updated = await ZoomScheduleSheet.show(context, initial: item);
    if (updated == null || !mounted) return;
    await MeetingStore.instance.addSchedule(updated);
  }

  Future<void> _confirmClearHistory() async {
    final l10n = context.l10n;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AppDialog(
        icon: Icons.delete_sweep_rounded,
        title: l10n.homeClearHistory,
        subtitle: l10n.homeClearHistoryAsk,
        primaryAction: AppDialogActionItem(
          label: l10n.homeClearHistory,
          isDestructive: true,
          onPressed: () => Navigator.pop(context, true),
        ),
        secondaryAction: AppDialogActionItem(
          label: l10n.cancel,
          onPressed: () => Navigator.pop(context, false),
        ),
      ),
    );
    if ((confirmed ?? false) && mounted) {
      await MeetingStore.instance.clearHistory();
      _historyQuery.clear();
    }
  }

  Future<void> _editDisplayName() => showMeetingNameDialog(context);

  void _toast(String text) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));

  Future<void> _startPersonal() async {
    if (_isInMeeting(MeetingStore.instance.personalMeetingId)) return;
    // First, because the meeting is called after them.
    if (!await ensureMeetingName(context) || !mounted) return;
    await _startNewMeeting(
      title: _personalTitle(context),
      customCode: MeetingStore.instance.personalMeetingId,
    );
  }

  void _copyLink(String code) {
    unawaited(
      Clipboard.setData(ClipboardData(text: MaglisLinkService.formatUrl(code))),
    );
    _toast(context.l10n.meetingLinkCopied);
  }

  static String _personalTitle(BuildContext context) {
    final name = MeetingStore.instance.displayName;
    return name.isEmpty
        ? context.l10n.appName
        : context.l10n.homeMeetingOf(name);
  }

  // ── Build ──────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final c = ZoomSurfaceColors.of(context);
    final l10n = context.l10n;
    return Scaffold(
      backgroundColor: c.bg,
      body: Stack(
        children: [
          ListenableBuilder(
            listenable: Listenable.merge([
              MeetingStore.instance,
              MaglisController.instance.sessionListenable,
            ]),
            builder: (context, _) => SafeArea(
              bottom: false,
              child: Column(
                children: [
                  if (MaglisController.instance.inSession)
                    _OngoingBar(onTap: widget.onOpenActiveSession),
                  _ZoomHeader(
                    title: _tab == 1 ? l10n.homeHistory : null,
                    onProfile: _editDisplayName,
                  ),
                  Expanded(
                    child: _tab == 0
                        ? _meetingsTab(context, c)
                        : _historyTab(context, c),
                  ),
                ],
              ),
            ),
          ),
          if (_busy)
            Positioned.fill(
              child: ColoredBox(
                color: Colors.black.withValues(alpha: 0.42),
                child: const Center(
                  child: CircularProgressIndicator(color: Colors.white),
                ),
              ),
            ),
        ],
      ),
      bottomNavigationBar: _ZoomBottomNav(
        selectedIndex: _tab,
        colors: c,
        l10n: l10n,
        onTap: (index) => index == 2
            ? DialogService.showSettings(context)
            : setState(() => _tab = index),
      ),
    );
  }

  Widget _meetingsTab(BuildContext context, ZoomSurfaceColors c) {
    final store = MeetingStore.instance;
    final listBlock = <Widget>[
      _buildPersonalIdSection(context, c),
      if (store.schedules.isEmpty &&
          store.history.isEmpty &&
          !MaglisController.instance.inSession)
        _FirstMeeting(onStart: _onTapNewMeeting),
      ..._buildUpcomingSection(context, c),
      ..._buildRecentSection(context, c),
    ];

    return LayoutBuilder(
      builder: (context, box) {
        if (box.maxWidth >= 820) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                flex: 11,
                child: Align(
                  alignment: Alignment.topCenter,
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(36, 32, 32, 32),
                    child: _buildZoomQuickActions(context, c),
                  ),
                ),
              ),
              VerticalDivider(width: 1, thickness: 0.7, color: c.hairline),
              Expanded(
                flex: 10,
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(28, 16, 36, 32),
                  children: listBlock,
                ),
              ),
            ],
          );
        }

        final double side = box.maxWidth > 620
            ? (box.maxWidth - 588) / 2
            : 16;
        return ListView(
          padding: const EdgeInsets.only(bottom: 24),
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(side, 12, side, 14),
              child: _buildZoomQuickActions(context, c),
            ),
            Padding(
              padding: EdgeInsets.symmetric(horizontal: side),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: listBlock,
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildZoomQuickActions(BuildContext context, ZoomSurfaceColors c) {
    final l10n = context.l10n;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _ZoomActionTile(
          label: l10n.meetingNew,
          color: ZoomPalette.orange,
          icon: const Icon(
            Icons.videocam_rounded,
            color: Colors.white,
            size: 28,
          ),
          onTap: _onTapNewMeeting,
        ),
        _ZoomActionTile(
          label: l10n.meetingJoin,
          color: ZoomPalette.blue,
          icon: Container(
            width: 27,
            height: 27,
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(8),
            ),
            child: const Icon(
              Icons.add_rounded,
              color: ZoomPalette.blue,
              size: 21,
            ),
          ),
          onTap: () => _openJoin(),
        ),
        _ZoomActionTile(
          label: l10n.homeSchedule,
          color: const Color(0xFF2B7CE9),
          icon: const Icon(
            Icons.calendar_today_rounded,
            color: Colors.white,
            size: 23,
          ),
          onTap: _onTapSchedule,
        ),
        _ZoomActionTile(
          label: l10n.surahMushafView,
          color: ZoomPalette.mushafTeal,
          icon: const Icon(
            Icons.menu_book_rounded,
            color: Colors.white,
            size: 25,
          ),
          onTap: widget.onOpenMushaf,
        ),
      ],
    );
  }

  Widget _buildPersonalIdSection(BuildContext context, ZoomSurfaceColors c) {
    final l10n = context.l10n;
    final code = MeetingStore.instance.personalMeetingId;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Container(
        padding: const EdgeInsetsDirectional.fromSTEB(14, 10, 8, 10),
        decoration: BoxDecoration(
          color: c.card,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: c.hairline),
          boxShadow: c.isDark
              ? null
              : [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.03),
                    blurRadius: 10,
                    offset: const Offset(0, 2),
                  ),
                ],
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    l10n.homePersonalId,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: UiType.body(c.sub, size: 12, height: 1.25),
                  ),
                  const SizedBox(height: 2),
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        meetingCodeText(l10n, code),
                        maxLines: 1,
                        textDirection: TextDirection.ltr,
                        style: UiType.number(
                          c.text,
                          size: 19,
                          letterSpacing: 0.9,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            _CircleActionButton(
              icon: Icons.copy_rounded,
              tooltip: l10n.homeCopyLink,
              onTap: () => _copyLink(code),
            ),
            _CircleActionButton(
              icon: Icons.share_rounded,
              tooltip: l10n.homeSendInvite,
              onTap: () => shareZoomInvite(
                code: code,
                title: _personalTitle(context),
              ),
            ),
            const SizedBox(width: 4),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 100),
              child: ZoomSolidButton(
                backgroundColor: ZoomPalette.blue,
                foregroundColor: Colors.white,
                borderRadius: BorderRadius.circular(12),
                minHeight: 48,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                onPressed: _startPersonal,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    l10n.homeStart,
                    maxLines: 1,
                    style: UiType.button(Colors.white, size: 13.5),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _buildUpcomingSection(
    BuildContext context,
    ZoomSurfaceColors c,
  ) {
    final l10n = context.l10n;
    final store = MeetingStore.instance;
    final items = store.upcoming(DateTime.now());
    if (items.isEmpty && store.history.isEmpty) {
      return const [];
    }
    return [
      _SectionHeader(
        title: l10n.homeUpcoming,
        action: l10n.homeSchedule,
        onAction: _onTapSchedule,
      ),
      if (items.isEmpty)
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: c.card,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: c.hairline),
            ),
            child: Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: c.accent.withValues(alpha: c.isDark ? 0.16 : 0.09),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(
                    Icons.event_available_rounded,
                    size: 21,
                    color: c.accent,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        l10n.homeNoSchedule,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: UiType.display(c.text, size: 14.5),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        l10n.homeNoScheduleBody,
                        style: UiType.body(c.sub, size: 13, height: 1.35),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        )
      else
        for (final (i, (item, next)) in items.indexed) ...[
          if (i == 0) const SizedBox(height: 2),
          _MeetingListRow(
            leading: _DateBadge(next),
            title: item.title,
            subtitle: scheduleLabel(context, item, next),
            buttonLabel: l10n.homeStart,
            isPrimary: i == 0,
            onPressed: () => _startScheduled(item),
            menu: {
              l10n.homeSendInvite: () => shareZoomInvite(
                code: item.code,
                title: item.title,
                timeLabel: scheduleLabel(context, item, next),
              ),
              l10n.homeEdit: () => unawaited(_editSchedule(item)),
              l10n.homeCopyLink: () => _copyLink(item.code),
            },
            onDelete: () => unawaited(store.deleteSchedule(item.code)),
          ),
        ],
    ];
  }

  List<Widget> _buildRecentSection(BuildContext context, ZoomSurfaceColors c) {
    final items = MeetingStore.instance.history.take(4).toList();
    if (items.isEmpty) return const [];
    return [
      _SectionHeader(title: context.l10n.homeRecent),
      ..._buildHistoryRows(context, c, items),
    ];
  }

  List<Widget> _buildHistoryRows(
    BuildContext context,
    ZoomSurfaceColors c,
    List<MeetingHistoryItem> items,
  ) {
    final l10n = context.l10n;
    final material = MaterialLocalizations.of(context);
    return [
      for (final item in items)
        _MeetingListRow(
          leading: Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: (item.isHost ? ZoomPalette.orange : ZoomPalette.blue)
                  .withValues(alpha: c.isDark ? 0.18 : 0.10),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(
              item.isHost ? Icons.videocam_rounded : Icons.login_rounded,
              size: 20,
              color: item.isHost ? ZoomPalette.orange : ZoomPalette.blue,
            ),
          ),
          title: item.title,
          subtitle:
              '${meetingCodeText(l10n, item.code)} · '
              '${material.formatMediumDate(item.joinedAt)} · '
              '${TimeOfDay.fromDateTime(item.joinedAt).format(context)}',
          buttonLabel: item.isHost ? l10n.homeStart : l10n.meetingJoin,
          onPressed: () => item.isHost
              ? _startAgain(item)
              : _openJoin(initialCode: item.code),
          menu: {l10n.homeCopyLink: () => _copyLink(item.code)},
          onDelete: () => unawaited(MeetingStore.instance.deleteHistory(item.code)),
        ),
    ];
  }

  Widget _historyTab(BuildContext context, ZoomSurfaceColors c) {
    final allItems = MeetingStore.instance.history;
    final l10n = context.l10n;
    if (allItems.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 60,
                height: 60,
                decoration: BoxDecoration(
                  color: c.card,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: c.hairline),
                ),
                child: Icon(Icons.history_rounded, size: 28, color: c.sub),
              ),
              const SizedBox(height: 14),
              Text(
                l10n.homeNoHistory,
                textAlign: TextAlign.center,
                style: UiType.display(c.text, size: 16),
              ),
              const SizedBox(height: 4),
              Text(
                l10n.homeNoHistoryBody,
                textAlign: TextAlign.center,
                style: UiType.body(c.sub, size: 14, height: 1.45),
              ),
            ],
          ),
        ),
      );
    }
    return ValueListenableBuilder<TextEditingValue>(
      valueListenable: _historyQuery,
      builder: (context, queryVal, _) {
        final q = queryVal.text.trim().toLowerCase();
        final digitsQ = q.replaceAll(RegExp(r'\s+'), '');
        final items = q.isEmpty
            ? allItems
            : allItems
                  .where(
                    (h) =>
                        h.title.toLowerCase().contains(q) ||
                        h.code.contains(digitsQ),
                  )
                  .toList();
        return Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 680),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
              children: [
                if (allItems.length >= 5) ...[
                  TextField(
                    controller: _historyQuery,
                    textInputAction: TextInputAction.search,
                    style: UiType.body(c.text, size: 14.5, height: 1.3),
                    decoration: InputDecoration(
                      hintText: l10n.homeSearchHistory,
                      hintStyle: UiType.body(c.sub, size: 14, height: 1.3),
                      prefixIcon: Icon(Icons.search_rounded, color: c.sub),
                      suffixIcon: q.isEmpty
                          ? null
                          : IconButton(
                              tooltip: l10n.clear,
                              constraints: const BoxConstraints(
                                minWidth: 48,
                                minHeight: 48,
                              ),
                              icon: Icon(Icons.close_rounded, color: c.sub),
                              onPressed: _historyQuery.clear,
                            ),
                      filled: true,
                      fillColor: c.card,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(16),
                        borderSide: BorderSide(color: c.hairline),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(16),
                        borderSide: BorderSide(color: c.hairline),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(16),
                        borderSide: BorderSide(color: c.accent, width: 1.4),
                      ),
                    ),
                  ),
                  const SizedBox(height: 6),
                ],
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        l10n.digits(items.length),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: UiType.body(c.sub, size: 12.5, height: 1.2),
                      ),
                    ),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 170),
                      child: TextButton(
                        style: TextButton.styleFrom(
                          foregroundColor: ZoomPalette.endRed,
                          minimumSize: const Size(48, 48),
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                        ),
                        onPressed: _confirmClearHistory,
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(
                                Icons.delete_sweep_rounded,
                                size: 18,
                                color: ZoomPalette.endRed,
                              ),
                              const SizedBox(width: 6),
                              Text(
                                l10n.homeClearHistory,
                                maxLines: 1,
                                style: UiType.display(
                                  ZoomPalette.endRed,
                                  size: 13,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                ..._buildHistoryRows(context, c, items),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// "Today · 7:30 PM", or the day, and how often it repeats.
String scheduleLabel(
  BuildContext context,
  MeetingScheduleItem item,
  DateTime? next,
) {
  final l10n = context.l10n;
  final now = DateTime.now();
  final time = TimeOfDay(hour: item.hour, minute: item.minute).format(context);
  final day = next == null
      ? item.onceDate
      : DateUtils.isSameDay(next, now)
      ? l10n.homeToday
      : MaterialLocalizations.of(context).formatMediumDate(next);
  final repeat = switch (item.recurrence) {
    MeetingRecurrenceType.weekly => l10n.scheduleWeekly,
    MeetingRecurrenceType.monthly => l10n.scheduleMonthly,
    _ => null,
  };
  String? countdown;
  if (next != null) {
    final diff = next.difference(now);
    if (diff.inMinutes <= 0 && diff.inMinutes > -60) {
      countdown = l10n.scheduleLiveNow;
    } else if (diff.inMinutes > 0 && diff.inMinutes < 60) {
      countdown = l10n.digits(l10n.scheduleInMinutes(diff.inMinutes));
    } else if (diff.inHours >= 1 && diff.inHours < 12) {
      countdown = l10n.digits(l10n.scheduleInHours(diff.inHours));
    }
  }
  return [?countdown, ?day, time, ?repeat].join(' · ');
}

// ── Header ───────────────────────────────────────────────────────────────────

class _ZoomHeader extends StatelessWidget {
  final String? title;
  final VoidCallback onProfile;

  const _ZoomHeader({required this.title, required this.onProfile});

  @override
  Widget build(BuildContext context) {
    final c = ZoomSurfaceColors.of(context);
    final l10n = context.l10n;
    final name = MeetingStore.instance.displayName;
    return SizedBox(
      height: 56,
      child: Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(16, 0, 8, 0),
        child: Row(
          children: [
            const MeetingLogoTile(size: 30),
            const SizedBox(width: 11),
            Expanded(
              child: Text(
                title ?? (name.isEmpty ? l10n.appName : name),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: UiType.title(c.text, size: 19),
              ),
            ),
            IconButton(
              tooltip: l10n.homeYourName,
              onPressed: onProfile,
              constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
              padding: EdgeInsets.zero,
              icon: Container(
                width: 36,
                height: 36,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: name.isEmpty
                      ? (c.isDark
                            ? Colors.white.withValues(alpha: 0.08)
                            : c.card)
                      : ZoomPalette.avatarColorFor(name),
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: name.isEmpty
                        ? c.hairline
                        : ZoomPalette.avatarColorFor(name),
                  ),
                ),
                child: name.isEmpty
                    ? Icon(Icons.person_rounded, size: 20, color: c.sub)
                    : Text(
                        ZoomPalette.initialsOf(name),
                        textScaler: TextScaler.noScaling,
                        style: UiType.display(Colors.white, size: 13),
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ── Flat Zoom Bottom Tab Bar ─────────────────────────────────────────────────

class _ZoomBottomNav extends StatelessWidget {
  final int selectedIndex;
  final ZoomSurfaceColors colors;
  final AppLocalizations l10n;
  final ValueChanged<int> onTap;

  const _ZoomBottomNav({
    required this.selectedIndex,
    required this.colors,
    required this.l10n,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final c = colors;
    final items = [
      (Icons.videocam_outlined, Icons.videocam_rounded, l10n.homeMeetings),
      (
        Icons.access_time_rounded,
        Icons.access_time_filled_rounded,
        l10n.homeHistory,
      ),
      (Icons.settings_outlined, Icons.settings_rounded, l10n.dockSettings),
    ];
    return DecoratedBox(
      decoration: BoxDecoration(
        color: c.surface,
        border: Border(top: BorderSide(color: c.hairline, width: 1)),
      ),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: 58,
          child: Row(
            children: [
              for (final (i, (icon, activeIcon, label)) in items.indexed)
                Expanded(
                  child: Semantics(
                    button: true,
                    selected: selectedIndex == i,
                    child: InkWell(
                      onTap: () => onTap(i),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          AnimatedContainer(
                            duration: UiMotion.fast,
                            width: 42,
                            height: 24,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: selectedIndex == i
                                  ? c.accent.withValues(alpha: 0.13)
                                  : Colors.transparent,
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Icon(
                              selectedIndex == i ? activeIcon : icon,
                              size: 20,
                              color: selectedIndex == i ? c.accent : c.sub,
                            ),
                          ),
                          const SizedBox(height: 2),
                          SizedBox(
                            height: 14,
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                label,
                                maxLines: 1,
                                textScaler: MediaQuery.textScalerOf(
                                  context,
                                ).clamp(maxScaleFactor: 1.2),
                                style: UiType.display(
                                  selectedIndex == i ? c.accent : c.sub,
                                  size: 11,
                                  weight: selectedIndex == i
                                      ? FontWeight.w600
                                      : FontWeight.w500,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

// ── Ongoing Banner ───────────────────────────────────────────────────────────

class _OngoingBar extends StatelessWidget {
  final VoidCallback onTap;

  const _OngoingBar({required this.onTap});

  static const Color _ink = Color(0xFF042B16);

  @override
  Widget build(BuildContext context) {
    final maglis = MaglisController.instance;
    final l10n = context.l10n;
    return Semantics(
      button: true,
      child: Material(
        color: ZoomPalette.speakingGreen,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 60),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Row(
                children: [
                  const Icon(Icons.videocam_rounded, color: _ink, size: 23),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          l10n.dockBackToMeeting,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: UiType.display(_ink, size: 15.5),
                        ),
                        if (maglis.meetingTitle.isNotEmpty)
                          Text(
                            maglis.meetingTitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: UiType.body(_ink, size: 12.5, height: 1.3),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  const Icon(Icons.people_alt_rounded, color: _ink, size: 17),
                  const SizedBox(width: 4),
                  Text(
                    l10n.digits(maglis.participantCount),
                    textScaler: MediaQuery.textScalerOf(
                      context,
                    ).clamp(maxScaleFactor: 1.2),
                    style: UiType.display(_ink, size: 14),
                  ),
                  const SizedBox(width: 4),
                  const Icon(Icons.chevron_right_rounded, color: _ink, size: 23),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ── Before the first meeting ─────────────────────────────────────────────────

/// Where the meetings will be listed: the one next step, and the button for it.
class _FirstMeeting extends StatelessWidget {
  final VoidCallback onStart;

  const _FirstMeeting({required this.onStart});

  @override
  Widget build(BuildContext context) {
    final c = ZoomSurfaceColors.of(context);
    final l10n = context.l10n;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: c.card,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: c.hairline),
          boxShadow: c.isDark
              ? null
              : [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.03),
                    blurRadius: 10,
                    offset: const Offset(0, 2),
                  ),
                ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    color: ZoomPalette.blue.withValues(
                      alpha: c.isDark ? 0.18 : 0.11,
                    ),
                    borderRadius: BorderRadius.circular(13),
                  ),
                  child: const Icon(
                    Icons.videocam_rounded,
                    color: ZoomPalette.blue,
                    size: 22,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        l10n.homeLinkTitle,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: UiType.title(c.text, size: 16.5),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        l10n.homeLinkBody,
                        style: UiType.body(c.sub, size: 13.5, height: 1.4),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            SizedBox(
              width: double.infinity,
              child: ZoomSolidButton(
                backgroundColor: ZoomPalette.blue,
                foregroundColor: Colors.white,
                borderRadius: BorderRadius.circular(12),
                minHeight: 48,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                onPressed: onStart,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.videocam_rounded,
                        color: Colors.white,
                        size: 19,
                      ),
                      const SizedBox(width: 8),
                      Text(
                        l10n.prejoinStart,
                        maxLines: 1,
                        style: UiType.button(Colors.white, size: 14.5),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ── Action Tiles ─────────────────────────────────────────────────────────────

class _ZoomActionTile extends StatelessWidget {
  final String label;
  final Color color;
  final Widget icon;
  final VoidCallback onTap;

  const _ZoomActionTile({
    required this.label,
    required this.color,
    required this.icon,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final c = ZoomSurfaceColors.of(context);
    final darker = Color.lerp(color, Colors.black, 0.16) ?? color;
    return Expanded(
      child: Semantics(
        button: true,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(16),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 2),
            child: Column(
              children: [
                Container(
                  width: 58,
                  height: 58,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [color, darker],
                    ),
                    borderRadius: BorderRadius.circular(18),
                    boxShadow: [
                      BoxShadow(
                        color: color.withValues(alpha: c.isDark ? 0.30 : 0.24),
                        blurRadius: 12,
                        offset: const Offset(0, 5),
                      ),
                    ],
                  ),
                  child: icon,
                ),
                const SizedBox(height: 8),
                SizedBox(
                  height: 18,
                  width: double.infinity,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      label,
                      maxLines: 1,
                      textAlign: TextAlign.center,
                      textScaler: MediaQuery.textScalerOf(
                        context,
                      ).clamp(maxScaleFactor: 1.2),
                      style: UiType.display(
                        c.text,
                        size: 12,
                        weight: FontWeight.w600,
                        height: 1.2,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _CircleActionButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  const _CircleActionButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final c = ZoomSurfaceColors.of(context);
    return IconButton(
      tooltip: tooltip,
      onPressed: onTap,
      constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
      padding: EdgeInsets.zero,
      icon: Container(
        width: 38,
        height: 38,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: c.accent.withValues(alpha: c.isDark ? 0.16 : 0.09),
          shape: BoxShape.circle,
        ),
        child: Icon(icon, size: 19, color: c.accent),
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  final String title;
  final String? action;
  final VoidCallback? onAction;

  const _SectionHeader({required this.title, this.action, this.onAction});

  @override
  Widget build(BuildContext context) {
    final c = ZoomSurfaceColors.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 4, bottom: 4),
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: UiType.display(c.sub, size: 13, weight: FontWeight.w600),
            ),
          ),
          if (action case final action?)
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 150),
              child: TextButton(
                style: TextButton.styleFrom(
                  foregroundColor: c.accent,
                  minimumSize: const Size(48, 48),
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  tapTargetSize: MaterialTapTargetSize.padded,
                ),
                onPressed: onAction,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.add_rounded, size: 17, color: c.accent),
                      const SizedBox(width: 4),
                      Text(
                        action,
                        maxLines: 1,
                        style: UiType.display(c.accent, size: 13),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _DateBadge extends StatelessWidget {
  final DateTime? day;

  const _DateBadge(this.day);

  @override
  Widget build(BuildContext context) {
    final c = ZoomSurfaceColors.of(context);
    final day = this.day;
    if (day == null) {
      return Container(
        width: 40,
        height: 40,
        decoration: BoxDecoration(
          color: c.bg,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Icon(Icons.event_busy_rounded, color: c.sub, size: 19),
      );
    }
    final isToday = DateUtils.isSameDay(day, DateTime.now());
    return Container(
      width: 40,
      height: 40,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: isToday
            ? ZoomPalette.blue
            : ZoomPalette.blue.withValues(alpha: c.isDark ? 0.18 : 0.10),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        context.l10n.digits(day.day),
        textScaler: TextScaler.noScaling,
        style: UiType.number(
          isToday ? Colors.white : c.accent,
          size: 17,
          letterSpacing: 0,
        ),
      ),
    );
  }
}

class _MeetingListRow extends StatelessWidget {
  final Widget leading;
  final String title;
  final String subtitle;
  final String buttonLabel;
  final bool isPrimary;
  final VoidCallback onPressed;
  final Map<String, VoidCallback> menu;
  final VoidCallback onDelete;

  const _MeetingListRow({
    required this.leading,
    required this.title,
    required this.subtitle,
    required this.buttonLabel,
    this.isPrimary = false,
    required this.onPressed,
    required this.menu,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final c = ZoomSurfaceColors.of(context);
    final l10n = context.l10n;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: c.card,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: c.hairline),
        ),
        clipBehavior: Clip.antiAlias,
        child: Row(
          children: [
            Expanded(
              // The whole row does what its button says, and is read out as one.
              child: MergeSemantics(
                child: InkWell(
                  onTap: onPressed,
                  child: Padding(
                    padding: const EdgeInsetsDirectional.fromSTEB(10, 8, 6, 8),
                    child: Row(
                      children: [
                        leading,
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: UiType.rowTitle(c.text),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                subtitle,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: UiType.body(
                                  c.sub,
                                  size: 12.5,
                                  height: 1.3,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 6),
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 92),
                          child: Semantics(
                            button: true,
                            child: ZoomSolidButton(
                              backgroundColor: isPrimary ? c.accent : c.bg,
                              foregroundColor: isPrimary
                                  ? Colors.white
                                  : c.accent,
                              borderRadius: BorderRadius.circular(999),
                              minHeight: 48,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                              ),
                              onPressed: onPressed,
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text(
                                  buttonLabel,
                                  maxLines: 1,
                                  style: UiType.button(
                                    isPrimary ? Colors.white : c.accent,
                                    size: 12.5,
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
              padding: const EdgeInsetsDirectional.only(end: 4),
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
                      l10n.homeDelete,
                      style: const TextStyle(color: ZoomPalette.endRed),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
