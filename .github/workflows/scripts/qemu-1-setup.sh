#!/usr/bin/env bash

######################################################################
# 1) setup qemu instance on action runner
######################################################################

set -eu

# install needed packages
export DEBIAN_FRONTEND="noninteractive"
sudo apt-get -y update
sudo apt-get install -y axel cloud-image-utils curl gdisk libvirt-daemon-system \
  qemu-system-x86 qemu-utils virtinst xz-utils \
  "linux-modules-extra-$(uname -r)" zfsutils-linux

# generate ssh keys
rm -f ~/.ssh/id_ed25519
ssh-keygen -t ed25519 -f ~/.ssh/id_ed25519 -q -N ""

# not needed
sudo systemctl stop docker.socket
sudo systemctl stop multipathd.socket

sudo modprobe loop
sudo modprobe zfs

# Prepare swap and the first pool device. Newer runners may have no
# Azure resource disk; never substitute an arbitrary physical disk.
sudo swapoff -a
DISK="/dev/disk/cloud/azure_resource"
if [ -b "$DISK" ]; then
  if mountpoint -q /mnt; then
    sudo umount -l /mnt
  fi
  sudo sed -e "s|^$DISK-part1.*||g" -i /etc/fstab
  if [ -b "$DISK-part1" ]; then
    sudo wipefs -aq "$DISK-part1"
  fi
  sudo systemctl daemon-reload

  sudo sgdisk --zap-all "$DISK"
  sudo sgdisk -p \
   -n 1:0:+16G -c 1:"swap" \
   -n 2:0:0    -c 2:"tests" \
   "$DISK"
  sync
  sleep 1

  SWAP="$DISK-part1"
  SSD1="$DISK-part2"
else
  echo "No Azure resource disk; using file-backed QEMU storage."
  # These SDKs are unused by the host, which builds ZFS inside guests.
  sudo rm -rf /usr/local/lib/android /usr/share/dotnet \
    /opt/ghc /usr/local/.ghcup
  # Reserve 16 GiB swap, 12 GiB for SSD2, and 8 GiB for host/log growth.
  AVAILABLE_GIB=$(df -B1 --output=avail / | \
    awk 'NR == 2 { print int($1 / 1073741824) }')
  POOL_GIB=$((AVAILABLE_GIB - 16 - 12 - 8))
  if [ "$POOL_GIB" -lt 12 ]; then
    echo "Insufficient root space for QEMU: ${AVAILABLE_GIB} GiB available;" \
      "need 48 GiB." >&2
    df -h /
    exit 1
  fi
  echo "Allocating ${POOL_GIB} GiB primary pool device and 12 GiB secondary."
  SWAP="/swapfile.qemu"
  sudo install -m 600 /dev/null "$SWAP"
  sudo fallocate -l 16G "$SWAP"
  sudo fallocate -l "${POOL_GIB}G" /test.ssd1
  SSD1=$(sudo losetup -b 4096 -f /test.ssd1 --show)
fi

# swap with same size as RAM (16GiB)
sudo mkswap "$SWAP"
sudo swapon "$SWAP"

# JBOD 2xdisk for OpenZFS storage (test vm's)
sudo fallocate -l 12G /test.ssd2
SSD2=$(sudo losetup -b 4096 -f /test.ssd2 --show)

# adjust zfs module parameter and create pool
exec 1>/dev/null
ARC_MIN=$((1024*1024*256))
ARC_MAX=$((1024*1024*512))
echo $ARC_MIN | sudo tee /sys/module/zfs/parameters/zfs_arc_min
echo $ARC_MAX | sudo tee /sys/module/zfs/parameters/zfs_arc_max
echo 1 | sudo tee /sys/module/zfs/parameters/zvol_use_blk_mq
sudo zpool create -f -o ashift=12 zpool "$SSD1" "$SSD2" -O relatime=off \
  -O atime=off -O xattr=sa -O compression=lz4 -O sync=disabled \
  -O redundant_metadata=most -O mountpoint=/mnt/tests

# Some runners have only NVMe/loop devices or no tunable schedulers.
for i in /sys/block/*/queue/scheduler; do
  [ -f "$i" ] || continue
  if grep -qw none "$i"; then
    echo "none" | sudo tee "$i"
  fi
done
