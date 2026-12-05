# jukebox-container-runtime Specification

## Purpose

Defines how yagsvc runs game containers on jukebox hosts. It covers the container launch specification and image naming, the clone and NFS volume, the environment handed to streamd and the jukebox image, and container pause, resume and stop. Node and core selection is yagsvc-internal and host provisioning is infra-internal; both live in their repositories' specs.

## Requirements

### Requirement: Encoder and image selection
yagsvc SHALL build the image name `{APP_JUKEBOX_DOCKER_REPO_PREFIX}/{window_system}_{video_enc}_{runner}:{ver}`, where the prefix in deployed environments is `ghcr.io/yag-im/jukebox`. `video_enc` SHALL come from the vendor of the node's **first** GPU:
- Intel → `gpu-intel`, adding devices `/dev/dri/card{APP_GPU_CARD_ID}` and `/dev/dri/renderD{APP_GPU_RENDER_DEVICE_ID}`;
- NVIDIA → `gpu-nvidia`, adding a GPU device request, `privileged` and `NVIDIA_DRIVER_CAPABILITIES=all`.

A node with no GPU SHALL fail with 500, so the `cpu` fallback is never reached. Every deployed runner SHALL use `window_system = x11`.
Owner: yagsvc · Consumers: jukebox images (repo not analysed) · [Confirmed] · Evidence: yagsvc `jukebox/service.py:267-285`, `jukebox/node.py:78`, `jukebox/ovh_defs.py:64-72`; infra `tofu/envs/prod/main.tf:246-254`. Issues: X-33, X-25.

#### Scenario: Prod Intel node
- **WHEN** a container is placed on a prod dedicated node
- **THEN** the image is `ghcr.io/yag-im/jukebox/x11_gpu-intel_<runner>:<ver>`, with the `/dev/dri` devices mounted

### Requirement: Container launch specification
yagsvc SHALL start one container per session on the node's Docker daemon with:
- host networking, `auto_remove`, detached;
- one core in `cpuset_cpus`, plus memory, nano-CPU and shm limits;
- device `/dev/snd/seq`; for qemu also `/dev/kvm` and `cap_add SYS_ADMIN`;
- labels `app_release_uuid`, `app_slug` and `user_id`, and name `jukebox_<user_id>_<slug>_<rnd8>`;
- volume `appstor0-vol` mounted at `APP_JUKEBOX_CONTAINER_APP_DIR` (`/opt/yag`) with subpath `<user_id>/<slug>/<uuidv4 or uuid>`.

Docker SHALL pull a missing image during `run`. A stopped or crashed container SHALL be removed with its logs.
Owner: yagsvc · Consumers: jobs (labels), jukebox image · [Confirmed] · Evidence: yagsvc `jukebox/service.py:218-358`, `jukebox/node.py:128-160`, `core/config.py:80`.

#### Scenario: Game crashes
- **WHEN** a game container exits on its own
- **THEN** Docker removes it, and its session becomes an orphan that jobs closes about 30 s after the session's last update

### Requirement: App clone before launch
Before launch, yagsvc SHALL SSH as `APP_APPSTOR_USER` to `appstor0-<region>`, always shard 0, and run `/opt/yag/appstor/clone_app.sh <user_id> <slug> <release_uuid>`. The script reflink-copies `apps/<slug>/<uuid>` to `clones/<user_id>/<slug>/<uuid>` only if the destination is missing. In the local environment yagsvc SHALL copy files instead. Only a non-zero script exit SHALL map to 502 `app-clone-failed`; connection and auth errors SHALL be 500. No SSH timeout SHALL be set.
Owner: yagsvc, infra (script) · [Confirmed] · Evidence: yagsvc `jukebox/service.py:137-183`; infra `ansible/roles/appstor/files/clone_app.sh:13-34`. Issues: X-47, X-51.

#### Scenario: Returning player
- **WHEN** a user starts a game they played before in the same region
- **THEN** the existing clone, including saves, is reused without copying

### Requirement: Container environment contract for streamd
yagsvc SHALL set these container environment variables:
- `SIGNALER_URI` and `SIGNALER_HOST` (prod `wss://yag.im/webrtc/streamd` and `yag.im`);
- `STUN_URI` (`stun://stun.l.google.com:19302`);
- `WS_CONN_ID` and `WS_CONSUMER_ID`;
- `FPS` (60);
- `LOADING_DURATION`: the runner/platform constant plus the app's value, or `APP_JUKEBOX_CONTAINER_STREAMD_LOADING_DURATION` (5);
- `MAX_INACTIVITY_DURATION` (600);
- `SCREEN_WIDTH` and `SCREEN_HEIGHT`, both doubled when below 640×400;
- `COLOR_BITS`, clamped to 16–24, with wine's 16 raised to 24;
- `RUN_MIDI_SYNTH`, `GST_DEBUG`, `DISPLAY=:<100..50000>`, and `SHOW_POINTER` (`True` only for wine).

Variables whose value is None SHALL be passed as bare names. yagsvc SHALL NOT set `SIGNALER_AUTH_TOKEN`.
Owner: yagsvc · Consumers: streamd, jukebox image · [Confirmed] · Evidence: yagsvc `jukebox/service.py:186-215,289-318`, `app/service.py:236-248`; infra `tofu/envs/prod/main.tf:255-257`. Issues: X-04, X-21.

#### Scenario: streamd reads the token
- **WHEN** streamd builds its signaller cookie
- **THEN** `SIGNALER_AUTH_TOKEN` is unset, and the cookie value is `(null)` [Inferred]

### Requirement: Container pause, resume and stop
- **Pause:** Docker pause, tolerating "already paused".
- **Resume:** Docker unpause, then a detached `exec` of `/home/<APP_JUKEBOX_CONTAINER_USER>/restart_streamd.sh <ws_conn.id> <consumer_id>`. The script is not in the analysed repos, and the yagsvc docstring says it works only on X11.
- **Stop:** Docker stop with a 5 s grace period. A container that is already gone counts as stopped.

An unknown or malformed node id SHALL give 404 `node-not-found`.
Owner: yagsvc · Producers: session domain, jobs (stop) · [Confirmed] · Evidence: yagsvc `jukebox/service.py:62-94`, `jukebox/node.py:170-195`. Open: Q-03.

#### Scenario: Stop an auto-removed container
- **WHEN** jobs stops a container Docker has already removed
- **THEN** yagsvc returns 204

### Requirement: Image pre-pull is fire-and-forget
`POST /jukebox/cluster/pull_image{repository, tag}` SHALL return 204 at once and pull on every node in a background task, only logging errors. It SHALL be called only by hand (infra docs). Ansible SHALL pre-pull `x11_gpu-nvidia_*` images only on NVIDIA bakes, and the runner versions in that list differ from tofu's `APP_RUNNERS_CONF`.
Owner: yagsvc, infra · [Confirmed] · Evidence: yagsvc `jukebox/api.py:118`, `jukebox/service.py:379-392`; infra `doc/readme.md:6-16`, `ansible/roles/jukebox/defaults/main.yml:31-39`. Issue: X-56.

#### Scenario: Missing image at first launch
- **WHEN** a runner image was never pre-pulled on an Intel node
- **THEN** the first `docker run` pulls it within the 55 s Docker client timeout, or fails with 502
