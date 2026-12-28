#!/usr/bin/env bash

######################################################################
# 2) start qemu with some operating system, init via cloud-init
######################################################################

set -euo pipefail

# short name used in zfs-qemu.yml
OS="$1"

# OS variant (virt-install --os-variant list)
OSv=$OS

FREEBSD_IMAGE_URL=""
FREEBSD_SRC_URL=""

# Ubuntu mirrors
UBMIRROR="https://cloud-images.ubuntu.com"
#UBMIRROR="https://mirrors.cloud.tencent.com/ubuntu-cloud-images"
#UBMIRROR="https://mirror.citrahost.com/ubuntu-cloud-images"

# default nic model for vm's
NIC="virtio"

case "$OS" in
  almalinux8)
    OSNAME="AlmaLinux 8"
    URL="https://repo.almalinux.org/almalinux/8/cloud/x86_64/images/AlmaLinux-8-GenericCloud-latest.x86_64.qcow2"
    ;;
  almalinux9)
    OSNAME="AlmaLinux 9 (9.8 kernel)"
    # Keep a kernel with the dentry layout this branch uses.
    URL="https://repo.almalinux.org/vault/9.8/cloud/x86_64/images/AlmaLinux-9-GenericCloud-9.8-20261112.x86_64.qcow2"
    ;;
  almalinux10)
    OSNAME="AlmaLinux 10 (10.1 kernel)"
    OSv="almalinux9"
    # Keep a kernel with the VFS interfaces this branch uses.
    URL="https://repo.almalinux.org/vault/10.1/cloud/x86_64/images/AlmaLinux-10-GenericCloud-10.1-20251125.0.x86_64.qcow2"
    ;;
  archlinux)
    OSNAME="Archlinux"
    URL="https://geo.mirror.pkgbuild.com/images/latest/Arch-Linux-x86_64-cloudimg.qcow2"
    ;;
  centos-stream10)
    OSNAME="CentOS Stream 10"
    # TODO: #16903 Overwrite OSv to stream9 for virt-install until it's added to osinfo
    OSv="centos-stream9"
    URL="https://cloud.centos.org/centos/10-stream/x86_64/images/CentOS-Stream-GenericCloud-10-latest.x86_64.qcow2"
    ;;
  centos-stream9)
    OSNAME="CentOS Stream 9"
    URL="https://cloud.centos.org/centos/9-stream/x86_64/images/CentOS-Stream-GenericCloud-9-latest.x86_64.qcow2"
    ;;
  debian11)
    OSNAME="Debian 11"
    URL="https://cloud.debian.org/images/cloud/bullseye/latest/debian-11-generic-amd64.qcow2"
    ;;
  debian12)
    OSNAME="Debian 12"
    URL="https://cloud.debian.org/images/cloud/bookworm/latest/debian-12-generic-amd64.qcow2"
    ;;
  fedora41)
    OSNAME="Fedora 41"
    OSv="fedora-unknown"
    # This release image is retained in Fedora's archive.
    URL="https://archives.fedoraproject.org/pub/archive/fedora/linux/releases/41/Cloud/x86_64/images/Fedora-Cloud-Base-Generic-41-1.4.x86_64.qcow2"
    ;;
  fedora42)
    OSNAME="Fedora 42"
    OSv="fedora-unknown"
    URL="https://archives.fedoraproject.org/pub/archive/fedora/linux/releases/42/Cloud/x86_64/images/Fedora-Cloud-Base-Generic-42-1.1.x86_64.qcow2"
    ;;
  freebsd14-5r|freebsd14-5s|freebsd15-2r)
    channel=releases
    case "$OS" in
      freebsd14-5r) release=14.5-RELEASE ;;
      freebsd14-5s) release=14.5-STABLE; channel=snapshots ;;
      freebsd15-2r) release=15.2-RELEASE ;;
    esac
    OSNAME="FreeBSD $release"
    OSv="freebsd14.0"
    mirror="https://download.freebsd.org/$channel"
    FREEBSD_IMAGE_URL="$mirror/CI-IMAGES/$release/amd64/Latest/FreeBSD-$release-amd64-BASIC-CI-ufs.raw.xz"
    FREEBSD_SRC_URL="$mirror/amd64/$release/src.txz"
    ;;
  tumbleweed)
    OSNAME="openSUSE Tumbleweed"
    OSv="opensusetumbleweed"
    MIRROR="http://opensuse-mirror-gce-us.susecloud.net"
    URL="$MIRROR/tumbleweed/appliances/openSUSE-MicroOS.x86_64-OpenStack-Cloud.qcow2"
    ;;
  ubuntu22)
    OSNAME="Ubuntu 22.04"
    OSv="ubuntu22.04"
    URL="$UBMIRROR/jammy/current/jammy-server-cloudimg-amd64.img"
    ;;
  ubuntu24)
    OSNAME="Ubuntu 24.04"
    OSv="ubuntu24.04"
    URL="$UBMIRROR/noble/current/noble-server-cloudimg-amd64.img"
    ;;
  *)
    echo "Wrong value for OS variable!"
    exit 111
    ;;
