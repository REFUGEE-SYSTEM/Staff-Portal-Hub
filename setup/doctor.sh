#!/usr/bin/env bash
set -euo pipefail

# doctor.sh — Read-only diagnostic tool for the 6-repo Refugee System.
# Keeps checking after every failure.
# Resolves containers dynamically via Docker Compose labels (no hardcoded names).
# Includes all checks from Refugee-PBMS/scripts/diagnose-environment.sh and
# verifies every cross-module connection.
# Writes one redacted report file (secrets and personal data scrubbed).
#
# Usage: bash doctor.sh [--root <parent-dir>] [--report <path>]

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "$SCRIPT_DIR/../.." && pwd)"
STAMP="$(date -u +%Y%m%dT%H%M%SZ)"
REPORT_FILE=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    --root) ROOT_DIR="$2"; shift 2 ;;
    --report) REPORT_FILE="$2"; shift 2 ;;
    -h|--help)
      sed -n '3,11p' "$0"
      exit 0
      ;;
    *) echo "Unknown option: $1" >&2; exit 2 ;;
  esac
done

REPORT_FILE="${REPORT_FILE:-$SCRIPT_DIR/doctor-report-${STAMP}.txt}"
RAW_TMP="$(mktemp)"
trap 'rm -f "$RAW_TMP"' EXIT

FAIL=0
WARN=0

log() { printf '%s\n' "$*" | tee -a "$RAW_TMP"; }
ok()  { log "[PASS] | $1 | $2"; }
wrn() { log "[WARN] | $1 | $2 | Cause: $3 | Fix: $4"; WARN=$((WARN + 1)); }
bad() { log "[FAIL] | $1 | $2 | Cause: $3 | Fix: $4"; FAIL=$((FAIL + 1)); }

kv() {
  local f="$1" k="$2" def="${3:-}"
  if [[ -f "$f" ]]; then
    local v
    v="$(sed -n "s/^${k}=//p" "$f" | tail -n1 | tr -d "\"'\r")"
    [[ -n "$v" ]] && echo "$v" || echo "$def"
  else
    echo "$def"
  fi
}

resolve_ctr() {
  local proj="$1" svc="$2"
  docker ps -a --filter "label=com.docker.compose.project=${proj}" --filter "label=com.docker.compose.service=${svc}" --format '{{.Names}}' | head -n 1
}

REG_PROJ="$(kv "$ROOT_DIR/Refugee-Registry/.env" COMPOSE_PROJECT_NAME refugee-registry)"
PBMS_PROJ="$(kv "$ROOT_DIR/Refugee-PBMS/.env" COMPOSE_PROJECT_NAME refugee-pbms)"
SPAR_PROJ="$(kv "$ROOT_DIR/Refugee-SPAR/.env" COMPOSE_PROJECT_NAME refugee-spar)"
BRIDGE_PROJ="$(kv "$ROOT_DIR/Refugee-G2P-Bridge/.env" COMPOSE_PROJECT_NAME refugee-g2p-bridge)"
DASH_PROJ="$(kv "$ROOT_DIR/Refugee-Dashboard/.env" COMPOSE_PROJECT_NAME refugee-dashboard)"

log "=== Refugee System Doctor Report (UTC ${STAMP}) ==="
log "Root: ${ROOT_DIR}"
log "Host: $(uname -a)"
log ""

# 1. Prerequisites (read-only)
log "--- 1. Prerequisites ---"
if command -v docker >/dev/null 2>&1 && docker info >/dev/null 2>&1; then
  ok "docker" "Docker daemon reachable ($(docker compose version --short 2>/dev/null || echo compose))"
else
  bad "docker" "Docker daemon unreachable" "Docker not running or permission denied" "Start Docker and ensure user is in docker group"
fi
DISK_GIB="$(df -Pk "$ROOT_DIR" | awk 'NR==2{print int($4/1048576)}')"
if [[ "$DISK_GIB" -ge 25 ]]; then
  ok "disk" "${DISK_GIB} GiB free at ${ROOT_DIR}"
