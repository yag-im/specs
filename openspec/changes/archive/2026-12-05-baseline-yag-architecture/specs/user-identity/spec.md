# Spec Delta

## Purpose

Defines how someone becomes an authenticated yag.im user and how that identity reaches other services: OAuth sign-in through webapi, the signed session cookie, gateway verification through `x-auth-uid`, optional cookie identity on catalogue routes, and reading and updating one's own profile.

## ADDED Requirements

### Requirement: OAuth sign-in with four providers
webapi SHALL offer OAuth sign-in at `GET /auth/{provider}?next_url=` (alias `/auth/login/{provider}`) for `google`, `discord`, `reddit` and `twitch`. The callback SHALL be `GET /auth/login/{provider}/authorized`. Any other provider value SHALL get 422.
Owner: webapi · Consumers: webapp sign-in buttons · [Confirmed] · Evidence: webapi `api/auth.py:52-95,173-209`; webapp `src/account/signin.tsx:86-104`.

#### Scenario: Successful sign-in
- **WHEN** the callback exchanges the code and fetches user info successfully
- **THEN** webapi calls yagsvc `POST /users/oauth/sign_in`
- **AND** stores `user_id` in the session cookie if the returned user is active
- **AND** redirects 302 to the stored `next_url` (default `/`) without validating it (X-45)

#### Scenario: Provider failure
- **WHEN** `authorize_access_token` raises `OAuthError`, or the user-info response is an HTTP error
- **THEN** webapi redirects 302 to `/` without signing in

#### Scenario: Unhandled callback failures
- **WHEN** one of these happens during the callback:
  - a network exception;
  - a yagsvc failure;
  - a Google profile without `email`;
  - any other parse KeyError
- **THEN** it is not caught by the redirect handling and returns an error response (409 for yagsvc, otherwise 500)

### Requirement: yagsvc links provider identities to users
yagsvc `POST /users/oauth/sign_in` SHALL look up the link by `(provider, provider_user_id)`. If there is none, it SHALL create the link and a new user inside a savepoint. A concurrent duplicate SHALL resolve to the existing link. A link with no user SHALL get a new user bound under `SELECT … FOR UPDATE`. The provider token SHALL be stored only when the link is created.
Owner: yagsvc · Producers: webapi · [Confirmed] · Evidence: yagsvc `account/service.py:60-88`, `account/repository.py:44-81`, `models/accounts.py:29,42`; `tests/integration/test_account_api.py`.

#### Scenario: Same provider_user_id under two providers
- **WHEN** a sign-in for provider B uses a `provider_user_id` already linked under provider A
- **THEN** the insert hits the unique constraint, the re-read by `(B, id)` finds nothing, and yagsvc returns 500

### Requirement: Session cookie
webapi SHALL keep identity in a Starlette signed (not encrypted) cookie `session`, signed with `APP_SECRET_KEY` (from SSM `/authsvc/flask_secret_key`). The cookie SHALL have `SameSite=Lax`, no max-age and no `Secure` flag. It SHALL hold `user_id`, `next_url` and OAuth state.
Owner: webapi · [Confirmed] · Evidence: webapi `__init__.py:63-65`; infra `tofu/envs/prod/secrets.tf`. Issue: X-48.

#### Scenario: Logout
- **WHEN** a signed-in user calls `GET /auth/logout`
- **THEN** `user_id` is removed and the browser is redirected 302 to `/`

#### Scenario: Logout without a session
- **WHEN** an anonymous user calls `GET /auth/logout`
- **THEN** webapi responds 401

### Requirement: Inactive users cannot start a browser session
webapi SHALL put `user_id` in the cookie only when yagsvc returns `is_active=true`. After that, `/auth/verify`, `/auth/logout` and cookie-based routes SHALL NOT re-check `is_active`.
Owner: webapi · [Confirmed] · Evidence: webapi `api/auth.py:113-124,204-208`. Issue: X-12.

#### Scenario: User deactivated after sign-in
- **WHEN** a signed-in user's `is_active` becomes false
- **THEN** their existing cookie keeps passing `/auth/verify`

