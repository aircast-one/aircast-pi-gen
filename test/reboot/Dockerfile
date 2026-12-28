FROM debian:trixie
RUN apt-get update -qq && apt-get install -y -qq systemd systemd-sysv dbus libpam-systemd
COPY stage-aircast/12-overlay/files/aircast-firstboot-data.sh /usr/local/sbin/
COPY stage-aircast/12-overlay/files/aircast-firstboot-data.service /etc/systemd/system/
COPY test/reboot/stubs.conf /etc/systemd/system/aircast-firstboot-data.service.d/
RUN mkdir /stubs \
 && printf '#!/bin/sh\nexit 1\n' >/stubs/blkid \
 && printf '#!/bin/sh\necho /dev/mmcblk9p2\n' >/stubs/findmnt \
 && printf '#!/bin/sh\nexit 0\n' | tee /stubs/partprobe /stubs/udevadm /stubs/mount /stubs/umount /stubs/rmdir >/dev/null \
 && printf '#!/bin/sh\nuntil [ -S /run/dbus/system_bus_socket ]; do sleep 0.1; done\n' >/stubs/mkfs.ext4 \
 && chmod 755 /stubs/* \
 && systemctl enable aircast-firstboot-data.service
CMD ["/bin/bash", "-c", "mknod /dev/mmcblk9p3 b 7 200 && exec /sbin/init"]