else
  wrn "disk" "Only ${DISK_GIB} GiB free at ${ROOT_DIR}" "Low free disk (<25 GiB)" "Free disk space before image rebuilds"
fi

# 2. Branches & commits
log ""
log "--- 2. Git Branches & Commits ---"
for repo in Refugee-Registry Refugee-PBMS Refugee-G2P-Bridge Refugee-SPAR Refugee-Dashboard Staff-Portal-Hub; do
  rdir="$ROOT_DIR/$repo"
  if [[ -d "$rdir/.git" || -f "$rdir/.git" ]]; then
    br="$(git -C "$rdir" branch --show-current 2>/dev/null || echo detached)"
    sha="$(git -C "$rdir" rev-parse --short HEAD 2>/dev/null || echo unknown)"
    dirty="$(git -C "$rdir" status --porcelain --untracked-files=no 2>/dev/null | wc -l | tr -d ' ')"
    if [[ "$dirty" -gt 0 ]]; then
      wrn "$repo" "branch=${br} sha=${sha} modified=${dirty}" "Uncommitted tracked changes present" "Check: git -C $rdir status"
    else
      ok "$repo" "branch=${br} sha=${sha} clean"
    fi
  else
    bad "$repo" "Not a git checkout at $rdir" "Repo missing or moved" "Clone $repo into $ROOT_DIR"
  fi
done

# 3. .env key parity (NEVER log values)
log ""
log "--- 3. Env Key Parity (keys only, no values) ---"
check_env_keys() {
  local mod="$1" ex="$2" ac="$3"
  if [[ ! -f "$ac" ]]; then
    bad "$mod" "Missing .env ($ac)" "refugee.sh / init-env.sh not run" "Run: bash $SCRIPT_DIR/refugee.sh"
    return
  fi
  if [[ ! -f "$ex" ]]; then
    wrn "$mod" "Missing .env.example ($ex)" "Template missing" "Check repo checkout"
    return
  fi
  local missing
  missing="$(comm -23 <(grep -oE '^[A-Za-z_][A-Za-z0-9_]*=' "$ex" | tr -d '=' | sort -u) <(grep -oE '^[A-Za-z_][A-Za-z0-9_]*=' "$ac" | tr -d '=' | sort -u) | tr '\n' ' ')"
  if [[ -n "${missing// /}" ]]; then
    wrn "$mod" ".env missing keys from .env.example: ${missing}" "Older .env created before new keys were added" "Run: bash $SCRIPT_DIR/refugee.sh"
  else
    ok "$mod" ".env contains all keys from .env.example"
  fi
}
check_env_keys "Refugee-Registry" "$ROOT_DIR/Refugee-Registry/.env.example" "$ROOT_DIR/Refugee-Registry/.env"
check_env_keys "Refugee-PBMS" "$ROOT_DIR/Refugee-PBMS/.env.example" "$ROOT_DIR/Refugee-PBMS/.env"
check_env_keys "Refugee-G2P-Bridge" "$ROOT_DIR/Refugee-G2P-Bridge/.env.example" "$ROOT_DIR/Refugee-G2P-Bridge/.env"
check_env_keys "Refugee-SPAR" "$ROOT_DIR/Refugee-SPAR/.env.example" "$ROOT_DIR/Refugee-SPAR/.env"
check_env_keys "Refugee-Dashboard" "$ROOT_DIR/Refugee-Dashboard/.env.example" "$ROOT_DIR/Refugee-Dashboard/.env"
check_env_keys "Staff-Portal-Hub" "$ROOT_DIR/Staff-Portal-Hub/Portal_hub/.env.example" "$ROOT_DIR/Staff-Portal-Hub/Portal_hub/.env"

