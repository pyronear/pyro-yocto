# Set up a station: from a blank SD card to a running engine

This guide goes from a built Pyro OS image to a Raspberry Pi 5 running the
Pyro-Engine containers, deployed with
[pi-manager-template](https://github.com/pyronear/pi-manager-template).

It assumes the image is already built. To build it, follow the
[README](../README.md) up to "Build the pyronear-image".

## The short version

1. Flash the SD card and boot the Pi.
2. Do **not** run `make init-one-engine`: the image replaces it.
3. Describe the station in your private `pi-manager-X` repo.
4. Run `make deploy-one-engine SITE=<station>`.
5. Set up by hand what the image does not cover yet (VPN, see step 7).

## What you need

* A Raspberry Pi 5, a microSD card (4 GB minimum), Ethernet.
* The built image: `pyronear-image-prod-pyronear-rpi5.rootfs.wic.bz2` and its `.wic.bmap`.
* A clone of [pi-manager-template](https://github.com/pyronear/pi-manager-template)
  and, next to it, your private `pi-manager-X` repo (inventory and secrets).
  [pi-manager-example](https://github.com/pyronear/pi-manager-example) shows the
  layout with fake data: copy its structure, do not fill it in.
* An alert API reachable over HTTPS, with an admin login.
* At least one camera on the same network as the Pi.

## 1. Flash the SD card

On the build host, outside the build container:

```bash
lsblk
```

Find the SD card device (for example `/dev/sdb`), unmount its partitions, then:

```bash
cd bitbake-builds/pyro-wrynose-pyro-rpi5/build/tmp/deploy/images/pyronear-rpi5/
sudo bmaptool copy pyronear-image-prod-pyronear-rpi5.rootfs.wic.bz2 /dev/<sd-card>
sync
```

Write down the commit the image was built from (`git log -1 --oneline` at
build time). The OS version is always `1.0` today, so once flashed two images
cannot be told apart on the Pi.

## 2. First boot

Insert the card, plug Ethernet and power. The first boot expands the `/data`
partition to fill the card.

The Pi takes a DHCP lease **and** keeps the fixed address `10.0.0.10` on `eth0`:

* Plugged into a router: use the DHCP address (look it up on the router, or with
  `ip a` on the [UART console](../README.md#-debug-connection)).
* Direct cable to your PC: use `10.0.0.10`, with your PC on `10.0.0.0/24`.

Log in as `pi` (see
[Pi user login and password](../README.md#️-pi-user-login-and-password)):

```bash
ssh pi@<pi-ip>
```

Check the image is healthy before going further:

```bash
df -h /data
systemctl --failed
systemctl status expand-data.service pyronear-health-check.service rauc-mark-good.service --no-pager
sudo rauc status
```

Expected: `/data` is close to the card size, no failed unit, the three services
are `active (exited)`, and the booted slot is `good`.

## 3. What the image already does

On Raspberry Pi OS, `make init-one-engine` (`rpi-init.yml`) prepares the Pi. On
Pyro OS it cannot run: its first task calls `apt`, which does not exist here.
Most of its work is already in the image.

| `init-one-engine` step | On Pyro OS |
|---|---|
| System packages, git | In the image |
| Docker and Docker Compose | In the image |
| NetworkManager | In the image |
| OpenVPN | Binary in the image, client config to add by hand (step 7) |
| SSH authorized keys | Not set, add by hand (step 5) |
| Wi-Fi, static IP | Not set, `nmcli` by hand (step 7) |
| Stream registration on mediamtx | Server side, `make update-mediamtx-conf` (step 7) |
| Reverse SSH tunnel | Not available yet |
| Grafana Alloy monitoring | Not available yet |

Tracking issue for the missing parts: [#5](https://github.com/pyronear/pyro-yocto/issues/5).

## 4. Describe the station in `pi-manager-X`

All of this happens in your private sister repo, not in the template.

**Cameras in the API.** The deploy fetches one token per camera, so the cameras
must exist in the API first. Create them with the helpers in
`pi-manager-template/init_script/` (see the template's
[how-to](https://github.com/pyronear/pi-manager-template/blob/main/docs/howto/how-to-configure-a-new-raspberry.md))
and keep the returned ids.

**Inventory**, in `inventory/hosts_prod`:

```yaml
all:
  hosts:
    my-station:
      ansible_host: <pi-ip>
  children:
    engine_servers:
      hosts:
        my-station:
```

**Host variables**, in `host_vars/my-station/vars.yml` (at the repo root):

```yaml
watchdog_type: "no_watchdog"   # nightly reboot at midnight, no extra hardware
config_json: |
    {
        "<camera-ip>": {
            "adapter": "reolink-823S2",
            "id": "<camera id in the API>",
            "name": "my-station-01",
            "type": "ptz",
            "poses": [0, 1, 2],
            "pose_ids": [1, 2, 3],
            "bbox_mask_url": "",
            "token": ""
        }
    }
```

**Secrets**, in `host_vars/my-station/vars.vault.yml`, encrypted with
`ansible-vault`:

```yaml
ansible_password: "<password of the pi user>"
```

`ansible_password` is required on Pyro OS: `sudo` asks the `pi` user for its
password, and the template uses this variable for it.

**Group variables** the deploy refuses to run without: `api_dns`,
`pyro_engine_git_ref`, `pyro_engine_docker_tag`, `CAM_USER`, `CAM_PWD`,
`S3_ENDPOINT_URL`, `S3_ACCESS_KEY`, `S3_SECRET_KEY`, `S3_REGION` and
`alloy_config`. The last five must be set even though this deploy does not use
them. See `inventory/group_vars/` in pi-manager-example for where each one goes.

## 5. Give Ansible access to the Pi

Ansible connects as `pi` with the private key named in the template's `.env`.
A freshly flashed Pi has no authorized key, so add the matching public key once:

```bash
ssh-copy-id -i <path-to-key>.pub pi@<pi-ip>
```

`/home/pi` is stored on `/data`, so the key survives reboots and OS updates.

## 6. Deploy the engine

In `pi-manager-template`, create `.env` from `.env.template`:

```bash
REPO_PATH=../pi-manager-X
VAULT_PASSWORD_FILE=../pi-manager-X/.vault_passwrd
SSH_PRIVATE_KEY_FILE=../pi-manager-X/id_rsa

SUPERADMIN_LOGIN=<api admin login>
SUPERADMIN_PWD=<api admin password>
```

Start the Ansible container (this opens a shell inside it):

```bash
make ansible-up
```

From that shell, deploy this station only:

```bash
make deploy-one-engine SITE=my-station
```

Use `deploy-one-engine-preprod` if the station is listed in
`inventory/hosts_preprod`. Do not use `make deploy-all-engines` for a single
station: it redeploys every engine of the inventory.

The deploy clones pyro-engine into `/home/pyro-engine`, pulls the images, writes
`/home/engine/data/credentials.json` and `/home/engine/.env`, starts the
containers and installs the nightly reboot cron. It does not reboot the Pi.

When done, leave the shell and run `make ansible-stop` on the host.

### Check the result

On the Pi:

```bash
docker ps
docker logs --tail 50 engine
```

Expected: `engine` and `pyro-camera-api` are up (plus `pyro-temporal-api` unless
`temporal_enabled` is `false`), and the engine logs show frames being analysed.

Then check it survives a reboot:

```bash
sudo reboot
```

```bash
systemctl status pyro-engine.service --no-pager
docker ps
sudo crontab -l
```

Expected: the service is active, the containers are back without any action,
and the "Restart Raspberry Pi" cron line is still there.

## 7. Manual steps not covered yet

`/etc`, `/home/pi` and `/home/engine` are writable and kept across reboots and
OS updates, so everything below is done once per station.

### OpenVPN client

Get the station's client file from whoever runs the VPN server, then on the Pi:

```bash
sudo install -m 600 <station>.ovpn /etc/openvpn/client.conf
echo "askpass /etc/openvpn/auth.txt" | sudo tee -a /etc/openvpn/client.conf
sudo install -m 600 /dev/null /etc/openvpn/auth.txt
sudo nano /etc/openvpn/auth.txt        # one line: the client password
sudo systemctl enable --now openvpn@client
ip -4 addr show dev tun0
```

If the last `systemctl` command fails, list the unit names the image provides
with `systemctl list-unit-files | grep -i openvpn`.

### Stream registration on mediamtx

Needed only to watch the live stream from the platform. From the Ansible
container, with the station in the inventory:

```bash
make update-mediamtx-conf
```

### Wi-Fi

```bash
sudo nmcli con add type wifi ifname wlan0 con-name "<ssid>" ssid "<ssid>" \
  wifi-sec.key-mgmt wpa-psk wifi-sec.psk "<password>" connection.autoconnect yes
```

### Static IP on Ethernet

```bash
sudo nmcli con add type ethernet ifname eth0 con-name eth0-static \
  ipv4.addresses <ip>/24 ipv4.gateway <gateway> ipv4.dns <dns> \
  ipv4.method manual connection.autoconnect yes connection.autoconnect-priority 100
sudo reboot
```

Then update `ansible_host` for the station in `pi-manager-X`.

### Not available on Pyro OS yet

* **Reverse SSH tunnel**: the template's role needs the OpenSSH client and
  `ssh-keygen`; the image ships dropbear.
* **Grafana Alloy**: the template installs a Debian package. Until there is a
  recipe or a container for it, the station has no remote monitoring.

## 8. Update the OS later

Build a bundle (`bitbake pyronear-bundle-prod`), copy it to the Pi and install it:

```bash
scp pyronear-bundle-prod-pyronear-rpi5.raucb pi@<pi-ip>:/home/pi/
ssh pi@<pi-ip> "sudo rauc install /home/pi/pyronear-bundle-prod-pyronear-rpi5.raucb && sudo reboot"
```

After the reboot, `sudo rauc status` must show the other slot booted and marked
`good`. The engine containers, their configuration and everything under `/data`
are untouched by an OS update. If the new slot fails its health check, the Pi
reboots by itself and falls back to the previous slot after three attempts.

The bundle must be signed with the same keys as the image running on the Pi:
keep `credentials/rauc/` backed up.