esac

# environment file
ENV="/var/tmp/env.txt"
echo "ENV=$ENV" >> $ENV

# result path
echo 'RESPATH="/var/tmp/test_results"' >> $ENV

echo "NIC=$NIC" >> $ENV

# freebsd15 -> used in zfs-qemu.yml
echo "OS=$OS" >> $ENV

# freebsd14.0 -> used for virt-install
echo "OSv=\"$OSv\"" >> $ENV

# FreeBSD 15 (Current) -> used for summary
echo "OSNAME=\"$OSNAME\"" >> $ENV

# default vm count for testings
VMs=2
echo "VMs=\"$VMs\"" >> $ENV

# default cpu count for testing vm's
CPU=2
echo "CPU=\"$CPU\"" >> $ENV

sudo mkdir -p "/mnt/tests"
sudo chown -R $(whoami) /mnt/tests

if [ -n "$FREEBSD_IMAGE_URL" ]; then
  IMG="/mnt/tests/freebsd.raw.xz"
  KSRC="/mnt/tests/freebsd-src.txz"
  echo "Loading image $FREEBSD_IMAGE_URL ..."
  curl --fail --location --silent --show-error --retry 3 -o "$IMG" "$FREEBSD_IMAGE_URL"
  curl --fail --location --silent --show-error --retry 3 -o "$KSRC" "$FREEBSD_SRC_URL"
else
  IMG="/mnt/tests/cloudimg.qcow2"
  echo "Loading image $URL ..."
  time axel -q -o "$IMG" "$URL"
fi

DISK="/dev/zvol/zpool/openzfs"
FORMAT="raw"
volume_options=()
if [[ "$OS" == ubuntu24 ]]; then
  # The runner's zvol_id can mistake Noble's partition 16 for the
  # whole disk. Only expose the whole zvol to the host (OpenZFS #15904).
  volume_options=(-o volmode=dev)
fi
sudo zfs create -ps -b 64k -V 80g "${volume_options[@]}" zpool/openzfs
while true; do test -b $DISK && break; sleep 1; done
echo "Importing VM image to zvol..."
if [ -n "$FREEBSD_IMAGE_URL" ]; then
  xz -dc "$IMG" | sudo dd of="$DISK" bs=4M
else
  sudo qemu-img dd -f qcow2 -O raw if="$IMG" of="$DISK" bs=4M
fi
rm -f "$IMG"

if [[ "$OS" == ubuntu24 ]]; then
  sudo udevadm settle --timeout=15
  if [[ $(lsblk -dn -o TYPE "$DISK") != disk ]]; then
    echo "Noble boot volume does not resolve to a whole disk: $DISK" >&2
    ls -l "$DISK" >&2
    exit 1
  fi
