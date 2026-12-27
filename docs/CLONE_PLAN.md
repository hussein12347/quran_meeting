# From "looks like Zoom" to "feels like Meet and Zoom"

Written 27 December 2026, from the code, its tests and rendered screens, and
from what Google and Zoom publish about their own apps.

## Verdict

The app is **close in looks and features, and far in size and in feel**. It is
a real video meeting app, not a mock-up. What still tells it apart from Meet and
Zoom is below.

| Area | Meet / Zoom | This app before this round | Gap |
| --- | --- | --- | --- |
| Start, join, schedule, link, code | yes | yes | small |
| Preview before joining | camera, mic, one button | the same, plus topic and meeting ID always open | small |
| Mute, camera, flip, share screen, chat, hand, reactions | yes | yes | none |
| Waiting room, remove, mute all, end for all | yes | yes | small: could not mute one person |
| Who is speaking | ring, and the large picture follows | only while reciting with the engine | **large** |
| Two people | the other one large, you small | two equal halves | medium |
| Pin somebody | yes | no | medium |
| "Ahmad joined", "the host ended the meeting" | yes | drawn only on the Mushaf, without names | **large** |
| Back or the down arrow | makes the meeting small | opened the Mushaf | medium |
| People in one meeting | 100 or more | **4** | **very large**, needs a server |
| Screen off or another app in front | goes on | off until the Play Console declaration | large, needs the owner |
| Recording, captions, blurred background | yes | no | large, not in this round |
| **Mushaf with shared highlights and tajweed** | no | **yes** | this is the app's own advantage |

## What the Mushaf button must do

1. One press in the meeting opens the Mushaf. Everybody stays in the meeting,
   and their faces, mute and camera stay in reach.
2. The others see "Ahmad opened the Mushaf" with **Open**, which goes to the
   same page. Nobody's screen is taken over.
3. If recitation can be recognised, **Recite** is there: words light up and
   tajweed mistakes show for everyone in the meeting.
4. If it cannot, or nobody uses it, there is only the Mushaf. No dead button,
   no error.

## Pipeline

```
0  Safety copy, baseline of analyze and all tests            (lead)
1  Shared groundwork: texts in 14 languages, interfaces      (lead)
2  A network │ B room │ C home │ D Mushaf in the meeting     (4 agents at once)
3  Put together, analyze, all tests in parallel parts        (lead)
4  E review of the whole change with fresh eyes              (1 agent)
5  Fix, test again, look at the screens                      (lead)
```

Every agent owns its own files, so no two write the same one. Nobody commits.

### Interfaces agreed before the agents start

- `MaglisController.speakers`, `mainSpeakerId`: who is speaking now, who spoke
  last. Apart from `sessionListenable`, as they change often.
- `onPersonJoined(name)`, `onPersonLeft(name)`, `onEndedByHost`,
  `onMutedByHost`.
- `muteParticipant(id)`, `setMushafPage(page or null)`,
  `MaglisParticipant.mushafPage`.
- `ZoomSessionScreen(onOpenMushafAt:, onMinimize:)`.

### Never break

- No new `MaglisExtType`: older apps read an unknown one as "mute all". New
  state goes into `MaglisPeerMeta`, new host actions to the end of
  `MaglisHostActionKind`.
- Meeting codes stay at 5 digits.
- `HighlightingController` is the only source of highlights, and
  `MushafOverlays.paintWordColorHighlights` the only place that draws them. See
  `.agents/AGENTS.md`.
- Every text in all 14 languages, right-to-left included.

## Prompts

### Rules for every agent

You work in a Flutter app whose folder has many uncommitted changes that belong
to the owner. They are not yours: never `git restore`, `checkout`, `stash`,
`clean`, `reset`, commit or push. Other agents work in the same folder at the
same time. Write only to the files you own. If you need a change elsewhere, say
so in your report.

- Read `.agents/AGENTS.md` and the files you own before you change anything.
- Match the code around you: names, short plain-English comments that say why,
  small private widgets. No new packages.
- Texts come from `context.l10n`. The lead owns `lib/l10n`. Look for a text that
  exists; if there is none, use the closest and name the missing one in your
  report.
- Everything works from right to left (`EdgeInsetsDirectional`,
  `PositionedDirectional`), with large system text, and in light and dark where
  the surface has both. Touch targets are at least 48 px and have a label for
  screen readers.
