#!/usr/bin/env bash
# refugee.sh - one command to install OR update the whole refugee system.
# Usage:  bash refugee.sh [--secure] [project-folder]
# Safe to run again. Never deletes volumes, never stashes or discards code.
# Demo data is seeded only for databases that did not exist before.
# Set SECURE=1 (or pass --secure) to generate random secrets instead of demo defaults.

main() {
set -Eeuo pipefail
umask 022

local here script_dir target_dir=""
here="$PWD"
script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SECURE="${SECURE:-0}"
while [[ $# -gt 0 ]]; do
  case "$1" in
    --secure) SECURE=1; shift ;;
    -*) die "Unknown option: $1" ;;
    *) target_dir="$1"; shift ;;
  esac
done

if [[ -n "$target_dir" ]]; then mkdir -p "$target_dir"; ROOT="$(cd "$target_dir" && pwd)"
elif [[ "$script_dir" == */Staff-Portal-Hub/setup ]]; then ROOT="$(cd "$script_dir/../.." && pwd)"
else ROOT="$here"; fi

BRANCH="${BRANCH:-develop}"                  # branch for our five repos
REG_BRANCH="${REG_BRANCH:-develop}"          # Registry has its own owner
REPO_BASE="${REPO_BASE:-https://github.com/REFUGEE-SYSTEM}"
STATE="$ROOT/.refugee"; mkdir -p "$STATE/logs" "$STATE/backups"
STAMP="$(date +%Y%m%d-%H%M%S)"; LOG="$STATE/logs/$STAMP.log"
STEP="start"
exec > >(tee -a "$LOG") 2>&1
trap 'on_error' ERR

say "Project folder: $ROOT"
if [[ "$SECURE" == "1" ]]; then
  echo "Using SECURE mode (random generated passwords)."
else
  echo "Using DEMO passwords (admin/admin). Do not use on a public server. Run with SECURE=1 for random."
fi
check_tools
get_code
note_new_databases
prepare_env
backup
start_modules
post_setup
portal
verify
say "DONE. Portal: http://localhost:5173   Log: $LOG"
echo "Still check by hand: create a test program and run one cycle in PBMS."
}

say()  { printf '\n==== %s\n' "$*"; }
die()  { printf '\n[STOPPED] %s\n' "$*" >&2; exit 1; }

on_error() {
  local rc=$?
  trap - ERR
  [[ "$BASH_SUBSHELL" -eq 0 ]] || exit "$rc"   # report once, from the top level
  printf '\n[FAILED] step: %s (exit %s)\n' "$STEP" "$rc"
  local doc="$ROOT/Staff-Portal-Hub/setup/doctor.sh"
  if [[ -f "$doc" ]]; then
    bash "$doc" --root "$ROOT" --report "$STATE/logs/$STAMP-doctor.txt" || true
  fi
  echo "Send these files (check them for passwords first): $STATE/logs/$STAMP*"
  exit "$rc"
}

kv() { [[ -f "$1" ]] && sed -n "s/^$2=//p" "$1" | tail -n1 | tr -d "\"'\r" || true; }

has_volume() { docker volume ls --format '{{.Name}}' | grep -E "(^|_)$1\$" >/dev/null; }

check_tools() {
  STEP="check tools"; say "Checking tools"
  local t missing=""
  for t in git docker python3 node npm curl; do command -v "$t" >/dev/null || missing="$missing $t"; done
  [[ -z "$missing" ]] || die "Install these first:$missing"
  docker info >/dev/null 2>&1 || die "Docker is not running, or your user cannot use it (sudo usermod -aG docker \$USER, then log in again)."
  docker compose version >/dev/null 2>&1 || die "Docker Compose v2 is missing."
  [[ "$(node -p 'process.versions.node.split(".")[0]')" -ge 18 ]] || die "Node 18 or newer is required."
  local free; free="$(df -Pk "$ROOT" | awk 'NR==2{print int($4/1048576)}')"
  [[ "$free" -ge 5 ]] || die "Only ${free} GB free disk. Free some space first."
  [[ "$free" -ge 25 ]] || echo "[WARN] Only ${free} GB free disk; a first build may run out."
}