### Requirement: Gateway verification endpoint
webapi SHALL serve `/auth/verify` and `/auth/verify/{path}` for GET, POST, PUT, DELETE and PATCH; HEAD and OPTIONS SHALL get 405. If the cookie's user exists in yagsvc it SHALL respond 200 with `x-auth-uid: <id>`. With no cookie user, or a user yagsvc reports as not found, it SHALL respond 401. Other yagsvc failures SHALL give 409.
Owner: webapi · Consumers: Istio ext_authz (see edge-gateway) · [Confirmed] · Evidence: webapi `api/auth.py:159-170`, `services/yagsvc.py:64-70`; infra `tofu/modules/istio/manifests/istiod.yaml:8-17`.

#### Scenario: WebSocket upgrade authorisation
- **WHEN** the browser opens `wss://<tld>/webrtc` with a valid cookie
- **THEN** the gateway calls `/auth/verify/webrtc` and sigsvc receives `x-auth-uid` on the upgrade

### Requirement: Two identity mechanisms inside webapi
webapi SHALL resolve identity in two ways:
- **Optional cookie identity** (`CurrentUser`) on `/api/apps/search`, `/auth/verify*` and `/auth/logout`. With no cookie user, `/api/apps/search` SHALL serve the request anonymously.
- **Gateway header** `x-auth-uid` on `/api/accounts/*`, trusted with no cookie check. A missing header SHALL give 401; a non-numeric header SHALL give 500.

`/api/apps/{id}`, `/api/apps/search/acl` and `/api/status` SHALL use no identity.
Owner: webapi · [Confirmed] · Evidence: webapi `api/auth.py:113-127`, `api/app.py:20-32`, `api/account.py:24-33`. Issue: X-54.

#### Scenario: Anonymous search
- **WHEN** a visitor without a session cookie searches the catalogue
- **THEN** webapi sends `user_id=null` to yagsvc, and teen-mode filtering applies

#### Scenario: Signed-in search
- **WHEN** a signed-in visitor searches
- **THEN** webapi resolves the user from the cookie through yagsvc `GET /users/{id}` and forwards that id

### Requirement: Own-profile read and update
webapi SHALL expose, for the user named in `x-auth-uid`:
- `GET /api/accounts/user`;
- `PUT /api/accounts/user`: full replace. `tz`, `dob` and `is_active` are required. Omitted `email`, `name` and `apps_lib` are sent as null. `is_active` is forwarded to yagsvc.
- `PATCH /api/accounts/user`: only fields that are set, among `email`, `name`, `tz`, `apps_lib` and `dob`. Unknown fields are rejected.

PUT and PATCH SHALL return 200 with an empty body.
Owner: webapi · Producers: webapp (GET and PATCH only) · Downstream: yagsvc `/users/{id}` · [Confirmed] · Evidence: webapi `api/account.py:36-60`, `dto/account.py:25-50`, `services/yagsvc.py:93-100`. Issues: X-12, X-54.

#### Scenario: User deactivates themselves
- **WHEN** an authenticated client sends a `PUT` with `is_active: false`
- **THEN** yagsvc stores `is_active=false` for that user

### Requirement: Age mode derives from date of birth
Age mode SHALL be derived from `dob`: under 13 → `K`, under 18 → `T`, otherwise `A`. A new user SHALL default to `dob = CURRENT_DATE`, which is kid. webapp SHALL switch modes by writing `dob`:
- kid: today;
- teen: now − 15×365 days;
- adult: `1970-01-01`, after an 18+ confirmation.

The PATCH SHALL be sent when the drawer closes, and the page then reloads.
Owner: yagsvc (filter), sqldb (default), webapp (UI) · [Confirmed] · Evidence: yagsvc `app/service.py:311-325`; sqldb `init/101…`; webapp `src/account/profile.tsx:20-39,111-123`. Issue: X-22.

#### Scenario: Birthday edge
- **WHEN** `dob` is within a few days of an age boundary
- **THEN** webapp (365-day years) and yagsvc (calendar years) can disagree on the mode

### Requirement: Profile changes sync across tabs
After a successful profile mutation, webapp SHALL broadcast `{type:'updated', profile}` on `BroadcastChannel('user-profile-sync')`. Receiving tabs SHALL update their cached profile and invalidate their "my stuff" lists. Because webapi returns no body, webapp SHALL merge the change locally.
Owner: webapp · [Confirmed] · Evidence: webapp `src/account/user-profile-hooks.ts:9-28,91-103,149-174`. Issue: X-13.

#### Scenario: Favourite toggled in one tab
- **WHEN** a user toggles a favourite in tab A
- **THEN** tab B shows the change without refetching
