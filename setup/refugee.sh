#!/usr/bin/env bash
# refugee.sh - one command to install, update, or manage the whole refugee system.
# Usage:  bash refugee.sh [up|stop|status|logs <module>|reset|doctor] [--secure] [project-folder]
# Safe to run again. Never deletes volumes (except explicit 'reset' with RESET confirmation),
# never stashes or discards code. Demo data is seeded only for databases that did not exist before.
# Set SECURE=1 (or pass --secure) to generate random secrets instead of demo defaults.

main() {
set -Eeuo pipefail
umask 022

local here script_dir cmd="up" mod_arg="" target_dir=""
here="$PWD"
script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SECURE="${SECURE:-0}"

if [[ "${1:-}" =~ ^(up|stop|status|logs|reset|doctor)$ ]]; then
  cmd="$1"; shift
  if [[ "$cmd" == "logs" && -n "${1:-}" && ! "${1:-}" =~ ^- ]]; then
    mod_arg="$1"; shift
  fi
fi

while [[ $# -gt 0 ]]; do
  case "$1" in
    --secure) SECURE=1; shift ;;
    -h|--help)
      sed -n '2,6p' "${BASH_SOURCE[0]}"
      exit 0
      ;;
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

case "$cmd" in
  stop)   cmd_stop; return 0 ;;
  status) cmd_status; return 0 ;;
  logs)   cmd_logs "$mod_arg"; return 0 ;;
  reset)  cmd_reset; return 0 ;;
  doctor) exec bash "$ROOT/Staff-Portal-Hub/setup/doctor.sh" --root "$ROOT" ;;
esac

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

kv() { [[ -f "$1" ]] && sed -n "s/^$2=//p" "$1" | tail -n1 | tr -d "\"'\r" || true; }

proj_of() {
  local repo="$1" def="$2" p=""
  [[ -f "$ROOT/$repo/.env" ]] && p="$(kv "$ROOT/$repo/.env" COMPOSE_PROJECT_NAME)"
  [[ -z "$p" && -f "$ROOT/$repo/.env.example" ]] && p="$(kv "$ROOT/$repo/.env.example" COMPOSE_PROJECT_NAME)"
  echo "${p:-$def}"
}

resolve_ctr() {
  local proj="$1" svc="$2"
  docker ps -a --filter "label=com.docker.compose.project=${proj}" --filter "label=com.docker.compose.service=${svc}" --format '{{.Names}}' | head -n 1
}

has_volume() {
  local proj="$1" vol="$2"
  docker volume ls --filter "label=com.docker.compose.project=${proj}" --format '{{.Name}}' | grep -E "(^|_)${vol}\$" >/dev/null
}

repo_for_module() {
  case "$1" in
    registry|Refugee-Registry)     echo "Refugee-Registry" ;;
    pbms|Refugee-PBMS)             echo "Refugee-PBMS" ;;
    bridge|Refugee-G2P-Bridge)     echo "Refugee-G2P-Bridge" ;;
    spar|Refugee-SPAR)             echo "Refugee-SPAR" ;;
    dashboard|Refugee-Dashboard)   echo "Refugee-Dashboard" ;;
    portal|Staff-Portal-Hub)       echo "Staff-Portal-Hub" ;;
    *) die "Unknown module '$1'. Use: registry, pbms, bridge, spar, dashboard, portal" ;;
  esac
}

cmd_stop() {
  say "Stopping Staff Portal Hub and all Docker stacks"
  if [[ -f "$STATE/portal.pid" ]]; then
    kill -- "-$(cat "$STATE/portal.pid")" 2>/dev/null || true
    rm -f "$STATE/portal.pid"
  fi
  local r
  for r in Refugee-Dashboard Refugee-PBMS Refugee-G2P-Bridge Refugee-SPAR Refugee-Registry; do
    [[ -d "$ROOT/$r" ]] && (cd "$ROOT/$r" && docker compose down) || true
  done
}

