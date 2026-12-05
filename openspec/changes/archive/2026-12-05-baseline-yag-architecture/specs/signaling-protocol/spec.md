# Spec Delta

## Purpose

Defines the WebSocket signalling contract between the browser consumer (webapp), the in-container producer (streamd's GStreamer `webrtcsink` signaller) and sigsvc. It covers connection identity, roles, producer–consumer pairing, the session messages proxied to yagsvc, the SDP/ICE relay, error frames, disconnect handling and client reconnects.

## ADDED Requirements

### Requirement: Connection handshake identity
sigsvc SHALL accept a WebSocket upgrade on any path. On every connection it SHALL:
- assign a new uuid4 `peerId` and send `{"type":"welcome","peerId"}`;
- require a `sigsvc_wsconnid` cookie;
- take `x-auth-uid`, if present, as the peer's user id (an unconverted string).

sigsvc SHALL NOT read the `session` or `sigsvc_authtoken` cookies.
Owner: sigsvc · Producers: webapp (cookie: random UUID, 7 days, not Secure), streamd (cookie from `WS_CONN_ID`), gateway (`x-auth-uid` on `/webrtc` only) · [Confirmed] · Evidence: sigsvc `biz/peer.py:12-59`, `main.py:14-32`; webapp `game-player.tsx:362-364`. Issues: X-04, X-31.

#### Scenario: Missing wsconnid cookie
- **WHEN** a client connects without `sigsvc_wsconnid`
- **THEN** sigsvc raises before `welcome` and the socket closes with no `error` frame

#### Scenario: Reconnect
- **WHEN** a peer reconnects
- **THEN** it gets a new `peerId` that is not linked to its previous one

### Requirement: Peer role registration
A peer SHALL register with `setPeerStatus{roles, meta, peerId?}`. `meta` is required; `peerId` is ignored.
- `roles` containing `listener` (checked first) makes it a consumer.
- `roles` containing `producer` makes it a producer.
- Anything else gets error 1400.

sigsvc SHALL echo `peerStatusChanged{roles, meta, peerId}` to the sender. Roles MAY be changed by re-registering. webapp registers with `meta:{name:"YagGamePlayer-<ts>"}`; streamd registers with `meta:{name:"streamd", consumerId:<WS_CONSUMER_ID>}`.
Owner: sigsvc · Producers: webapp, streamd · [Confirmed] · Evidence: sigsvc `biz/webrtc.py:170-192`; webapp `com-channel.js:113-119`; streamd `x11/src/main.c:88`.

#### Scenario: Consumer becomes ready
- **WHEN** webapp receives `peerStatusChanged` for its own `peerId` with role `listener`
- **THEN** its channel becomes ready

### Requirement: Producer is pushed to its designated consumer
When a producer registers with `meta.consumerId`, sigsvc SHALL record consumer→producer (entries are never removed). If that consumer is connected, sigsvc SHALL forward the producer's `peerStatusChanged` to it, and webapp SHALL raise `producerAdded`. `list` SHALL return at most that one mapped producer. webapp SHALL NOT send `list`.
Owner: sigsvc · Producers: streamd · Consumers: webapp · [Confirmed] · Evidence: sigsvc `biz/webrtc.py:44,155-188`; webapp `com-channel.js:132-151`. Issue: X-27.

#### Scenario: Producer registers before the session id is known
- **WHEN** streamd registers before webapp has received `sessionCreated`
- **THEN** webapp's `createConsumerSession(producerId, null)` returns null and the producer is cached, so it is never offered again and the UI stays on "Connecting" (X-35)

### Requirement: Session management messages
sigsvc SHALL handle these session messages:

| Message | yagsvc call | Reply |
|---|---|---|
| `createSession{app_release_uuid, preferred_dcs?}` (consumer with a user id only; otherwise 1409) | `POST /sessions/create` with `ws_conn{id: cookie, consumer_id: peerId}`, 55 s timeout | `sessionCreated{session_id}` |
| `getSessions` (consumer, by user id; producer, by producer id; unregistered → 1400) | — | `sessionsList{sessions[]}` |
| `getSession{sessionId}` | — | `session{session}`, or the literal `{}` when not found |
| `submitWebRtcStats{sessionId, stats: JSON string}` | `POST /sessions/{id}/stats` | none |

webapp SHALL send only `createSession` and `getSessions`. No analysed component SHALL send `getSession` or `submitWebRtcStats`.
Owner: sigsvc · Producers: webapp · Downstream: yagsvc · [Confirmed] · Evidence: sigsvc `biz/webrtc.py:195-222`, `biz/dto.py:100-157`; webapp `com-channel.js:330-370`. Issues: X-05, X-06.

#### Scenario: Unregistered peer creates a session
- **WHEN** a peer without the consumer role sends `createSession`
- **THEN** sigsvc replies `error` 1409 "only consumers can run apps"

### Requirement: Session start handshake
On `startSession{peerId:<producer>, sessionId}`, sigsvc SHALL:
1. require the producer peer to be connected (else error 1404);
2. call yagsvc `POST /sessions/{id}/start` and refresh its cache;
3. send `startSession{peerId:<sender>, sessionId}` to the producer;
4. send `sessionStarted{peerId:<producer>, sessionId}` to the sender.

It SHALL check neither the sender's role nor its ownership of the session.
Owner: sigsvc · Producers: webapp · Consumers: streamd · [Confirmed] · Evidence: sigsvc `biz/webrtc.py:143-152`. Issue: X-29.

#### Scenario: Stranger starts someone else's session
- **WHEN** a peer sends `startSession` with another user's `sessionId` and a connected producer id
- **THEN** yagsvc marks that session active with that producer, and the stranger's later `peer` messages get 1404

### Requirement: SDP and ICE relay between session parties
sigsvc SHALL relay `peer{sessionId, sdp|ice}` verbatim to the other party of the session:
- a sender that is not a party SHALL get `error` 1404;
- a message without `sessionId` SHALL be logged and dropped;
- if the other party is not connected, the message SHALL be dropped silently.

The producer SHALL offer and the consumer SHALL answer. ICE SHALL trickle in both directions.
Owner: sigsvc · Producers/Consumers: webapp ⇄ streamd · [Confirmed] · Evidence: sigsvc `biz/webrtc.py:126-140,244-250`; webapp `consumer-session.js:178-213`.

#### Scenario: Offer relayed
- **WHEN** streamd sends `peer{sessionId, sdp:{type:"offer"}}`
- **THEN** the consumer receives the same message and replies with an answer

### Requirement: Session end handling
On `endSession{sessionId, soft=false}`, sigsvc SHALL:
1. If the session is unknown or already `ending`: send `sessionEnded{session_id}` if the sender is a consumer acting directly, and stop.
2. Mark it `ending` in the cache.
3. If the sender is a party: forward `endSession{sessionId, soft}` to the other party and remove that party from the registry (its socket stays open).
4. Pause (if `soft`) or close the session in yagsvc, **even if the sender is not a party**.
5. Send `sessionEnded{session_id}` to a consumer that sent the message directly.
Owner: sigsvc · Producers: webapp, streamd · [Confirmed] · Evidence: sigsvc `biz/webrtc.py:78-123`. Issues: X-29, X-37.

#### Scenario: User exits the game
- **WHEN** webapp sends `endSession{sessionId}`
- **THEN** streamd receives `endSession`, yagsvc closes the session, and webapp receives `sessionEnded` and reloads

#### Scenario: Ending a stranger's session
- **WHEN** a peer sends `endSession` for a session it is not part of
- **THEN** the session is paused or closed in yagsvc, and its real parties are not told

#### Scenario: Pause or close fails
- **WHEN** the yagsvc call in step 4 raises
- **THEN** the sender gets an `error` frame, `ending` stays set in the cache, and later end attempts for that session do nothing

### Requirement: Disconnect handling runs concurrently
sigsvc SHALL handle a closed connection in a separate task, possibly while that connection's message handler is still awaiting. If the peer is still in the registry, it SHALL remove the peer, list the peer's sessions from yagsvc, and end each one (soft for consumers, hard for producers). A peer already removed by the other side's `endSession` SHALL be ignored. An error in this task SHALL abort the remaining sessions.
Owner: sigsvc · [Confirmed] · Evidence: sigsvc `biz/webrtc.py:49-75,226-234`. Issue: X-36.

#### Scenario: Unregistered peer disconnects
- **WHEN** a peer that never sent `setPeerStatus` disconnects
- **THEN** the close task raises an unknown-peer error, which is only logged

### Requirement: Error frames and codes
sigsvc error frames SHALL be `{"type":"error","code":<int>,"message":<str>}`, with codes:
- 1400: unknown message type, unknown role, `getSessions` from an unregistered peer;
- 1404: unknown peer, session not found;
- 1409: sigsvc operational error, or any other yagsvc error;
- 1429: quota exceeded.

Validation and parse failures SHALL get no frame (see service-error-contract).
Owner: sigsvc · Consumers: webapp (handles codes), streamd (frame compatibility unverified) · [Confirmed] sigsvc and webapp; streamd [Inferred] · Evidence: sigsvc `biz/errors.py:3-8`, `biz/dto.py:208`. Issue: X-07.

#### Scenario: Unknown message type
- **WHEN** a peer sends `{"type":"foo"}`
- **THEN** sigsvc replies `error` 1400

### Requirement: Single-process state and sequential per-connection processing
sigsvc SHALL keep its peer registry, the consumer→producer map and its session cache in process memory, with no locks. It SHALL handle one connection's messages strictly in order, so a `createSession` can block that connection for up to 55 s. Different connections SHALL interleave on one event loop.
Owner: sigsvc · [Confirmed] · Evidence: sigsvc `biz/webrtc.py:42-46,235-274`, `biz/sessions_manager.py:24`.

#### Scenario: Long createSession
- **WHEN** yagsvc takes 40 s to place a container
- **THEN** that consumer's next messages wait until `sessionCreated` or `error`

### Requirement: Consumer and producer meet on one sigsvc pod
A consumer and its producer SHALL reach the same sigsvc pod through the gateway's consistent hash on the shared `sigsvc_wsconnid` cookie (see edge-gateway). Prod runs 2 sigsvc replicas.
Owner: infra (routing), sigsvc (constraint) · [Confirmed] · Evidence: infra `tofu/modules/istio/vs.tf:75-99`, `tofu/envs/prod/main.tf:189`.

#### Scenario: Normal pairing
- **WHEN** the browser and its game container both connect with cookie value W
- **THEN** both connections hash to the same sigsvc pod

### Requirement: Signalling endpoint addressing
The browser SHALL connect to `ws(s)://<page host>/webrtc`. streamd SHALL connect to `$SIGNALER_URI` with `Host: $SIGNALER_HOST` and TLS verification disabled; deployed values are `wss://<tld>/webrtc/streamd` and `<tld>`. sigsvc SHALL ignore the path and listen on port 80.
Owner: webapp, streamd, yagsvc (sets `SIGNALER_*`), infra (values), sigsvc · [Confirmed] · Evidence: webapp `game-player.tsx:308-311`; streamd `x11/src/main.c:86-95`; infra `tofu/envs/prod/main.tf:255-256`. Issue: X-08.

#### Scenario: Producer through the edge
- **WHEN** a prod container starts
- **THEN** streamd's upgrade to `wss://yag.im/webrtc/streamd` passes the gateway without ext_authz (X-31)

### Requirement: Client behaviour on signalling loss
When the signalling socket closes, webapp's channel SHALL close all consumer sessions. During play, the player's `closed` handler SHALL then exit fullscreen, and the fullscreen handler SHALL reload the page. Separately, gstwebrtc-api SHALL schedule a new channel after 2500 ms; that does not restore any session and adds another producers listener.
Owner: webapp · [Confirmed] · Evidence: webapp `src/webrtc/com-channel.js` `onclose`, `gstwebrtc-api.js:301-316`, `src/games/game-player.tsx:114-128,222-241,321-325`. Issue: X-27.

#### Scenario: Network drop mid-game
- **WHEN** the signalling socket drops during an active stream
- **THEN** sigsvc pauses the session (consumer disconnect) and the page reloads, so the next Play finds a paused orphan
