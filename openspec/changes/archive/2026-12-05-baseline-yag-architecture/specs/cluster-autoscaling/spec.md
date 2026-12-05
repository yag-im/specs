# Spec Delta

## Purpose

Defines how the jukebox node inventory is kept and how the cluster is resized and observed: syncing OVH dedicated and cloud nodes into `cluster.nodes`, the scaling algorithm that yagsvc implements but no environment runs, and the cluster status and state views.

## ADDED Requirements

### Requirement: Node inventory sync from OVH
yagsvc `POST /jukebox/cluster/state/sync` SHALL:
1. List every OVH dedicated server (kept if IAM state is `OK`; reported ACTIVE with `created_ts` 2026-01-01).
2. List every OpenStack server in US-EAST-VA-1 and US-WEST-OR-1.
3. For service types `jukebox` and `appstor`, keep `ACTIVE` nodes whose name starts with the service type. Dedicated nodes must also end in `-{APP_ENVIRONMENT}`.
4. Insert missing ids into `cluster.nodes`, with the flavour lower-cased, delete rows no longer listed, and commit per service type.

jobs SHALL call it every 66 s in every environment.
Owner: yagsvc · Producers: jobs · [Confirmed] · Evidence: yagsvc `jukebox/cluster_scaler.py:36-84`, `jukebox/ovh_client.py:112-151`; infra `tofu/envs/prod/main.tf:106`.

#### Scenario: Cloud instance deleted
- **WHEN** a cloud node is gone or `DELETED`
- **THEN** the next sync removes its row, and placement stops considering it

#### Scenario: Server in an unmodelled state
- **WHEN** any OpenStack server in the project is `SHUTOFF`, or has a flavour or region yagsvc does not know
- **THEN** parsing raises before filtering, sync returns 500 on every run, and `cluster.nodes` stops being updated (X-30)

### Requirement: Node identity and addressing
A node SHALL be identified by its OVH id (`cluster.nodes.uuid`), unique per `(region, service_type, node_ix)`. Its hostname SHALL be `{service_type}{node_ix}-{region}`, resolved through per-node Kubernetes Services. Its Docker endpoint SHALL be `http://<hostname>:{APP_DOCKER_API_PORT=2375}`. Private IPs SHALL be `192.168.{12 for us-east-1 | 13 for us-west-1}.{2+ix}` for jukebox nodes and `.{200+ix}` for appstor nodes.
Owner: yagsvc, sqldb, infra · [Confirmed] · Evidence: sqldb `init/104…:21`; yagsvc `models/cluster.py:45-47`, `jukebox/node.py:88-96`; infra `tofu/modules/ovh_vms/main.tf:1-111`.

#### Scenario: Docker endpoint
- **WHEN** yagsvc contacts `jukebox1-us-east-1`
- **THEN** it calls `http://jukebox1-us-east-1:2375`, routed by the Service/Endpoints to `192.168.12.3`

### Requirement: Autoscaling is implemented but disabled
yagsvc `POST /jukebox/cluster/scale` SHALL implement scale-up, scale-down and then sync. jobs SHALL NOT call it in any environment (`APP_ENABLE_CLUSTER_SCALE_JOB=false`). Capacity in prod SHALL be the fixed set of dedicated nodes.
Owner: yagsvc, infra · [Confirmed] · Evidence: yagsvc `jukebox/cluster_scaler.py:114-173`; infra `tofu/envs/{local,dev,prod}/main.tf` jobs flags. Issue: X-53.

#### Scenario: Region saturated in prod
- **WHEN** every core in `us-east-1` is in use
- **THEN** no node is added, and new sessions in that region get 503

### Requirement: Scale-up algorithm (when invoked)
When invoked, scale-up SHALL compute utilisation per region as used cores ÷ total cores, from session data. For each region above 0.95 that has at least one registered node, it SHALL create one cloud instance:
- name `jukebox{N}-{region}`, where N is one more than the highest index among all `jukebox*` OVH nodes in any region, status or environment;
- flavour `l4-90`, image `debian13-jukebox-gpu-nvidia`;
- a fixed private IP, and cloud-init `boot.env`.

It SHALL create nothing while any jukebox node is `BUILD` or `BUILDING`.
Owner: yagsvc · [Confirmed] · Evidence: yagsvc `jukebox/cluster_scaler.py:89-150`, `ovh_utils.py:71-94`. Issue: X-40.

#### Scenario: Region without nodes
- **WHEN** a region has no `cluster.nodes` rows
- **THEN** it is never scaled up

### Requirement: Scale-down algorithm (when invoked)
When invoked, scale-down SHALL delete every ACTIVE, non-dedicated `jukebox*` OpenStack instance in the project that is at least 55 minutes old and has no session with a container on it. This includes instances not yet in `cluster.nodes` and instances not created by this environment. Dedicated servers SHALL never be deleted.
Owner: yagsvc · [Confirmed] · Evidence: yagsvc `jukebox/cluster_scaler.py:144-170`. Issue: X-40; Q-16.

#### Scenario: Node holding only a pending session
- **WHEN** a cloud node's only session is still `pending` with no container recorded
- **THEN** the node counts as idle and may be deleted

### Requirement: Cluster state view queries every node live
`GET /jukebox/cluster/state` SHALL return every jukebox node with its hardware specs and its live `jukebox_*` containers. Each container has a status, run specs (attributes, env vars, labels) and a creation time; stats are always null. A Docker error on any node SHALL fail the call with 502. An untagged image or a container with missing labels SHALL fail it with 500.
Owner: yagsvc · Consumers: jobs · [Confirmed] · Evidence: yagsvc `jukebox/cluster.py:55-59`, `jukebox/container.py:71-104`, `jukebox/node.py:61,212-230`. Issue: X-19.

#### Scenario: One node unreachable
- **WHEN** one Docker daemon does not answer
- **THEN** the endpoint returns 502 and jobs skips trimming for that run

### Requirement: Cluster status view
`GET /jukebox/cluster/status` SHALL return, per region, the session-derived container count divided by total cores, computed from the database only. The reserved core is not excluded.
Owner: yagsvc · Consumers: webapi `/api/status` · [Confirmed] · Evidence: yagsvc `jukebox/service.py:361-376`.

#### Scenario: Status during an outage
- **WHEN** a node's Docker daemon is down
- **THEN** the status view still reports usage from session rows

### Requirement: Region enum covers two OVH regions
OVH region mapping, private IP allocation and the database enum SHALL support only `us-east-1` and `us-west-1`. yagsvc's `DcRegion` SHALL also accept `eu-central-1`, and the local environment configures it.
Owner: yagsvc, sqldb, infra · [Confirmed] · Evidence: yagsvc `jukebox/ovh_defs.py`, `jukebox/ovh_utils.py node_ix_to_private_ip`; sqldb `init/104…:5`; infra `tofu/envs/local/main.tf:158`. Issues: X-01, X-23.

#### Scenario: eu-central-1 placement
- **WHEN** a session prefers `eu-central-1`
- **THEN** no node exists there and yagsvc returns 503

#### Scenario: eu-central-1 instance creation
- **WHEN** `POST /jukebox/ovh/cluster/nodes/create` names `eu-central-1`
- **THEN** yagsvc returns 422 `invalid-cloud-instance-request`
