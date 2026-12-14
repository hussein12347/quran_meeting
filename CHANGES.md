# Meeting state fixes: camera, screen share and grid

This patch is the result of studying the meeting layer of `quran_meeting` and
`packages/p2p_rooms`, turning every media and session state into an automatic
test, and fixing the defects those tests found.

Everything below is measured, not asserted: 181 package tests and 39 app tests
pass, `flutter analyze` reports no errors in either project.

Read the "What is still not fixed" section before treating this as finished.

---

## How to apply

```bash
git apply --binary quran_meeting_meeting_state_fixes.patch
```

`--binary` is required: the patch carries the golden images.

To check first without touching anything:

```bash
git apply --check --binary quran_meeting_meeting_state_fixes.patch
```

Then reproduce the numbers:

```bash
cd packages/p2p_rooms && flutter test && cd ../..
flutter test
flutter analyze
```

Requires Flutter 3.47 or newer (tested on 3.50.3 / Dart 3.14.3, which is what
the lockfile pins). Run `flutter pub get` in both the root and
`packages/p2p_rooms` first if you have never built the project.

---

## What was broken

1. **A camera that stops on its own was never reported.** The room listened to
   capture failures and only emitted an error event. It never cleared
   `videoEnabled`, never stopped publishing and never re-announced, so every
   peer kept showing the camera as on with a dead stream: a frozen last frame
   that never goes away, and a camera button that does nothing afterwards
   because the room already believed the camera was running.
2. **Turning the camera off left the dead video track attached** to the stream
   the UI renders, so a renderer kept painting the last decoded frame.
3. **A guest never learned the host's name.** The roster only filled a name
   when it created a participant, and a guest creates the host entry before the
   first roster arrives, so the host's name was never written.
4. **Choosing a camera inside a meeting reset the video settings** to the
   `VideoConfig` defaults (24 fps, no bitrate cap) instead of keeping the
   meeting's configured 20 fps / 450 kbps.
5. **The camera grid did not fill the stage.** A `GridView` with a fixed
   `childAspectRatio` made one row 240 px tall for three participants at
   1200x800 and left the lower two thirds empty.
6. **Rail tiles clipped participant names** to about two characters because the
   name and the microphone badge shared one row in a 150 px cell.

---

## Changed files

### packages/p2p_rooms (the meeting engine)

| File | What changed and why |
| --- | --- |
| `lib/src/media/media_backend.dart` **(new)** | `MediaBackend` and `MediaCapture` interfaces. They are the seam that lets a room run with a substitute capture layer, which is what makes the media state machine testable without a camera, microphone or screen. |
| `lib/src/media/media_controller.dart` | Implements those two interfaces. `stopScreenCapture` accepts a `MediaCapture`. No behaviour change: this is the real capture path, now typed against the seam. |
| `lib/src/room/room.dart` | `mediaBackend` parameter on `createAsHost`/`joinAsGuest`; `_media` typed as the interface; capture types widened to `MediaCapture`; new public `videoConfig` getter; `_onCaptureFailed` makes a dead capture authoritative (fix 1); `_dropRemoteVideo` removes the dead video track and re-announces the stream (fix 2); the roster merge now fills `displayName` and `metadata` (fix 3). |
| `lib/src/services/screen_share_service.dart` | `localStream` works off `MediaCapture` instead of the concrete capture class. |
| `lib/p2p_rooms.dart` | Exports `MediaBackend` and `MediaCapture`. |
| `test/support/fake_media.dart` **(new)** | Fake camera, microphone, screen capture, streams and tracks, one independent set per simulated participant. |
| `test/support/memory_peer.dart` | The in-memory link now models media the way WebRTC does: a published track reaches the peer only after a renegotiation, removing a track sends nothing at all, and a `renego` control message is answered by the link itself as `PeerLink` does. |
| `test/support/cluster.dart` | Passes the media backend, the media configuration and the join-time audio/video flags. |
| `test/meeting_state_matrix_test.dart` **(new)** | 17 tests over three real rooms (four where it matters): roster, camera on/off/late/glare/capture-refused, microphone mute and stop, one and two screen shares, share plus camera, a fourth joiner during media, a participant leaving, host migration, and connection recovery. |

### quran_meeting (the app)

| File | What changed and why |
| --- | --- |
| `lib/meeting/views/widgets/participant_video_tile.dart` | Split into `ParticipantVideoTile` (decides between video and avatar) and `ParticipantTileView` (draws, takes an injected video surface so it can be rendered in a test). The name now gets the full width and the microphone badge sits in its own corner, and the compact self tile reads "You" (fix 6). |
| `lib/meeting/views/widgets/camera_grid.dart` **(new)** | `cameraGridColumns` and `CameraGrid`: rows share the height, so the grid fills the stage at every participant count (fix 5). |
| `lib/meeting/views/widgets/meeting_video_grid.dart` | The camera grid is now a `CameraGrid` of real tiles, so the fix reaches the actual screen. |
| `lib/meeting/meeting_controller.dart` | `cameraConfigFor` keeps the meeting's frame rate, size and bitrate cap when a camera is chosen (fix 4), and `toggleCamera` uses it. |
| `test/meeting_states_golden_test.dart` **(new)** | 8 golden tests: tile with camera on, tile after the camera went off, peer with no video, muted peer with video, the three-participant grid, the share stage with a three-camera rail, a rail tile at the real 150 px width, and the join lobby. |
| `test/camera_grid_test.dart` **(new)** | 19 tests: the column table for 1 to 9 participants, the painted grid covering more than 95% of a 1200x800 stage for 1 to 7 participants, and the cell shapes for 2 and 3. |
| `test/camera_config_test.dart` **(new)** | 3 tests: a chosen camera keeps 20 fps and the 450 kbps cap, and a default room still produces a valid configuration. |
| `test/goldens/*.png` **(new)** | The golden baseline, including `grid_three_mixed_media_before.png`, the old layout kept for comparison. |

---

## What is still not fixed

Stated plainly, because none of it is finished work:

1. **The frozen frame is fixed at the state and stream level, not at the
   decoder.** The room now stops claiming a dead camera, drops the video track
   from what the UI attaches, and the tile shows the avatar. What is not done is
   tearing down the decoded frame inside the Windows renderer, which would mean
   a second audio-only renderer per peer and cannot be validated without a
   device. So: correct on screen, not proven at the decoder.
2. **"Turn the camera on mid-meeting and nothing happens" is not confirmed
   fixed.** The protocol path was already correct and is now covered by a test
   that counts the renegotiation; the one real defect found on that path was the
   config reset, now fixed. If the symptom comes from Windows `addTrack` after
   `removeTrack`, it is still there. This is the one item that should not be
   called done.
3. **The screen-share complaint has no confirmed root cause.** Five share tests
   pass (start, stop, ended by the OS, two at once, share plus camera, a fourth
   joiner seeing a running share) and no defect was found in the share state
   machine. The symptom may be the same renderer story as the camera, which the
   test harness cannot reach.
4. **Nothing has been run on a real device or a real two or three person
   call.** Every claim above comes from the state machine, the widget layer and
   the golden images.

A fifth, smaller note: the app still hands the raw `Room` to its widgets
(`MeetingSession.room`). Media state is authoritative inside the package now,
but it is not yet funnelled through a single session object on the app side.
