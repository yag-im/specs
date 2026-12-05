# Spec Delta

## Purpose

Defines streamd, the WebRTC producer that runs inside every game container: capture and encoding, signalling identity, the loading overlay, the inactivity watchdog, how it terminates, and how it is built.

## ADDED Requirements

### Requirement: One producer per container for one designated consumer
streamd SHALL run one GStreamer pipeline with one `webrtcsink` per process. The sink SHALL advertise `meta{name:"streamd", consumerId:$WS_CONSUMER_ID}` and connect as role `Producer` to `$SIGNALER_URI` with `insecure-tls=true`. It SHALL send headers `host: $SIGNALER_HOST` and `cookie: sigsvc_wsconnid=$WS_CONN_ID; sigsvc_authtoken=$SIGNALER_AUTH_TOKEN`. It SHALL configure `stun-server=$STUN_URI` and no TURN server.
Owner: streamd · Consumers: sigsvc (via the gateway) · Env producer: yagsvc · [Confirmed] · Evidence: streamd `x11/src/main.c:86-99`. Issue: X-04.

#### Scenario: Container start in prod
- **WHEN** a container starts with yagsvc's environment
- **THEN** streamd connects to `wss://yag.im/webrtc/streamd` and registers as producer for exactly one consumer id

### Requirement: Capture and encoding on X11, the deployed variant
streamd built for X11 SHALL:
- capture `$DISPLAY` with `ximagesrc` at `$FPS`, and audio from the default PulseAudio source;
- overlay the loading text before encoding;
- encode H.264 `constrained-baseline` at 10 000 kbit/s with congestion control disabled.

The encoder SHALL be fixed at compile time by `VIDEO_ENC`: `x264enc` for `cpu`, `qsvh264enc` for `gpu-intel`, `nvh264enc` for `gpu-nvidia`. Every deployed runner image SHALL be X11.
Owner: streamd · Consumers: webapp · [Confirmed] · Evidence: streamd `x11/src/main.c:40-100`, `x11/src/CMakeLists.txt:22-24`; infra `tofu/envs/prod/main.tf:246-254`.

#### Scenario: Poor network
- **WHEN** bandwidth drops below 10 Mbit/s
- **THEN** the bitrate does not adapt

### Requirement: Wayland variant exists but is not deployed
streamd SHALL contain a Wayland variant: portal ScreenCast → PipeWire `pipewiresrc`, wlroots virtual pointer and keyboard, `profile=baseline`, no NVIDIA branch, and the overlay placed after the encoder. The root CMake SHALL exclude it, but `build.sh --window-system wayland` SHALL build its subdirectory. No deployed runner SHALL use it.
Owner: streamd · [Confirmed] structure; likely compile or link failure [Inferred] · Evidence: streamd `CMakeLists.txt:10`, `build.sh:44-53`, `wayland/src/main.c:39-77`. Issue: X-25.

#### Scenario: Default build
- **WHEN** `build.sh` runs with no arguments
- **THEN** it produces an X11 `cpu` binary

### Requirement: Loading overlay countdown
The X11 build SHALL show "Please wait, loading... N" for `$LOADING_DURATION` seconds, counting down once per second, then clear the text. The Wayland build SHALL show "Loading. Please wait... N" for a fixed 5 s.
Owner: streamd · Env producer: yagsvc · [Confirmed] · Evidence: streamd `x11/src/utils.c:39-50`, `wayland/src/main.c:115`, `wayland/src/utils.c:45`.

#### Scenario: Zero loading duration
- **WHEN** `LOADING_DURATION=0`
- **THEN** no countdown text is shown

### Requirement: Inactivity watchdog ends the process
Every 60 s, streamd SHALL check the time since the last upstream event at the capture source. If it is at least `MAX_INACTIVITY_DURATION` (code default 3600; 600 in every deployed environment), streamd SHALL exit 0. A gap larger than the maximum plus 120 s SHALL be treated as a container pause and reset the timer.
Owner: streamd · Env producer: yagsvc · [Confirmed] · Evidence: streamd `x11/src/utils.c:17-37`, `x11/src/utils.h:7-8`; infra `tofu/modules/yagsvc/main.tf`. Issue: X-21.

#### Scenario: Idle player
- **WHEN** a streaming user sends no input for 600 s
- **THEN** streamd exits between 600 and 660 s
- **AND** [Inferred chain] its signalling socket closes, sigsvc closes the session, yagsvc stops the container, and webapp reloads

### Requirement: Termination and no self-recovery
streamd SHALL exit 1 on any pipeline bus ERROR (including signaller failures) or an unknown encoder. It SHALL exit 0 on end-of-stream or inactivity. Several startup failures SHALL crash with SIGSEGV instead, because they are logged and then a NULL is used:
- `gst_parse_launch` failure;
- missing `ximagesrc0` or `overlay`;
- `XOpenDisplay` failure;
- unset `LOADING_DURATION`.

streamd SHALL install no signal handlers and SHALL never reconnect or restart itself. Supervision belongs to the jukebox image (not analysed).
Owner: streamd · [Confirmed] · Evidence: streamd `x11/src/main.c:14-35,67-70,108-131,149`, `x11/src/navi.c:153-157`. Issue: X-55; Q-03.

#### Scenario: Signalling pod restarts
- **WHEN** the sigsvc pod serving streamd restarts
- **THEN** streamd does not reconnect itself. Whether it exits depends on webrtcsink raising a bus error [Inferred]

### Requirement: Pipeline description is logged
streamd SHALL log the full pipeline description, including the cookie header, at INFO level.
Owner: streamd · [Confirmed] · Evidence: streamd `x11/src/main.c:107`. Issues: X-04, X-46.

#### Scenario: Startup log line
- **WHEN** streamd starts
- **THEN** stdout contains the signaller URI, the host, `WS_CONN_ID` and the token cookie value (`(null)` today)

### Requirement: Patched media stack
streamd SHALL be built against GStreamer 1.28.9 from source, with:
- `rtpsource.c` patched so RTCP Sender Reports carry the constant RTP timestamp `1307` ("fix 100ms delay A/V sync issue in chrome");
- gst-plugins-rs from the fork `rayrapetyan/gst-plugins-rs`, branch `add_send_webrtc_stats_1_28_9`.

The build SHALL happen in the devcontainer; the production image build belongs to the jukebox repository.
Owner: streamd · [Confirmed] · Evidence: streamd `.devcontainer/artifacts/build/build_gstreamer.sh:21-22,48-51`, `patches/rtpsource.c.patch`. Open: Q-09, Q-14.

#### Scenario: Browser lip-sync
- **WHEN** a browser receives the stream
- **THEN** the constant RTCP SR timestamp keeps it from deriving an A/V sync offset [Inferred]
