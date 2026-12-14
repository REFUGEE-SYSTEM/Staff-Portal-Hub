#!/usr/bin/env bash
set -euo pipefail

# install.sh — Fresh-machine installer for the 6-repo Refugee System.
# Reuses check-prereqs, setup-all, and smoke-all.
# Safe to re-run: if it stops partway, running it again resumes safely.
#
# Usage:
#   bash install.sh [--root <parent-dir>] [--branch <branch>] [--clone-base <url-prefix>] [--skip-smoke]
#
# Example:
#   bash install.sh --root ~/refugee-system --clone-base https://github.com/REFUGEE-SYSTEM --branch develop

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "$SCRIPT_DIR/../.." && pwd)"
BRANCH="develop"
CLONE_BASE=""
SKIP_SMOKE=0

REPOS=(
  Refugee-Registry
  Refugee-SPAR
  Refugee-G2P-Bridge
  Refugee-PBMS
  Refugee-Dashboard
  Staff-Portal-Hub
)

while [[ $# -gt 0 ]]; do
  case "$1" in
    --root) ROOT_DIR="$2"; shift 2 ;;
    --branch) BRANCH="$2"; shift 2 ;;
    --clone-base) CLONE_BASE="${2%/}"; shift 2 ;;
    --skip-smoke) SKIP_SMOKE=1; shift ;;
    -h|--help)
      sed -n '3,12p' "$0"
      exit 0
      ;;
    *) echo "Unknown option: $1" >&2; exit 2 ;;
  esac
done

mkdir -p "$ROOT_DIR"

echo "=== [install] Step 1/4: Check prerequisites ==="
if ! bash "$SCRIPT_DIR/check-prereqs" --allow-running --root "$ROOT_DIR"; then
  echo "[install] FAIL: Prerequisites check failed. Fix the items above and re-run." >&2
  exit 1
fi

echo ""
echo "=== [install] Step 2/4: Clone or verify repositories (branch: ${BRANCH}) ==="
for repo in "${REPOS[@]}"; do
  repo_dir="$ROOT_DIR/$repo"
  if [[ -d "$repo_dir/.git" || -f "$repo_dir/.git" ]]; then
    cur_branch="$(git -C "$repo_dir" branch --show-current 2>/dev/null || echo detached)"
    echo "[PASS] Repo present: ${repo} (branch: ${cur_branch})"
  elif [[ -n "$CLONE_BASE" ]]; then
    echo "[install] Cloning ${CLONE_BASE}/${repo}.git (branch: ${BRANCH}) -> ${repo_dir} ..."
    if ! git clone --branch "$BRANCH" "${CLONE_BASE}/${repo}.git" "$repo_dir"; then
      echo "[install] FAIL: Could not clone ${CLONE_BASE}/${repo}.git" >&2
      echo "          Fix: Check network/auth and --clone-base/--branch, then re-run install.sh." >&2
      exit 1
    fi
    echo "[PASS] Cloned ${repo}"
  else
    echo "[install] FAIL: Missing repo directory: ${repo_dir}" >&2
    echo "          Fix: Clone ${repo} into ${ROOT_DIR}/${repo}, or pass --clone-base <git-url-prefix>." >&2
    exit 1
  fi
done

echo ""
echo "=== [install] Step 3/4: Env files, dependency-ordered startup, migrations, grants & seeds ==="
# Note: setup-all already refuses to regenerate .env if a Postgres volume exists,
# syncs shared Keycloak admin passwords silently, brings up stacks in order,
# runs migrations/DDL/grants/seeds, provisions Keycloak SSO, and runs diagnose-environment.sh.
if ! bash "$SCRIPT_DIR/setup-all" --root "$ROOT_DIR" --skip-prereqs; then
  echo "[install] FAIL: setup-all stopped. Fix the error above and re-run:" >&2
  echo "          bash $SCRIPT_DIR/install.sh --root $ROOT_DIR" >&2
  exit 1
fi

echo ""
echo "=== [install] Step 4/4: Verify installation ==="
if [[ "$SKIP_SMOKE" -eq 0 ]]; then
  if ! bash "$SCRIPT_DIR/smoke-all" --root "$ROOT_DIR"; then
    echo "[install] FAIL: smoke-all reported failures. Run:" >&2
    echo "          bash $SCRIPT_DIR/doctor.sh --root $ROOT_DIR" >&2
    exit 1
  fi
else
  echo "[SKIP] smoke-all skipped (--skip-smoke)"
fi

echo ""
echo "=== [install] Complete ==="
echo "Start Staff-Portal-Hub UI separately:"
echo "  cd $ROOT_DIR/Staff-Portal-Hub/Portal_hub && npm ci && npm run dev"
echo "  Open http://localhost:5173 (must use localhost for Keycloak PKCE)."