- Write tests that would fail without your change. Run only your own test files
  and the existing ones for your area, one `flutter test` command at a time, as
  three other agents share this computer. Run `flutter analyze` on your files.
  If a file you do not own fails to compile, wait a minute and try again: its
  owner is in the middle of an edit.
- If a test fails that you did not cause, say so. Never weaken a test to pass.
- Report in at most 300 words: what works now, which tests ran with which
  result, what you could not check, what the lead must do.

### Agent A: network

You own `lib/maglis/**`, `test/maglis_*.dart` and `test/fakes.dart`.

1. **Who is speaking.** Fill `speakers` and `mainSpeakerId`, which exist but
   stay empty. Read the level of each voice from the WebRTC statistics about
   every 400 to 500 ms: `audioLevel` of `inbound-rtp` audio for the others and of
   `media-source` for us, and where it is missing, the change of
   `totalAudioEnergy` over `totalSamplesDuration`. The level can be above zero in
   silence, so use one threshold to start and a lower one to stop, and hold it
   for a moment so that the ring does not flicker between words. Somebody muted
   never speaks. `mainSpeakerId` is only ever one of the others, does not jump at
   a cough, stays with the one who is still speaking, and is cleared when they
   leave. Ask for statistics only in a meeting, with somebody else in it, while
   the app is visible, and never start a second request while one is running. See
   first how the statistics are read for the bandwidth, and share that request
   if the intervals allow it. Notify only on a real change.
2. **Who came and left.** Call `onPersonJoined` once per newcomer, as soon as
   their name is known or after about 2 s without one, and not for those who were
   there when we joined. Somebody who comes back after a short cut is not new.
   Call `onPersonLeft` with their last known name, also for those who were there
   when we joined, but not for somebody who was gone again before we knew them or
   whom we sent out ourselves. Leave `onPeerJoined` and
   `onPeerLeft` as they are.
3. **The host.** Call `onEndedByHost` before leaving on `endForAll`, and
   `onMutedByHost` when `muteAll` or `muteOne` really turns our microphone off:
   not if it was off already. Somebody reciting is muted after it, as now.
4. Tests for all of it, also that an older app which reads `muteOne` as
   `syncPage` does nothing, that only the host is obeyed, that only the one meant
   is muted, and that `mushafPage` survives the trip and is null from older apps.

### Agent B: the room

You own `lib/ui/zoom/zoom_session_screen.dart`,
`lib/ui/zoom/zoom_session_sheets.dart`, `test/meeting_hints_test.dart` and a new
`test/room_stage_test.dart`.

1. **Speaking.** A green ring on the tile of everyone in
   `MaglisController.speakers`. It listens by itself, so the tiles and videos are
   not rebuilt. Whoever recites keeps their own mark.
2. **Speaker view** shows, in this order: the pinned one, the one who recites,
   `mainSpeakerId`, the first of the others.
3. **Two people.** On a phone the other one fills the stage and we are a small
   picture in a corner that can be dragged and stays clear of the bars. Side by
   side from 768 px on. Gallery view still shows both equally.
4. **Pin.** A long press on a tile opens a small menu: Pin or Unpin, and for the
   host Mute and Remove. A pinned tile shows a pin, and pressing it unpins. A tap
   keeps hiding the bars, without delay. Pins are ours alone, and end when the
   person leaves.
5. **More** becomes a sheet with reactions and raising the hand on top, and below
   them a grid of large buttons with an icon and a word. Nothing that is there
   today gets lost. Screen readers and right-to-left work.
6. **People.** The host can mute one person (`muteParticipant`) beside removing
   them.
7. **Mushaf.** While one of the others has the Mushaf open (`mushafPage`), a slim
   bar over the stage says `roomMushafOpened` with their name, `roomOpen` and a
   close button. Open calls `onOpenMushafAt` with their page, or `onOpenMushaf`
   without it. Closed, it stays closed until they open the Mushaf anew. It never
   covers the message preview or the toolbar.
8. **The arrow at the top** calls `onMinimize`, or `onOpenMushaf` without it, and
   its label says what it does.
9. With `SHOTS=<folder>` the tests write screenshots, see
   `test/meeting_hints_test.dart`. Do so for your new states and look at them.

### Agent C: home and preview

You own `lib/ui/zoom/zoom_home_screen.dart`,
`lib/ui/zoom/zoom_prejoin_sheets.dart`, `test/meeting_name_test.dart` and a new
`test/home_flow_test.dart`.