cmd_status() {
  local r
  for r in Refugee-Registry Refugee-SPAR Refugee-G2P-Bridge Refugee-PBMS Refugee-Dashboard; do
    echo "=== $r ==="
    [[ -d "$ROOT/$r" ]] && (cd "$ROOT/$r" && docker compose ps) || echo "missing"
  done
  echo "=== Staff-Portal-Hub (:5173) ==="
  local code
  code="$(curl --noproxy '*' -s -o /dev/null -w '%{http_code}' --max-time 3 http://localhost:5173 || echo 000)"
  echo "http://localhost:5173 -> HTTP $code"
}

cmd_logs() {
  local mod="${1:-}"
  [[ -n "$mod" ]] || die "Usage: bash refugee.sh logs <registry|pbms|bridge|spar|dashboard|portal>"
  local repo
  repo="$(repo_for_module "$mod")"
  if [[ "$repo" == "Staff-Portal-Hub" ]]; then
    [[ -f "$STATE/logs/portal.log" ]] && tail -n 100 -f "$STATE/logs/portal.log" || die "No portal.log found"
  else
    (cd "$ROOT/$repo" && docker compose logs --tail 100 -f)
  fi
}

cmd_reset() {
  echo "WARNING: This will stop all containers and DELETE all Refugee database volumes under $ROOT."
  printf 'Type RESET to confirm: '
  local ans=""
  read -r ans
  [[ "$ans" == "RESET" ]] || die "Aborted (did not type RESET)."
  if [[ -f "$STATE/portal.pid" ]]; then
    kill -- "-$(cat "$STATE/portal.pid")" 2>/dev/null || true
    rm -f "$STATE/portal.pid"
  fi
  local r
  for r in Refugee-Dashboard Refugee-PBMS Refugee-G2P-Bridge Refugee-SPAR Refugee-Registry; do
    [[ -d "$ROOT/$r" ]] && (cd "$ROOT/$r" && docker compose down -v) || true
  done
  rm -f "$STATE/seed-pbms" "$STATE/seed-spar" "$STATE/seed-bridge"
  echo "Reset complete."
}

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

# A database without a volume for THIS compose project is new: remember to seed it.
note_new_databases() {
  STEP="detect new databases"
  has_volume "$(proj_of Refugee-PBMS refugee-pbms)" refugee_pbms_postgres_data       || touch "$STATE/seed-pbms"
  has_volume "$(proj_of Refugee-SPAR refugee-spar)" refugee_spar_postgres_data       || touch "$STATE/seed-spar"
  has_volume "$(proj_of Refugee-G2P-Bridge refugee-g2p-bridge)" refugee_bridge_postgres_data || touch "$STATE/seed-bridge"
}

