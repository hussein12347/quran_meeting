/// Production meeting engine entry point for `p2p_rooms`.
///
/// Separates signaling, RTC peer links, local media, room orchestration, and
/// topology transport behind constructor-injected interfaces.
library;

export 'src/config/ice_config.dart'
    show IceConfig, IceServer, IceTransportPolicy;
export 'src/config/meeting_env_config.dart'
    show EnvTurnCredentialSource, MeetingEnvConfig;
export 'src/media/audio_router.dart'
    show AudioOutputRoute, AudioRoutePlatform, AudioRouter, WebRtcAudioRoutePlatform;
export 'src/media/local_media.dart'
    show LocalMedia, LocalMediaConfig, WebRtcLocalMedia;
export 'src/media/screen_share.dart'
    show
        MeetingScreenShare,
        ScreenSharePlatform,
        WebRtcScreenSharePlatform;
export 'src/room/meeting_event.dart'
    show
        MeetingErrorEvent,
        MeetingEvent,
        MeetingParticipantsChanged,
        MeetingRoomState,
        MeetingScreenShareChanged,
        MeetingStateChanged,
        MeetingTopologyChanged;
export 'src/room/meeting_room.dart'
    show CallWakelock, MeetingConfig, MeetingRoom, NetworkTransportType;
export 'src/room/participant.dart' show MeetingParticipant;
export 'src/rtc/initiator_policy.dart' show InitiatorPolicy;
export 'src/rtc/meeting_peer_link.dart'
    show
        ControlChannelMessage,
        MeetingPeerLink,
        MeetingPeerLinkCallbacks,
        MeetingPeerLinkFactory,
        PeerLinkStatus,
        WebRtcPeerLink,
        WebRtcPeerLinkFactory;
export 'src/rtc/rtc_config.dart'
    show NoTurnCredentialSource, RtcConfig, TurnCredentialSource;
export 'src/rtc/stats_sampler.dart'
    show MeetingQualityGate, PeerStatsSnapshot, StatsSampler;
export 'src/signaling/nostr_meeting_signaling.dart' show NostrMeetingSignaling;
export 'src/signaling/signaling_client.dart'
    show
        JoinTokenProvider,
        MeetingSignaling,
        SignalingConnectionState,
        debugNoOpJoinToken;
export 'src/signaling/signaling_codec.dart'
    show
        AnswerEnvelope,
        ErrorEnvelope,
        HelloEnvelope,
        IceEnvelope,
        JoinEnvelope,
        LeaveEnvelope,
        OfferEnvelope,
        PingEnvelope,
        PongEnvelope,
        PresenceEnvelope,
        RenegotiateEnvelope,
        RosterEnvelope,
        SignalingCodec,
        SignalingEnvelope,
        SignalingMessageType,
        kSignalingProtocolVersion;
export 'src/signaling/ws_signaling_client.dart'
    show SignalingBackoffSchedule, SignalingSocketOpener, WsSignalingClient;
export 'src/topology/meeting_transport.dart'
    show
        MeetingTopologyMode,
        MeetingTransport,
        MeshMeetingTransport,
        SfuMeetingTransport,
        SfuSession,
        SfuSessionFactory;

