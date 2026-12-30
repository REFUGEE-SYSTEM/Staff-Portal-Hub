#!/usr/bin/env bash
set -euo pipefail

# acceptance-test.sh — Clean-machine acceptance check after refugee.sh finishes.
# Verifies:
#   1. doctor.sh passes (all 7 DB roles, all cross-module links)
#   2. spar-demo-autosync container is running
#   3. PBMS cron ir_cron_ensure_default_program_links exists and is active
#   4. Re-running refugee.sh changes no .env files and duplicates nothing
# Prints PASS/FAIL per check and never prints secrets.
#
# Usage: bash Staff-Portal-Hub/setup/acceptance-test.sh [--root <parent-dir>] [--skip-rerun]

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "$SCRIPT_DIR/../.." && pwd)"
SKIP_RERUN=0

while [[ $# -gt 0 ]]; do
  case "$1" in
    --root) ROOT_DIR="$2"; shift 2 ;;
    --skip-rerun) SKIP_RERUN=1; shift ;;
    -h|--help)
      sed -n '3,12p' "$0"
      exit 0
      ;;
    *) echo "Unknown option: $1" >&2; exit 2 ;;
  esac
done

FAIL=0
pass() { printf '[PASS] %s\n' "$1"; }
fail() { printf '[FAIL] %s\n' "$1" >&2; FAIL=1; }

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
  docker ps --filter "label=com.docker.compose.project=$1" --filter "label=com.docker.compose.service=$2" --format '{{.Names}}' | head -n 1
}

PBMS_PROJ="$(kv "$ROOT_DIR/Refugee-PBMS/.env" COMPOSE_PROJECT_NAME refugee-pbms)"
SPAR_PROJ="$(kv "$ROOT_DIR/Refugee-SPAR/.env" COMPOSE_PROJECT_NAME refugee-spar)"
PBMS_USER="$(kv "$ROOT_DIR/Refugee-PBMS/.env" PBMS_DB_USER pbmsuser)"
PBMS_DB="$(kv "$ROOT_DIR/Refugee-PBMS/.env" PBMS_ODOO_DB pbmsdb)"
SPAR_USER="$(kv "$ROOT_DIR/Refugee-SPAR/.env" SPAR_DB_USER sparuser)"
SPAR_DB="$(kv "$ROOT_DIR/Refugee-SPAR/.env" SPAR_DB_NAME spardb)"

echo "=== Acceptance Test (root: ${ROOT_DIR}) ==="

# 1. doctor.sh passes
REPORT_1="$(mktemp)"
trap 'rm -f "$REPORT_1"' EXIT
if bash "$SCRIPT_DIR/doctor.sh" --root "$ROOT_DIR" --report "$REPORT_1" >/dev/null 2>&1; then
  pass "doctor.sh passed (all 7 DB roles & all cross-module links)"
else
  fail "doctor.sh failed (inspect redacted report with: bash $SCRIPT_DIR/doctor.sh --root $ROOT_DIR)"
fi

# 2. spar-demo-autosync running
SPAR_SYNC_CTR="$(resolve_ctr "$SPAR_PROJ" spar-demo-autosync)"
if [[ -n "$SPAR_SYNC_CTR" ]]; then
  pass "spar-demo-autosync is running ($SPAR_SYNC_CTR)"
else
  fail "spar-demo-autosync container is not running for project '$SPAR_PROJ'"
fi

# 3. PBMS ir_cron_ensure_default_program_links exists and is active
PBMS_PG="$(resolve_ctr "$PBMS_PROJ" postgres)"
if [[ -n "$PBMS_PG" ]]; then
  cron_row="$(docker exec "$PBMS_PG" psql -U "$PBMS_USER" -d "$PBMS_DB" -Atc \
    "SELECT c.id || ':' || c.active FROM ir_cron c JOIN ir_model_data d ON d.res_id = c.id AND d.model = 'ir.cron' WHERE d.module = 'g2p_registry_type_refugee' AND d.name = 'ir_cron_ensure_default_program_links' LIMIT 1;" 2>/dev/null || true)"
  if [[ "$cron_row" == *:t ]]; then
    pass "PBMS cron ir_cron_ensure_default_program_links exists and is active ($cron_row)"
  else
    fail "PBMS cron ir_cron_ensure_default_program_links missing or inactive (got '${cron_row:-none}')"
  fi
