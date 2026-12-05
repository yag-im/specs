# edge-gateway Specification

## Purpose

Describes the public edge of yag.im as configured in `infra`: the Istio gateways, how routes map to services, which paths go through ext_authz identity verification, how the identity header is propagated, and sticky routing for signalling. Listener, TLS and operational-endpoint details are infra-internal and live in the infra repository's specs.

## Requirements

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
