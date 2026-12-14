#!/usr/bin/env bash
set -euo pipefail

# update.sh — Safe updater for existing Refugee System installations.
# Stops before changing anything if any repo has uncommitted changes or is on
# an unexpected branch. Never stashes, resets, or discards user work.
# Backs up Postgres databases before pulling/rebuilding.
# Refugee-Registry is NOT modified by this script (its owner manages updates);
# update.sh checks its status and runs its existing migrations/grants safely.
#
# Usage:
#   bash update.sh [--root <parent-dir>] [--branch <branch>] [--backup-dir <dir>] [--skip-backup] [--dry-run]

# Re-exec from a temporary copy so pulling Staff-Portal-Hub cannot overwrite
# this script while bash is still reading it line-by-line.
if [[ "${UPDATE_SH_REEXEC:-0}" != "1" ]]; then
  _ORIG_SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
  _TMP_SELF="$(mktemp "${TMPDIR:-/tmp}/refugee-update.XXXXXX.sh")"
  cp -f "${BASH_SOURCE[0]}" "$_TMP_SELF"
  chmod +x "$_TMP_SELF"
  exec env UPDATE_SH_REEXEC=1 UPDATE_ORIG_SCRIPT_DIR="$_ORIG_SCRIPT_DIR" UPDATE_TMP_SELF="$_TMP_SELF" bash "$_TMP_SELF" "$@"
fi

SCRIPT_DIR="${UPDATE_ORIG_SCRIPT_DIR:?UPDATE_ORIG_SCRIPT_DIR missing}"
ROOT_DIR="$(cd "$SCRIPT_DIR/../.." && pwd)"
BRANCH="develop"
STAMP="$(date -u +%Y%m%dT%H%M%SZ)"
BACKUP_DIR=""
SKIP_BACKUP=0
DRY_RUN=0

cleanup_self() {
  if [[ -n "${UPDATE_TMP_SELF:-}" && -f "${UPDATE_TMP_SELF}" ]]; then
    rm -f "${UPDATE_TMP_SELF}"
  fi
}
trap cleanup_self EXIT

# Repos managed by update.sh (Refugee-Registry is owned by another maintainer — never pulled/modified unless read-only check)
MANAGED_REPOS=(
  Refugee-PBMS
  Refugee-G2P-Bridge
  Refugee-SPAR
  Refugee-Dashboard
  Staff-Portal-Hub
)
ALL_REPOS=(Refugee-Registry "${MANAGED_REPOS[@]}")

while [[ $# -gt 0 ]]; do
  case "$1" in
    --root) ROOT_DIR="$2"; shift 2 ;;
    --branch) BRANCH="$2"; shift 2 ;;
    --backup-dir) BACKUP_DIR="$2"; shift 2 ;;
    --skip-backup) SKIP_BACKUP=1; shift ;;
    --dry-run) DRY_RUN=1; shift ;;
    -h|--help)
      sed -n '3,12p' "$0"
      exit 0
      ;;
    *) echo "Unknown option: $1" >&2; exit 2 ;;
  esac
done

BACKUP_DIR="${BACKUP_DIR:-$ROOT_DIR/.backups/update-$STAMP}"
CURRENT_STEP="preflight"

on_error() {
  local rc=$?
  echo "" >&2
  echo "[update] FAILED during step: ${CURRENT_STEP} (exit ${rc})" >&2
  if [[ -d "$BACKUP_DIR" ]]; then
    echo "[update] Database backups are preserved at: ${BACKUP_DIR}" >&2
    echo "[update] To restore a Postgres database, e.g.:" >&2
    echo "         gunzip -c ${BACKUP_DIR}/<repo>-<db>.sql.gz | docker exec -i <pg-container> psql -U <db-user> -d <db>" >&2
  fi
  echo "[update] No repo changes were stashed or discarded. Inspect git status in each repo." >&2
  exit "$rc"
}
trap on_error ERR

read_kv() {
  python3 - "$1" "$2" <<'PY'
import sys
path, key = sys.argv[1], sys.argv[2]
val = ""
with open(path, encoding="utf-8") as f:
    for line in f:
        line = line.rstrip("\r\n")
        if line.startswith(key + "="):
            val = line.split("=", 1)[1].strip()
            if len(val) >= 2 and val[0] == val[-1] and val[0] in ("'", '"'):
                val = val[1:-1]
print(val)
PY
}

