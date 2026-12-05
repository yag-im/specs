# Spec Delta

## Purpose

Describes the yag.im platform as built and deployed today. It covers the services and their responsibilities, how they depend on and reach each other, the trust model between them, and the deployment and infrastructure they run on. All yag.im baseline specs use these conventions:

- **Owner**: the repository that implements the behaviour.
- **Producers / Consumers**: the sides of a shared contract.
- **Status**: [Confirmed] (seen in code, config or tests) or [Inferred] (reasoned, not observed).
- **X-nn / Q-nn**: entries in `ISSUES.md` at the root of the specs repository.
- **Evidence**: `repo:path[:line]` at the commits pinned in `ISSUES.md`.

## ADDED Requirements

### Requirement: Platform service inventory
The platform SHALL consist of these units:

| Unit | Role |
|---|---|
| webapp | browser UI and WebRTC consumer |
| webapi | web BFF and identity |
| sigsvc | WebRTC signalling |
| yagsvc | core domain service |
| jobs | periodic maintenance |
| streamd | WebRTC producer inside each game container |
| sqldb | PostgreSQL schema image |

They run on infrastructure defined in `infra`: a managed Kubernetes cluster, Istio gateways, and OVH jukebox and appstor hosts.
Owner: all repos · [Confirmed] · Evidence: each repo `README.md`; infra `tofu/envs/prod/main.tf:82-200`.

#### Scenario: Responsibilities are disjoint
- **WHEN** a responsibility is located in the platform
- **THEN** it lives in exactly one place:
  - UI rendering: webapp
  - OAuth and the cookie session: webapi
  - WebSocket signalling: sigsvc
  - persistence and domain logic: yagsvc
  - scheduled reconciliation: jobs
  - media capture and encoding: streamd
  - DDL: sqldb
  - routing, authorisation hooks and hosts: infra

### Requirement: yagsvc is a modular monolith with five domains
yagsvc SHALL serve the domains `account` (`/users`), `app` (`/apps`), `session` (`/sessions`), `jukebox` (`/jukebox`) and `port` (`/ports`), plus `/healthz` and `/readyz`, from one FastAPI application using one database user. Domains SHALL call each other in-process within one request-scoped DB session. Some repository functions commit part-way through a request.
Owner: yagsvc · [Confirmed] · Evidence: yagsvc `README.md`, `src/yagsvc/api/router.py`, `api/dependencies.py:16-30`, `session/repository.py:37,50,69`.

#### Scenario: Session creation crosses domains in-process
- **WHEN** `POST /sessions/create` is handled
- **THEN** the session domain calls the app domain, which calls the jukebox domain, within the same HTTP request

### Requirement: Runtime dependency graph between yag services
yag services SHALL call each other only along these edges:
- browser → public gateway → {webapp, webapi, sigsvc};
- webapp server → webapi, over the in-cluster `API_URL`;
- webapi, sigsvc and jobs → yagsvc, over the in-cluster Service;
- streamd → public gateway → sigsvc;
- yagsvc → {PostgreSQL, the jukebox node Docker daemons, appstor SSH};
- browser ↔ streamd, directly, over WebRTC.

yagsvc SHALL NOT call webapi, sigsvc or jobs.
Owner: all · [Confirmed] · Evidence: infra `tofu/modules/istio/vs.tf:101-175`, `tofu/modules/{webapi,sigsvc,jobs,webapp}/main.tf` (ConfigMap URLs); yagsvc `jukebox/node.py:88-96`, `jukebox/service.py:163-176`.

#### Scenario: Only yagsvc connects to the database
- **WHEN** the dependencies of webapi, webapp, sigsvc, jobs and streamd are inspected
- **THEN** none of them has a database driver or DSN, and yagsvc is the only workload configured with `APP_DB_HOST`

#### Scenario: Producer reaches signalling through the gateway
- **WHEN** a game container starts in prod
- **THEN** streamd connects to `wss://yag.im/webrtc/streamd` with `Host: yag.im`, and that connection passes through the public gateway