if [[ -f "$ROOT_DIR/Refugee-G2P-Bridge/.env" ]]; then
  tok="$(kv "$ROOT_DIR/Refugee-G2P-Bridge/.env" BRIDGE_AGENCY_DEMO_TOKEN)"
  if [[ -n "$tok" && "$tok" != "__CHANGE_ME__" ]]; then
    ok "Bridge" "BRIDGE_AGENCY_DEMO_TOKEN configured"
  else
    bad "Bridge" "BRIDGE_AGENCY_DEMO_TOKEN missing or placeholder" "init-env.sh not run" "Run: bash $SCRIPT_DIR/refugee.sh"
  fi
fi

# 4. Containers & health (resolved via Compose labels)
log ""
log "--- 4. Containers & Health ---"
EXPECTED_SVCS=(
  "$REG_PROJ:postgres"
  "$REG_PROJ:keycloak"
  "$REG_PROJ:staff-api"
  "$REG_PROJ:staff-ui"
  "$REG_PROJ:program-sync"
  "$PBMS_PROJ:postgres"
  "$PBMS_PROJ:redis"
  "$PBMS_PROJ:pbms-odoo"
  "$PBMS_PROJ:pbms-staff-api"
  "$SPAR_PROJ:postgres"
  "$SPAR_PROJ:spar-mapper-api"
  "$SPAR_PROJ:spar-bene-api"
  "$BRIDGE_PROJ:postgres"
  "$BRIDGE_PROJ:redis"
  "$BRIDGE_PROJ:bridge-partner-api"
  "$BRIDGE_PROJ:example-bank-api"
  "$DASH_PROJ:dashboard-api"
  "$DASH_PROJ:dashboard-registry-ui"
  "$DASH_PROJ:dashboard-pbms-ui"
  "$DASH_PROJ:dashboard-bridge-ui"
)
RESOLVED_CTRS=()
for spec in "${EXPECTED_SVCS[@]}"; do
  IFS=: read -r proj svc <<< "$spec"
  ctr="$(resolve_ctr "$proj" "$svc")"
  if [[ -z "$ctr" ]]; then
    bad "$proj/$svc" "Container missing" "Stack not started" "Run: bash $SCRIPT_DIR/refugee.sh"
    continue
  fi
  RESOLVED_CTRS+=("$ctr")
  status="$(docker inspect "$ctr" --format '{{.State.Status}} {{if .State.Health}}{{.State.Health.Status}}{{else}}no-hc{{end}}' 2>/dev/null || echo "missing")"
  if [[ "$status" == "running healthy" || "$status" == "running no-hc" ]]; then
    ok "$ctr" "$status"
  else
    bad "$ctr" "status='${status}'" "Container stopped or unhealthy" "Inspect logs: docker logs --tail 50 $ctr"
  fi
done

for extra_kc in refugee-pbms-keycloak portal-hub-keycloak; do
  if docker ps --format '{{.Names}}' | grep -qx "$extra_kc"; then
    wrn "$extra_kc" "Extra Keycloak container running alongside Registry Keycloak" "Fallback keycloak compose was started" "Stop it: docker stop $extra_kc (Registry owns port 8280)"
  fi
done

