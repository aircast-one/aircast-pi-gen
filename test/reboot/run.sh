#!/bin/bash
set -euo pipefail

LIMIT_S=30

pigen=$(cd "$(dirname "$0")/../.." && pwd)
image=$(docker build -q -f "$pigen/test/reboot/Dockerfile" "$pigen")

started=$SECONDS
out=$(docker run --rm -t --privileged --tmpfs /run --tmpfs /tmp "$image" 2>&1) || true
took=$((SECONDS - started))

if ! grep -q "rebooting to engage overlay" <<<"$out"; then
	printf '%s\n' "$out"
	echo "  FAIL  the first-boot script never asked for the reboot"
	exit 1
fi
if [ "$took" -ge "$LIMIT_S" ]; then
	grep -i "reboot" <<<"$out" || true
	echo "  FAIL  the reboot took ${took}s, want under ${LIMIT_S}s"
	exit 1
fi
echo "  PASS  the first boot reboots in ${took}s"
