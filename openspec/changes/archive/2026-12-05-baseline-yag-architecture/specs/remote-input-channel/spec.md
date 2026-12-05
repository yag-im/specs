# Spec Delta

## Purpose

Defines the user-input contract from the browser (webapp) to the game container (streamd) over the WebRTC data channel: the message format, how coordinates and keys are encoded, and how each event is injected into the game display.

## ADDED Requirements

### Requirement: Input travels on the producer-created "input" data channel
webapp SHALL send input only on the RTCDataChannel that the producer created with the label `input`, as one `JSON.stringify` text message per event. streamd SHALL receive the events as upstream GStreamer navigation events from `webrtcsink`, which decodes the JSON. streamd SHALL intercept them with a pad probe on the capture source.
Owner: webapp (sender), streamd (receiver) · [Confirmed] channel and probe; JSON decoding inside webrtcsink [Inferred] · Evidence: webapp `src/webrtc/consumer-session.js:156-175`, `remote-controller.js:207-225`; streamd `x11/src/main.c` (`enable-data-channel-navigation=true`), `x11/src/navi.c:93`.

#### Scenario: Data channel opens
- **WHEN** the producer's `input` channel opens
- **THEN** webapp attaches a remote controller to the `<video>` element and focuses it

### Requirement: Input message schema
webapp SHALL send these events, using GstNavigation names:

| `event` | Fields | DOM source |
|---|---|---|
| `MouseMove` | `x`, `y` | mousemove |
| `MouseButtonPress`, `MouseButtonRelease` | `x`, `y`, `button` = DOM button + 1 | mousedown, mouseup |
| `MouseScroll` | `x`, `y`, `delta_x` = −deltaX, `delta_y` = −deltaY | wheel |
| `KeyPress`, `KeyRelease` | `key` = X11 keysym name | keydown, keyup |
| `TouchDown`, `TouchMotion` | `identifier`, `x`, `y`, `pressure?` | touchstart, touchmove |
| `TouchUp` | `identifier`, `x`, `y` | touchend, touchcancel |
| `TouchFrame` | — | after each touch batch |

Every message SHALL carry `modifier_state`: a `+`-joined subset of `mod1-mask`, `control-mask`, `meta-mask`, `shift-mask` and `lock-mask`. `contextmenu` SHALL be suppressed and nothing sent.
Owner: webapp · Consumers: streamd · [Confirmed] · Evidence: webapp `src/webrtc/remote-controller.js:14-69,207-413`.

#### Scenario: Left click
- **WHEN** the user presses the left button over the video
- **THEN** webapp sends `{event:"MouseButtonPress", x, y, button:1, modifier_state}`

### Requirement: Coordinates and pointer lock
`lock-mask` SHALL mean that the browser pointer is locked, not Caps Lock. While locked, `x`/`y` in mouse move, button and scroll messages SHALL be `movementX`/`movementY` deltas. Otherwise they SHALL be absolute positions in video pixel space, corrected for letterboxing and clamped to the video size, or `0,0` if the size is unknown. streamd X11 SHALL inject relative motion, with sub-pixel accumulation, when `lock-mask` is set, and absolute motion otherwise.
Owner: webapp, streamd · [Confirmed] · Evidence: webapp `remote-controller.js:34-69,227-278`; streamd `x11/src/navi.c:19-44,126-134`. Issue: X-16.

#### Scenario: Pointer-locked game on X11
- **WHEN** a pointer-locked user moves the mouse
- **THEN** streamd injects relative motion

### Requirement: Keyboard encoding and injection
webapp SHALL produce `key` as follows:
1. If `key` is a single character, look it up in a Unicode→keysym table; if it is not there, send `"Unidentified"`.
2. Otherwise map `code` through a code→keysym table (e.g. `ArrowUp → Up`, `Enter → Return`).
3. Otherwise, if `code` is in a list of known names, send the `code` itself.
4. Otherwise send `"Unidentified"`.

streamd X11 SHALL convert the name with `XStringToKeysym`/`XKeysymToKeycode` using the X server's keymap, with fixed corrections for `( ) < > |`. It SHALL inject the key with XTest and silently drop keysyms that have no keycode.
Owner: webapp, streamd · [Confirmed] · Evidence: webapp `src/webrtc/keysyms.js:1319-1389`; streamd `x11/src/navi.c:64-91`.

#### Scenario: Unmapped character
- **WHEN** a user types a character outside the Unicode table
- **THEN** webapp sends `"Unidentified"` and streamd injects nothing

### Requirement: Escape key handling
On an Escape keydown, webapp SHALL send `KeyPress`, followed by a synthetic `KeyRelease` 100 ms later. Further Escape keydowns SHALL be ignored until another key's keydown or the Escape keyup. The Escape keyup SHALL send nothing. All key events SHALL be prevented from reaching the page.
Owner: webapp · [Confirmed] · Evidence: webapp `remote-controller.js:355-413`.

#### Scenario: Long-press Escape to leave fullscreen
- **WHEN** a user holds Escape
- **THEN** the game sees a single short Escape press

### Requirement: Event coverage on the producer
streamd X11 SHALL handle key, button, motion and scroll events and drop them after injection:
- buttons are passed to XTest unchanged, so 4 and 5 (browser Back and Forward) become wheel up and down;
- a scroll becomes one click of button 5 when `(int)delta_y < 0`, otherwise button 4, so horizontal or sub-unit scroll becomes scroll-up, and `delta_x` is ignored;
- touch events are not handled.

streamd Wayland SHALL treat pointer-locked deltas as absolute positions and ignore buttons above 3.
Owner: streamd vs webapp · [Confirmed] · Evidence: streamd `x11/src/navi.c:46-62,110-148`, `wayland/src/navi/navi.c:42-90`. Issue: X-16.

#### Scenario: Browser Back button
- **WHEN** a user presses the mouse Back button
- **THEN** the game receives a wheel-up on X11

### Requirement: Any upstream event resets the inactivity timer
streamd SHALL update its last-activity time for every upstream event that reaches the capture-source probe, before checking the event type. Non-input upstream events MAY therefore also count as activity.
Owner: streamd · [Confirmed] ordering; which events occur [Inferred] · Evidence: streamd `x11/src/navi.c:94`.

#### Scenario: Active player
- **WHEN** input arrives at least once every `MAX_INACTIVITY_DURATION` seconds
- **THEN** streamd does not exit for inactivity

### Requirement: No gamepad input
webapp SHALL NOT send gamepad input to the game. It SHALL only report `gamepad_connected` and the first gamepad interaction (`input_first_interaction` with `input_type:'gamepad'`) to analytics.
Owner: webapp · [Confirmed] · Evidence: webapp `src/games/game-player.tsx:377-405`.

#### Scenario: Gamepad connected
- **WHEN** a user connects a gamepad and presses buttons
- **THEN** no gamepad event reaches the game
