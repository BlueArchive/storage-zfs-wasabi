#!/usr/bin/env bash

######################################################################
# 6) load openzfs module and run the tests
#
# called on runner:  qemu-6-tests.sh
# called on qemu-vm: qemu-6-tests.sh $OS $2/$3
######################################################################

set -eu

BASE="${GITHUB_WORKSPACE:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)}"

function prefix() {
  local ID="$1" LINE="$2"
  local CURRENT DIFF H M S CLINE
  case "$LINE" in
    Test:*|Test\ *) ;;
    *)
      printf "vm%s: %s\n" "$ID" "$LINE"
      return
      ;;
  esac

  CURRENT=$(date +%s)
  DIFF=$((CURRENT-TSSTART))
  H=$((DIFF/3600))
  DIFF=$((DIFF-(H*3600)))
  M=$((DIFF/60))
  S=$((DIFF-(M*60)))

  # Each reader counts only its own tests.
  CTR=$((CTR+1))
  CLINE=$(printf '%s\n' "$LINE" | sed -e 's|/usr/local|/usr|g' \
    -e 's| /usr/share/zfs/zfs-tests/tests/| |g' | "$BASE/scripts/zfs-tests-color.sh")
  printf "[vm%s: %02d:%02d:%02d %4d] %s\n" \
    "$ID" "$H" "$M" "$S" "$CTR" "$CLINE"
}

# called directly on the runner
if [ -z ${1:-} ]; then
  set -o pipefail
  cd "/var/tmp"
  source env.txt
  TESTS='$HOME/zfs/.github/workflows/scripts/qemu-6-tests.sh'
  TSSTART=$(date +%s)
  declare -a test_pids log_pids

  for ((i=1; i<=VMs; i++)); do
    IP="192.168.122.1$i"
    log="vm${i}log.txt"
    : > "$log"
    ssh "zfs@$IP" "$TESTS" "$OS" "$i" "$VMs" "$CI_TYPE" >> "$log" 2>&1 &
    test_pids[i]=$!
    (
      CTR=0
      tail --pid="${test_pids[i]}" -n +1 -f "$log" |
        while IFS= read -r line; do prefix "$i" "$line"; done
    ) &
    log_pids[i]=$!
    sleep 0.13
  done

  # Wait for every guest even if a log reader exits early or SSH fails.
  status=0
  for ((i=1; i<=VMs; i++)); do
    if ! wait "${test_pids[i]}"; then
      echo "Test command on vm$i failed. See /var/tmp/vm${i}log.txt." >&2
      status=1
    fi
    if ! wait "${log_pids[i]}"; then
      echo "Could not stream vm$i test log. See /var/tmp/vm${i}log.txt." >&2
    fi
  done

  exit "$status"
fi

# this part runs inside qemu vm
export PATH="$PATH:/bin:/sbin:/usr/bin:/usr/sbin:/usr/local/sbin:/usr/local/bin"
case "$1" in
  freebsd*)
    TDIR="/usr/local/share/zfs"
    sudo kldstat -n zfs 2>/dev/null && sudo kldunload zfs
    sudo -E ./zfs/scripts/zfs.sh
    sudo mv -f /var/tmp/*.txt /tmp
    sudo newfs -U -t -L tmp /dev/vtbd1 >/dev/null
    sudo mount -o noatime /dev/vtbd1 /var/tmp
    sudo chmod 1777 /var/tmp
    sudo mv -f /tmp/*.txt /var/tmp
    ;;
  *)
    # use xfs @ /var/tmp for all distros
    TDIR="/usr/share/zfs"
    sudo -E modprobe zfs
    sudo mv -f /var/tmp/*.txt /tmp
    sudo mkfs.xfs -fq /dev/vdb
    sudo mount -o noatime /dev/vdb /var/tmp
    sudo chmod 1777 /var/tmp
    sudo mv -f /tmp/*.txt /var/tmp
    ;;
esac

# enable io_uring on el9/el10
case "$1" in
  almalinux9|almalinux10|centos-stream*)
    sudo sysctl kernel.io_uring_disabled=0 > /dev/null
    ;;
esac

# run functional testings and save exitcode
cd /var/tmp
TAGS=$2/$3
if [ "$4" == "quick" ]; then
  export RUNFILES="sanity.run"
fi
sudo dmesg -c > dmesg-prerun.txt
mount > mount.txt
df -h > df-prerun.txt
RV=0
ZTS_CI_GUEST="$1" "$TDIR/zfs-tests.sh" -vK -s 3GB -T "$TAGS" || RV=$?
df -h > df-postrun.txt
echo $RV > tests-exitcode.txt
sync
exit 0
