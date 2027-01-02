#!/bin/bash -e

install -D -m 755 files/aircast-firstboot-data.sh "${ROOTFS_DIR}/usr/local/sbin/aircast-firstboot-data.sh"
install -D -m 644 files/aircast-firstboot-data.service "${ROOTFS_DIR}/etc/systemd/system/aircast-firstboot-data.service"
install -D -m 755 files/aircast-firstboot-update.sh "${ROOTFS_DIR}/usr/local/sbin/aircast-firstboot-update.sh"
install -D -m 644 files/aircast-firstboot-update.service "${ROOTFS_DIR}/etc/systemd/system/aircast-firstboot-update.service"

install -D -m 755 files/initramfs-scripts/aircast-overlay "${ROOTFS_DIR}/etc/initramfs-tools/scripts/local-bottom/aircast-overlay"
install -D -m 755 files/initramfs-hooks/aircast-overlay "${ROOTFS_DIR}/etc/initramfs-tools/hooks/aircast-overlay"

install -D -m 755 files/initramfs-scripts/aircast-bootlog "${ROOTFS_DIR}/etc/initramfs-tools/scripts/init-premount/aircast-bootlog"
install -D -m 755 files/initramfs-scripts/aircast-bootlog-stop "${ROOTFS_DIR}/etc/initramfs-tools/scripts/local-bottom/aircast-bootlog-stop"
install -D -m 755 files/initramfs-scripts/aircast-wifi "${ROOTFS_DIR}/etc/initramfs-tools/scripts/init-premount/aircast-wifi"
install -D -m 755 files/initramfs-scripts/aircast-wifi-stop "${ROOTFS_DIR}/etc/initramfs-tools/scripts/local-bottom/aircast-wifi-stop"
install -D -m 755 files/initramfs-hooks/aircast-wifi "${ROOTFS_DIR}/etc/initramfs-tools/hooks/aircast-wifi"

install -D -m 644 files/var-lib-tailscale.mount "${ROOTFS_DIR}/etc/systemd/system/var-lib-tailscale.mount"
install -D -m 644 files/aircast-overlay.tmpfiles "${ROOTFS_DIR}/etc/tmpfiles.d/aircast-overlay.conf"

install -D -m 644 /dev/stdin "${ROOTFS_DIR}/etc/cryptsetup-initramfs/conf-hook" <<'EOF'
CRYPTSETUP=y
EOF

on_chroot << 'EOF'
systemctl disable rpi-resize 2>/dev/null || true

systemctl enable aircast-firstboot-data.service
systemctl enable aircast-firstboot-update.service
systemctl enable var-lib-tailscale.mount

install -D -m 644 /dev/stdin /etc/apt/preferences.d/aircast-kernel <<PIN
Package: linux-image-* linux-headers-* linux-base-* linux-kbuild-* linux-libc-dev
Pin: version $(dpkg-query -W -f='${Version}' linux-image-rpi-v8)
Pin-Priority: 1001
PIN

update-initramfs -c -k all
EOF
