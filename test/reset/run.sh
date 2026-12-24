#!/bin/bash
set -euo pipefail

if [ ! -e /.dockerenv ]; then
	pigen=$(cd "$(dirname "$0")/../.." && pwd)
	exec docker run --rm -v "$pigen:/pi-gen:ro" debian:trixie bash /pi-gen/test/reset/run.sh
fi

apt-get update -qq >/dev/null
apt-get install -y -qq busybox >/dev/null 2>&1

OVERLAY=/pi-gen/stage3/12-overlay/files/initramfs-scripts/aircast-overlay
BOOT=/run/aircast-boot
DATA=/run/aircast-data
SEED=$DATA/keep/flash-settings
UPPER=$DATA/overlay/upper

mkdir -p /scripts /stubs /dev/disk/by-label "$BOOT" "$DATA"
printf 'log_warning_msg() { echo "$1"; }\nlog_failure_msg() { echo "$1"; }\n' >/scripts/functions
mknod /dev/disk/by-label/data b 7 200
mknod /dev/disk/by-label/bootfs b 7 201
printf '#!/bin/sh\nexit 0\n' >/stubs/mount
cp /stubs/mount /stubs/umount
cp /stubs/mount /stubs/modprobe
printf '#!/bin/sh\necho /dev/disk/by-label/bootfs\n' >/stubs/findfs
chmod 755 /stubs/*
for tool in cat chmod mkdir rm sed sync touch; do ln -s "$(command -v busybox)" "/stubs/$tool"; done

failures=0
check() {
	if [ "$2" = "$3" ]; then
		echo "  PASS  $1"
	else
		echo "  FAIL  $1: got '$2', want '$3'"
		failures=$((failures + 1))
	fi
}

boot() { PATH=/stubs rootmnt=/tmp/root /bin/busybox sh "$OVERLAY"; }
state() { [ -e "$1" ] && echo present || echo gone; }

flash() {
	rm -rf "${BOOT:?}"/*
	cat >"$BOOT/user-data" <<EOF
#cloud-config
hostname: $1
write_files:
  - path: /var/lib/aircastd/tailscale.json
    permissions: '0644'
    content: |
      {"loginServer":"https://ts.example"}
  - path: /var/lib/aircastd/tailscale.authkey
    permissions: '0600'
    content: |
      tskey-fleet
runcmd:
  - [ sh, -c, "scrub" ]
EOF
	printf 'wifi of %s\n' "$1" >"$BOOT/network-config"
}

scrub() {
	printf '#cloud-config\n' >"$BOOT/user-data"
	rm -f "$BOOT/network-config"
}

echo "a freshly flashed card"
flash pi4
boot >/dev/null
check "first boot still sees every setting" "$(grep -c -e 'hostname: pi4' -e tskey-fleet "$BOOT/user-data")" 2
check "only root can read the kept copy" "$(stat -c %a "$SEED" "$SEED/user-data" "$SEED/network-config" | tr '\n' ' ')" "700 600 600 "
check "the tailnet key is not kept" "$(grep -rc -e tskey -e authkey "$SEED/user-data")" 0
check "the rest of the file is intact" "$(tail -n 5 "$SEED/user-data" | tr -s ' ' | tr '\n' '|')" \
	" permissions: '0644'| content: || {\"loginServer\":\"https://ts.example\"}|runcmd:| - [ sh, -c, \"scrub\" ]|"

echo "an ordinary boot after the card was scrubbed"
scrub
touch "$UPPER/changed"
boot >/dev/null
check "the card stays scrubbed" "$(cat "$BOOT/user-data")/$(state "$BOOT/network-config")" "#cloud-config/gone"
check "the device's changes stay" "$(state "$UPPER/changed")" present

echo "a factory reset"
touch "$BOOT/factory-reset"
boot >/dev/null
check "wipes the device's changes" "$(state "$UPPER/changed")" gone
check "brings the name back" "$(grep -c 'hostname: pi4' "$BOOT/user-data")" 1
check "brings Wi-Fi back" "$(cat "$BOOT/network-config")" "wifi of pi4"
check "runs once" "$(state "$BOOT/factory-reset")" gone

echo "a second factory reset"
scrub
touch "$BOOT/factory-reset"
boot >/dev/null
check "brings the name back again" "$(grep -c 'hostname: pi4' "$BOOT/user-data")" 1

echo "the card flashed again for another device"
flash falcon
rm "$BOOT/network-config"
touch "$BOOT/factory-reset"
boot >/dev/null
check "keeps the new name" "$(grep -c 'hostname: falcon' "$BOOT/user-data" "$SEED/user-data" | tr '\n' ' ')" "$BOOT/user-data:1 $SEED/user-data:1 "
check "forgets the old Wi-Fi" "$(state "$SEED/network-config")/$(state "$BOOT/network-config")" gone/gone

echo "a fight mode card"
flash falcon
touch "$BOOT/aircast-fight-mode"
boot >/dev/null
check "keeps nothing" "$(state "$SEED")" gone

echo "a kept copy when fight mode is turned on later"
flash falcon
boot >/dev/null
touch "$BOOT/aircast-fight-mode"
boot >/dev/null
check "is deleted" "$(state "$SEED")" gone

echo "a reset on a card with no kept copy"
scrub
rm "$BOOT/aircast-fight-mode"
touch "$BOOT/factory-reset"
boot >/dev/null
check "still boots with an empty config" "$(cat "$BOOT/user-data")" "#cloud-config"

if [ "$failures" -ne 0 ]; then
	echo "$failures check(s) failed"
	exit 1
fi
echo "all checks passed"
