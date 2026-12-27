#!/bin/bash -e

boot="${ROOTFS_DIR}/boot/firmware"

sed -i -e 's/console=serial0,115200 //' -e 's/ resize\b//' "${boot}/cmdline.txt"
grep -q '^console=tty1 root=ROOTDEV .* rootwait' "${boot}/cmdline.txt"
[ -z "$(grep -wE 'serial0|resize' "${boot}/cmdline.txt")" ]

[ "$(tail -n 1 "${boot}/config.txt")" = "[all]" ]
cat files/config.txt >> "${boot}/config.txt"
