# autopush-rs staging POC (Azure dev VM)

A reachable **staging** Web Push endpoint built on Mozilla's
[autopush-rs](https://github.com/mozilla-services/autopush-rs) (MPL-2.0), so a
browser's push-server setting can be pointed at it for integration testing.
**Not production-grade** — see *Out of scope*.

Everything runs on this (throwaway) Azure VM via `docker compose`, with a
**Redis** datastore container and **Azure dev tunnels** for public ingress. The
real deliverable is this set of idempotent scripts that rebuild the whole stack
from zero.

## Architecture

```
browser ──WSS──▶ dev tunnel :8080 ──▶ autoconnect (WebSocket)
                                          │ registers subscription,
                                          │ returns push endpoint URL
                                          ▼
                                    shared Redis  ◀── shared CRYPTO_KEY
                                          ▲
app server ─HTTPS POST (RFC8030/VAPID)─▶ dev tunnel :8082 ──▶ autoendpoint
                                          │ stores/queues message, then routes
                                          │ to autoconnect over the internal
                                          ▼ docker network (router :8081)
                              autoconnect delivers it to the live browser via WS
```

- **autoconnect** — browser-facing WebSocket node. Listens `:8080` (WS) and
  `:8081` (router, internal docker network only — autoendpoint POSTs delivered
  messages here).
- **autoendpoint** — HTTP API app servers POST push messages to. Listens `:8082`.
- **redis** — shared datastore. Both services use `DB_DSN=redis://redis`.
- Both services share one **CRYPTO_KEY** (Fernet) used to encrypt endpoint URLs.

## Quick start (one command)

On a fresh VM, run the orchestrator — it runs every step below in the right
order and ends with a verified, public push endpoint:

```bash
./run-all.sh
```

It pauses once for the interactive `devtunnel` login, and **builds the images
exactly once** (it hosts the tunnel and captures the public hostname *before*
bringing the stack up, so there's no localhost-then-rebuild pass). It's
re-runnable: the tunnel is reused, keys are preserved, the build is cached.

> If `00-prereqs.sh` just installed Docker for the first time, your shell won't
> have docker-group access yet — the script tells you to `newgrp docker` (or log
> out/in) and re-run. That's the only case where you run it twice.

## Run order (what `run-all.sh` does, step by step)

```bash
./00-prereqs.sh             # docker, devtunnel, python venv  (idempotent)
./01-login.sh               # INTERACTIVE: devtunnel user login
./02-tunnels.sh --create-only   # create anonymous tunnel + forward 8080/8082
./05-host-tunnels.sh --bg   # host the tunnel (assigns the public URLs)
./02-tunnels.sh             # capture the public hostnames -> .tunnels.env
./03-config.sh              # generate CRYPTO_KEY/AUTH_KEY, write .env (public host)
./04-up.sh                  # build images ONCE + bring up the stack, wait for health
./06-verify.sh              # heartbeats + full push round-trip (local + public)
```

The host-then-capture ordering matters: dev tunnels only assign the public
per-port hostnames once the tunnel has been hosted. Capturing them before
`03/04` means the stack starts already wired with the public endpoint, so it's
built and started a single time.

Teardown: `./99-teardown.sh` (add `--tunnel` to also delete the dev tunnel).

## The push-server URL to configure

After `05-host-tunnels.sh` is live, the WebSocket push-server URL is:

```
wss://<tunnel>-8080.<cluster>.devtunnels.ms/
```

`02-tunnels.sh` prints it and writes it to `.tunnels.env`. In Firefox this maps
to `dom.push.serverURL` (+ `dom.push.testing.allowInsecureServerURL=true` only
if using a non-TLS URL); other browsers expose an equivalent push-server setting.

## Config reference (verified against the repo)

Config is the Rust `config` crate: env vars prefixed `AUTOCONNECT__` /
`AUTOEND__`, `__` for nested keys. Keys this POC sets (via `.env` →
`docker-compose.yml`):

| Setting | autoconnect | autoendpoint | POC value |
|---|---|---|---|
| DB DSN | `AUTOCONNECT__DB_DSN` | `AUTOEND__DB_DSN` | `redis://redis` |
| Crypto key (Fernet, **list**) | `AUTOCONNECT__CRYPTO_KEY` | `AUTOEND__CRYPTO_KEYS` | `["<key>"]` (same on both) |
| Registration auth key | — | `AUTOEND__AUTH_KEYS` | `["<key>"]` |
| Listen host | (binds `0.0.0.0`) | `AUTOEND__HOST` | `0.0.0.0` |
| Listen port | `:8080` (WS), `:8081` (router) | `AUTOEND__PORT` | `8082` |
| Public endpoint | `AUTOCONNECT__ENDPOINT_SCHEME/HOSTNAME/PORT` | `AUTOEND__ENDPOINT_URL` | tunnel host / `https` / `443` |
| Internal router target | `AUTOCONNECT__ROUTER_HOSTNAME` | — | `autoconnect` |

Findings worth recording:

- **Backend.** Redis is first-class — built with the cargo feature
  `--no-default-features --features redis` (default features assume Bigtable +
  pull in grpc/cmake, much heavier). Postgres also exists under the broader
  `enterprise` feature but Redis is the well-supported path the repo ships a
  compose file for, so we use Redis. **No schema/migration needed** for Redis.
- **Images are built from source** (repo `Dockerfile`); there is no published
  image with the Redis backend compiled in.
- **CRYPTO_KEY** is a Fernet key; generate with
  `python3 -c "from cryptography.fernet import Fernet;print(Fernet.generate_key().decode())"`.
  Both services must share the **same** key, supplied as a stringified list.
- **Health endpoints** (both services): `/__heartbeat__`, `/__lbheartbeat__`,
  `/health`.
- **Default autoendpoint port is 8000** in the sample config, but the
  repo's compose (and this POC) run it on **8082**.

### Dev tunnels notes

- `02-tunnels.sh` creates the tunnel with `--allow-anonymous` so browser teams
  need no login.
- Dev tunnels show an **anti-phishing interstitial** for browser navigations.
  It does not affect WebSocket upgrades or programmatic API POSTs; if a plain
  browser GET is needed, send header `X-Tunnel-Skip-AntiPhishing-Page: true`.

## Verification / tests

`06-verify.sh` runs the smoke test: heartbeats + a full push round-trip
(`roundtrip_test.py`: WS `hello`/`register` → POST to the endpoint → delivery
over WS → `ack`). This is the primary "it works" check for the Redis stack and
**passes** — live end-to-end push delivery works on Redis.

The repo also ships a Python integration suite under `tests/`
(`test_integration_all_rust.py`). The canonical run is `make integration-test`
(containerized, **Bigtable emulator**). We instead ran it directly against the
**Redis** binaries this POC builds, because the harness honors `DB_DSN` and
skips Bigtable setup for a `redis://` DSN (paths below are relative to the repo
root):

```bash
# binaries extracted from the built images into target/debug/
docker run -d -p 6399:6379 redis:7
cd tests
DB_DSN=redis://localhost:6399 python -m pytest \
  integration/test_integration_all_rust.py -q
# (pin websockets==12.0 to match the harness; newer versions removed
#  the extra_headers kwarg the test client uses)
```

**Result against Redis: 28 passed, 12 failed, 7 deselected.** The 28 passing
cover the live-delivery paths that matter for browser integration: hello/
register/unregister, basic delivery, VAPID (valid + many invalid variants),
topic basic delivery, and broadcasts.

The 12 failures are all in the **stored / offline-message redelivery** family
(reconnect-with-unacked-messages, repeat-without-ack, TTL batches, msg_limit,
empty messages). Each stalls ~20s on the reconnect `hello` (the server does not
return stored messages), until the test client's WebSocket keepalive closes the
socket (`1011 keepalive ping timeout`). This is a real limitation of the Redis
storage backend's offline-redelivery path, **not** a test-environment artifact
— but it does not affect the POC's purpose (push to a *connected* browser),
which works. Flag for production: a production deployment would use Bigtable
(autopush-rs's default backend), where these paths pass.

Rust unit tests live alongside the source (`cargo test`).

## Out of scope (POC)

HA / autoscaling of the WS fan-out, capacity planning, security triage of the
long-lived authenticated socket, metrics/SLO/monitoring/alerting, DR, backend
validation at scale, and mobile (desktop only for now).

## Files

This folder lives inside the autopush-rs checkout; the Docker build context is
the repo root (`..`), so no separate clone is needed.

```
docker-compose.yml   redis + autoconnect + autoendpoint, all config via .env
.env.sample          template for the generated .env (03-config.sh writes .env)
roundtrip_test.py    protocol-level end-to-end push check
00..99 *.sh          the run-order scripts above
```

Runtime-generated, git-ignored (never committed): `.env` (secrets + endpoint
wiring), `.tunnels.env` (captured tunnel hostnames), `.venv/`, `*.log`.