# 5. HTTP endpoints & Keycloak
log ""
log "--- 5. HTTP Endpoints & Keycloak ---"
check_url() {
  local mod="$1" label="$2" url="$3" pattern="$4" fix="$5"
  local code
  code="$(curl --noproxy '*' -sS -o /dev/null -w '%{http_code}' --max-time 4 "$url" 2>/dev/null || echo "000")"
  if [[ "$code" =~ $pattern ]]; then
    ok "$mod" "$label (HTTP $code)"
  else
    bad "$mod" "$label returned HTTP $code ($url)" "Service down, port blocked, or route missing" "$fix"
  fi
}
check_url "Registry" "UI /en" "http://localhost:$(kv "$ROOT_DIR/Refugee-Registry/.env" REFUGEE_UI_PORT 3150)/en" "^(200|301|302|307|308)$" "Check Registry staff-ui logs"
check_url "Registry" "Staff API /ping" "http://localhost:$(kv "$ROOT_DIR/Refugee-Registry/.env" REFUGEE_STAFF_API_PORT 8271)/ping" "^200$" "Check Registry staff-api logs"
check_url "Keycloak" "refugee OIDC discovery" "http://localhost:$(kv "$ROOT_DIR/Refugee-Registry/.env" REFUGEE_KEYCLOAK_PORT 8280)/realms/refugee/.well-known/openid-configuration" "^200$" "Check Registry keycloak logs"
check_url "PBMS" "Odoo /web/login" "http://localhost:$(kv "$ROOT_DIR/Refugee-PBMS/.env" PBMS_ODOO_PORT 8369)/web/login" "^(200|302|303)$" "Check PBMS odoo logs"
check_url "PBMS" "Staff API /programs" "http://localhost:$(kv "$ROOT_DIR/Refugee-PBMS/.env" PBMS_STAFF_API_PORT 8350)/programs" "^(200|401|403)$" "If 404, rebuild Refugee-PBMS from develop (missing controllers/programs.py)"
check_url "SPAR" "Mapper API /ping" "http://localhost:$(kv "$ROOT_DIR/Refugee-SPAR/.env" SPAR_MAPPER_PORT 8390)/ping" "^200$" "Check SPAR mapper-api logs"
check_url "SPAR" "Bene API /ping" "http://localhost:$(kv "$ROOT_DIR/Refugee-SPAR/.env" SPAR_BENE_PORT 8391)/ping" "^200$" "Check SPAR bene-api logs"
check_url "Bridge" "Partner API /ping" "http://localhost:$(kv "$ROOT_DIR/Refugee-G2P-Bridge/.env" BRIDGE_API_PORT 8395)/ping" "^200$" "Check Bridge partner-api logs"
check_url "Bridge" "Example Bank /ping" "http://localhost:$(kv "$ROOT_DIR/Refugee-G2P-Bridge/.env" EXAMPLE_BANK_PORT 8396)/ping" "^200$" "Check Bridge example-bank-api logs"
check_url "Dashboard" "API /ping" "http://127.0.0.1:$(kv "$ROOT_DIR/Refugee-Dashboard/.env" DASHBOARD_API_PORT 8480)/ping" "^200$" "Check Dashboard api logs"
check_url "Dashboard" "Registry UI" "http://127.0.0.1:$(kv "$ROOT_DIR/Refugee-Dashboard/.env" REGISTRY_DASHBOARD_PORT 8481)/" "^200$" "Check Dashboard registry-ui logs"
check_url "Dashboard" "PBMS UI" "http://127.0.0.1:$(kv "$ROOT_DIR/Refugee-Dashboard/.env" PBMS_DASHBOARD_PORT 8482)/" "^200$" "Check Dashboard pbms-ui logs"
check_url "Dashboard" "Bridge UI" "http://127.0.0.1:$(kv "$ROOT_DIR/Refugee-Dashboard/.env" BRIDGE_DASHBOARD_PORT 8483)/" "^200$" "Check Dashboard bridge-ui logs"
check_url "Portal" "UI :5173" "http://localhost:5173" "^200$" "Start Portal Hub: cd $ROOT_DIR/Staff-Portal-Hub/Portal_hub && npm run dev"

# 6. Module Connections, DB Grants & Seeded State
log ""
log "--- 6. Module Connections, Grants & Seeded State ---"
REG_PG="$(resolve_ctr "$REG_PROJ" postgres)"
PBMS_PG="$(resolve_ctr "$PBMS_PROJ" postgres)"
SPAR_PG="$(resolve_ctr "$SPAR_PROJ" postgres)"
BRIDGE_PG="$(resolve_ctr "$BRIDGE_PROJ" postgres)"