else
  fail "PBMS postgres container not found for project '$PBMS_PROJ'"
fi

# 4. Re-run refugee.sh and verify nothing changes or duplicates
if [[ "$SKIP_RERUN" -eq 0 ]]; then
  SNAP="$(mktemp -d)"
  trap 'rm -rf "$REPORT_1" "$SNAP"' EXIT
  ENV_FILES=(
    "Refugee-Registry/.env"
    "Refugee-PBMS/.env"
    "Refugee-SPAR/.env"
    "Refugee-G2P-Bridge/.env"
    "Refugee-Dashboard/.env"
    "Staff-Portal-Hub/Portal_hub/.env"
  )
  for rel in "${ENV_FILES[@]}"; do
    mkdir -p "$SNAP/$(dirname "$rel")"
    cp "$ROOT_DIR/$rel" "$SNAP/$rel"
  done

  SPAR_PG="$(resolve_ctr "$SPAR_PROJ" postgres)"
  prog_before="$(docker exec "$PBMS_PG" psql -U "$PBMS_USER" -d "$PBMS_DB" -Atc "SELECT COUNT(*) FROM g2p_program_definition;" 2>/dev/null || echo 0)"
  spar_before="$(docker exec "$SPAR_PG" psql -U "$SPAR_USER" -d "$SPAR_DB" -Atc "SELECT COUNT(*) FROM id_fa_mappings;" 2>/dev/null || echo 0)"

  if bash "$SCRIPT_DIR/refugee.sh" "$ROOT_DIR" >/dev/null 2>&1; then
    pass "refugee.sh re-run exited 0"
  else
    fail "refugee.sh re-run failed"
  fi

  env_changed=0
  for rel in "${ENV_FILES[@]}"; do
    if ! cmp -s "$SNAP/$rel" "$ROOT_DIR/$rel"; then
      fail ".env changed on re-run: $rel"
      env_changed=1
    fi
  done
  [[ "$env_changed" -eq 0 ]] && pass "All 6 .env files unchanged on refugee.sh re-run"

  prog_after="$(docker exec "$PBMS_PG" psql -U "$PBMS_USER" -d "$PBMS_DB" -Atc "SELECT COUNT(*) FROM g2p_program_definition;" 2>/dev/null || echo 0)"
  spar_after="$(docker exec "$SPAR_PG" psql -U "$SPAR_USER" -d "$SPAR_DB" -Atc "SELECT COUNT(*) FROM id_fa_mappings;" 2>/dev/null || echo 0)"
  if [[ "$prog_before" == "$prog_after" && "$spar_before" == "$spar_after" ]]; then
    pass "No duplicate PBMS programs ($prog_after) or SPAR mappings ($spar_after) after re-run"
  else
    fail "Counts changed on re-run (programs: $prog_before->$prog_after, spar: $spar_before->$spar_after)"
  fi
else
  echo "[SKIP] refugee.sh re-run skipped (--skip-rerun)"
fi

echo ""
echo "=== Manual UI Checklist (run after automated checks pass) ==="
cat <<'UI'
1. Portal Hub (http://localhost:5173): log in with admin / admin -> confirm Registry, PBMS, and all 3 Dashboards open.
2. Registry (http://localhost:3150/en): register a new RECOGNISED_REFUGEE (ACTIVE) person and approve.
   Wait <= 60s -> confirm spar-demo-autosync maps the person in SPAR without running any script.
3. PBMS (http://localhost:8369/web): create a NEW Cash programme (CASH_DIGITAL) and save.
   Confirm sponsor banks auto-link with #ACCOUNT#1000000001#BRANCH#MAIN#TYPE#CHECKING (no "sponsor bank is not set up").
   Run 1 enrolment + 1 disbursement cycle -> Monitoring Steps 1-6 all Done, "accounts found" == entitled count.
4. PBMS: create a NEW In-Kind programme (COMMODITY) and save.
   Confirm non-bank warehouses and agencies auto-link.
   Run 1 enrolment + 1 disbursement cycle -> Monitoring Steps 1-6 all Done.
5. Dashboards (http://127.0.0.1:8481, :8482, :8483): confirm figures reflect the new cycles.
UI

exit "$FAIL"
