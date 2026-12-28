#!/usr/bin/env bash

# Helper script to run after installing dependencies.  This brings the VM back
# up and copies over the zfs source directory.
set -eu

BASE="${GITHUB_WORKSPACE:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)}"

echo "Build modules in QEMU machine"
sudo virsh start openzfs
"$BASE/.github/workflows/scripts/qemu-wait-for-vm.sh" vm0
# Copy contents into the fixed guest directory, regardless of checkout name.
rsync -ar -- "$BASE/" zfs@vm0:./zfs/