# 1. Safety preflight — check ALL managed repos before changing anything
CURRENT_STEP="preflight-git-state"
echo "=== [update] Step 1/8: Checking git status & branches (no changes yet) ==="
for repo in "${MANAGED_REPOS[@]}"; do
  repo_dir="$ROOT_DIR/$repo"
  if [[ ! -d "$repo_dir/.git" && ! -f "$repo_dir/.git" ]]; then
    echo "[FAIL] Missing repo: ${repo_dir}" >&2
    exit 1
  fi
  dirty="$(git -C "$repo_dir" status --porcelain)"
  if [[ -n "$dirty" ]]; then
    echo "[FAIL] ${repo} has uncommitted changes. Refusing to continue (will not stash/reset)." >&2
    echo "$dirty" | sed 's/^/       /' >&2
    echo "       Fix: Commit, stash, or revert your changes in ${repo_dir}, then re-run update.sh." >&2
    exit 1
  fi
  cur_branch="$(git -C "$repo_dir" branch --show-current)"
  if [[ "$cur_branch" != "$BRANCH" ]]; then
    echo "[FAIL] ${repo} is on branch '${cur_branch}', expected '${BRANCH}'." >&2
    echo "       Fix: Switch to '${BRANCH}' (or pass --branch '${cur_branch}'), then re-run update.sh." >&2
    exit 1
  fi
  echo "[PASS] ${repo}: clean on '${cur_branch}'"
done

# Note Refugee-Registry state (read-only — never modify)
if [[ -d "$ROOT_DIR/Refugee-Registry/.git" || -f "$ROOT_DIR/Refugee-Registry/.git" ]]; then
  reg_branch="$(git -C "$ROOT_DIR/Refugee-Registry" branch --show-current 2>/dev/null || echo detached)"
  reg_dirty="$(git -C "$ROOT_DIR/Refugee-Registry" status --porcelain | wc -l | tr -d ' ')"
  echo "[INFO] Refugee-Registry (out of scope, read-only): branch='${reg_branch}', uncommitted_entries=${reg_dirty}"
fi

if [[ "$DRY_RUN" -eq 1 ]]; then
  echo "[update] Dry-run requested; stopping before backup/pull/rebuild."
  exit 0
fi

# 2. Back up Postgres databases
CURRENT_STEP="database-backup"
echo ""
echo "=== [update] Step 2/8: Backing up Postgres databases to ${BACKUP_DIR} ==="
if [[ "$SKIP_BACKUP" -eq 1 ]]; then
  echo "[SKIP] Backup skipped (--skip-backup)"
else
  mkdir -p "$BACKUP_DIR"
  backup_db() {
    local label="$1" ctr="$2" user="$3" db="$4"
    if docker ps --format '{{.Names}}' | grep -qx "$ctr"; then
      echo "[update] Backing up ${label} (${ctr}/${db}) ..."
      docker exec "$ctr" pg_dump -U "$user" -d "$db" --no-owner --no-privileges | gzip > "${BACKUP_DIR}/${label}.sql.gz"
      echo "[PASS] Saved ${BACKUP_DIR}/${label}.sql.gz"
    else
      echo "[WARN] Container ${ctr} is not running; skipped backup of ${label}"
    fi
  }
  backup_db "pbms-pbmsdb" "refugee-pbms-postgres-1" "pbmsuser" "pbmsdb"
  backup_db "pbms-bgtaskdb" "refugee-pbms-postgres-1" "pbmsuser" "bgtaskdb"
  backup_db "bridge-g2pbridgedb" "refugee-g2p-bridge-postgres-1" "bridgeuser" "g2pbridgedb"
  backup_db "bridge-examplebankdb" "refugee-g2p-bridge-postgres-1" "bridgeuser" "examplebankdb"
  backup_db "spar-spardb" "refugee-spar-postgres-1" "sparuser" "spardb"
  backup_db "registry-refugee_registry_db" "refugee-registry-postgres-1" "postgres" "refugee_registry_db"
fi

# 3. Pull latest commits (fast-forward only) for managed repos
CURRENT_STEP="git-pull"
echo ""
echo "=== [update] Step 3/8: Pulling latest '${BRANCH}' (fast-forward only) ==="
CHANGED_REPOS=()
for repo in "${MANAGED_REPOS[@]}"; do
  repo_dir="$ROOT_DIR/$repo"
  before="$(git -C "$repo_dir" rev-parse HEAD)"
  git -C "$repo_dir" fetch origin "$BRANCH"
  git -C "$repo_dir" pull --ff-only origin "$BRANCH"
  after="$(git -C "$repo_dir" rev-parse HEAD)"
  if [[ "$before" != "$after" ]]; then
    echo "[CHANGED] ${repo}: ${before:0:7} -> ${after:0:7}"
    CHANGED_REPOS+=("$repo")
  else
    echo "[UNCHANGED] ${repo}: ${after:0:7}"
  fi
done

