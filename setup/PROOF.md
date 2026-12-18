# Proof & Verification Guide (Spare Machine / VM)

**Status on current development laptop:** None of the end-to-end flows below have been executed against a clean install on this machine (disk is at ~97% full and the live stack must not be disturbed). Do **not** treat any scenario as verified until it has been run on a separate machine/VM with **≥ 16 GiB RAM** and **≥ 40 GiB free disk**.

All setup scripts live in **`Staff-Portal-Hub/setup/`** (no separate `refugee-setup` repo).

---

## 0. How the VM Gets the Code (`git bundle`)

### Branch Expectations Before vs. After Merge
- **Before `failures-and-fixes` is merged into `develop`:** pass `--branch failures-and-fixes` to `install.sh` and `update.sh`.
- **After `failures-and-fixes` is merged into `develop`:** omit `--branch` (both default to `develop`).
- **`Refugee-Registry`:** out of scope for our fixes — always uses `origin/develop` (`3945d1b`).

### On This Machine (Create Bundles — Read-Only)
```bash
OUT=~/refugee-bundles
mkdir -p "$OUT"
WT=/home/vilbertraj/work/REFUGEE-PROJECT-preprod

for r in Refugee-Registry Refugee-PBMS Refugee-G2P-Bridge Refugee-SPAR Refugee-Dashboard Staff-Portal-Hub; do
  git -C "$WT/$r" bundle create "$OUT/${r}.bundle" failures-and-fixes
done
ls -lh "$OUT"
```

Transfer `~/refugee-bundles/` to the spare VM (e.g. via `scp`, USB, or shared folder).

### On the Spare VM (Restore From Bundles)
```bash
mkdir -p ~/refugee-clean-test && cd ~/refugee-clean-test
BUNDLES=~/refugee-bundles

for r in Refugee-Registry Refugee-PBMS Refugee-G2P-Bridge Refugee-SPAR Refugee-Dashboard Staff-Portal-Hub; do
  git clone -b failures-and-fixes "$BUNDLES/${r}.bundle" "$r"
done
```

---

## 1. Fresh Install (Run 1)

```bash
cd ~/refugee-clean-test
bash Staff-Portal-Hub/setup/install.sh --branch failures-and-fixes 2>&1 | tee 01-install-run1.log
```

## 2. Second Install Run (Idempotency)

```bash
bash Staff-Portal-Hub/setup/install.sh --branch failures-and-fixes 2>&1 | tee 02-install-run2.log
```

Expected: exits `0`, does not regenerate any existing `.env` password, leaves databases intact.

## 3. Update From an Older Commit (Spare VM Only)

Keep `Refugee-Dashboard` on its expected branch (`failures-and-fixes`) and move **that branch** back one commit, keeping `origin` pointing at its bundle/remote containing the latest commit:

```bash
cd ~/refugee-clean-test/Refugee-Dashboard
git rev-parse HEAD > /tmp/dash-target-sha.txt
# Only on the spare VM! Keeps branch name 'failures-and-fixes' and moves it back 1 commit:
git reset --hard HEAD~1
cd ~/refugee-clean-test

bash Staff-Portal-Hub/setup/update.sh --branch failures-and-fixes --dry-run 2>&1 | tee 03-update-dryrun.log
bash Staff-Portal-Hub/setup/update.sh --branch failures-and-fixes 2>&1 | tee 04-update.log
```

Note: `update.sh` automatically re-execs from a temporary copy before pulling `Staff-Portal-Hub` so self-updates cannot break bash mid-run.

## 4. Program and Cycle Test (EXAMPLE-BANK Only)

```bash
bash Staff-Portal-Hub/setup/test-program-cycle.sh --test-env --i-confirm-example-bank-only 2>&1 | tee 05-program-cycle.log
```

Expected exit codes: `0` = PASS, `1` = FAIL (exact step printed), `3` = INCOMPLETE (prints exact manual UI checklist + expected results for remaining steps; never falsely reports PASS).

## 5. `doctor.sh` With a Service Deliberately Stopped

```bash
docker stop refugee-spar-spar-mapper-api-1
bash Staff-Portal-Hub/setup/doctor.sh --report 06-doctor-stopped.txt || true
docker start refugee-spar-spar-mapper-api-1
```

Expected: `doctor.sh` keeps checking all remaining services, flags `refugee-spar-spar-mapper-api-1` and `SPAR Mapper API /ping` with cause & fix, and writes a redacted report file.

---

## Logs to Send Back

- `01-install-run1.log`
- `02-install-run2.log`
- `03-update-dryrun.log`
- `04-update.log`
- `05-program-cycle.log`
- `06-doctor-stopped.txt`
- Output of: `uname -a && docker --version && docker compose version && node -v && free -h && df -h .`
- Confirmation of interactive SSO login at `http://localhost:5173` (Registry, PBMS, all 3 Dashboards).