### Requirement: External system dependencies
The platform SHALL depend on these external systems:
- **yagsvc**: OVH API and OVH Public Cloud (OpenStack regions US-EAST-VA-1 and US-WEST-OR-1); Twitch OAuth and IGDB v4; `images.igdb.com`; the AWS S3 bucket `cdn.yag.im`.
- **webapi**: Google, Discord, Reddit and Twitch OAuth (authorize, token and userinfo endpoints).
- **browser**: `https://cdn.yag.im` (CloudFront over S3), Google STUN, Google Analytics, AdSense.
- **streamd**: `APP_STUN_URI`, which is `stun://stun.l.google.com:19302` in every environment.
- **Container hosts**: pull images from `ghcr.io/yag-im/*`.
Owner: yagsvc, webapi, webapp, streamd, infra · [Confirmed] · Evidence: yagsvc `jukebox/ovh_client.py`, `port/igdb.py`, `port/media_assets.py:24-77`; webapi `api/auth.py:52-109`; webapp `src/webrtc/config.js:39-49`, `src/app/layout.tsx:24-33`; infra `tofu/envs/prod/main.tf:257`, `aws/aws/cdn_stack.py`.

#### Scenario: No TURN relay
- **WHEN** a browser and streamd cannot connect directly using STUN-derived candidates
- **THEN** no TURN server exists to relay media. Direct reachability depends on jukebox containers using host networking on hosts with public IPs and no firewall [Inferred]

### Requirement: Observability pipeline
Application logs SHALL reach Loki only through stdout collection by the otelcol-node DaemonSet. Loki keeps 31 days of logs and has auth disabled. No application exports traces or metrics:
- yagsvc's `OTEL_*_EXPORTER` variables are `none`;
- webapi's OTLP settings are unset;
- there is no tracing backend.

Jukebox and appstor hosts SHALL send host metrics through an otel-collector container to `otelcol-gw.yag.internal:4317`. Grafana SHALL be publicly routed at `grafana.<tld>`. Alertmanager SHALL be disabled.
Owner: infra · [Confirmed] · Evidence: infra `tofu/modules/otel/main.tf`, `tofu/modules/otel/helm-values/*.yaml`, `tofu/modules/yagsvc/main.tf:145-149`, `ansible/roles/otel_collector/*`. Issues: X-46, X-59.

#### Scenario: A yagsvc error is investigated
- **WHEN** an operator looks for a yagsvc error
- **THEN** it is available only as a log line in Loki or Grafana, with no trace or alert

### Requirement: Internal services rely on the network perimeter
yagsvc SHALL accept all requests on all routes, including destructive cluster and OVH routes, without authentication. It SHALL be reachable only inside the cluster as ClusterIP Service `yagsvc` (port 80 → 8080), with no gateway route.

Jukebox Docker daemons SHALL listen on `tcp://<private-ip>:2375` with no TLS. They SHALL be exposed to every pod through per-node Services `jukebox{0..9}-<region>`. No NetworkPolicy, host firewall or security group SHALL restrict access.
Owner: yagsvc, infra · [Confirmed] · Evidence: yagsvc `api/router.py` (no auth dependency); infra `tofu/modules/yagsvc/main.tf:90-106`, `ansible/roles/jukebox/files/boot/override.conf.tmpl:3`, `tofu/modules/ovh_vms/main.tf:31-70`. Issue: X-32.

#### Scenario: Any pod controls a game host
- **WHEN** any pod in the cluster connects to `jukebox0-us-east-1:2375`
- **THEN** it can run, stop or exec into containers on that host, with no credentials

### Requirement: Contracts to yagsvc use committed OpenAPI snapshots
webapi, sigsvc and jobs SHALL each call yagsvc through a client generated at build time from a `yagsvc.json` snapshot committed in their own repo. The generated code is not committed. webapi's snapshot SHALL match yagsvc's live spec. The sigsvc and jobs snapshots SHALL lack only `POST /users/oauth/sign_in`, which neither service uses.
Owner: webapi, sigsvc, jobs (consumers); yagsvc (producer) · [Confirmed] · Evidence: `*/services/clients/yagsvc.json`, `*/Makefile generate-clients`; structural diff against `yagsvc.main:create_app().openapi()`.

#### Scenario: Snapshot drift does not fail the build
- **WHEN** yagsvc adds an operation that a consumer's snapshot lacks
- **THEN** the consumer still builds, and cannot call that operation until its snapshot is updated

### Requirement: Kubernetes workloads and replicas
All yag workloads SHALL run in namespace `default` of the managed OVH cluster `yag-k8s` (US-EAST-VA-1) with no Istio sidecars:

| Workload | Kind | Replicas (local/dev/prod) | Ports |
|---|---|---|---|
| webapp | Deployment | 3/1/2 | 80 |
| webapi | Deployment | 3/1/2 | 80 |
| sigsvc | Deployment | 3/1/2 | 80 |
| yagsvc | Deployment | 3/1/2 | 8080, Service 80 |
| jobs | Deployment, no Service | 1/1/1 | — |
| sqldb | StatefulSet | 1 | 5432 |
| bastion | Deployment | 1 | 22, public 2207 |
Owner: infra · [Confirmed] · Evidence: infra `tofu/modules/*/main.tf`, `tofu/envs/{local,dev,prod}/main.tf`; infra.md §3.

#### Scenario: Two sigsvc replicas in prod
- **WHEN** prod runs two sigsvc pods
- **THEN** pairing of a consumer and its producer depends on the gateway's sticky routing (see edge-gateway)

### Requirement: Health probes and shutdown behaviour
Only yagsvc SHALL have Kubernetes probes: liveness `/healthz`, readiness `/readyz` (which checks the DB). webapi, sigsvc and jobs SHALL run under `start.sh`, which on SIGTERM removes `$APP_HOME_DIR/enabled.txt` and kills the app after `GRACEFUL_STOP_SLEEP` (30 s). Nothing consumes `enabled.txt`, and the pod termination grace period stays at the default 30 s.
Owner: infra, webapi, sigsvc, jobs · [Confirmed] · Evidence: infra `tofu/modules/yagsvc/main.tf:54-71`; `*/runtime/bin/start.sh`. Issue: X-52.

#### Scenario: Rollout of sigsvc
- **WHEN** a sigsvc pod is terminated during a rollout
- **THEN** no readiness signal removes it from routing beforehand, and the pod is killed after about 30 s [Inferred]

### Requirement: Image delivery and deployment
sqldb, webapi, webapp, jobs and sigsvc SHALL publish `ghcr.io/yag-im/<repo>:{latest,<semver>}` on every push to `main`. yagsvc SHALL publish only when semantic-release creates a release, with tags `sha-<sha>`, `<version>` and `latest`. streamd SHALL have no image or CI; it is built into the jukebox runner images (repo not analysed). Deployment SHALL be manual: image tags are pinned in infra tofu and applied with `tofu apply`, and infra has no CI.
Owner: each repo, infra · [Confirmed] · Evidence: `.github/workflows/*.yml`; yagsvc `.github/workflows/release.yml`; infra `tofu/envs/prod/main.tf:82-88`, `Makefile:12-15`. Issue: X-57.

#### Scenario: Merged service change
- **WHEN** a webapi change is merged to `main`
- **THEN** a new image is published, but prod keeps running the pinned tag until someone edits infra and runs `tofu apply`

### Requirement: Secrets management
Runtime secrets SHALL be read from AWS SSM Parameter Store (us-east-1) when tofu plans, and stored as Kubernetes Secrets:
- `webapi-secret`, `yagsvc-secret`, `yagsvc-ssh-keys`, `sqldb-secret`, `bastion-ssh-keys`;
- `yag-im-tls`, created by cert-manager.

Tofu state SHALL be local, with no remote backend.
Owner: infra · [Confirmed] · Evidence: infra `tofu/envs/{dev,prod}/secrets.tf`, `tofu/modules/*/main.tf`; infra.md §8. Issue: X-59.

#### Scenario: Rotating the session signing key
- **WHEN** `/authsvc/flask_secret_key` changes in SSM
- **THEN** it reaches webapi `APP_SECRET_KEY` only on the next `tofu apply` and pod restart [Inferred]

### Requirement: Webapp runtime configuration
In every deployed environment, webapp SHALL receive `PORT=80`, `API_URL=http://webapi.default.svc.cluster.local/api`, `APP_ENV`, `GA_ID` and the AdSense ids from ConfigMap `webapp-cm` at runtime. The image itself sets no `PORT`, so `next start` would otherwise listen on 3000. The image runs `next build` with no environment.
Owner: webapp, infra · [Confirmed] config; build-time bake [Inferred] · Evidence: webapp `Dockerfile`, `package.json:16`; infra `tofu/modules/webapp/main.tf:68-82`. Issue: X-60.

#### Scenario: Server-side data fetching
- **WHEN** webapp renders `/games` on the server
- **THEN** it calls webapi directly at `API_URL` (in-cluster), not through the public gateway