guard_env() {
  local repo="$1" proj="$2" vol="$3" db_key="${4:-}"
  local env_file="$ROOT/$repo/.env"
  if has_volume "$proj" "$vol"; then
    [[ -f "$env_file" ]] ||
      die "$repo/.env is missing but its database already exists. Restore your old .env file."
    if [[ -n "$db_key" ]]; then
      local val
      val="$(kv "$env_file" "$db_key")"
      if [[ -z "$val" || "$val" == *CHANGE_ME* ]]; then
        die "$db_key is empty or a placeholder in $repo/.env, but database volume '$vol' (project '$proj') already exists. Put the old password back."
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

sync_keycloak_password() {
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
    if not os.path.isfile(p):
        continue
    body = open(p, encoding="utf-8").read()
    for k, val in pairs:
        if k == "KEYCLOAK_ADMIN":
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

prepare_env() {
  STEP="env files"; say "Preparing .env files"
  guard_env Refugee-Registry "$(proj_of Refugee-Registry refugee-registry)" refugee_postgres_data POSTGRES_PASSWORD
  guard_env Refugee-PBMS "$(proj_of Refugee-PBMS refugee-pbms)" refugee_pbms_postgres_data PBMS_DB_PASSWORD
  guard_env Refugee-SPAR "$(proj_of Refugee-SPAR refugee-spar)" refugee_spar_postgres_data SPAR_DB_PASSWORD
  guard_env Refugee-G2P-Bridge "$(proj_of Refugee-G2P-Bridge refugee-g2p-bridge)" refugee_bridge_postgres_data BRIDGE_DB_PASSWORD

  local r vol_exists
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
  local -A DEFPROJ_FOR=(
    [Refugee-Registry]="refugee-registry"
    [Refugee-PBMS]="refugee-pbms"
    [Refugee-SPAR]="refugee-spar"
    [Refugee-G2P-Bridge]="refugee-g2p-bridge"
  )
  for r in Refugee-Registry Refugee-SPAR Refugee-G2P-Bridge Refugee-PBMS Refugee-Dashboard Portal_hub; do
    local env_target="$ROOT/$r/.env"
    [[ "$r" == "Portal_hub" ]] && env_target="$ROOT/Staff-Portal-Hub/Portal_hub/.env"
    vol_exists=0
    if [[ -n "${VOL_FOR[$r]:-}" ]] && has_volume "$(proj_of "$r" "${DEFPROJ_FOR[$r]}")" "${VOL_FOR[$r]}"; then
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

    if k == db_key and vol_exists:
        out.append(line)
        continue

    if secure:
        if k == "SPAR_DEMO_AUTOSYNC" and is_new:
            out.append("SPAR_DEMO_AUTOSYNC=false\n")
            changed = True
            continue
        if is_placeholder or (is_new and is_secret_key(k) and v == "admin"):
            new_val = str(uuid.uuid4()) if is_uuid_key(k, v) else gen_secret()
            out.append(f"{k}={new_val}\n")
            changed = True
        else:
            out.append(line)
    else:
        if is_uuid_key(k, v):
            if is_placeholder:
                out.append(f"{k}={uuid.uuid4()}\n")
                changed = True
            elif is_new:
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
  sync_keycloak_password

  STEP="env: sync SPAR REGISTRY_RO_DSN"
  local spar_env="$ROOT/Refugee-SPAR/.env" pbms_env="$ROOT/Refugee-PBMS/.env" reg_env="$ROOT/Refugee-Registry/.env"
  if [[ -f "$spar_env" && -f "$pbms_env" ]] && [[ "$(kv "$spar_env" SPAR_DEMO_AUTOSYNC)" == "true" ]]; then
    local sr_u sr_pw sr_db reg_p dsn
    sr_u="$(kv "$pbms_env" PBMS_SR_DB_USER)"; sr_u="${sr_u:-pbms_reader}"
    sr_pw="$(kv "$pbms_env" PBMS_SR_DB_PASSWORD)"
    sr_db="$(kv "$pbms_env" PBMS_SR_DB_NAME)"; sr_db="${sr_db:-refugee_registry_db}"
    reg_p="$(kv "$reg_env" REFUGEE_POSTGRES_PORT)"; reg_p="${reg_p:-5535}"
    if [[ -n "$sr_pw" ]]; then
      dsn="postgresql://${sr_u}:${sr_pw}@host.docker.internal:${reg_p}/${sr_db}"
      python3 - "$spar_env" "$dsn" <<'PY'
import re, sys
p, dsn = sys.argv[1], sys.argv[2]
txt = open(p, encoding="utf-8").read()
txt, n = re.subn(r'^REGISTRY_RO_DSN=.*$', lambda _: f"REGISTRY_RO_DSN={dsn}", txt, flags=re.M)
if not n:
    txt += f"\nREGISTRY_RO_DSN={dsn}\n"
open(p, "w", encoding="utf-8").write(txt)
PY
    fi
  fi
}

backup() {
  STEP="backup"; say "Backing up existing databases"
  local spec repo def_proj user vol proj ctr out n
  for spec in \
    Refugee-Registry:refugee-registry:postgres:refugee_postgres_data \
    Refugee-PBMS:refugee-pbms:pbmsuser:refugee_pbms_postgres_data \
    Refugee-SPAR:refugee-spar:sparuser:refugee_spar_postgres_data \
    Refugee-G2P-Bridge:refugee-g2p-bridge:bridgeuser:refugee_bridge_postgres_data; do
    IFS=: read -r repo def_proj user vol <<< "$spec"
    proj="$(proj_of "$repo" "$def_proj")"
    has_volume "$proj" "$vol" || continue
    ctr="$(resolve_ctr "$proj" postgres)"
    STEP="backup: $repo"
    if [[ -z "$ctr" ]]; then
      echo "[WARN] No postgres container found for project '$proj'; its data volume is kept but not backed up."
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

grants() {
  STEP="grants"; say "Applying cross-repo read-only grants"
  local reg_proj pbms_proj spar_proj bridge_proj
  reg_proj="$(proj_of Refugee-Registry refugee-registry)"
  pbms_proj="$(proj_of Refugee-PBMS refugee-pbms)"
  spar_proj="$(proj_of Refugee-SPAR refugee-spar)"
  bridge_proj="$(proj_of Refugee-G2P-Bridge refugee-g2p-bridge)"

  REGISTRY_COMPOSE_PROJECT="$reg_proj" PBMS_COMPOSE_PROJECT="$pbms_proj" \
    run_in Refugee-PBMS grant-registry-readonly.sh "$reg_proj"

  local reg_pg pbms_pg spar_pg bridge_pg
  reg_pg="$(resolve_ctr "$reg_proj" postgres)"
  pbms_pg="$(resolve_ctr "$pbms_proj" postgres)"
  spar_pg="$(resolve_ctr "$spar_proj" postgres)"
  bridge_pg="$(resolve_ctr "$bridge_proj" postgres)"

  # bridge_ro on PBMS & Registry
  local br_pw
  br_pw="$(kv "$ROOT/Refugee-G2P-Bridge/.env" BRIDGE_RO_PASSWORD)"
  if [[ -n "$pbms_pg" && -n "$reg_pg" && -n "$br_pw" && "$br_pw" != "__CHANGE_ME__" ]]; then
    docker exec -i "$pbms_pg" sh -c 'psql -v ON_ERROR_STOP=1 -U "${POSTGRES_USER:-postgres}" -d pbmsdb -v pw="$1"' _ "$br_pw" <<'SQL' >/dev/null
SELECT format('CREATE ROLE bridge_ro WITH LOGIN PASSWORD %L NOSUPERUSER NOCREATEDB NOCREATEROLE', :'pw')
WHERE NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'bridge_ro') \gexec
ALTER ROLE bridge_ro WITH LOGIN PASSWORD :'pw' NOSUPERUSER NOCREATEDB NOCREATEROLE;
GRANT CONNECT ON DATABASE pbmsdb TO bridge_ro;
GRANT USAGE ON SCHEMA public TO bridge_ro;
GRANT SELECT ON TABLE
  g2p_administrative_area_large, g2p_administrative_area_small, g2p_warehouse,
  g2p_warehouse_program_benefit_codes, g2p_administrative_area_large_g2p_warehouse_rel,
  g2p_agency, g2p_agency_program_benefit_codes, g2p_administrative_area_small_g2p_agency_rel
TO bridge_ro;
SQL
    docker exec -i "$reg_pg" sh -c 'psql -v ON_ERROR_STOP=1 -U "${POSTGRES_USER:-postgres}" -d refugee_registry_db -v pw="$1"' _ "$br_pw" <<'SQL' >/dev/null
SELECT format('CREATE ROLE bridge_ro WITH LOGIN PASSWORD %L NOSUPERUSER NOCREATEDB NOCREATEROLE', :'pw')
WHERE NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'bridge_ro') \gexec
ALTER ROLE bridge_ro WITH LOGIN PASSWORD :'pw' NOSUPERUSER NOCREATEDB NOCREATEROLE;
GRANT CONNECT ON DATABASE refugee_registry_db TO bridge_ro;
GRANT USAGE ON SCHEMA public TO bridge_ro;
REVOKE SELECT ON TABLE public.g2p_register_refugees FROM bridge_ro;
GRANT SELECT (internal_record_id, current_region, current_settlement) ON public.g2p_register_refugees TO bridge_ro;
SQL
  fi

  # dashboard_ro across all 4 Postgres instances
  local dash_user dash_pw
  dash_user="$(kv "$ROOT/Refugee-Dashboard/.env" DASHBOARD_RO_USER)"; dash_user="${dash_user:-dashboard_ro}"
  dash_pw="$(kv "$ROOT/Refugee-Dashboard/.env" DASHBOARD_RO_PASSWORD)"
  if [[ -n "$reg_pg" && -n "$pbms_pg" && -n "$spar_pg" && -n "$bridge_pg" && -n "$dash_pw" ]]; then
    grant_dash() {
      local ctr="$1" db="$2" tables="$3"
      docker exec -i -e RO_USER="$dash_user" -e RO_PASS="$dash_pw" -e TARGET_DB="$db" "$ctr" \
        sh -c 'psql -v ON_ERROR_STOP=1 -U "${POSTGRES_USER:-postgres}" -d "$TARGET_DB"' <<SQL >/dev/null
\set ro_user \`printenv RO_USER\`
\set ro_pass \`printenv RO_PASS\`
SELECT format('CREATE ROLE %I WITH LOGIN PASSWORD %L NOSUPERUSER NOCREATEDB NOCREATEROLE', :'ro_user', :'ro_pass')
WHERE NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = :'ro_user') \gexec
SELECT format('ALTER ROLE %I WITH LOGIN PASSWORD %L NOSUPERUSER NOCREATEDB NOCREATEROLE', :'ro_user', :'ro_pass') \gexec
SELECT format('GRANT CONNECT ON DATABASE %I TO %I', :'TARGET_DB', :'ro_user') \gexec
SELECT format('GRANT USAGE ON SCHEMA public TO %I', :'ro_user') \gexec
SELECT format('GRANT SELECT ON TABLE ${tables} TO %I', :'ro_user') \gexec
SQL
    }
    grant_dash "$reg_pg" "refugee_registry_db" "g2p_register_refugees, g2p_register_specific_needs, ref_settlement_location"
    grant_dash "$pbms_pg" "pbmsdb" "g2p_program_definition, g2p_enrollment_cycle, g2p_disbursement_cycle, g2p_beneficiary_list"
    grant_dash "$pbms_pg" "bgtaskdb" "disbursement_envelope, disbursement_batch, beneficiary_list_details"
    grant_dash "$spar_pg" "spardb" "id_fa_mappings"
    grant_dash "$bridge_pg" "g2pbridgedb" "disbursement_envelopes, envelope_batch_status_for_cash, disbursements, disbursement_batch_control, disbursement_resolution_financial_address, disbursement_recons, disbursement_error_recons, delivery_confirmations_summary, disbursement_batch_control_geo, envelope_control"
    grant_dash "$bridge_pg" "examplebankdb" "accounting_logs"
    docker exec -i -e RO_USER="$dash_user" -e TARGET_DB="g2pbridgedb" "$bridge_pg" \
      sh -c 'psql -v ON_ERROR_STOP=1 -U "${POSTGRES_USER:-postgres}" -d "$TARGET_DB"' <<'SQL' >/dev/null
\set ro_user `printenv RO_USER`
SELECT format('GRANT SELECT (id, disbursement_id, disbursement_cycle_id, disbursement_envelope_id, disbursement_batch_control_id, disbursement_batch_control_geo_id, beneficiary_id, administrative_zone_id_large, administrative_zone_mnemonic_large, administrative_zone_id_small, administrative_zone_mnemonic_small, warehouse_id, warehouse_mnemonic, agency_id, agency_mnemonic, beneficiary_notification_status, beneficiary_notification_attempts, created_at, updated_at) ON TABLE disbursement_resolution_geo_address TO %I', :'ro_user') \gexec
SELECT format('GRANT SELECT (id, notification_type, sent_at, processed_at, error_message, created_at) ON TABLE notification_logs TO %I', :'ro_user') \gexec
SQL
  fi

  run_in Refugee-Registry grant-location-readonly.sh
}

post_setup() {
  rm -f "$STATE/seed-bridge" "$STATE/seed-spar"
  if [[ -f "$STATE/seed-pbms" ]]; then
    run_in Refugee-PBMS seed-programs.sh; rm -f "$STATE/seed-pbms"
  fi

  grants

  STEP="keycloak: pbms"; say "Syncing PBMS Keycloak client & roles"
  (cd "$ROOT/Refugee-PBMS" && python3 scripts/setup-keycloak.py)
  sync_keycloak_password
}

portal() {
  STEP="portal"; say "Setting up the portal"
  cd "$ROOT/Staff-Portal-Hub/Portal_hub"
  if [[ -f "$STATE/portal.pid" ]]; then
    kill -- "-$(cat "$STATE/portal.pid")" 2>/dev/null || true
    rm -f "$STATE/portal.pid"; sleep 2
  fi
  npm ci --no-audit --no-fund
  node scripts/setup-keycloak.mjs
  sync_keycloak_password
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
