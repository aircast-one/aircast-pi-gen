# Contributing

This is Aircast's fork of [pi-gen](https://github.com/RPI-Distro/pi-gen), customized to build
the Raspberry Pi OS image that ships on Aircast drones. Upstream's stage-based build pipeline
(see README.md) is unchanged; the Aircast-specific pieces are `stage-aircast`'s overlay (encryption
unlock, Wi-Fi, boot reporting over JetKVM), `justfile`, `build-local.sh`, and the release
pipeline under `.github/workflows/` and `scripts/`.

**The default branch is `arm64`: upstream's `arm64` branch with the Aircast commits on top.** To take
upstream updates, rebase it, build an image, and boot that image on a Pi before the push:

```bash
git switch arm64
git pull --rebase --no-tags upstream arm64
just build
git push --force-with-lease origin arm64
```

The rebase rewrites `arm64`, so other checkouts take it with `git fetch origin` and
`git reset --hard origin/arm64`, not a pull. `git log upstream/arm64..arm64` lists every Aircast change.

The first time, add the remote: `git remote add upstream https://github.com/RPi-Distro/pi-gen.git`.

## Building

```bash
just build              # test your working-copy aircastd
just build v1.2.3 v0.3.4  # build against a specific aircastd version, ready to publish
```

On Apple Silicon this builds natively (arm64 host + arm64 Docker, no QEMU). The first build of
the day rebuilds every stage; later ones reuse the cached `pigen_work` base and only redo
stage-aircast. `just reset` forces a full rebuild if a stage change isn't picking up.

`just cache` starts the apt-cacher-ng container that caches `.deb` downloads across builds —
worth running once up front.

## Making a change

Everything Aircast puts in the image lives in `stage-aircast/`'s numbered sub-stage scripts
(`NN-run.sh` / `NN-run-chroot.sh`). Leave upstream's files as they are: to change something an
upstream stage installs, edit the result in the rootfs, as `00-pi-base` does for the boot files.
The one exception is `export-image/02-set-sources`, which skips upstream's upgrade because that
moves aircastd past its pinned version. `stage2/SKIP_IMAGES` stops upstream's Lite image from being
exported next to ours. pi-gen silently skips any script that doesn't match that
naming exactly — `just lint-stage-scripts` catches this and runs in CI, run it locally before
pushing if you add or rename a stage script.

Iterate with `just build` against your local aircastd build; a full `just build v1.2.3 v0.3.4`
is only needed to produce something publishable.

## First boot

Two oneshot units from `stage-aircast/12-overlay` run before `basic.target`, in this order:

1. `aircast-firstboot-update` installs a newer aircastd the Flasher left on the boot partition, so
   a card gets the current aircastd without a new image. The Flasher writes
   `aircast-update/aircastd.deb` and `aircast-update/aircastd.deb.sha256` (lowercase hex). The
   package goes in only if the hash matches and its version is strictly newer than the installed
   one, through apt with every source disabled, so a missing dependency fails before anything is
   unpacked. `aircast-update/` is deleted whatever the outcome, and one line goes to the journal
   and, outside fight mode, to `aircast-boot.log` (on an encrypted card the initramfs replaces that
   file on the next boot). It runs before the reboot below, on the plain root, so the update lands
   in the image layer under the overlay and survives a factory reset.
2. `aircast-firstboot-data` creates the data partition, LUKS-enrolled when `aircast-encrypt` is on
   the boot partition, and reboots into the overlay. cloud-init waits for it: started before that
   reboot, it could be killed halfway and then skip the Wi-Fi settings for good.

3. The first boot into the overlay copies the flasher's `user-data` and `network-config` to
   `/data/keep/flash-settings`, readable by root only and without the tailnet key, before cloud-init
   applies them and the flasher's own scrub empties them on the card. A factory reset puts them back
   on the boot partition, so the device returns with the name, Wi-Fi and SSH access it was flashed
   with. To clear those, flash the card again. A fight mode card keeps no copy, and neither does a
   card whose `user-data` still mentions a tailnet key once its `write_files` entry is removed.

`just test-reset` checks the reset with the real boot script in a trixie container, and
`test/encryption/run.py reset` does one on a booted card.
`just test-reboot` checks that the first boot reboots at once, with systemd as PID 1 in a trixie
container.
`just test-update` checks the update decisions against real apt and dpkg in a trixie container;
`test/encryption/run.py update` boots an encrypted card with an update end to end.

## CI

`.github/workflows/validate.yml` runs on PRs touching `stage**`, `scripts/**`, or `justfile`:
- `just lint-stage-scripts` — stage script naming
- `just test-release` — release.sh picks the correct next version
- `just test-update` — the first-boot aircastd update installs, skips and fails as it should
- `just test-reboot` — the first boot reboots without waiting for D-Bus

Run them locally before opening a PR.

## Releases

Releases are tag-driven (`.github/workflows/release.yml`), not manual. Use `just release TYPE`
(`patch|minor|major|dev|stage|rc|beta`) — the tag suffix selects both the publish channel and
the aircastd apt channel baked into the image. Never push a release tag by hand.

## Commits

Keep commits scoped and imperative (`fix(overlay): ...`, `feat(kvm): ...`, `ci(release): ...`),
matching `git log` on this branch. PRs target `arm64`.
