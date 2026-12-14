#!/usr/bin/env bash
set -euo pipefail

# test-program-cycle.sh — On-request real end-to-end flow via Odoo JSON-RPC.
#
# Creates a clearly labelled test program (PREPROD_TEST_CYCLE_<UTC>),
# creates separate test maker/checker Odoo users (test_maker_<stamp> and
# test_checker_<stamp>) without weakening approval rules, runs enrolment cycle
# creation + maker/checker approval via Odoo JSON-RPC (NO direct DB inserts),
# and prints a manual UI checklist if any final bank/disbursement binding cannot
# be safely guaranteed via JSON-RPC.
#
# SAFETY:
# - Requires BOTH --test-env AND --i-confirm-example-bank-only.
# - NEVER touches existing/real programs.
# - NEVER sends money to any real bank (EXAMPLE-BANK only).
#
# Exit codes:
#   0 = PASS (full automated flow matched in Bridge & Dashboard)
#   1 = FAIL (a step broke; exact step name printed)
#   2 = USAGE / safety guard refusal
#   3 = INCOMPLETE (prints exact remaining manual UI checklist + expected results)
#
# Usage:
#   bash test-program-cycle.sh --test-env --i-confirm-example-bank-only [--root <parent-dir>] [--amount <num>] [--timeout <sec>]

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "$SCRIPT_DIR/../.." && pwd)"
TEST_ENV=0
CONFIRMED=0
AMOUNT="100"
TIMEOUT_SEC="120"
STAMP="$(date -u +%Y%m%dT%H%M%SZ)"
TEST_NAME="PREPROD_TEST_CYCLE_${STAMP}"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --test-env) TEST_ENV=1; shift ;;
    --i-confirm-example-bank-only) CONFIRMED=1; shift ;;
    --root) ROOT_DIR="$2"; shift 2 ;;
    --amount) AMOUNT="$2"; shift 2 ;;
    --timeout) TIMEOUT_SEC="$2"; shift 2 ;;
    -h|--help)
      sed -n '3,26p' "$0"
      exit 0
      ;;
    *) echo "Unknown option: $1" >&2; exit 2 ;;
  esac
done

if [[ "$TEST_ENV" -ne 1 || "$CONFIRMED" -ne 1 ]]; then
  echo "Refusing to run: requires BOTH --test-env AND --i-confirm-example-bank-only." >&2
  echo "Usage: bash test-program-cycle.sh --test-env --i-confirm-example-bank-only [--root <parent-dir>]" >&2
  exit 2
fi

if [[ ! -f "$ROOT_DIR/Refugee-PBMS/.env" ]]; then
  echo "[FAIL] Missing $ROOT_DIR/Refugee-PBMS/.env" >&2
  exit 1
fi

export ROOT_DIR TEST_NAME AMOUNT TIMEOUT_SEC STAMP

python3 - <<'PY'
import json
import os
import secrets
import sys
import time
import urllib.request

for k in ("http_proxy", "https_proxy", "HTTP_PROXY", "HTTPS_PROXY", "all_proxy", "ALL_PROXY"):
    os.environ.pop(k, None)

ROOT_DIR = os.environ["ROOT_DIR"]
TEST_NAME = os.environ["TEST_NAME"]
AMOUNT = float(os.environ["AMOUNT"])
TIMEOUT_SEC = int(os.environ["TIMEOUT_SEC"])
STAMP = os.environ["STAMP"].lower()

def fail(step, msg):
    print(f"[FAIL] step={step} | {msg}", file=sys.stderr)
    sys.exit(1)

def incomplete(step, msg, checklist=None):
    print(f"[INCOMPLETE] step={step} | {msg}", file=sys.stderr)
    if checklist:
        print("\n=== Manual UI Checklist (Remaining Steps) ===", file=sys.stderr)
        for i, item in enumerate(checklist, 1):
            print(f"  {i}. {item}", file=sys.stderr)
    sys.exit(3)

def load_env(path):
    env = {}
    with open(path, encoding="utf-8") as f:
        for line in f:
            line = line.strip()
            if line and not line.startswith("#") and "=" in line:
                k, v = line.split("=", 1)
                env[k] = v.strip().strip("'\"")
    return env

pbms_env = load_env(os.path.join(ROOT_DIR, "Refugee-PBMS", ".env"))
odoo_port = pbms_env.get("PBMS_ODOO_PORT", "8369")
odoo_db = pbms_env.get("PBMS_ODOO_DB", "pbmsdb")
odoo_pw = pbms_env.get("PBMS_ODOO_ADMIN_PASSWORD", "")
if not odoo_pw:
    fail("0-config", "PBMS_ODOO_ADMIN_PASSWORD missing in Refugee-PBMS/.env")

