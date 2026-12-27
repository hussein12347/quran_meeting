# Meetings in the background (Android)

Today Android silences the microphone as soon as the app is minimized or the screen
goes off, and the app shows a reminder instead. With `MaglisCallService` the voices go
on in both directions, as in other meeting apps. The camera still pauses.

The code is ready and switched off, because Google Play accepts it only together with
a declaration. An upload with the switch on and without the declaration is rejected.

## Switching it on

1. Set `backgroundCalls=true` in [`gradle.properties`](gradle.properties). It adds
   [`src/backgroundCalls/AndroidManifest.xml`](app/src/backgroundCalls/AndroidManifest.xml),
   which has the two permissions and the service.
2. Try it on phones, best one with Android 14 or later and one from Xiaomi, Oppo or
   Samsung, which are strict about the background:
   - Join from two phones, press Home on one, and wait 10 minutes with the screen off.
     Both still hear each other, and "Leave" in the notification ends the meeting.
   - Mute, minimize, return, unmute: the voice is back at once.
   - Swipe the app away: the notification goes, and the other phone sees them leave.
   - Refuse the notification permission: the meeting still goes on.
3. Upload to the internal testing track first. Play Console then asks for the
   declaration under **App content > Foreground service permissions**.

## What to declare

Type: **Microphone**. If the form asks for a use case, choose the one for calls.

> Quran Meeting is a voice and video call for up to 4 people who recite the Quran to
> each other. The user starts or joins a meeting themselves. The foreground service
> runs only during that meeting, so that the others still hear the user when they
> switch to another app or the screen turns off. Its notification says that a meeting
> is open and has a Leave button. The service stops when the meeting ends or the app is
> closed. If it could not run, the user would go silent in the middle of a recitation.

The video, 30 seconds from a phone's screen recorder:

1. Open the app, start a meeting, and show a second person in it.
2. Press Home. Pull down the notifications and show "Leave".
3. Speak, so that the second phone is heard to receive it.
4. Tap the notification to return, and leave the meeting. The notification is gone.

Upload it to YouTube as unlisted, or to Google Drive with access for everyone who has
the link.