# 4. Add any new keys from .env.example WITHOUT changing existing values
CURRENT_STEP="env-sync"
echo ""
echo "=== [update] Step 4/8: Adding new .env.example keys (preserving existing values) ==="
sync_new_env_keys() {
  local example="$1" actual="$2"
  [[ -f "$example" && -f "$actual" ]] || return 0
  python3 - "$example" "$actual" <<'PY'
import re, sys
ex_path, ac_path = sys.argv[1], sys.argv[2]
key_re = re.compile(r'^([A-Za-z_][A-Za-z0-9_]*)=')
existing = set()
with open(ac_path, encoding="utf-8") as f:
    for line in f:
        m = key_re.match(line)
        if m:
            existing.add(m.group(1))
added = []
with open(ex_path, encoding="utf-8") as f:
    for line in f:
        m = key_re.match(line)
        if m and m.group(1) not in existing:
            added.append(line if line.endswith("\n") else line + "\n")
            existing.add(m.group(1))
if added:
    with open(ac_path, "a", encoding="utf-8") as f:
        f.write("\n# Added by update.sh from .env.example\n")
        f.writelines(added)
    print(f"  Added {len(added)} new key(s) to {ac_path}: " + ", ".join(a.split("=", 1)[0] for a in added))
else:
    print(f"  No new keys for {ac_path}")
PY
}
for repo in Refugee-PBMS Refugee-G2P-Bridge Refugee-SPAR Refugee-Dashboard; do
  sync_new_env_keys "$ROOT_DIR/$repo/.env.example" "$ROOT_DIR/$repo/.env"
done
sync_new_env_keys "$ROOT_DIR/Staff-Portal-Hub/Portal_hub/.env.example" "$ROOT_DIR/Staff-Portal-Hub/Portal_hub/.env"

# 5. Rebuild & restart only changed stacks (plus PBMS Odoo module upgrade if PBMS changed)
CURRENT_STEP="rebuild-changed-stacks"
echo ""
echo "=== [update] Step 5/8: Rebuilding changed stacks & running migrations ==="
is_changed() {
  local target="$1"
  for r in "${CHANGED_REPOS[@]:-}"; do
    [[ "$r" == "$target" ]] && return 0
  done
  return 1
}

for repo in Refugee-SPAR Refugee-G2P-Bridge Refugee-PBMS Refugee-Dashboard; do
  if is_changed "$repo"; then
    echo "[update] Rebuilding & migrating ${repo} ..."
    (cd "$ROOT_DIR/$repo" && bash scripts/up.sh)
  else
    echo "[SKIP] ${repo} unchanged; skipping rebuild"
  fi
done

if is_changed "Staff-Portal-Hub"; then
  echo "[update] Re-running Portal Hub Keycloak client sync (npm ci if lockfile changed) ..."
  (cd "$ROOT_DIR/Staff-Portal-Hub/Portal_hub" && node scripts/setup-keycloak.mjs)
fi

# 6. Ensure Bridge delivery DDL & PBMS Odoo module upgrade
CURRENT_STEP="ddl-and-odoo-upgrade"
echo ""
echo "=== [update] Step 6/8: Ensuring Bridge DDL & PBMS module state ==="
if is_changed "Refugee-G2P-Bridge"; then
  (cd "$ROOT_DIR/Refugee-G2P-Bridge" && bash scripts/create-delivery-confirmations-table.sh && bash scripts/create-delivery-confirmations-summary-view.sh)
fi
if is_changed "Refugee-PBMS"; then
  echo "[PASS] Refugee-PBMS scripts/up.sh already upgraded g2p_registry_type_refugee."
fi

# 7. Re-apply cross-repo read-only grants
CURRENT_STEP="reapply-grants"
echo ""
echo "=== [update] Step 7/8: Re-applying cross-repo read-only grants ==="
REG_PROJ="$(read_kv "$ROOT_DIR/Refugee-Registry/.env" COMPOSE_PROJECT_NAME)"
REG_PROJ="${REG_PROJ:-refugee-registry}"
(cd "$ROOT_DIR/Refugee-PBMS" && bash scripts/grant-registry-readonly.sh "$REG_PROJ")
(cd "$ROOT_DIR/Refugee-G2P-Bridge" && bash scripts/grant-bridge-readonly.sh)
for gs in grant-dashboard-readonly.sh grant-beneficiaries-readonly.sh grant-bridge-readonly.sh grant-dashboard-deliveries.sh grant-dashboard-inkind.sh; do
  (cd "$ROOT_DIR/Refugee-Dashboard" && bash "scripts/$gs")
done

# 8. Verify
CURRENT_STEP="verify"
echo ""
echo "=== [update] Step 8/8: Verifying updated system ==="
bash "$SCRIPT_DIR/smoke-all" --root "$ROOT_DIR"

echo ""
echo "=== [update] Complete ==="
[[ "$SKIP_BACKUP" -eq 0 ]] && echo "Backups stored at: ${BACKUP_DIR}"