REG_USER="$(kv "$ROOT_DIR/Refugee-Registry/.env" POSTGRES_USER postgres)"
REG_DB="$(kv "$ROOT_DIR/Refugee-Registry/.env" REFUGEE_REGISTRY_DB refugee_registry_db)"
REG_MDS_DB="$(kv "$ROOT_DIR/Refugee-Registry/.env" REFUGEE_MASTER_DATA_DB refugee_master_data_db)"
PBMS_USER="$(kv "$ROOT_DIR/Refugee-PBMS/.env" PBMS_DB_USER pbmsuser)"
PBMS_DB="$(kv "$ROOT_DIR/Refugee-PBMS/.env" PBMS_ODOO_DB pbmsdb)"
SPAR_USER="$(kv "$ROOT_DIR/Refugee-SPAR/.env" SPAR_DB_USER sparuser)"
SPAR_DB="$(kv "$ROOT_DIR/Refugee-SPAR/.env" SPAR_DB_NAME spardb)"
BRIDGE_USER="$(kv "$ROOT_DIR/Refugee-G2P-Bridge/.env" BRIDGE_DB_USER bridgeuser)"
BRIDGE_DB="$(kv "$ROOT_DIR/Refugee-G2P-Bridge/.env" BRIDGE_DB_NAME g2pbridgedb)"

check_db_role() {
  local mod="$1" ctr="$2" user="$3" db="$4" role="$5" fix="$6"
  if [[ -n "$ctr" ]] && out="$(docker exec "$ctr" psql -U "$user" -d "$db" -tAc "SELECT 1 FROM pg_roles WHERE rolname='${role}';" 2>/dev/null)" && [[ "${out//[[:space:]]/}" == "1" ]]; then
    ok "$mod" "Role ${role} exists on ${ctr}/${db}"
  else
    bad "$mod" "Role ${role} missing or DB unreachable on ${ctr:-missing}/${db}" "Grant script not run or Postgres down" "$fix"
  fi
}
check_db_role "PBMS->Registry" "$REG_PG" "$REG_USER" "$REG_DB" "pbms_reader" "Run: bash $SCRIPT_DIR/refugee.sh"
check_db_role "Bridge->PBMS" "$PBMS_PG" "$PBMS_USER" "$PBMS_DB" "bridge_ro" "Run: bash $SCRIPT_DIR/refugee.sh"
check_db_role "Bridge->Registry" "$REG_PG" "$REG_USER" "$REG_DB" "bridge_ro" "Run: bash $SCRIPT_DIR/refugee.sh"
check_db_role "Dashboard->Registry" "$REG_PG" "$REG_USER" "$REG_DB" "dashboard_ro" "Run: bash $SCRIPT_DIR/refugee.sh"
check_db_role "Dashboard->PBMS" "$PBMS_PG" "$PBMS_USER" "$PBMS_DB" "dashboard_ro" "Run: bash $SCRIPT_DIR/refugee.sh"
check_db_role "Dashboard->SPAR" "$SPAR_PG" "$SPAR_USER" "$SPAR_DB" "dashboard_ro" "Run: bash $SCRIPT_DIR/refugee.sh"
check_db_role "Dashboard->Bridge" "$BRIDGE_PG" "$BRIDGE_USER" "$BRIDGE_DB" "dashboard_ro" "Run: bash $SCRIPT_DIR/refugee.sh"

PBMS_WORKER="$(resolve_ctr "$PBMS_PROJ" pbms-celery-worker)"
if [[ -n "$PBMS_WORKER" ]]; then
  if pr_out="$(docker exec "$PBMS_WORKER" python3 -c '
import os, psycopg
host = next((v for k,v in os.environ.items() if k.endswith("DB_HOSTNAME_SR")), "host.docker.internal")
port = next((v for k,v in os.environ.items() if k.endswith("DB_PORT_SR")), "5535")
db   = next((v for k,v in os.environ.items() if k.endswith("DB_DBNAME_SR")), "refugee_registry_db")
user = next((v for k,v in os.environ.items() if k.endswith("DB_USERNAME_SR")), "pbms_reader")
pw   = next((v for k,v in os.environ.items() if k.endswith("DB_PASSWORD_SR")), "")
with psycopg.connect(host=host, port=port, dbname=db, user=user, password=pw, connect_timeout=5) as c:
    with c.cursor() as cur:
        cur.execute("SELECT 1")
