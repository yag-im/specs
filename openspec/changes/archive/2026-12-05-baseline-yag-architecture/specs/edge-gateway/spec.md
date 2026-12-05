# Spec Delta

## Purpose

Describes the public edge of yag.im as configured in `infra`: the Istio gateways, how routes map to services, which paths go through ext_authz identity verification, how the identity header is propagated, sticky routing for signalling, and TLS and public exposure.

## ADDED Requirements

### Requirement: Public gateway hosts and listeners
The public Istio gateway `istio-gw-public` SHALL serve:
- hosts `<tld>` and `grafana.<tld>` on 443 (TLS `SIMPLE`, certificate `yag-im-tls`) and on 80 (plain HTTP, `httpsRedirect: false`);
- TCP 2207 → `bastion:22`.

`<tld>` SHALL be `yag.im` (prod), `dev.yag.im` (dev) or `yag.mk` (local). A private gateway SHALL expose only `otelcol-gw.yag.internal:4317`.
Owner: infra · [Confirmed] · Evidence: infra `tofu/modules/istio/main.tf:114-231`, `tofu/envs/prod/main.tf:74-80`. Issue: X-48.

#### Scenario: Plain HTTP request in prod
- **WHEN** a client requests `http://yag.im/games`
- **THEN** the gateway serves it over HTTP without redirecting to HTTPS

### Requirement: Path routing on the main host
On `<tld>`, the gateway SHALL route:
- prefix `/api` and prefix `/auth` → `webapi:80`;
- prefix `/webrtc` → `sigsvc:80` (this covers both the browser path `/webrtc` and the producer path `/webrtc/streamd`);
- everything else → `webapp:80`.

yagsvc and sqldb SHALL have no gateway route.
Owner: infra · Consumers: webapp, streamd · [Confirmed] · Evidence: infra `tofu/modules/istio/vs.tf:101-175`.

#### Scenario: Producer path
- **WHEN** streamd connects to `wss://yag.im/webrtc/streamd`
- **THEN** the request is routed to a sigsvc pod, and sigsvc ignores the path

### Requirement: ext_authz coverage
A CUSTOM AuthorizationPolicy SHALL send requests on host `<tld>` through ext_authz when the path matches `/api/*` or exactly `/webrtc`. These paths SHALL be excluded: `/api/docs`, `/api/specs`, `/api/apps/*` and `/api/status`. The excluded paths, `/auth/*`, `/webrtc/streamd`, every webapp page and `grafana.<tld>` SHALL NOT be authorised at the gateway.
Owner: infra · [Confirmed] config; Istio path-matching semantics [Inferred] · Evidence: infra `tofu/modules/istio/main.tf:78-112`. Issues: X-31, X-49.

#### Scenario: Anonymous catalogue search
- **WHEN** an anonymous browser calls `POST /api/apps/search`
- **THEN** the gateway forwards it without ext_authz, and webapi serves it anonymously

#### Scenario: API docs with trailing slash
- **WHEN** a browser opens `/api/docs/`, the path webapi actually serves
- **THEN** ext_authz applies, because only the exact `/api/docs` is excluded, and an anonymous visitor gets 401 [Inferred]

### Requirement: ext_authz verification and header propagation
For authorised paths, the gateway SHALL call `webapi:80` at `/auth/verify<original-path>` with the original method, forwarding only the `cookie` header. On a 200 response it SHALL copy `x-auth-uid` onto the upstream request; any other response denies the request. No configuration SHALL strip a client-supplied `x-auth-uid` on paths that skip ext_authz.
Owner: infra (gateway), webapi (verifier) · Consumers: webapi `/api/accounts/*`, sigsvc · [Confirmed] config; overwrite on allow [Inferred, Envoy semantics] · Evidence: infra `tofu/modules/istio/manifests/istiod.yaml:8-17`; webapi `api/auth.py:159-170`. Issue: X-31.

#### Scenario: Forged identity on the producer path
- **WHEN** a client opens `wss://yag.im/webrtc/streamd` with its own `x-auth-uid: 42` header and a `sigsvc_wsconnid` cookie
- **THEN** the request reaches sigsvc unauthenticated with the header intact, and sigsvc treats the peer as user 42 [Inferred]

### Requirement: Sticky signalling routing
At the gateway, a DestinationRule for `sigsvc.default.svc.cluster.local` SHALL apply consistent-hash load balancing on the HTTP cookie `sigsvc_wsconnid` (ttl 0s). This makes connections from a browser and from its game container, which share that cookie value, land on the same sigsvc pod while the set of pods is stable.
Owner: infra · Producers of the cookie: webapp (browser), yagsvc → streamd (`WS_CONN_ID`) · [Confirmed] config; re-mapping on pod changes [Inferred] · Evidence: infra `tofu/modules/istio/vs.tf:75-99`.

#### Scenario: Scale-out during a session
- **WHEN** the set of sigsvc pods changes while sessions are being set up
- **THEN** the hash ring may map a cookie to a different pod, and that pod has no in-memory record of the peers [Inferred]

### Requirement: TLS certificates
TLS for `<tld>` and `grafana.<tld>` SHALL be a cert-manager Let's Encrypt certificate (RSA 2048, HTTP-01 through the Istio ingress), terminated at the gateway. The gateway SHALL trust 1 proxy hop. No minimum TLS version and no HSTS SHALL be configured.
Owner: infra · [Confirmed] · Evidence: infra `tofu/modules/misc/certman.tf:25-83`, `tofu/modules/istio/manifests/istiod.yaml:4-7`.

#### Scenario: Forwarded scheme reaches webapi
- **WHEN** webapi builds an OAuth `redirect_uri` behind the gateway
- **THEN** it uses the forwarded scheme and host, because `APP_BEHIND_PROXY=true` in every environment

### Requirement: Publicly exposed operational endpoints
The gateway SHALL expose Grafana at `grafana.<tld>` without ext_authz, relying on Grafana's own admin login. It SHALL expose the bastion SSH service on TCP 2207.
Owner: infra · [Confirmed] · Evidence: infra `tofu/modules/istio/vs.tf:1-73`. Issue: X-59.

#### Scenario: Operator database access
- **WHEN** an operator needs psql access to prod
- **THEN** they tunnel through `bastion.yag.im:2207` as user `infra`, which the sqldb scripts do