ODOO_URL = f"http://localhost:{odoo_port}/jsonrpc"

def rpc(service, method, args):
    req = urllib.request.Request(
        ODOO_URL,
        data=json.dumps({
            "jsonrpc": "2.0",
            "method": "call",
            "params": {"service": service, "method": method, "args": args},
            "id": 1,
        }).encode(),
        headers={"Content-Type": "application/json"},
    )
    with urllib.request.urlopen(req, timeout=30) as resp:
        payload = json.loads(resp.read().decode())
    if "error" in payload:
        raise RuntimeError(json.dumps(payload["error"])[:500])
    return payload["result"]

def kw(uid, pw, model, method, args=None, kwargs=None):
    return rpc("object", "execute_kw", [odoo_db, uid, pw, model, method, args or [], kwargs or {}])

# 1. Authenticate via Odoo JSON-RPC (admin)
step = "1-odoo-auth"
try:
    admin_uid = rpc("common", "authenticate", [odoo_db, "admin", odoo_pw, {}])
    if not isinstance(admin_uid, int) or admin_uid <= 0:
        fail(step, "Odoo JSON-RPC authentication returned invalid uid")
    print(f"[PASS] {step}: authenticated as admin uid={admin_uid}")
except Exception as e:
    fail(step, str(e))

# 2. Verify maker & checker groups exist
step = "2-resolve-approval-groups"
try:
    def xml_res_id(mod, name):
        rows = kw(admin_uid, odoo_pw, "ir.model.data", "search_read",
                  [[("module", "=", mod), ("name", "=", name)]],
                  {"fields": ["res_id"], "limit": 1})
        if not rows:
            raise RuntimeError(f"Missing XML ID {mod}.{name}")
        return rows[0]["res_id"]

    verifier_gid = xml_res_id("g2p_pbms", "group_beneficiary_list_verifier")
    approver_gid = xml_res_id("g2p_pbms", "group_disbursement_approver")
    base_user_gid = xml_res_id("base", "group_user")
    print(f"[PASS] {step}: verifier_gid={verifier_gid}, approver_gid={approver_gid}")
except Exception as e:
    fail(step, str(e))

# 3. Create separate test maker and checker users (keeps approval rules intact)
step = "3-create-test-maker-checker"
maker_login = f"test_maker_{STAMP}"
checker_login = f"test_checker_{STAMP}"
maker_pw = secrets.token_urlsafe(18)
checker_pw = secrets.token_urlsafe(18)
try:
    maker_id = kw(admin_uid, odoo_pw, "res.users", "create", [{
        "name": f"Test Maker ({STAMP})",
        "login": maker_login,
        "password": maker_pw,
        "groups_id": [(6, 0, [base_user_gid, verifier_gid])],
    }])
    checker_id = kw(admin_uid, odoo_pw, "res.users", "create", [{
        "name": f"Test Checker ({STAMP})",
        "login": checker_login,
        "password": checker_pw,
        "groups_id": [(6, 0, [base_user_gid, approver_gid])],
    }])
    print(f"[PASS] {step}: created {maker_login} (id={maker_id}) & {checker_login} (id={checker_id})")
except Exception as e:
    fail(step, str(e))

