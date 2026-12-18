#!/usr/bin/env bash
set -euo pipefail

# doctor.sh — Read-only diagnostic tool for the 6-repo Refugee System.
# Keeps checking after every failure.
# Writes one redacted report file (secrets and personal data scrubbed).
# Reuses check-prereqs and Refugee-PBMS/scripts/diagnose-environment.sh where available.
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
      sed -n '3,9p' "$0"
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

log "=== Refugee System Doctor Report (UTC ${STAMP}) ==="
log "Root: ${ROOT_DIR}"
log "Host: $(uname -a)"
log ""

# 1. Prerequisites (read-only)
log "--- 1. Prerequisites ---"
if prereq_out="$(bash "$SCRIPT_DIR/check-prereqs" --allow-running --root "$ROOT_DIR" 2>&1)"; then
  ok "prereqs" "check-prereqs passed"
else
  bad "prereqs" "One or more prerequisites failed" "Missing tool, low disk/RAM, or Docker unavailable" "Review details below and run: bash $SCRIPT_DIR/check-prereqs --allow-running"
  while IFS= read -r l; do log "  $l"; done <<< "$prereq_out"
fi

# 2. Branches & commits
log ""
log "--- 2. Git Branches & Commits ---"
for repo in Refugee-Registry Refugee-PBMS Refugee-G2P-Bridge Refugee-SPAR Refugee-Dashboard Staff-Portal-Hub; do
  rdir="$ROOT_DIR/$repo"
  if [[ -d "$rdir/.git" || -f "$rdir/.git" ]]; then
    br="$(git -C "$rdir" branch --show-current 2>/dev/null || echo detached)"
    sha="$(git -C "$rdir" rev-parse --short HEAD 2>/dev/null || echo unknown)"
    dirty="$(git -C "$rdir" status --porcelain 2>/dev/null | wc -l | tr -d ' ')"
    if [[ "$dirty" -gt 0 ]]; then
      wrn "$repo" "branch=${br} sha=${sha} uncommitted=${dirty}" "Local edits or untracked files present" "Check: git -C $rdir status"
    else
      ok "$repo" "branch=${br} sha=${sha} clean"
    fi
  else
    bad "$repo" "Not a git checkout at $rdir" "Repo missing or moved" "Clone $repo into $ROOT_DIR"
  fi
done

