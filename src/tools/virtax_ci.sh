#!/usr/bin/env bash
# Spawn an ephemeral OVH Virtax CoW x86_64 VM (~0.9s boot) from golden disk
# dsk_119ae31e5e053cc3a1c3, clone a branch of Wolframko/dota2.c, run full build +
# tests + fuzz + benchmarks, and tear down the VM automatically.
#
# Usage:
#   src/tools/virtax_ci.sh [branch=main] [cpus=4] [mem=4G] [ssh_host=root@137.74.95.221]
set -euo pipefail

BRANCH="${1:-main}"
CPUS="${2:-4}"
MEM="${3:-4G}"
SSH_HOST="${4:-root@137.74.95.221}"
GOLDEN_DISK="${VIRTAX_GOLDEN_DISK:-dsk_119ae31e5e053cc3a1c3}"
NET_ID="${VIRTAX_NET_ID:-net_66d7b58ed4f948c2579d}"
RUN_TAG="ci-$(date +%s)-$$"

ssh -o ConnectTimeout=10 "$SSH_HOST" bash -s -- "$BRANCH" "$CPUS" "$MEM" "$GOLDEN_DISK" "$NET_ID" "$RUN_TAG" <<'REMOTE'
set -euo pipefail
BRANCH="$1"; CPUS="$2"; MEM="$3"; GOLDEN="$4"; NET="$5"; TAG="$6"
source /root/.virtax-env

DISK_ID=$(vx disk copy "$GOLDEN" --name "${TAG}-disk" -o json | python3 -c "import sys,json; print(json.load(sys.stdin)['id'])")
VM_ID=$(vx machine create --wait --name "${TAG}-vm" --cpus "$CPUS" --memory "$MEM" \
  --net "eth0=${NET}" --command /bin/sleep -- "$DISK_ID" infinity \
  -o json | python3 -c "import sys,json; print(json.load(sys.stdin)['id'])")

cleanup() {
  vx machine stop "$VM_ID" >/dev/null 2>&1 || true
  vx machine rm "$VM_ID" >/dev/null 2>&1 || true
  vx disk rm "$DISK_ID" >/dev/null 2>&1 || true
}
trap cleanup EXIT

echo "[virtax-ci] Booted $VM_ID ($CPUS vCPU / $MEM) on branch=$BRANCH"
vx machine exec "$VM_ID" -- bash -lc "
set -euo pipefail
rm -rf /tmp/dota2.c
git clone --depth 1 --branch '$BRANCH' https://github.com/Wolframko/dota2.c.git /tmp/dota2.c
cd /tmp/dota2.c
make -j$CPUS cpu test bench fuzz
./build/test_sim
./build/fuzz_sim --all-modes --envs 64 --steps 400
./build/bench_cpu
"
echo "[virtax-ci] PASS on $BRANCH ($VM_ID)"
REMOTE