print(f"OK {host}:{port}/{db} as {user}")
' 2>&1)"; then
    ok "PBMS->Registry (live auth)" "$pr_out"
  else
    bad "PBMS->Registry (live auth)" "pbms_reader auth failed from $PBMS_WORKER" "PBMS_SR_DB_PASSWORD mismatch" "Run: bash $ROOT_DIR/Refugee-PBMS/scripts/grant-registry-readonly.sh"
  fi
fi

# Bridge->SPAR & PBMS->Bridge reachability from inside Bridge worker / PBMS Odoo
BRIDGE_WORKER="$(resolve_ctr "$BRIDGE_PROJ" bridge-celery-worker)"
if [[ -n "$BRIDGE_WORKER" ]]; then
  if docker exec "$BRIDGE_WORKER" python3 -c 'import urllib.request; urllib.request.urlopen("http://host.docker.internal:'"$(kv "$ROOT_DIR/Refugee-SPAR/.env" SPAR_MAPPER_PORT 8390)"'/ping", timeout=4)' >/dev/null 2>&1; then
    ok "Bridge->SPAR" "bridge-celery-worker reached SPAR mapper /ping"
  else
    bad "Bridge->SPAR" "bridge-celery-worker cannot reach SPAR mapper" "SPAR down or host.docker.internal unreachable" "Check SPAR & Bridge compose extra_hosts"
  fi
fi

# PBMS -> Registry program-sync link (new PBMS programs appear in Registry PROGRAMME codelist)
if [[ -n "$PBMS_PG" && -n "$REG_PG" ]]; then
  pbms_prog_cnt="$(docker exec "$PBMS_PG" psql -U "$PBMS_USER" -d "$PBMS_DB" -Atc "SELECT COUNT(*) FROM g2p_program_definition WHERE program_status = 'ACTIVE';" 2>/dev/null || echo 0)"
  reg_prog_cnt="$(docker exec "$REG_PG" psql -U "$REG_USER" -d "$REG_MDS_DB" -Atc "SELECT COUNT(*) FROM g2p_attribute_values av JOIN g2p_attributes a ON a.attribute_id = av.attribute_id WHERE a.attribute_code = 'PROGRAMME';" 2>/dev/null || echo 0)"
  if [[ "${pbms_prog_cnt:-0}" -ge 1 && "${reg_prog_cnt:-0}" -ge "${pbms_prog_cnt:-0}" ]]; then
    ok "PBMS->Registry (program-sync)" "PBMS active=${pbms_prog_cnt}, Registry PROGRAMME values=${reg_prog_cnt}"
  else
    wrn "PBMS->Registry (program-sync)" "PBMS active=${pbms_prog_cnt}, Registry PROGRAMME=${reg_prog_cnt}" "program-sync lagging or PBMS /programs unreachable" "Check Registry program-sync container logs"
  fi
fi

# Folded from PBMS diagnose-environment.sh: Bridge DDL, PBMS programs, sponsor bank, SPAR mappings
if [[ -n "$BRIDGE_PG" ]]; then
  tbl="$(docker exec "$BRIDGE_PG" psql -U "$BRIDGE_USER" -d "$BRIDGE_DB" -Atc "SELECT to_regclass('public.delivery_confirmations') IS NOT NULL;" 2>/dev/null || echo err)"
  if [[ "$tbl" == "t" ]]; then
    ok "Bridge DDL" "delivery_confirmations table present"
  else
    bad "Bridge DDL" "delivery_confirmations missing" "DDL not applied" "Run: bash $SCRIPT_DIR/refugee.sh"
  fi
fi

