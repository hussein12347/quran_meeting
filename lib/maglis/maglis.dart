/// Maglis: recite together over free peer-to-peer WebRTC.
///
/// The app imports this file and nothing below it. In return Maglis knows
/// nothing about the Mushaf, the recitation engines or any screen: it takes
/// words and cursors, and gives back [HighlightPacket]s through the callbacks
/// of [MaglisController].
///
/// ```
/// app ─ MaglisController   who recites, what is cleared, who follows
///         └ MaglisNetworkEngine   who is in the room, relaying, heartbeat
///             ├ MaglisLink        one direct WebRTC connection per person
///             ├ MaglisAudio       the microphone and everyone's voice
///             ├ MaglisVideo       cameras and shared screens, and showing them
///             └ MaglisSignaling   introductions: Nostr relays, Cloudflare in reserve
///     MaglisFriends      who is a friend, who of them is here, calling them
///         ├ FriendLine            messages between friends, over the same relays
///         ├ FriendStore           our key and our friends, on this device only
///         └ FriendRing            the ringtone
/// ```
library;

export 'friends/friend_store.dart' show MaglisFriend;
export 'friends/maglis_friends.dart'
    show FriendCall, FriendCallEnd, FriendCallState, FriendRequest, MaglisFriends;
export 'maglis_controller.dart' show MaglisController, MaglisParticipant;
export 'maglis_lifecycle.dart' show MaglisLifecycle;
export 'maglis_packet.dart'
    show
        MaglisChatMessage,
        MaglisCursor,
        MaglisExtType,
        MaglisHostAction,
        MaglisHostActionKind,
        MaglisPeerMeta,
        QuranWordId;
export 'network/maglis_platform.dart' show MaglisPlatform;
export 'network/maglis_relay_fleet.dart' show MaglisJoinResult;
export 'network/maglis_video.dart'
    show MaglisPicture, MaglisPictureSize, MaglisVideo;
