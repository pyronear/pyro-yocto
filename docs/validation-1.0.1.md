# Validation of Pyro OS 1.0.1

What was tested on a real board before the long-run stability test, what was
found, and what is still open. Tests ran on 15 and 16 December 2026.

To set up a board like this one, follow [station-setup.md](station-setup.md).

## Summary

Every test below passed on `v1.0.1`, some of them only after a fix that is now
part of this version. The board is left running for a stability test of several
weeks.

Not covered yet: a Docker daemon that hangs on a real board, a boot without
network or time, the VPN, and anything that needs weeks to show up.

## Test setup

| Item | Value |
|---|---|
| Board | Raspberry Pi 5, 4 GB RAM, 32 GB SD card |
| Image | `pyronear-image-prod`, flashed as `1.0.0` plus a known `pi` password, then updated to `1.0.1` |
| Network | Ethernet with DHCP and internet access. OpenVPN is in the image but not configured |
| Engine | pyro-engine 1.1.2, deployed with pi-manager-template |
| Cameras | Two real PTZ cameras at first, then two fake cameras (`pyronear/fake-camera`) replaying smoke frames in a loop |
| Alert API | Production for the first deploy, preprod after that |

## Results

### OS only, no container

| Test | How | Result |
|---|---|---|
| First boot | Flash and power on | Pass: read-only rootfs, `/data` grown to 27 GB, NTP synced, hardware watchdog active, no failed unit |
| Persistence | Write files in `/data`, `/etc` and `/home/pi`, reboot | Pass |
| Slot validation | Normal reboot | Pass: health check passes after about 36 s, slot marked good, boot attempts back to 3 |
| Kernel crash | `echo c > /proc/sysrq-trigger` | Pass: back on the same slot in 51 s |
| Fallback A to B | Set `BOOT_A_LEFT` to 0 | Pass: boots B |
| One broken slot | Rename `dockerd` on B and make B active | Pass: three failed boots of about 5 minutes each, then back on A |
| Two broken slots | Mask Docker (shared `/etc`) | Pass: six reboots, then the reboots stop and the board stays reachable over SSH |

### Engine deployment

| Test | Result |
|---|---|
| `make deploy-one-engine` on the Yocto image, no change to the Ansible roles | Pass |
| `make deploy-one-engine-preprod` with fake cameras ([pi-manager-template#133](https://github.com/pyronear/pi-manager-template/pull/133), not merged yet) | Pass |
| Engine with two real cameras | Pass: 8 poses analysed every 30 s, images sent |
| Engine with two fake cameras | Pass: smoke detected and confirmed by the temporal model, alerts sent to preprod |
| Reboot with the engine deployed | Pass since `1.0.1`: five healthy containers, no restart, slot marked good |

Steps 1 to 6 of [station-setup.md](station-setup.md) were run on the board.

### OS update (RAUC)

| Test | Result |
|---|---|
| Update from `1.0.0` to a `1.0.1` candidate, A to B | Pass |
| Update to `1.0.1`, B to A | Pass |
| Engine, `/data`, `/etc`, `/home` and the cron jobs kept across both updates | Pass |
| System journal kept across reboots and updates | Pass since `1.0.1` |

### Power cuts

| Test | Result |
|---|---|
| Cut during `rauc install`, about 5 s after the slot write started | Pass: boots the running slot, the half-written slot is marked bad and left out of the boot order. A new `rauc install` repairs it |
| Cut while the engine is running | Pass |
| Cut about 60 s after power-on, while the containers were starting | Pass |

After each cut, `/data` was recovered by its ext4 journal at boot, the five
containers came back healthy, and `journalctl --verify` passed.

## Problems found

### Fixed in 1.0.1

| Problem | Fix |
|---|---|
| The engine restarted in a loop after every reboot. `/home/engine/data` was reset to `engine:engine` at boot, but the engine container writes to it as root with all capabilities dropped. | [#41](https://github.com/pyronear/pyro-yocto/pull/41) |
| The system journal was lost at every reboot, so a crash left no log. | [#40](https://github.com/pyronear/pyro-yocto/pull/40) |
| With a Docker daemon that hangs, the health check was killed by systemd before it asked for a reboot, so the board never fell back to the other slot. Found by reading the code, tested with a simulated daemon only. | [#42](https://github.com/pyronear/pyro-yocto/pull/42) |
| Nobody knew the password behind the `pi` hash on `main`. | [#45](https://github.com/pyronear/pyro-yocto/pull/45) |

### Still open

* **Docker bridge networks do not work**
  ([#43](https://github.com/pyronear/pyro-yocto/issues/43)). The engine stack
  uses the host network and is not affected.
* **One `pi` password for every board, with its hash in a public repo**
  ([#16](https://github.com/pyronear/pyro-yocto/issues/16)). Fine for test
  boards, to fix before real stations.
* **`docker logs` is incomplete after a power cut.** The cut leaves a torn line
  in the container log file and `docker logs engine` stops there, while the
  engine keeps running. The system journal has everything:
  `journalctl -u pyro-engine`. A clean reboot recreates the containers and
  clears it.
* **A file changed in `/etc` on a board is never updated again.** `/etc` is an
  overlay stored on `/data` and shared by both slots, so the copy on the board
  hides the one from a new image.
* **`/data` has no fallback.** It holds `/etc`, Docker and the reboot counter,
  is not covered by A/B, and is not checked by `fsck` at boot.
* **The rootfs is mounted read-write for about 2.5 s early in the boot**, before
  it goes read-only. Not investigated.
* **Container restart counts reset at every reboot**, because
  `pyro-engine.service` runs `docker compose down` on stop. They say nothing
  over several days.

## Not tested

* A Docker daemon that really hangs on the board.
* A power cut in the first 35 s of the boot, before the slot is marked good.
* A boot without network, or without NTP.
* The VPN and Wi-Fi steps of the setup guide.
* A corrupted `/data`.
* Several days without the nightly reboot. The engine deploy installs a reboot
  at midnight on stations without a watchdog, which hides slow leaks.

## The stability test

The board runs `1.0.1` with the engine and two fake cameras, and sends alerts
to preprod. A cron job on the board appends one line per hour to
`/home/pi/releve.csv`: uptime, version, booted slot, boot attempts left, failed
units, healthy containers, engine activity over the last five minutes, memory,
temperature, `/data` usage, journal size and kernel errors.

Two things on this board were set by hand and are lost if the card is flashed
again: passwordless `sudo` for `pi`, and the hourly record script with its cron
entry.