if [[ -n "$PBMS_PG" ]]; then
  prog_cnt="$(docker exec "$PBMS_PG" psql -U "$PBMS_USER" -d "$PBMS_DB" -Atc "SELECT COUNT(*) FROM g2p_program_definition;" 2>/dev/null || echo 0)"
  if [[ "${prog_cnt:-0}" -ge 2 ]]; then
    ok "PBMS programs" "${prog_cnt} programme(s) present"
  else
    bad "PBMS programs" "only ${prog_cnt:-0} programme(s)" "seed-programs.sh not run" "cd $ROOT_DIR/Refugee-PBMS && bash scripts/seed-programs.sh"
  fi
  bank_cnt="$(docker exec "$PBMS_PG" psql -U "$PBMS_USER" -d "$PBMS_DB" -Atc "SELECT COUNT(*) FROM g2p_warehouse_program_benefit_codes wpb JOIN g2p_warehouse w ON w.id = wpb.warehouse_id WHERE w.is_sponsor_bank = true AND COALESCE(TRIM(wpb.additional_info), '') <> '';" 2>/dev/null || echo 0)"
  if [[ "${bank_cnt:-0}" -ge 1 ]]; then
    ok "PBMS sponsor bank" "${bank_cnt} cash sponsor bank link(s) configured"
  else
    bad "PBMS sponsor bank" "0 configured sponsor bank links" "Missing additional_info" "Upgrade PBMS addon & run seed-uganda-master-data.sh"
  fi
fi

if [[ -n "$SPAR_PG" ]]; then
  spar_cnt="$(docker exec "$SPAR_PG" psql -U "$SPAR_USER" -d "$SPAR_DB" -Atc "SELECT COUNT(*) FROM id_fa_mappings WHERE active = true;" 2>/dev/null || echo 0)"
  if [[ "${spar_cnt:-0}" -ge 1 ]]; then
    ok "SPAR mappings" "${spar_cnt} active ID->FA mapping(s)"
  else
    bad "SPAR mappings" "0 active ID->FA mappings" "SPAR autosync/seed not run" "Check spar-demo-autosync logs"
  fi
fi

# 7. Recent error lines in resolved containers
log ""
log "--- 7. Recent Error Log Scan (last 30 lines per service) ---"
for ctr in "${RESOLVED_CTRS[@]}"; do
  if docker ps --format '{{.Names}}' | grep -qx "$ctr"; then
    errs="$(docker logs --tail 30 "$ctr" 2>&1 | grep -iE 'error|exception|traceback|fatal|404 not found' | tail -n 5 || true)"
    if [[ -n "$errs" ]]; then
      wrn "$ctr" "Recent error-like log lines detected" "See excerpt below" "Run: docker logs --tail 100 $ctr"
      while IFS= read -r l; do log "  $l"; done <<< "$errs"
    fi
  fi
done

log ""
log "=== Summary: FAIL=${FAIL} WARN=${WARN} ==="

python3 - "$RAW_TMP" "$REPORT_FILE" <<'PY'
import re, sys

src, dst = sys.argv[1], sys.argv[2]
with open(src, encoding="utf-8", errors="replace") as f:
    text = f.read()

text = re.sub(r'(?i)(password|passwd|secret|token|api[_-]?key|client[_-]?secret)(\s*[:=]\s*)([^\s"\',;]+)', r'\1\2[REDACTED]', text)
text = re.sub(r'(?i)(postgresql://[^:\s/]+:)([^@\s]+)(@)', r'\1[REDACTED]\3', text)
text = re.sub(r'(?i)(Bearer\s+)[A-Za-z0-9._\-]+', r'\1[REDACTED]', text)
text = re.sub(r'[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}', '[EMAIL_REDACTED]', text)
text = re.sub(r'\+?[0-9]{9,15}', '[NUMBER_REDACTED]', text)

with open(dst, "w", encoding="utf-8") as f:
    f.write(text)
PY

chmod 600 "$REPORT_FILE"
echo ""
echo "[doctor] Redacted report written to: ${REPORT_FILE}"
echo "[doctor] FAIL=${FAIL} WARN=${WARN}"
exit "$FAIL"
