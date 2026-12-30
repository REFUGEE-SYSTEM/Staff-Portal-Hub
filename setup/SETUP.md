# Refugee System — Unified Setup Guide

One guide to bring up all 6 repositories together on a fresh machine with no manual fixes:
`Refugee-Registry`, `Refugee-PBMS`, `Refugee-G2P-Bridge`, `Refugee-SPAR`, `Refugee-Dashboard`, and `Staff-Portal-Hub` (`Portal_hub/`).

All setup scripts live in **`Staff-Portal-Hub/setup/`**.

---

## Expected Folder Layout

```text
<parent-dir>/
├── Refugee-Registry/
├── Refugee-PBMS/
├── Refugee-G2P-Bridge/
├── Refugee-SPAR/
├── Refugee-Dashboard/
└── Staff-Portal-Hub/
    ├── Portal_hub/          # Staff Portal Hub React/Vite app
    └── setup/               # refugee.sh, doctor.sh, test-program-cycle.sh, SETUP.md, registry.env.demo
```

---

## Commands

### Unified (`Staff-Portal-Hub/setup/`)
- `bash Staff-Portal-Hub/setup/refugee.sh` (or `up`) — Install or update all 6 repos, generate `.env` (demo `admin`/`admin` by default; pass `--secure` or `SECURE=1` for random secrets), back up DBs, start stacks, apply grants & seeds, start Portal Hub, and verify endpoints.
- `bash Staff-Portal-Hub/setup/refugee.sh stop` — Stop Portal Hub and all Docker stacks (keeps volumes).
- `bash Staff-Portal-Hub/setup/refugee.sh status` — Show status of all stacks and Portal Hub.
- `bash Staff-Portal-Hub/setup/refugee.sh logs <registry|pbms|bridge|spar|dashboard|portal>` — Tail service logs.
- `bash Staff-Portal-Hub/setup/refugee.sh reset` — Stop stacks and wipe volumes (requires typing `RESET`).
- `bash Staff-Portal-Hub/setup/refugee.sh doctor` (or `bash Staff-Portal-Hub/setup/doctor.sh`) — Read-only diagnostics with a redacted report.
- `bash Staff-Portal-Hub/setup/test-program-cycle.sh --test-env --i-confirm-example-bank-only` — On-request PBMS test cycle against `EXAMPLE-BANK` only.

### Per-Repo (Kept)
- `scripts/init-env.sh`, `scripts/up.sh`, `scripts/smoke-test.sh` (where present)
- PBMS: `scripts/setup-keycloak.py`, `scripts/seed-programs.sh`, `scripts/seed-uganda-master-data.sh`
- Bridge: `scripts/demo-confirm-deliveries.sh`
- Portal Hub: `Portal_hub/scripts/setup-keycloak.mjs`

---

## Supported Operating Systems

| OS | Status | Notes |
|---|---|---|
| **Linux (Ubuntu 22.04 / 24.04 x86_64)** | Primary target *(clean-install test pending on spare VM)* | Uses `extra_hosts: host.docker.internal:host-gateway` |
| **macOS (Intel)** | Supported *(untested)* | Use Docker Desktop |
| **macOS (Apple Silicon / ARM64)** | Supported *(untested)* | Registry forces `linux/amd64` on `keycloak` and `id-generator`; enable Rosetta/QEMU in Docker Desktop |
| **Windows (via WSL2)** | Supported *(untested)* | Clone inside the WSL2 Linux filesystem (not `/mnt/c/...`) and enable Docker Desktop WSL2 integration |

---

## Prerequisites

- **RAM:** ≥ 16 GiB total (minimum 12 GiB allocated to Docker Desktop)
- **Disk:** ≥ 40 GiB free (minimum 25 GiB)
- **Tools:** `bash`, `git`, `curl`, `python3` (≥ 3.10), `node` (≥ 18 LTS), `npm`, Docker Engine + Compose v2 plugin (`docker compose --wait`)
- **Network:** Access to Docker Hub, `quay.io`, `cgr.dev`, PyPI, npm, and GitHub during first build
- **Free host ports:** `3150, 5173, 5535, 5635, 5735, 5736, 6481, 6581, 6681, 8220, 8230, 8240, 8249, 8271, 8280, 8350, 8369, 8390, 8391, 8395, 8396, 8480-8483, 9100-9101`

---

## Quick Start (Fresh Machine)

Clone all 6 repositories into one parent directory (or let `install.sh --clone-base` clone them after cloning `Staff-Portal-Hub`):