# 3. .env key presence (NEVER log values)
log ""
log "--- 3. Env Key Parity (keys only, no values) ---"
check_env_keys() {
  local mod="$1" ex="$2" ac="$3"
  if [[ ! -f "$ac" ]]; then
    bad "$mod" "Missing .env ($ac)" "init-env.sh or setup-all not run" "Run: bash $SCRIPT_DIR/install.sh --root $ROOT_DIR"
    return
  fi
  if [[ ! -f "$ex" ]]; then
    wrn "$mod" "Missing .env.example ($ex)" "Template missing" "Check repo checkout"
    return
  fi
  local missing
  missing="$(comm -23 <(grep -oE '^[A-Za-z_][A-Za-z0-9_]*=' "$ex" | tr -d '=' | sort -u) <(grep -oE '^[A-Za-z_][A-Za-z0-9_]*=' "$ac" | tr -d '=' | sort -u) | tr '\n' ' ')"
  if [[ -n "${missing// /}" ]]; then
    wrn "$mod" ".env missing keys from .env.example: ${missing}" "Older .env created before new keys were added" "Run: bash $SCRIPT_DIR/update.sh --root $ROOT_DIR (or add keys manually)"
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

# 4. Containers & health
log ""
log "--- 4. Containers & Health ---"
EXPECTED_CONTAINERS=(
  refugee-registry-postgres-1
  refugee-registry-keycloak-1
  refugee-registry-staff-api-1
  refugee-registry-staff-ui-1
  refugee-registry-program-sync-1
  refugee-pbms-postgres-1
  refugee-pbms-redis-1
  refugee-pbms-pbms-odoo-1
  refugee-pbms-pbms-staff-api-1
  refugee-spar-postgres-1
  refugee-spar-spar-mapper-api-1
  refugee-spar-spar-bene-api-1
  refugee-g2p-bridge-postgres-1
  refugee-g2p-bridge-redis-1
  refugee-g2p-bridge-bridge-partner-api-1
  refugee-g2p-bridge-example-bank-api-1
  refugee-dashboard-dashboard-api-1
  refugee-dashboard-dashboard-registry-ui-1
  refugee-dashboard-dashboard-pbms-ui-1
  refugee-dashboard-dashboard-bridge-ui-1
)
for ctr in "${EXPECTED_CONTAINERS[@]}"; do
  status="$(docker inspect "$ctr" --format '{{.State.Status}} {{if .State.Health}}{{.State.Health.Status}}{{else}}no-hc{{end}}' 2>/dev/null || echo "missing")"
  if [[ "$status" == "running healthy" || "$status" == "running no-hc" ]]; then
    ok "$ctr" "$status"
  else
    bad "$ctr" "status='${status}'" "Container stopped, unhealthy, or not created" "Inspect logs: docker logs --tail 50 $ctr"
  fi
done

# Detect duplicate Keycloak containers
for extra_kc in refugee-pbms-keycloak portal-hub-keycloak; do
  if docker ps --format '{{.Names}}' | grep -qx "$extra_kc"; then
    wrn "$extra_kc" "Extra Keycloak container is running alongside Registry Keycloak" "Fallback keycloak compose was started" "Stop it: docker stop $extra_kc (Registry owns port 8280)"
  fi
done

# 5. HTTP endpoints & cross-service reachability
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
check_url "Registry" "UI /en" "http://localhost:3150/en" "^(200|301|302|307|308)$" "Check refugee-registry-staff-ui-1 logs"
check_url "Registry" "Staff API /ping" "http://localhost:8271/ping" "^200$" "Check refugee-registry-staff-api-1 logs"
check_url "Keycloak" "refugee OIDC discovery" "http://localhost:8280/realms/refugee/.well-known/openid-configuration" "^200$" "Check refugee-registry-keycloak-1 logs"
check_url "PBMS" "Odoo /web/login" "http://localhost:8369/web/login" "^(200|302|303)$" "Check refugee-pbms-pbms-odoo-1 logs"
check_url "PBMS" "Staff API /programs" "http://localhost:8350/programs" "^(200|401|403)$" "If 404, rebuild Refugee-PBMS from develop/failures-and-fixes (missing controllers/programs.py)"
check_url "SPAR" "Mapper API /ping" "http://localhost:8390/ping" "^200$" "Check refugee-spar-spar-mapper-api-1 logs"
check_url "SPAR" "Bene API /ping" "http://localhost:8391/ping" "^200$" "Check refugee-spar-spar-bene-api-1 logs"
check_url "Bridge" "Partner API /ping" "http://localhost:8395/ping" "^200$" "Check refugee-g2p-bridge-bridge-partner-api-1 logs"
check_url "Bridge" "Example Bank /ping" "http://localhost:8396/ping" "^200$" "Check refugee-g2p-bridge-example-bank-api-1 logs"
check_url "Dashboard" "API /ping" "http://127.0.0.1:8480/ping" "^200$" "Check refugee-dashboard-dashboard-api-1 logs"
check_url "Dashboard" "Registry UI" "http://127.0.0.1:8481/" "^200$" "Check refugee-dashboard-dashboard-registry-ui-1 logs"
check_url "Dashboard" "PBMS UI" "http://127.0.0.1:8482/" "^200$" "Check refugee-dashboard-dashboard-pbms-ui-1 logs"
check_url "Dashboard" "Bridge UI" "http://127.0.0.1:8483/" "^200$" "Check refugee-dashboard-dashboard-bridge-ui-1 logs"

# 6. Databases & read-only role grants
log ""
log "--- 6. Databases & Grants ---"
check_db_role() {
  local mod="$1" ctr="$2" user="$3" db="$4" role="$5" fix="$6"
  if out="$(docker exec "$ctr" psql -U "$user" -d "$db" -tAc "SELECT 1 FROM pg_roles WHERE rolname='${role}';" 2>/dev/null)" && [[ "${out//[[:space:]]/}" == "1" ]]; then
    ok "$mod" "Role ${role} exists on ${ctr}/${db}"
  else
    bad "$mod" "Role ${role} missing or DB unreachable on ${ctr}/${db}" "Grant script not run or Postgres down" "$fix"
  fi
}
check_db_role "PBMS->Registry" "refugee-registry-postgres-1" "postgres" "refugee_registry_db" "pbms_reader" "bash $ROOT_DIR/Refugee-PBMS/scripts/grant-registry-readonly.sh"
check_db_role "Bridge->PBMS" "refugee-pbms-postgres-1" "pbmsuser" "pbmsdb" "bridge_ro" "bash $ROOT_DIR/Refugee-G2P-Bridge/scripts/grant-bridge-readonly.sh"
check_db_role "Bridge->Registry" "refugee-registry-postgres-1" "postgres" "refugee_registry_db" "bridge_ro" "bash $ROOT_DIR/Refugee-G2P-Bridge/scripts/grant-bridge-readonly.sh"
check_db_role "Dashboard->Registry" "refugee-registry-postgres-1" "postgres" "refugee_registry_db" "dashboard_ro" "bash $ROOT_DIR/Refugee-Dashboard/scripts/grant-dashboard-readonly.sh"
check_db_role "Dashboard->PBMS" "refugee-pbms-postgres-1" "pbmsuser" "pbmsdb" "dashboard_ro" "bash $ROOT_DIR/Refugee-Dashboard/scripts/grant-dashboard-readonly.sh"
check_db_role "Dashboard->SPAR" "refugee-spar-postgres-1" "sparuser" "spardb" "dashboard_ro" "bash $ROOT_DIR/Refugee-Dashboard/scripts/grant-dashboard-readonly.sh"
check_db_role "Dashboard->Bridge" "refugee-g2p-bridge-postgres-1" "bridgeuser" "g2pbridgedb" "dashboard_ro" "bash $ROOT_DIR/Refugee-Dashboard/scripts/grant-bridge-readonly.sh"

# Live read-only pbms_reader auth check (catches password drift without printing secrets)
if docker ps --format '{{.Names}}' | grep -qx "refugee-pbms-pbms-celery-worker-1"; then
  if pr_out="$(docker exec refugee-pbms-pbms-celery-worker-1 python3 -c '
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
    bad "PBMS->Registry (live auth)" "pbms_reader connection failed from pbms-celery-worker" "PBMS_SR_DB_PASSWORD mismatch with Registry pbms_reader role or Registry Postgres unreachable" "Re-run: bash $ROOT_DIR/Refugee-PBMS/scripts/grant-registry-readonly.sh (with user approval before changing roles)"
  fi
fi

# 7. Recent error lines in key container logs (redacted below)
log ""
log "--- 7. Recent Error Log Scan (last 30 lines per service) ---"
for ctr in "${EXPECTED_CONTAINERS[@]}"; do
  if docker ps --format '{{.Names}}' | grep -qx "$ctr"; then
    errs="$(docker logs --tail 30 "$ctr" 2>&1 | grep -iE 'error|exception|traceback|fatal|404 not found' | tail -n 5 || true)"
    if [[ -n "$errs" ]]; then
      wrn "$ctr" "Recent error-like log lines detected" "See excerpt below" "Run: docker logs --tail 100 $ctr"
      while IFS= read -r l; do log "  $l"; done <<< "$errs"
    fi
  fi
done

# 8. Reuse PBMS diagnose-environment.sh if present
if [[ -f "$ROOT_DIR/Refugee-PBMS/scripts/diagnose-environment.sh" ]]; then
  log ""
  log "--- 8. PBMS diagnose-environment.sh ---"
  bash "$ROOT_DIR/Refugee-PBMS/scripts/diagnose-environment.sh" --root "$ROOT_DIR" >> "$RAW_TMP" 2>&1 || true
fi

log ""
log "=== Summary: FAIL=${FAIL} WARN=${WARN} ==="

# Redact secrets & potential PII before saving report file
python3 - "$RAW_TMP" "$REPORT_FILE" <<'PY'
import re, sys

src, dst = sys.argv[1], sys.argv[2]
with open(src, encoding="utf-8", errors="replace") as f:
    text = f.read()

# Redact common secret key=value / URL user:pass / bearer tokens / emails / phone numbers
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
