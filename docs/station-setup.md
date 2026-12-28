# Set up a station

How to go from a blank SD card to a Raspberry Pi 5 running the Pyro-Engine
containers, deployed with
[pi-manager-template](https://github.com/pyronear/pi-manager-template).

You do not need to build anything: each
[release](https://github.com/pyronear/pyro-yocto/releases) carries the image
and its update file. To build them yourself, see the [README](../README.md).

For what was already tested on a board and the known limits, see
[validation-1.0.1.md](validation-1.0.1.md).

## Before you start

You need:

* A Raspberry Pi 5, a microSD card (4 GB minimum) and an Ethernet cable.
* The image and its `.wic.bmap` file, from a release or from your own build:
  see [Get the image](#get-the-image).
* The password of the `pi` user. Ask the person who built the image.
* Docker on your computer, and `bmaptool` if it runs Linux.
* Internet access from the Pi, to reach GitHub, Docker Hub and the alert API.
* An admin login on the alert API.
* At least one camera reachable from the Pi.

## 1. Flash the SD card

### Get the image

You need two files, in the same folder:

* `pyronear-image-prod-pyronear-rpi5.rootfs.wic.bz2`, the image. Do not
  decompress it.
* `pyronear-image-prod-pyronear-rpi5.rootfs.wic.bmap`, its block map. Only `bmaptool`, on Linux,
  uses it.

There are two ways to get them:

* **From a release (recommended).** Open the
  [latest release](https://github.com/pyronear/pyro-yocto/releases/latest) and
  download both files from its "Assets". Or download them into the current
  folder from a terminal, here for version `v1.0.1` (set the version you want):

  ```bash
  VERSION=v1.0.1
  curl -fL --remote-name-all "https://github.com/pyronear/pyro-yocto/releases/download/$VERSION/pyronear-image-prod-pyronear-rpi5.rootfs.wic."{bz2,bmap}
  ```

* **From your own build.** Follow the [README](../README.md). The files are in
  `bitbake-builds/pyro-wrynose-pyro-rpi5/build/tmp/deploy/images/pyronear-rpi5/`
  on the build host, outside the build container.

Then open a terminal in the folder that holds them, and check that both are
listed:

```bash
cd <image-folder>
ls pyronear-image-prod-pyronear-rpi5.rootfs.wic.*
```

Stay in this folder for the next commands. On Linux, if `bmaptool` fails with
`unknown url type`, it did not find the image in the current folder.

### Before you write

> **Warning:** this erases the whole target disk, at once and without asking.
> Check the disk name every time: it can change when you plug the card back in.

The commands below only write to a whole removable disk or SD card, so they
refuse a partition and the internal disk of your computer. They cannot tell
your card from another card or a USB stick: check the size and the name
yourself.

Follow the part for your computer, Linux or macOS.

### Linux

Install `bmaptool`, on Debian or Ubuntu:

```bash
sudo apt install bmap-tools
```

Find the card by its size and model. Use the name of the whole disk, such as
`sdb` or `mmcblk0`, not a partition such as `sdb1`:

```bash
lsblk -d -o NAME,SIZE,RM,TRAN,MODEL
```

Set the name, in place of `sdX`:

```bash
DISK=sdX
```

Then unmount the card and write the image:

```bash
if [ "$(lsblk -dnro TYPE "/dev/$DISK")" = disk ] &&
  { [ "$(lsblk -dnro RM "/dev/$DISK")" = 1 ] || grep -qsx SD "/sys/block/$DISK/device/type"; }; then
  sudo umount "/dev/$DISK"?*
  sudo bmaptool copy pyronear-image-prod-pyronear-rpi5.rootfs.wic.bz2 "/dev/$DISK" && sync
else
  echo "STOP: $DISK is not a whole removable disk, nothing was written"
fi
```

A "not mounted" message from `umount` is harmless.

### macOS

Use `dd`, which comes with macOS: `bmaptool` does not work well there.

Find the card by its size. Use the name of the whole disk, such as `disk4`, not
a partition such as `disk4s1`. A card in a built-in reader can be listed as
"internal":

```bash
diskutil list
```

Set the name, in place of `diskN`:

```bash
DISK=diskN
```

Then unmount the card and write the image:

```bash
if diskutil info "$DISK" | grep -q "Whole: *Yes" &&
  diskutil info "$DISK" | grep -q "Removable Media: *Removable"; then
  diskutil unmountDisk "$DISK" &&
    bzcat pyronear-image-prod-pyronear-rpi5.rootfs.wic.bz2 | sudo dd of="/dev/r$DISK" ibs=64k obs=4m &&
    sync && diskutil eject "$DISK"
else
  echo "STOP: $DISK is not a whole removable disk, nothing was written"
fi
```

`/dev/rdisk4` is the same card as `/dev/disk4`, with faster access. Nothing is
shown while `dd` writes: press `Ctrl+T` to see the progress. `dd` does not check
the image, so if `bzcat` prints an error, download the image again and start
over.

If macOS says that it cannot read the disk, choose "Ignore" or "Eject", never
"Initialize": it does not know the Linux partitions.

### Image version

The image carries its version, taken from git (see "Versioning" in the
[README](../README.md)). You will read it on the Pi in the next step.

## 2. First boot

Insert the card, plug in Ethernet, then power. Wait about two minutes.

The Pi has two addresses on Ethernet:

* The one your router gives it (DHCP). Look it up on the router.
* The fixed address `10.0.0.10`. Use it with a direct cable to your PC, after
  giving your PC an address in `10.0.0.0/24`.

Connect:

```bash
ssh pi@<pi-ip>
```

Check that the system is healthy:

```bash
cat /etc/os-release
df -h /data
systemctl --failed
sudo rauc status
```

Expected:

* `VERSION_ID` is the version of the image, and `BUILD_ID` its git commit.
* `/data` takes the rest of the card (the system itself uses about 3 GB).
* No failed unit.
* The booted slot shows `boot status: good`.

## 3. Skip `make init-one-engine`

On Raspberry Pi OS, this command prepares a new Pi. Do not run it on Pyro OS:
it uses `apt`, which the image does not have. The image already contains most
of what it installs.

| What `init-one-engine` sets up | On Pyro OS |
|---|---|
| System packages, git, Docker, NetworkManager | Already in the image |
| OpenVPN | In the image, you add the client config (step 7) |
| Wi-Fi, static IP | You set them with `nmcli` (step 7) |
| Live stream registration | Separate command (step 7) |
| Reverse SSH tunnel, Grafana Alloy | Not available yet, see [#5](https://github.com/pyronear/pyro-yocto/issues/5) |

## 4. Create your private configuration repo

pi-manager-template holds the playbooks. Your stations and secrets live in a
second, **private** repo, called `pi-manager-X` here.

Clone the template:

```bash
git clone https://github.com/pyronear/pi-manager-template.git
```

If your organisation already has a `pi-manager-X` repo, clone it next to the
template and add your station to it, on a branch, under a name no other station
uses. Otherwise, start `pi-manager-X` as a copy of
[pi-manager-example](https://github.com/pyronear/pi-manager-example):

```bash
git clone https://github.com/pyronear/pi-manager-example.git pi-manager-X
```

The example only contains fake values. Replace them:

| File in `pi-manager-X` | What to change |
|---|---|
| `inventory/hosts_prod` | Rename `example-station` to your station name and set `ansible_host` to the Pi's address |
| `host_vars/example-station/` | Rename the folder to your station name |
| `host_vars/<station>/vars.yml` | `config_json`: your cameras (see below). Add `watchdog_type: "no_watchdog"` |
| `inventory/group_vars/envprod/vars.yml` | `api_dns`: host name of the alert API, without `https://` |
| `inventory/group_vars/engine_servers/vars.yml` | `pyro_engine_git_ref` and `pyro_engine_docker_tag`: the engine version. Add `ansible_become_pass: "{{ ansible_password }}"` |

`watchdog_type: "no_watchdog"` means the Pi reboots itself every night at
midnight. The other values need extra hardware.

**Cameras.** Each camera must exist in the alert API before you deploy. Create
them with the scripts in `pi-manager-template/init_script/`
([how-to](https://github.com/pyronear/pi-manager-template/blob/main/docs/howto/how-to-configure-a-new-raspberry.md)).
`create_cameras.py` prints, for each camera, its `id`, its `pose_ids` and its
`patrol_ids`. Copy them into `config_json`:

```yaml
config_json: |
    {
        "<camera-ip>": {
            "name": "my-station-01",
            "adapter": "reolink-823S2",
            "type": "ptz",
            "id": "<id>",
            "poses": [<patrol_ids>],
            "pose_ids": [<pose_ids>],
            "bbox_mask_url": "",
            "token": ""
        }
    }
```

Passwords are set in step 5, once the Ansible container is running.

## 5. Start Ansible and give it access to the Pi

**SSH key.** Create a key pair for deployments and install it on the Pi. Run
this from the folder that contains both repos:

```bash
ssh-keygen -t ed25519 -f pi-manager-X/id_rsa -N ""
ssh-copy-id -i pi-manager-X/id_rsa.pub pi@<pi-ip>
```

**Template settings.** In `pi-manager-template`, create a file named `.env`:

```bash
REPO_PATH=../pi-manager-X
VAULT_PASSWORD_FILE=../pi-manager-X/.vault_passwrd
SSH_PRIVATE_KEY_FILE=../pi-manager-X/id_rsa

SUPERADMIN_LOGIN=<alert API admin login>
SUPERADMIN_PWD=<alert API admin password>
```

**Start the container.** This opens a shell where the next commands run:

```bash
cd pi-manager-template
make ansible-up
```

**Passwords.** They are stored in encrypted files. Edit each one from the
container shell:

```bash
EDITOR=nano ansible-vault edit inventory/host_vars/<station>/vars.vault.yml
EDITOR=nano ansible-vault edit inventory/group_vars/engine_servers/vars.vault.yml
```

* In the first file, set `ansible_password` to the password of the `pi` user.
  Ansible needs it for `sudo`.
* In the second file, set `CAM_USER` and `CAM_PWD` to the camera login.
* The first file of the example also has `CAM_USER` and `CAM_PWD`. They win
  over the second file: set them too, or delete them.

These files are encrypted with the password in `pi-manager-X/.vault_passwrd`.
The example ships a fake one. Change it before you store real secrets:

1. Run `ansible-vault rekey <file>` on every `vars.vault.yml`, with the same
   new password.
2. Write the new password in `pi-manager-X/.vault_passwrd`.
3. Leave the container, then run `make ansible-stop` and `make ansible-up`:
   the container reads the password file only when it starts.

## 6. Deploy the engine

From the container shell:

```bash
make deploy-one-engine SITE=<station>
```

Do not use `make deploy-all-engines` here: it redeploys every station of the
inventory.

The deploy downloads the engine, writes its configuration, starts the
containers and installs the nightly reboot. It does not reboot the Pi.

When it is done, type `exit`, then run `make ansible-stop`.

### Check the result

On the Pi:

```bash
sudo docker ps
sudo journalctl -u pyro-engine -n 50 --no-pager
```

Expected: the containers `engine`, `pyro-camera-api` and `pyro-temporal-api`
are healthy, and the log shows `Inference round` lines. Prefer this log to
`docker logs engine`, which can stop early after a power cut.

Reboot once to check that everything comes back by itself:

```bash
sudo reboot
```

Wait two minutes, reconnect with `ssh pi@<pi-ip>`, then:

```bash
sudo docker ps
```

### Test without a real camera

A test station can run fake cameras on the Pi itself. They replay images of a
real smoke, so the engine sends alerts like on a real site. Use the preprod
alert API for this, not the production one.

This needs
[pi-manager-template#133](https://github.com/pyronear/pi-manager-template/pull/133).
Its README section explains the two things to add to
`host_vars/<station>/vars.yml`: the fake cameras in `config_json`, and the
`fake_cameras` list.

The station must also be in a preprod inventory, not in `inventory/hosts_prod`:

* Create `inventory/hosts_preprod` with the same layout as `hosts_prod`, and
  put the station in the groups `engine_servers` and `envpreprod`.
* In `inventory/group_vars/envpreprod/vars.yml`, set `api_dns` to the preprod
  alert API.

The station `yocto-test` of `pi-manager-fr` is a working example of all this.
Then deploy with `make deploy-one-engine-preprod SITE=<station>`.

Only containers on the host network work on the image today
([#43](https://github.com/pyronear/pyro-yocto/issues/43)). The engine and the
fake cameras use it, so they are not affected.

## 7. Optional manual steps

Do these once per station. They survive reboots and OS updates. If the Pi needs
one of them to reach the internet, do it before step 6.

### VPN (OpenVPN client)

Ask the VPN administrator for the station's `.ovpn` file and its passphrase.
Copy the file to the Pi:

```bash
scp -O <station>.ovpn pi@<pi-ip>:/home/pi/
```

Keep `-O`, here and in step 8: without it, `scp` fails from some computers.

On the Pi:

```bash
sudo install -m 600 /home/pi/<station>.ovpn /etc/openvpn/client/client.conf
echo "askpass /etc/openvpn/client/auth.txt" | sudo tee -a /etc/openvpn/client/client.conf
sudo install -m 600 /dev/null /etc/openvpn/client/auth.txt
sudo vi /etc/openvpn/client/auth.txt
```

Write the passphrase on a single line, save, then start the VPN:

```bash
sudo systemctl enable --now openvpn-client@client
ip -4 addr show dev tun0
```

The last command shows the VPN address of the Pi. If it shows nothing, read the
error with `sudo journalctl -u openvpn-client@client -b --no-pager`.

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

Then set `ansible_host` to the new address in `pi-manager-X`.

### Live stream on the platform

The stream server must be told about the new station. This needs the real
stream server in your inventory (group `mediamtx_server`). From the container
shell:

```bash
make update-mediamtx-conf
```

## 8. Update the OS

The update file, called a bundle, is `pyronear-bundle-prod-pyronear-rpi5.raucb`.
Download it from the release, or build it in the build container:

```bash
bitbake pyronear-bundle-prod
```

Copy it to the Pi and install it, from the folder that holds it:

```bash
scp -O pyronear-bundle-prod-pyronear-rpi5.raucb pi@<pi-ip>:/home/pi/
ssh -t pi@<pi-ip> "sudo rauc install /home/pi/pyronear-bundle-prod-pyronear-rpi5.raucb && sudo reboot"
```

The Pi keeps two copies of the system, called slots A and B. The update is
written to the slot that is not running, and the Pi restarts on it. After the
reboot, check:

```bash
sudo rauc status
```

Expected: the Pi booted from the other slot, and it shows `boot status: good`.
The slot is marked good only once the health check has passed, which can take
up to five minutes after boot.

Good to know:

* The engine, its configuration and everything under `/data` are not touched.
* If the new system fails its health check (storage, network service, Docker),
  the Pi reboots by itself and goes back to the previous slot after three tries.
* The bundle must be signed with the keys in `credentials/rauc/`. Keep that
  folder backed up: without it, the Pi accepts no more updates.
