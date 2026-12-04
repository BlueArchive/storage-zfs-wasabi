#!/usr/bin/env bash

######################################################################
# 4) configure and build openzfs modules
######################################################################
set -eu

echo "Build modules in QEMU machine"

# Bring our VM back up and copy over ZFS source
SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
"$SCRIPT_DIR/qemu-prepare-for-build.sh"

# Build options expand locally; the quoted $HOME expands on the guest.
# shellcheck disable=SC2029
ssh zfs@vm0 '$HOME/zfs/.github/workflows/scripts/qemu-4-build-vm.sh' "$@"