get_code() {
  STEP="get code"; say "Getting the latest code"
  [[ ! -d "$ROOT/REFUGEE_PBMS" || -d "$ROOT/Refugee-PBMS" ]] || die "Rename folder REFUGEE_PBMS to Refugee-PBMS, then run again."
  local repo dir want cur cur_origin
  for repo in Refugee-Registry Refugee-SPAR Refugee-G2P-Bridge Refugee-PBMS Refugee-Dashboard Staff-Portal-Hub; do
    dir="$ROOT/$repo"
    want="$BRANCH"; [[ "$repo" == Refugee-Registry ]] && want="$REG_BRANCH"
    STEP="get code: $repo"
    if [[ ! -e "$dir/.git" ]]; then
      git clone --branch "$want" "$REPO_BASE/$repo" "$dir"
      continue
    fi
    [[ -z "$(git -C "$dir" status --porcelain --untracked-files=no)" ]] ||
      die "$repo has edited files. Commit or stash them yourself, then run again."
    if [[ "$repo" == Refugee-PBMS ]]; then
      cur_origin="$(git -C "$dir" remote get-url origin 2>/dev/null || true)"
      if [[ "$cur_origin" =~ /REFUGEE_PBMS(\.git)?$ ]]; then
        echo "[INFO] Refugee-PBMS: updating origin remote from renamed REFUGEE_PBMS to Refugee-PBMS"
        git -C "$dir" remote set-url origin "$REPO_BASE/Refugee-PBMS"
      fi
    fi
    git -C "$dir" fetch origin "$want"
    cur="$(git -C "$dir" branch --show-current)"
    if [[ "$cur" != "$want" ]]; then
      echo "[INFO] $repo: switching from '${cur:-detached}' to '$want' (your commits are kept)"
      git -C "$dir" switch "$want"
    fi
    git -C "$dir" merge --ff-only FETCH_HEAD
  done
}

# A database without a volume is new: remember to seed it, even if this run fails.
note_new_databases() {
  STEP="detect new databases"
  has_volume refugee_pbms_postgres_data   || touch "$STATE/seed-pbms"
  has_volume refugee_spar_postgres_data   || touch "$STATE/seed-spar"
  has_volume refugee_bridge_postgres_data || touch "$STATE/seed-bridge"
}

guard_env() {
  local repo="$1" vol="$2" db_key="${3:-}"
  local env_file="$ROOT/$repo/.env"
  if has_volume "$vol"; then
    [[ -f "$env_file" ]] ||
      die "$repo/.env is missing but its database already exists. Restore your old .env file."
    if [[ -n "$db_key" ]]; then
      local val
      val="$(kv "$env_file" "$db_key")"
      if [[ -z "$val" || "$val" == *CHANGE_ME* ]]; then
        die "$db_key is empty or a placeholder in $repo/.env, but database volume '$vol' already exists. Put the old password back."
      fi
    fi
  fi
}

add_new_keys() {
  [[ -f "$1/.env" && -f "$1/.env.example" ]] || return 0
  python3 - "$1/.env.example" "$1/.env" <<'PY'
import re, sys
key = re.compile(r'^([A-Za-z_]\w*)=(.*)$')
have = {m.group(1) for l in open(sys.argv[2], encoding="utf-8") if (m := key.match(l.rstrip("\r\n")))}
add = []
for line in open(sys.argv[1], encoding="utf-8"):
    m = key.match(line.rstrip("\r\n"))
    if not m or m.group(1) in have:
        continue
    if "CHANGE_ME" in m.group(2):
        print(f"[WARN] new secret {m.group(1)} is not set in {sys.argv[2]}")
    else:
        add.append(line.rstrip("\r\n") + "\n")
if add:
    with open(sys.argv[2], "a", encoding="utf-8") as f:
        f.write("\n" + "".join(add))
    print(f"added {len(add)} new setting(s) to {sys.argv[2]}")
PY
}

