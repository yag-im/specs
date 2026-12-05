# game-stream-producer Specification

## Purpose

Defines streamd, the WebRTC producer that runs inside every game container: capture and encoding, signalling identity, the loading overlay and the inactivity watchdog. Termination, logging, build and the Wayland variant are streamd-internal and live in the streamd repository's specs.

## Requirements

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
