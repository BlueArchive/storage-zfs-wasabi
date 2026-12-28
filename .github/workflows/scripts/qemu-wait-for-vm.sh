#!/bin/bash
#
# Wait for a VM to boot up and become active.  This is used in a number of our
# scripts.
#
# $1: VM hostname
# $2: maximum seconds to wait (default: 120)

host=$1
domain=$host
if [[ "$host" == vm0 ]]; then
  domain=openzfs
fi
wait_seconds=${2:-120}
deadline=$((SECONDS + wait_seconds))
ssh_output=""

echo "Waiting up to $wait_seconds seconds for SSH on $host"
while (( SECONDS < deadline )); do
  if ssh_output=$(timeout 5s ssh -o BatchMode=yes -o ConnectTimeout=3 \
      "zfs@$host" 'uname -a' 2>&1); then
    echo "$ssh_output"
    exit 0
  fi

  domain_id=$(sudo virsh domid "$domain")
  if [[ ! "$domain_id" =~ ^[0-9]+$ ]]; then
    break
  fi
  sleep 2
done

echo "SSH did not become ready on $host" >&2
if [[ -n "$ssh_output" ]]; then
  echo "$ssh_output" >&2
fi
sudo virsh domstate "$domain" >&2
sudo virsh net-dhcp-leases default >&2
if [[ "$host" == vm0 ]] && sudo test -s /var/tmp/qemu-vm0-console.log; then
  sudo cat /var/tmp/qemu-vm0-console.log \
    | tee /var/tmp/qemu-vm0-console.txt | tail -n 100 >&2
fi
exit 1