prepare_env() {
  STEP="env files"; say "Preparing .env files"
  guard_env Refugee-Registry refugee_postgres_data POSTGRES_PASSWORD
  guard_env Refugee-PBMS refugee_pbms_postgres_data PBMS_DB_PASSWORD
  guard_env Refugee-SPAR refugee_spar_postgres_data SPAR_DB_PASSWORD
  guard_env Refugee-G2P-Bridge refugee_bridge_postgres_data BRIDGE_DB_PASSWORD

  local r is_new vol_exists
  local -A WAS_NEW=()
  for r in Refugee-Registry Refugee-SPAR Refugee-G2P-Bridge Refugee-PBMS Refugee-Dashboard; do
    STEP="env: $r"
    [[ -f "$ROOT/$r/.env" ]] && WAS_NEW[$r]=0 || WAS_NEW[$r]=1
    (cd "$ROOT/$r" && bash scripts/init-env.sh)
    add_new_keys "$ROOT/$r"
  done
  local p="$ROOT/Staff-Portal-Hub/Portal_hub"
  [[ -f "$p/.env" ]] && WAS_NEW[Portal_hub]=0 || { WAS_NEW[Portal_hub]=1; cp "$p/.env.example" "$p/.env"; }
  add_new_keys "$p"

  STEP="env: apply defaults"
  local -A VOL_FOR=(
    [Refugee-Registry]="refugee_postgres_data"
    [Refugee-PBMS]="refugee_pbms_postgres_data"
    [Refugee-SPAR]="refugee_spar_postgres_data"
    [Refugee-G2P-Bridge]="refugee_bridge_postgres_data"
  )
  local -A DBKEY_FOR=(
    [Refugee-Registry]="POSTGRES_PASSWORD"
    [Refugee-PBMS]="PBMS_DB_PASSWORD"
    [Refugee-SPAR]="SPAR_DB_PASSWORD"
    [Refugee-G2P-Bridge]="BRIDGE_DB_PASSWORD"
  )
  for r in Refugee-Registry Refugee-SPAR Refugee-G2P-Bridge Refugee-PBMS Refugee-Dashboard Portal_hub; do
    local env_target="$ROOT/$r/.env"
    [[ "$r" == "Portal_hub" ]] && env_target="$ROOT/Staff-Portal-Hub/Portal_hub/.env"
    vol_exists=0
    if [[ -n "${VOL_FOR[$r]:-}" ]] && has_volume "${VOL_FOR[$r]}"; then
      vol_exists=1
    fi
    python3 - "$env_target" "${WAS_NEW[$r]}" "$SECURE" "$vol_exists" "${DBKEY_FOR[$r]:-}" <<'PY'
import re, secrets, sys, uuid

env_path, is_new, secure, vol_exists, db_key = (
    sys.argv[1], sys.argv[2] == "1", sys.argv[3] == "1", sys.argv[4] == "1", sys.argv[5]
)
lines = open(env_path, encoding="utf-8").read().splitlines(keepends=True)
kv_re = re.compile(r'^([A-Za-z_]\w*)=(.*)$')

def is_secret_key(k):
    return any(s in k for s in ("PASSWORD", "SECRET", "TOKEN"))

def is_uuid_key(k, v):
    return k.endswith("_UUID") or k == "AWE_CALLBACK_SECRET_ID" or "CHANGE_ME_UUID" in v

def gen_secret():
    return secrets.token_urlsafe(24).replace("-", "A").replace("_", "B")

out = []
changed = False
for line in lines:
    raw = line.rstrip("\r\n")
    m = kv_re.match(raw)
    if not m:
        out.append(line)
        continue
    k, v = m.group(1), m.group(2).strip()
    is_placeholder = (v == "" and is_secret_key(k)) or ("CHANGE_ME" in v)

    # Never alter an existing DB password when its volume already exists
    if k == db_key and vol_exists:
        out.append(line)
        continue

    if secure:
        # In SECURE=1 mode, fill missing/placeholder values AND replace demo "admin" on NEW .env
        if is_placeholder or (is_new and is_secret_key(k) and v == "admin"):
            new_val = str(uuid.uuid4()) if is_uuid_key(k, v) else gen_secret()
            out.append(f"{k}={new_val}\n")
            changed = True
        else:
            out.append(line)
    else:
        # Demo mode: fill on NEW .env (for secret/password keys) OR if empty/CHANGE_ME
        if is_uuid_key(k, v):
            if is_placeholder:
                out.append(f"{k}={uuid.uuid4()}\n")
                changed = True
            elif is_new:
                # Keep valid UUID generated by init-env.sh
                try:
                    uuid.UUID(v)
                    out.append(line)
                except ValueError:
                    out.append(f"{k}={uuid.uuid4()}\n")
                    changed = True
            else:
                out.append(line)
        elif is_secret_key(k) and (is_new or is_placeholder):
            if v != "admin":
                out.append(f"{k}=admin\n")
                changed = True
            else:
                out.append(line)
        else:
            out.append(line)

if changed:
    with open(env_path, "w", encoding="utf-8") as f:
        f.writelines(out)
PY
  done

  STEP="env: shared Keycloak password"
  python3 - "$ROOT" <<'PY'
import os, re, sys
root = sys.argv[1]
text = open(os.path.join(root, "Refugee-Registry/.env"), encoding="utf-8").read()
m = re.search(r'^REFUGEE_KEYCLOAK_ADMIN_PASSWORD=(.*)$', text, re.M)
pw = m.group(1).strip() if m else ""
if not pw or "CHANGE_ME" in pw:
    raise SystemExit("REFUGEE_KEYCLOAK_ADMIN_PASSWORD is not set in Refugee-Registry/.env")
for path, pairs in [
    ("Refugee-PBMS/.env", [("PBMS_KEYCLOAK_ADMIN_PASSWORD", pw)]),
    ("Staff-Portal-Hub/Portal_hub/.env", [("KEYCLOAK_ADMIN", "admin"), ("KEYCLOAK_ADMIN_PASSWORD", pw)]),
]:
    p = os.path.join(root, path)
    body = open(p, encoding="utf-8").read()
    for k, val in pairs:
        if k == "KEYCLOAK_ADMIN":
            # Only uncomment/set if commented or placeholder; preserve custom non-empty user
            body, n = re.subn(rf'^#\s*{k}=.*$', f"{k}={val}", body, flags=re.M)
            if not n and not re.search(rf'^{k}=.+$', body, flags=re.M):
                body += f"\n{k}={val}\n"
        else:
            body, n = re.subn(rf'^#? ?{k}=.*$', lambda _: f"{k}={val}", body, flags=re.M)
            if not n:
                body += f"\n{k}={val}\n"
    open(p, "w", encoding="utf-8").write(body)
PY
}