The goal: somebody who has never used a meeting app is in a meeting after two
presses, and can bring somebody else in after one more.

1. **Preview.** Only what everybody needs stays open: the picture, microphone and
   camera as large buttons, and one large button to start or join. The topic, the
   personal meeting ID and asking before joining go under `prejoinMore`, closed
   at first. If one of them is not at its normal value, say so on the closed row.
2. **Join.** The code field opens the number keyboard and takes digits only, but
   a pasted invitation link or a pasted text with a code still works. With 5
   digits the button is ready. Arabic and Persian digits count as digits. What is
   wrong with a code is said beside the field.
3. **Home.** Without meetings, the empty space explains the one next step with
   the texts `homeLinkTitle` and `homeLinkBody` and a button that does it. While
   a meeting goes on, the way back to it is the first thing on the page. Pressing
   an earlier meeting starts or joins it again.
4. Nothing that is there today gets lost. Tests for each point, and screenshots
   that you look at: small phone (360×640), large phone, tablet, Arabic, dark and
   light.

### Agent D: the Mushaf in the meeting

You own `lib/app/recitation_orchestrator.dart`, `lib/ui/tracking_screen.dart`,
`lib/ui/widgets/mic_bar.dart`, `lib/ui/widgets/app_banner.dart`,
`lib/ui/zoom/zoom_pip_overlay.dart`, a new `lib/ui/zoom/meeting_strip.dart` and a
new `test/meeting_mushaf_test.dart`, and may correct `test/orchestrator_test.dart`
and `test/quran_meeting_features_test.dart` where the behaviour changes on
purpose.

1. **Faces above the page.** In a meeting on an upright phone, the open Mushaf has
   a strip of about 64 px at the top: small round or square pictures of everyone,
   a ring on whoever speaks (`speakers`), and buttons for the microphone, the
   camera and back to the meeting. The page moves down by as much, through the
   padding that `MushafView` reads from `MediaQuery`. It must not cover the Quran
   text. Where the page would become too small for its 15 lines, and in landscape
   and on wide screens, keep the floating picture that is there now. Never change
   how the page itself is drawn.
2. **No recognition, only the Mushaf.** Where the engine is not configured or not
   supported, there is no Recite button, no tajweed card and no hint about them,
   in a meeting and outside. What others recite still lights up.
3. **One microphone.** In a meeting it must be plain which button mutes and which
   one recites. Reciting is called Recite and has another picture than the mute
   button.
4. **Leaving** from the Mushaf asks with `ZoomEndLeaveSheet` like the room does.
5. **Messages everywhere.** What the banner says is seen on the home page and in
   the room, too, once and above everything, without covering the buttons. Use
   `onPersonJoined`, `onPersonLeft` with `roomJoined`, `roomLeft`, and
   `onEndedByHost`, `onMutedByHost` with `roomEndedByHost`, `roomMutedByHost`.
   Without a name, the texts that are there now.
6. **Tell the others.** `setMushafPage` with the page while the Mushaf is open in
   a meeting, about 400 ms after the last turn of a page, and null at once when it
   is closed. `onOpenMushafAt` opens that page, but never turns the page of
   somebody who is reciting.
7. **Back.** From the room to the home page while the meeting goes on
   (`onMinimize` does the same), from the Mushaf to the room. "Bring everyone to
   my page" can be reached from the Mushaf in a meeting.
8. Tests for each point, and screenshots that you look at.

### Agent E: review

Read-only. Read the whole change (the safety copy against the folder) as somebody
who has not seen it. Look for what breaks in a real meeting: people leaving in the
middle of something, timers and listeners that outlive the meeting, a rebuild of
the videos several times a second, older apps in the same meeting, right-to-left,
large text, small phones, and what the prompts above asked for but is missing.
Report only what you have checked in the code, with file and line and how it
happens.

## What needs the owner

1. **More than 4 people.** Each phone now sends its picture to each other phone,
   which suits 2 to 4 people. More need a server that passes the pictures on. The
   recommendation is Cloudflare Realtime SFU, as the app has a Cloudflare worker
   already: 1,000 GB a month are free. It needs an account and a key that must
   never be in the app.
2. **Two real Android phones**: mute and unmute, unplug the headphones, leave the
   app and come back.
3. **The Play Console declaration** for calls in the background, then the switch
   `backgroundCalls`.
4. **A TURN key** for networks that allow no direct connection.