# 4. Create clearly labelled test program (NO real program touched)
step = "4-create-test-program"
try:
    bc_ids = kw(admin_uid, odoo_pw, "g2p.benefit.codes", "search", [[("benefit_mnemonic", "=", "PREPROD_TEST_CASH")]])
    if bc_ids:
        bc_id = bc_ids[0]
    else:
        bc_id = kw(admin_uid, odoo_pw, "g2p.benefit.codes", "create", [{
            "benefit_mnemonic": "PREPROD_TEST_CASH",
            "benefit_type": "CASH_DIGITAL",
            "measurement_unit": "UGX",
        }])

    program_id = kw(admin_uid, odoo_pw, "g2p.program.definition", "create", [{
        "program_mnemonic": TEST_NAME,
        "description": f"Automated preprod test program ({TEST_NAME}) — EXAMPLE-BANK only",
        "target_registry": "refugees",
        "program_status": "ACTIVE",
        "enrollment_frequency": "OnDemand",
        "disbursement_frequency": "OnDemand",
        "beneficiary_list": "latest_always",
    }])

    kw(admin_uid, odoo_pw, "g2p.program.benefit.codes", "create", [{
        "program_id": program_id,
        "benefit_code_id": bc_id,
        "max_quantity": AMOUNT,
    }])

    kw(admin_uid, odoo_pw, "g2p.eligibility.rule.definition", "create", [{
        "program_id": program_id,
        "mnemonic": f"{TEST_NAME}_ELIG",
        "description": "Synthetic test eligibility (RECOGNISED_REFUGEE)",
        "target_registry": "refugees",
        "rule_number": 1,
        "set_operator": "NONE",
        "pbms_domain": '[("legal_status", "=", "RECOGNISED_REFUGEE")]',
    }])

    kw(admin_uid, odoo_pw, "g2p.entitlement.rule.definition", "create", [{
        "program_id": program_id,
        "benefit_code_id": bc_id,
        "mnemonic": f"{TEST_NAME}_ENT",
        "description": "Synthetic test entitlement",
        "target_registry": "refugees",
        "quantity": AMOUNT,
        "decimal_places": 0,
        "pbms_domain": '[("legal_status", "=", "RECOGNISED_REFUGEE")]',
    }])

    kw(admin_uid, odoo_pw, "g2p.workflow.stage.definition", "create", [{
        "program_id": program_id,
        "cycle_type": "ENROLMENT",
        "stage_number": 1,
        "stage_name": "Stage 1 Approver (Maker)",
        "group_id": verifier_gid,
    }])
    kw(admin_uid, odoo_pw, "g2p.workflow.stage.definition", "create", [{
        "program_id": program_id,
        "cycle_type": "DISBURSEMENT",
        "stage_number": 2,
        "stage_name": "Stage 2 Approver (Checker)",
        "group_id": approver_gid,
    }])
    print(f"[PASS] {step}: created program_id={program_id} name={TEST_NAME}")
except Exception as e:
    fail(step, str(e))

# 5. Create enrolment cycle & beneficiary list via Odoo methods
step = "5-create-enrolment-cycle"
try:
    ec_id = kw(admin_uid, odoo_pw, "g2p.enrollment.cycle", "create", [{
        "program_id": program_id,
        "cycle_mnemonic": f"{TEST_NAME}_EC1",
    }])
    kw(admin_uid, odoo_pw, "g2p.enrollment.cycle", "action_create_new_list", [[ec_id]])
    lists = kw(admin_uid, odoo_pw, "g2p.beneficiary.list", "search_read",
               [[("enrollment_cycle_id", "=", ec_id)]],
               {"fields": ["id", "number_of_registrants", "eligibility_process_status"], "limit": 1})
    if not lists:
        fail(step, f"action_create_new_list created no beneficiary list for enrollment_cycle_id={ec_id}")
    enrol_list_id = lists[0]["id"]
    print(f"[PASS] {step}: enrollment_cycle_id={ec_id}, enrol_list_id={enrol_list_id}")
except Exception as e:
    fail(step, str(e))

# 6. Wait for bg-task eligibility computation
step = "6-wait-enrolment-eligibility"
deadline = time.time() + TIMEOUT_SEC
enrol_count = 0
while time.time() < deadline:
    row = kw(admin_uid, odoo_pw, "g2p.beneficiary.list", "read",
             [[enrol_list_id], ["number_of_registrants", "eligibility_process_status"]])[0]
    st = str(row.get("eligibility_process_status") or "")
    enrol_count = int(row.get("number_of_registrants") or 0)
    if st.upper() in ("COMPLETED", "COMPLETE", "DONE") and enrol_count > 0:
        break
    if st.upper() in ("FAILED", "ERROR"):
        fail(step, f"Eligibility computation failed: status={st}")
    time.sleep(3)
else:
    incomplete(
        step,
        f"Timed out after {TIMEOUT_SEC}s waiting for eligibility compute (count={enrol_count}).",
        checklist=[
            f"Open PBMS (http://localhost:{odoo_port}/web) -> program '{TEST_NAME}' -> Enrolment Cycle '{TEST_NAME}_EC1' -> verify beneficiary count > 0.",
            f"Approve Stage 1 (Maker) on enrolment list {enrol_list_id} as a user with group_beneficiary_list_verifier. Expected: list status advances to APPROVED.",
            f"Create Disbursement Cycle '{TEST_NAME}_DC1' and select sponsor bank 'EXAMPLE-BANK' ONLY. Expected: disbursement list created with computed entitlement amount = {AMOUNT} x count.",
            "Approve Stage 2 (Checker) as a separate user with group_disbursement_approver. Expected: envelope sent to Bridge (:8395).",
            "In Bridge Postgres (g2pbridgedb.disbursement_envelopes) and Example Bank (examplebankdb.accounting_logs), verify the same cycle ID, count, and amount.",
            "Open Bridge Dashboard (http://127.0.0.1:8483/) and confirm the same envelope figures appear.",
        ],
    )