backup() {
  STEP="backup"; say "Backing up existing databases"
  local spec proj user vol ctr out n
  for spec in registry:postgres:refugee_postgres_data pbms:pbmsuser:refugee_pbms_postgres_data \
              spar:sparuser:refugee_spar_postgres_data g2p-bridge:bridgeuser:refugee_bridge_postgres_data; do
    IFS=: read -r proj user vol <<< "$spec"
    has_volume "$vol" || continue
    ctr="refugee-$proj-postgres-1"
    STEP="backup: $ctr"
    if ! docker inspect "$ctr" >/dev/null 2>&1; then
      echo "[WARN] $ctr does not exist; its data volume is kept but not backed up."
      continue
    fi
    docker start "$ctr" >/dev/null
    for n in $(seq 1 30); do
      docker exec "$ctr" pg_isready -U "$user" >/dev/null 2>&1 && break
      sleep 2
    done
    out="$STATE/backups/$STAMP-$proj.sql.gz"
    (umask 077; docker exec "$ctr" pg_dumpall -U "$user" | gzip > "$out")
    echo "saved $out"
  done
}

start_modules() {
  local r
  for r in Refugee-Registry Refugee-SPAR Refugee-G2P-Bridge Refugee-PBMS Refugee-Dashboard; do
    STEP="build and start: $r"; say "Building and starting $r"
    (cd "$ROOT/$r" && bash scripts/up.sh)
  done
}

