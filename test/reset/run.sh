#!/bin/bash
set -euo pipefail

if [ ! -e /.dockerenv ]; then
	pigen=$(cd "$(dirname "$0")/../.." && pwd)
	exec docker run --rm -v "$pigen:/pi-gen:ro" debian:trixie bash /pi-gen/test/reset/run.sh
fi

apt-get update -qq >/dev/null
apt-get install -y -qq busybox >/dev/null 2>&1

OVERLAY=/pi-gen/stage-aircast/12-overlay/files/initramfs-scripts/aircast-overlay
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
for tool in cat chmod grep mkdir mv rm sed sync touch; do ln -s "$(command -v busybox)" "/stubs/$tool"; done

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
rm "$BOOT/aircast-fight-mode"

keep() { rm -rf "$SEED" "$BOOT/aircast-installed"; boot; }

echo "a longer tailnet key entry"
flash pi4
sed -i "/tailscale.authkey/a\\    owner: root:root\n    defer: true" "$BOOT/user-data"
sed -i "s/^      tskey-fleet/      tskey-fleet\n\n      second-line/" "$BOOT/user-data"
keep >/dev/null
check "is removed whole" "$(grep -c -e tskey -e authkey -e owner -e defer -e second-line "$SEED/user-data")" 0
check "leaves its neighbours" "$(grep -c -e 'hostname: pi4' -e loginServer -e '^runcmd:' -e scrub "$SEED/user-data")" 4

echo "a tailnet key entry that is not the last one"
flash pi4
sed -i "s/^runcmd:/  - path: \/etc\/after\n    content: kept\nruncmd:/" "$BOOT/user-data"
keep >/dev/null
check "takes nothing after it" "$(grep -c -e tskey -e authkey "$SEED/user-data")/$(grep -c -e /etc/after -e 'content: kept' "$SEED/user-data")" 0/2

echo "a tailnet key written some other way"
for shape in '  - {path: /var/lib/aircastd/tailscale.authkey, content: secret}' '  - [ tailscale, up, --auth-key=secret ]' '- path: /var/lib/aircastd/tailscale.authkey\n  content: secret'; do
	flash pi4
	printf '%b\n' "$shape" >>"$BOOT/user-data"
	said=$(keep)
	check "is not kept: ${shape%%secret*}" "$(grep -rl secret "$SEED" | wc -l)/$(state "$SEED/user-data")/$(state "$SEED/network-config")" 0/gone/present
	check "is reported" "$(echo "$said" | grep -c 'could not keep user-data')" 1
done

echo "a write that fails halfway"
flash pi4
rm /stubs/sed
printf '#!/bin/sh\n/bin/busybox head -c 20 "$2"\nexit 1\n' >/stubs/sed
chmod 755 /stubs/sed
keep >/dev/null
check "keeps no partial copy" "$(ls -A "$SEED" | wc -l)" 0
ln -sf "$(command -v busybox)" /stubs/sed
keep >/dev/null
scrub
rm /stubs/cat
printf '#!/bin/sh\n/bin/busybox head -c 20 "$1"\nexit 1\n' >/stubs/cat
chmod 755 /stubs/cat
touch "$BOOT/factory-reset"
boot >/dev/null
check "leaves the card's config whole" "$(cat "$BOOT/user-data")/$(state "$BOOT/user-data.new")" "#cloud-config/gone"
ln -sf "$(command -v busybox)" /stubs/cat
touch "$BOOT/factory-reset"
boot >/dev/null
check "the next reset still brings the name back" "$(grep -c 'hostname: pi4' "$BOOT/user-data")" 1

echo "a reset on a card with no kept copy"
rm -rf "$SEED"
scrub
touch "$BOOT/factory-reset"
boot >/dev/null
check "still boots with an empty config" "$(cat "$BOOT/user-data")" "#cloud-config"

if [ "$failures" -ne 0 ]; then
	echo "$failures check(s) failed"
	exit 1
fi
echo "all checks passed"