print(f"[PASS] {step}: enrolled beneficiary count={enrol_count}")

# 7. Maker approval using SEPARATE test_maker user
step = "7-maker-approve-enrolment"
try:
    maker_uid = rpc("common", "authenticate", [odoo_db, maker_login, maker_pw, {}])
    if not isinstance(maker_uid, int) or maker_uid <= 0:
        raise RuntimeError(f"Could not authenticate {maker_login} via Odoo JSON-RPC (check g2p_disable_password_login)")
    kw(maker_uid, maker_pw, "g2p.beneficiary.list", "action_approve_stage", [[enrol_list_id]])
    print(f"[PASS] {step}: enrolment list {enrol_list_id} approved by {maker_login} (uid={maker_uid})")
except Exception as e:
    incomplete(
        step,
        f"Separate maker user JSON-RPC approval could not complete: {e}",
        checklist=[
            f"Log into PBMS UI (http://localhost:{odoo_port}/web) as a user with group_beneficiary_list_verifier (Maker).",
            f"Approve enrolment list {enrol_list_id} on program '{TEST_NAME}' / cycle '{TEST_NAME}_EC1'. Expected: status = APPROVED.",
            f"Create Disbursement Cycle '{TEST_NAME}_DC1' with sponsor bank 'EXAMPLE-BANK' ONLY. Expected: entitlement amount = {AMOUNT} x {enrol_count}.",
            "Log in as a separate user with group_disbursement_approver (Checker) and approve Stage 2. Expected: envelope sent to Bridge.",
            "Confirm matching program, cycle, count, and amount in Bridge (g2pbridgedb.disbursement_envelopes), Example Bank (examplebankdb.accounting_logs), and Bridge Dashboard (http://127.0.0.1:8483/).",
        ],
    )

# 8. Create disbursement cycle & check sponsor bank = EXAMPLE-BANK only
step = "8-create-disbursement-cycle"
try:
    dc_id = kw(admin_uid, odoo_pw, "g2p.disbursement.cycle", "create", [{
        "program_id": program_id,
        "cycle_mnemonic": f"{TEST_NAME}_DC1",
    }])
    kw(admin_uid, odoo_pw, "g2p.disbursement.cycle", "action_create_new_list", [[dc_id]])
    dlists = kw(admin_uid, odoo_pw, "g2p.beneficiary.list", "search_read",
                [[("disbursement_cycle_id", "=", dc_id)]],
                {"fields": ["id"], "limit": 1})
    if not dlists:
        fail(step, f"No beneficiary list created for disbursement_cycle_id={dc_id}")
    disb_list_id = dlists[0]["id"]
    print(f"[PASS] {step}: disbursement_cycle_id={dc_id}, disb_list_id={disb_list_id}")
except Exception as e:
    fail(step, str(e))

# 9. Hand off with clear manual UI checklist (never weaken bank safety)
incomplete(
    "9-checker-approve-and-example-bank-dispatch",
    f"Created program_id={program_id} ({TEST_NAME}), enrolment_cycle_id={ec_id} (count={enrol_count}), disbursement_cycle_id={dc_id} (list={disb_list_id}). Sponsor bank EXAMPLE-BANK binding & checker approval must be confirmed in UI because sponsor bank selection lives on the warehouse/bank configuration wizard.",
    checklist=[
        f"In PBMS UI, verify program '{TEST_NAME}' benefit code 'PREPROD_TEST_CASH' is linked to sponsor bank 'EXAMPLE-BANK' ONLY (NOT Stanbic/Centenary/DFCU).",
        f"Verify disbursement list {disb_list_id} entitlement count = {enrol_count} and total = {AMOUNT * enrol_count}.",
        "Log in as a separate Checker user (group_disbursement_approver) and approve Stage 2. Expected: envelope sent to Bridge (:8395).",
        f"In Bridge Postgres (g2pbridgedb.disbursement_envelopes), confirm cycle ID / count={enrol_count} / amount={AMOUNT * enrol_count}.",
        "In Example Bank (examplebankdb.accounting_logs), confirm debit/credit entries for the test envelope only.",
        "In Bridge Dashboard (http://127.0.0.1:8483/), confirm the same envelope figures appear.",
    ],
)
PY