run_in() { STEP="$1: $2"; say "$STEP"; (cd "$ROOT/$1" && bash "scripts/$2" "${@:3}"); }

post_setup() {
  run_in Refugee-G2P-Bridge create-delivery-confirmations-table.sh
  run_in Refugee-G2P-Bridge create-delivery-confirmations-summary-view.sh

  local reg="$ROOT/Refugee-Registry/.env" pb="$ROOT/Refugee-PBMS/.env" proj
  proj="$(kv "$reg" COMPOSE_PROJECT_NAME)"
  run_in Refugee-PBMS grant-registry-readonly.sh "${proj:-refugee-registry}"

  if [[ -f "$STATE/seed-bridge" ]]; then
    run_in Refugee-G2P-Bridge seed-demo.sh; rm "$STATE/seed-bridge"
  fi
  if [[ -f "$STATE/seed-spar" ]]; then
    local u pw db port
    u="$(kv "$pb" PBMS_SR_DB_USER)"; pw="$(kv "$pb" PBMS_SR_DB_PASSWORD)"
    db="$(kv "$pb" PBMS_SR_DB_NAME)"; port="$(kv "$reg" REFUGEE_POSTGRES_PORT)"
    REGISTRY_RO_DSN="postgresql://${u:-pbms_reader}:${pw}@host.docker.internal:${port:-5535}/${db:-refugee_registry_db}" \
      run_in Refugee-SPAR seed-demo.sh
    rm "$STATE/seed-spar"
  fi
  if [[ -f "$STATE/seed-pbms" ]]; then
    run_in Refugee-PBMS seed-programs.sh; rm "$STATE/seed-pbms"
  fi

  run_in Refugee-G2P-Bridge grant-bridge-readonly.sh
  local g
  for g in dashboard-readonly beneficiaries-readonly bridge-readonly dashboard-deliveries dashboard-inkind; do
    run_in Refugee-Dashboard "grant-$g.sh"
  done
  run_in Refugee-Registry grant-location-readonly.sh
}

portal() {
  STEP="portal"; say "Setting up the portal"
  cd "$ROOT/Staff-Portal-Hub/Portal_hub"
  # Stop our own earlier dev server so it picks up the new code.
  if [[ -f "$STATE/portal.pid" ]]; then
    kill -- "-$(cat "$STATE/portal.pid")" 2>/dev/null || true
    rm "$STATE/portal.pid"; sleep 2
  fi
  npm ci --no-audit --no-fund
  node scripts/setup-keycloak.mjs
  if curl --noproxy '*' -s -o /dev/null --max-time 3 http://localhost:5173; then
    echo "[INFO] Something already serves port 5173; leaving it running."
  else
    set -m
    nohup npm run dev > "$STATE/logs/portal.log" 2>&1 &
    echo $! > "$STATE/portal.pid"
    set +m
  fi
  cd "$ROOT"
}

verify() {
  STEP="verify"; say "Checking every service"
  local url code i bad=0
  for url in http://localhost:8280/realms/refugee/.well-known/openid-configuration \
      http://localhost:3150/en http://localhost:8271/ping http://localhost:8369/web/login \
      http://localhost:8350/programs http://localhost:8390/ping http://localhost:8391/ping \
      http://localhost:8395/ping http://localhost:8396/ping http://127.0.0.1:8480/ping \
      http://127.0.0.1:8481/ http://127.0.0.1:8482/ http://127.0.0.1:8483/ http://localhost:5173; do
    for i in $(seq 1 "${WAIT_TRIES:-30}"); do
      code="$(curl --noproxy '*' -s -o /dev/null -w '%{http_code}' --max-time 5 "$url" || true)"
      [[ "$code" =~ ^(2|3|401|403) ]] && break
      sleep 2
    done
    if [[ "$code" =~ ^(2|3|401|403) ]]; then echo "[OK]   $url"; else echo "[FAIL] $url ($code)"; bad=1; fi
  done
  [[ "$bad" -eq 0 ]]
}

main "$@"; exit