```bash
# Clone Staff-Portal-Hub first, then let refugee.sh clone & start the rest
mkdir -p ~/refugee-system && cd ~/refugee-system
git clone --branch develop <STAFF_PORTAL_HUB_URL> Staff-Portal-Hub
bash Staff-Portal-Hub/setup/refugee.sh

# Open http://localhost:5173 (must use localhost for Keycloak PKCE)
```

> **Branch note:** Pass `BRANCH=failures-and-fixes` (or `--branch failures-and-fixes` with `install.sh`/`update.sh`) before `failures-and-fixes` is merged into `develop`. After merging, omit it (defaults to `develop`). `Refugee-Registry` is owned by another maintainer and stays on `develop`.

> **Hand-copying `.env` files:** Our 5 repos' `.env.example` templates include demo defaults (`admin`). For Registry by hand: `cp setup/registry.env.demo ../Refugee-Registry/.env` (optionally generate a fresh UUID for `AWE_CALLBACK_SECRET_ID` with `python3 -c 'import uuid; print(uuid.uuid4())'`). For any repo, running `bash scripts/init-env.sh` fills remaining `CHANGE_ME` tokens/secrets automatically.

> **Single Keycloak rule:** `Refugee-Registry` owns the shared Keycloak instance on port `8280` (`refugee` realm). Do **not** run `Refugee-PBMS/docker-compose.keycloak.yml` or `Staff-Portal-Hub/Portal_hub/docker-compose.keycloak.yml` when Registry is running.

---

## Default Logins (Demo Mode)

By default, `refugee.sh` uses simple demo passwords (`admin`) on fresh installs so you can log in immediately. **Do not use demo passwords on a public server** — pass `SECURE=1` or `--secure` (`SECURE=1 bash Staff-Portal-Hub/setup/refugee.sh` or `bash Staff-Portal-Hub/setup/refugee.sh --secure`) to generate random secrets instead.

| Service | URL | Username | Password |
|---|---|---|---|
| Staff Portal Hub (Keycloak SSO) | `http://localhost:5173` | `admin` (or `staff` / `alex.carter`) | `admin` (demo user `staff`: `staff`) |
| Keycloak Admin Console | `http://localhost:8280` | `admin` | `admin` |
| PBMS Odoo | `http://localhost:8369/web/login` | `admin` (or SSO via Keycloak) | `admin` |
| Registry Staff UI | `http://localhost:3150/en` | SSO via Keycloak (`admin`) | `admin` |
| MinIO Console | `http://localhost:9101` | `refugeeadmin` | `admin` |

---

## Service URLs & Ports

| Module | URL / Port |
|---|---|
| Staff Portal Hub (UI) | `http://localhost:5173` |
| Keycloak (`refugee` realm) | `http://localhost:8280` |
| Refugee Registry UI / Staff API | `http://localhost:3150/en` / `:8271` |
| PBMS Odoo / Staff API | `http://localhost:8369/web/login` / `:8350` |
| SPAR Mapper API / Bene API | `http://localhost:8390` / `:8391` |
| G2P Bridge Partner API / Example Bank | `http://localhost:8395` / `:8396` |
| Dashboard API / Registry / PBMS / Bridge UIs | `http://127.0.0.1:8480` / `:8481` / `:8482` / `:8483` |

---

## Troubleshooting

| Symptom | Cause | Fix |
|---|---|---|
| `setup-all` refuses to generate `.env` | Postgres volume already exists without `.env` | Restore the original `.env`, or explicitly delete the old volume before re-running |
| Port `8280` already in use | Second Keycloak compose started | Stop `refugee-pbms-keycloak` / `portal-hub-keycloak` and keep only Registry Keycloak |
| `host.docker.internal` fails on Linux | Old compose file missing `extra_hosts` | Ensure all repos are on `failures-and-fixes` (`Refugee-SPAR/docker-compose.yml` adds `host-gateway`) |
| `program-sync` logs 404 on `/programs` | `Refugee-PBMS` image built from `feature/self-setup` instead of `origin/develop` / `failures-and-fixes` | Rebuild `pbms-staff-api` from `failures-and-fixes` |
| Portal Hub login fails with Web Crypto error | Opened via LAN IP instead of `localhost` | Open `http://localhost:5173` (or serve over HTTPS) |
| `npm run setup:sso` fails with 401 | `KEYCLOAK_ADMIN_PASSWORD` doesn't match Registry | Re-run `bash Staff-Portal-Hub/setup/setup-all` |
| Any unexpected error | Multiple possible causes | Run `bash Staff-Portal-Hub/setup/doctor.sh` for a full redacted diagnostic report |