fi

PUBKEY=$(cat ~/.ssh/id_ed25519.pub)
if [ -n "$FREEBSD_IMAGE_URL" ]; then
  cat <<EOF > /tmp/user-data
#cloud-config

hostname: $OS
disable_root: false
ssh_pwauth: false
users:
  - name: root
    ssh_authorized_keys:
      - $PUBKEY
EOF
else
  cat <<EOF > /tmp/user-data
#cloud-config

fqdn: $OS

users:
- name: root
  shell: $BASH
- name: zfs
  sudo: ALL=(ALL) NOPASSWD:ALL
  shell: $BASH
  ssh_authorized_keys:
    - $PUBKEY

growpart:
  mode: auto
  devices: ['/']
  ignore_growroot_disabled: false
EOF
fi

sudo virsh net-update default add ip-dhcp-host \
  "<host mac='52:54:00:83:79:00' ip='192.168.122.10'/>" --live --config

sudo virt-install \
  --os-variant $OSv \
  --name "openzfs" \
  --cpu host-passthrough \
  --virt-type=kvm --hvm \
  --vcpus=4,sockets=1 \
  --memory $((1024*12)) \
  --memballoon model=virtio \
  --graphics none \
  --serial file,path=/var/tmp/qemu-vm0-console.log \
  --network bridge=virbr0,model=$NIC,mac='52:54:00:83:79:00' \
  --cloud-init user-data=/tmp/user-data \
  --disk $DISK,bus=virtio,cache=none,format=$FORMAT,driver.discard=unmap \
  --import --noautoconsole >/dev/null

# enable KSM on Linux
if [ -z "$FREEBSD_IMAGE_URL" ]; then
  sudo virsh dommemstat --domain "openzfs" --period 5
  sudo virsh node-memory-tune 100 50 1
  echo 1 | sudo tee /sys/kernel/mm/ksm/run > /dev/null
fi

# Give the VMs hostnames so we don't have to refer to them with
# hardcoded IP addresses.
#
# vm0:          Initial VM we install dependencies and build ZFS on.
# vm1..2        Testing VMs
for ((i=0; i<=VMs; i++)); do
  echo "192.168.122.1$i vm$i" | sudo tee -a /etc/hosts
done

# in case the directory isn't there already
mkdir -p $HOME/.ssh

cat <<EOF >> $HOME/.ssh/config
# no questions please
StrictHostKeyChecking no

# small timeout, used in while loops later
ConnectTimeout 1
EOF

if [ -n "$FREEBSD_IMAGE_URL" ]; then
  # Bootstrap the guest with key-only access on the private QEMU network.
  for attempt in {1..45}; do
    if ssh -o BatchMode=yes root@vm0 true 2>/dev/null; then
      break
    fi
    sleep 2
  done

  ssh -o BatchMode=yes root@vm0 \
    'env ASSUME_ALWAYS_YES=yes pkg install -y bash sudo ca_root_nss net/cloud-init'
  ssh root@vm0 'sysrc cloudinit_enable=YES &&
    pw add user zfs -m -w no -s /usr/local/bin/bash &&
    install -d -m 700 -o zfs -g zfs /home/zfs/.ssh &&
    printf "%s\n" "zfs ALL=(ALL:ALL) NOPASSWD: ALL" >> /usr/local/etc/sudoers'
  scp ~/.ssh/id_ed25519.pub root@vm0:/home/zfs/.ssh/authorized_keys
  scp "$KSRC" root@vm0:/tmp/src.txz
  ssh root@vm0 'chown zfs:zfs /home/zfs/.ssh/authorized_keys &&
    chmod 600 /home/zfs/.ssh/authorized_keys &&
    tar -C / -xf /tmp/src.txz &&
    rm /tmp/src.txz'
  rm -f "$KSRC"
fi
