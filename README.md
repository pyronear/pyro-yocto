# Pyro Yocto

This repository is the manual for building, flashing, provisioning, and updating the Yocto image used to run Pyro-Engine on a Raspberry Pi 5. It covers:

* Setting up the Yocto build environment and building the `pyronear-image` (dev or prod)
* Flashing the image onto a microSD card
* Provisioning the Raspberry Pi 5 with Ansible (network, credentials, Docker services)
* Building and deploying RAUC OTA update bundles, and managing OS updates

For the end-to-end procedure, from a blank SD card to a running engine deployed with pi-manager-template, see [docs/station-setup.md](docs/station-setup.md).

For what was tested on a real board, and what is still open, see [docs/validation-1.0.1.md](docs/validation-1.0.1.md).

## 🧭 How it works

```text
 Linux PC                          Raspberry Pi 5
+------------------+              +--------------------------------+
| Yocto builds:    |  first time  | slot A  \  system, read-only:  |
|  - the image     | -- flash --> | slot B  /  one runs at a time  |
|  - the update    |              |                                |
|    bundle        | -- update -> | /data      kept across updates |
+------------------+  (idle slot) +--------------------------------+
```

* Your PC builds the image, and you flash it onto the SD card of the Pi.
* The Pi has two system slots, A and B. An update is written to the slot that is not running, then the Pi restarts on it. `/data` is not touched: it holds the settings, the Docker images and the logs.
* Yocto owns the OS (this repository). Ansible owns the application: it deploys Pyro-Engine from [pi-manager-template](https://github.com/pyronear/pi-manager-template).

## ✅ Prerequisites

### Hardware

#### Host

The build host must run Linux. Follow Yocto's official [system requirements](https://docs.yoctoproject.org/ref-manual/system-requirements.html):

* At least 140 GB of free disk space (more for complex images, running multiple builds, or caching build artifacts)
* As much RAM and as many CPU cores as possible (builds can technically run with 32 GB of RAM on a 4-core machine, but will be much faster with more)

#### Target

* You will need a Raspberry Pi 5 (minimum 2 GB RAM)
* You will need a micro SD card (16 GB or larger recommended, 4 GB is the technical minimum)

### Development environment

We will use the "Wrynose" version of Yocto. The whole Yocto/BitBake toolchain (including `bitbake-setup`) runs inside a Docker container, so you don't need to install any of it on your host.

* Install Docker on your host machine: see the [official instructions](https://docs.docker.com/engine/install/).

* Install bmaptool on your host machine. This one runs on the host, not in the container, since you will use it later to flash the microSD card directly from your PC:

  ```bash
  sudo apt install bmap-tools
  ```

* Start the container:

  ```bash
  ./start-docker.sh
  ```

  This builds the image if needed (see `support/docker/dockerfile`) and opens a shell inside it. The project's root folder is bind-mounted at the exact same path inside the container as on your host, so every path shown in this README, in build logs, or in error messages is identical whether a command runs on the host or inside the container.

  You will see a prompt like `I have no name!@<container-id>:/...`: this is expected. The container runs with your host's user and group IDs (`--user "$(id -u):$(id -g)"`) so that files created inside it keep your host ownership, but that ID has no matching entry in the container's `/etc/passwd`, hence the generic prompt. It does not affect anything.

## 💻 Build the image

**All the commands in this chapter run inside the Docker container opened by `./start-docker.sh`.**

### Setup the Yocto Build Environment

The project uses the official `bitbake-setup` tool (introduced in Yocto 5.3+) to automate the environment initialization using the `pyro-wrynose.conf.json` file.

Run the initialization command:

```bash
bitbake-setup init pyro-wrynose.conf.json
```

When prompted, answer the questions as follows:

```bash
A common site.conf file will be created, please check it is correct before running builds
...

Proceed? (y/N): y

# Press only the "Enter" key without entering a specific name for the setup directory (the default name will be "pyro-wrynose-pyro-rpi5")
Enter setup directory name [pyro-wrynose-pyro-rpi5]:

Initializing a setup directory in
...
Continue? (y/N): y
```

**This initialization only needs to be done once. For every subsequent session, you only need to source the build environment, as shown in [Build the pyronear-image](#build-the-pyronear-image).**

### 🔑 Keys generation

The final Yocto image will include a RAUC system for updates. These updates require RSA keys.
You must therefore generate these keys before starting the build. These keys will be stored in the project and used by RAUC to sign and verify updates.

* In the first step, you need to generate a certification authority (CA) and the associated key pairs. To do this, use the RAUC key generation script:

  ```bash
  ./bitbake-builds/pyro-wrynose-pyro-rpi5/layers/meta-rauc/scripts/openssl-ca.sh
  ```

* Copy the keyring file `ca.cert.pem` into the folder `credentials/rauc` at the root of the project, renaming it to `rauc-ca.cert.pem`:

  ```bash
  cp ./openssl-ca/dev/ca.cert.pem ./credentials/rauc/rauc-ca.cert.pem
  ```

* Copy the key file `development-1.key.pem` and the cert file `development-1.cert.pem` into the folder `credentials/rauc` at the root of the project, renaming them to `rauc.key.pem` and `rauc.cert.pem`:

  ```bash
  cp ./openssl-ca/dev/private/development-1.key.pem ./credentials/rauc/rauc.key.pem
  cp ./openssl-ca/dev/development-1.cert.pem ./credentials/rauc/rauc.cert.pem
  ```

* At this point, `credentials/rauc` should contain exactly these three files:

  ```bash
  $ ls credentials/rauc/
  rauc-ca.cert.pem  rauc.cert.pem  rauc.key.pem
  ```

* Once these files have been copied, you can safely delete the `openssl-ca` folder generated by the script.

`rauc-ca.cert.pem`, `rauc.cert.pem` and `rauc.key.pem` are the filenames expected by default by the Yocto layer. If you need to use different key pairs (e.g. per-environment), you have two options, both set in `local-layers/meta-pyronear/conf/layer.conf`:

* Copy your own certificates into the `credentials/rauc` folder at the root of the project, or point `RAUC_CREDENTIALS_DIR` (or `CREDENTIALS_DIR`) to a different folder - this moves the whole set of certificates (`rauc-ca.cert.pem`, `rauc.cert.pem`, `rauc.key.pem`) at once:

  ```bash
  CREDENTIALS_DIR := "/path/to/your/certificates"
  RAUC_CREDENTIALS_DIR := "${CREDENTIALS_DIR}/rauc"
  ```

* Or override `RAUC_CERT_FILE`, `RAUC_KEY_FILE` and/or `RAUC_CA_FILE` directly if you only need to change one filename without moving the others. `RAUC_CERT_FILE`/`RAUC_KEY_FILE` take a full path, while `RAUC_CA_FILE` is just a filename, looked up inside `RAUC_CREDENTIALS_DIR`:

  ```bash
  RAUC_CERT_FILE := "${RAUC_CREDENTIALS_DIR}/my-other-cert.pem"
  RAUC_KEY_FILE := "${RAUC_CREDENTIALS_DIR}/my-other-key.pem"
  RAUC_CA_FILE := "my-other-ca.cert.pem"
  ```

### Build the pyronear-image

* Source the Yocto/BitBake build environment:

  ```bash
  source bitbake-builds/pyro-wrynose-pyro-rpi5/build/init-build-env
  ```

Start the compilation of the `pyronear-image` custom image.

The first build takes hours (3 to 4 hours on a GitHub runner, for example) and downloads tens of GB. If it is interrupted, run the same command again: it resumes from where it stopped. If it then fails, see [Build interrupted mid-way](#build-interrupted-mid-way).

* **Production image**: Contains only what is strictly necessary to run the Pyro Engine:

    ```bash
    bitbake pyronear-image-prod
    ```

* **Development image**:  Contains development and debugging tools:
  * rootfs access without a password
  * nano
  * htop

    ```bash
    bitbake pyronear-image-dev
    ```

  **It is recommended to start by creating the image in dev mode in order to carry out the system configuration more efficiently thanks to the user "root" without password**

### Versioning

The OS version comes from git, so every image and bundle can be traced back to a commit.

* To release a version, tag `main` and push the tag, then build:

  ```bash
  git tag v1.2.0
  git push origin v1.2.0
  ```

* On the tag, the version is `1.2.0`. Three commits later it is `1.2.0-3-gabc1234`. Uncommitted changes add `-dirty`. Without any tag, it is the short commit.
* On a device, read it with `cat /etc/os-release`: `VERSION_ID` is the version and `BUILD_ID` is the commit.
* For a bundle, `rauc info <bundle>.raucb` shows the same version.
* The files in `deploy/images` carry it too, for example `pyronear-bundle-dev-pyronear-rpi5-1.2.0-3-gabc1234.raucb`. The names without a version, such as `pyronear-bundle-dev-pyronear-rpi5.raucb`, are links to the latest build.

The build needs the tags: fetch them with `git fetch --tags` if your clone does not have them.

## 🔁 Build with GitHub Actions

The images and bundles can also be built on GitHub, without a local Yocto setup. There are two workflows in `.github/workflows`:

| Workflow | File | Purpose |
| --- | --- | --- |
| Build Yocto Environment Docker image | `docker-image.yml` | Publishes the build container to `ghcr.io/<owner>/<repo>:latest` |
| Build Yocto images and RAUC bundles | `build.yml` | Builds the image and the RAUC bundle inside this container |

### First setup of a repository or fork

* Add the three RAUC files described in [Keys generation](#-keys-generation) as repository secrets (**Settings > Secrets and variables > Actions**). Use development keys here:

  | Secret | File |
  | --- | --- |
  | `RAUC_CA_CERT_PEM` | `rauc-ca.cert.pem` |
  | `RAUC_CERT_PEM` | `rauc.cert.pem` |
  | `RAUC_KEY_PEM` | `rauc.key.pem` |

* For releases, create an environment named `cred-prod` (**Settings > Environments**) with a required reviewer, and add the production keys to it as environment secrets. They have their own names, so that a missing production key stops the build instead of falling back on a development one:

  | Secret | File |
  | --- | --- |
  | `RAUC_PROD_CA_CERT_PEM` | `rauc-ca.cert.pem` |
  | `RAUC_PROD_CERT_PEM` | `rauc.cert.pem` |
  | `RAUC_PROD_KEY_PEM` | `rauc.key.pem` |

* Run **Build Yocto Environment Docker image** once. Run it again only when `support/docker/dockerfile` changes.

### Start a build

* **Manually**: in the **Actions** tab, select **Build Yocto images and RAUC bundles**, click **Run workflow**, then choose the branch and the image variant (`dev` or `prod`). The result is signed with the development keys.
* **With a tag**: pushing a tag (see [Versioning](#versioning)) builds the `prod` variant, signed with the production keys once a reviewer approves the run.

GitHub only shows the **Run workflow** button when the workflow file is on the default branch. The branch to build must contain it too.

A full build takes more than two hours. The image (`.wic.bz2` and `.wic.bmap`), the manifest and the bundle (`.raucb`) are then available in the **Artifacts** section of the run.

**A device only accepts bundles signed by the CA built into its image**: a bundle signed with the development keys cannot update a device running a release.

## 💾 Flash the microSD card

**This step runs on your host, not inside the container**: exit the container shell (or open a new terminal on your host) so that `bmaptool` has direct access to the microSD card device. The build outputs are visible either way, since the project's root folder is bind-mounted at the same path on the host and in the container.

* Insert the micro SD card into your computer.
* Note down the path to your microSD card (e.g. /dev/sdb or /dev/mmcblk0) to avoid any write errors :

  ```bash
  lsblk
  ```

* Unmount the partitions on the microSD card.
* Go to the deploy folder:

  ```bash
  cd bitbake-builds/pyro-wrynose-pyro-rpi5/build/tmp/deploy/images/pyronear-rpi5/
  ```

* Run the following command (replace `/dev/location_microSD` with your microSD card device, e.g., `/dev/sdb` or `/dev/mmcblk0`):

  ```bash
  # image prod
  sudo bmaptool copy pyronear-image-prod-pyronear-rpi5.rootfs.wic.bz2 /dev/location_microSD

  # image dev
  sudo bmaptool copy pyronear-image-dev-pyronear-rpi5.rootfs.wic.bz2 /dev/location_microSD
  ```

* Run the command "sync" before removing your microSD card :

  ```bash
  sync
  ```

**Now you can insert the micro-sd card into your Raspberry Pi 5 and turn it on.**

* On first boot, the `/data` partition automatically expands to occupy the SD card. **Do NOT power off during this first boot.** Check completion with `systemctl status expand-data.service` (`active (exited)`), or check that `/data/.resized` exists.

**If you used prod mode during image creation, you will need to log in with the "pi" user. Information about the default password and how to change it is available in the [Pi user login and password](#️-pi-user-login-and-password) section.**

**You can connect to the Raspberry Pi 5 via SSH to finish configuring the system. To do this, please follow the steps in the [Debug connection](#-debug-connection) section.**

## 🔌 Debug connection

You need access to your Raspberry Pi 5 to finish configuring it. For the first connection, it is recommended to use Ethernet.

Log in as `root` on the dev image (no password), and as `pi` on the prod image. The `pi` user needs `sudo` for system commands, so the commands to run on the Pi are written with `sudo`. They also work as `root`.

### UART

> [!WARNING]
> **The serial console is disabled by default.** With the default build, no UART gives access to the board: neither the J16 debug connector nor GPIO14/15 shows a login prompt or the kernel logs. This is the configuration to use for every device deployed in the field, so that nobody with physical access to the board can log in through a debug connector.
>
> The UART is a **development tool only**, mainly to debug a boot that fails (U-Boot, RAUC slot selection, kernel, systemd) or a board that is not reachable over the network. To use it, rebuild the image with `PYRONEAR_DEBUG_UART` set, as explained in the [UART](#-uart) section of the target configuration, and **never deploy that image in the field**.

Once the image is built with a debug UART, connect your Raspberry Pi 5 to your PC using a USB-to-TTL (3.3V) adapter, on the J16 debug connector or on GPIO14/15 depending on the value chosen. This gives you access to the debug console without a screen or a network connection.

* Open a serial terminal on your PC (e.g. Minicom, Screen or PuTTY) set to a baud rate of 115,200.

  ```bash
    # Replace /dev/ttyUSB0 with your UART device
    sudo screen /dev/ttyUSB0 115200
                  or
    sudo picocom -b 115200 /dev/ttyUSB0
  ```

  **How to identify your UART adapter ?**

  Run "ls /dev/ttyUSB*" or "ls /dev/ttyACM*" before and after plugging in your adapter to see which name appears.

* Once logged in, run the following command to retrieve the IP address:

  ```bash
  ip a
  ```

### SSH

The board can have two addresses on Ethernet at the same time:

* **DHCP address**: given by your router, when there is one. Look it up on the router (e.g. in its list of DHCP leases). With an image built with a debug UART, you can also connect via UART (see above) and run `ip a`.
* **Fixed address 10.0.0.10**: always there, even without a DHCP server. It is only reachable from a PC that has an address in `10.0.0.0/24`, in practice with a direct cable between the PC and the board. Behind a router, use the DHCP address.

Connect with the user of your image, `root` on the dev image or `pi` on the prod image:

```bash
ssh root@<pi-ip>   # dev image
ssh pi@<pi-ip>     # prod image
```

**For the future** if you want to connect the raspberry pi in wifi, you can refer to the [Network configuration](#-network-configuration) section.

## 🧩 Target configuration

The Pyronear solution (Docker images: **pyro-engine** and **pyro-camera-api**) is deployed on the Raspberry Pi 5 with Ansible, from [pi-manager-template](https://github.com/pyronear/pi-manager-template).

Follow [docs/station-setup.md](docs/station-setup.md), from step 3: it covers your private configuration repo, the `.env` file, the Ansible container, the deployment of one station, and the network and VPN settings.

> **Warning:** On a Yocto device, **never** run `setup_pi.sh` or `make init-one-engine`. They use `apt` and target Raspberry Pi OS. The guide says how to set up what they would have configured.

## 🛠️ Test

Once provisioning is complete, Ansible has installed all the configuration on the target and pulled the `pyro-engine` Docker image.

* Reconnect via SSH, either with the fixed IP or the DHCP-assigned IP (see [Debug connection](#-debug-connection)).
* Run this command in the Pi 5 terminal to check that everything is working properly:

  ```bash
  sudo docker logs -f engine
  ```

## 🔄 OS Update

The system uses a symmetric A/B rootfs layout managed by RAUC, consisting of two rootfs slots (`rootfs.0` / Slot A and `rootfs.1` / Slot B) and a persistent `/data` partition for user state, Docker images, and logs.

Updates are installed on the inactive slot while the active slot runs. Upon reboot, U-Boot switches to the updated slot. If the new slot does not boot, or boots but fails its health check, U-Boot falls back to the previous slot after 3 failed attempts (`BOOT_A_LEFT` / `BOOT_B_LEFT`). See [Boot verification](#boot-verification).

### 🚀 System Update

The OS update process consists of two steps:

* Build the RAUC bundle
* Manual update or using Ansible

#### **Build RAUC bundle image :**

* Build the ```.raucb``` image using the following command:

  ```bash
  # Production image
  bitbake pyronear-bundle-prod

  # Development image
  bitbake pyronear-bundle-dev
  ```

#### **Manual update :**

* Go to the deploy folder:

  ```bash
  cd bitbake-builds/pyro-wrynose-pyro-rpi5/build/tmp/deploy/images/pyronear-rpi5/
  ```

* Copy via scp the bundle image file (```.raucb```) :

  ```bash
  # bundle dev
  scp -O pyronear-bundle-dev-pyronear-rpi5.raucb root@X.X.X.X:/tmp/
  ```

  ```bash
  # bundle prod
  scp -O pyronear-bundle-prod-pyronear-rpi5.raucb pi@X.X.X.X:/tmp/
  ```

* Connect to the Pi 5 via SSH

* Run the update command:

  ```bash
  sudo rauc install /tmp/pyronear-bundle-*.raucb
  ```

If everything goes well, you should see the following message:

```bash
installing
  0% Installing
  0% Determining slot states
 10% Determining slot states done.
 10% Checking bundle
 10% Verifying signature
 20% Verifying signature done.
 20% Checking bundle done.
 20% Checking manifest contents
 30% Checking manifest contents done.
 30% Determining target install group
 40% Determining target install group done.
 40% Updating slots
 40% Checking slot rootfs.1 (B)
 46% Checking slot rootfs.1 (B) done.
 46% Copying image to rootfs.1
 47% Copying image to rootfs.1
 48% Copying image to rootfs.1
 49% Copying image to rootfs.1
 50% Copying image to rootfs.1
 51% Copying image to rootfs.1
 52% Copying image to rootfs.1
 53% Copying image to rootfs.1

...

 95% Copying image to rootfs.1
 96% Copying image to rootfs.1
 97% Copying image to rootfs.1
 98% Copying image to rootfs.1
 99% Copying image to rootfs.1
 99% Copying image to rootfs.1 done.
 99% Updating slots done.
100% Installing done.
Installing `/tmp/pyronear-bundle-prod-pyronear-rpi5.raucb` succeeded
  ```

To finish, you just need to restart the Raspberry Pi 5 in order to boot on the new image:

```bash
sudo reboot
```

* Once rebooted, check that the update was successful:

  ```bash
  sudo rauc status
  ```

  Here is an example of what you should see if the update was successful. Notice that the system has booted from rootfs.1 (B), the slot that was just updated.

  ```bash
  === System Info ===
  Compatible:  pyronear-rpi5
  Variant:     
  Booted from: rootfs.1 (B)

  === Bootloader ===
  Activated: rootfs.1 (B)

  === Slot States ===
  x [rootfs.1] (/dev/disk/by-partlabel/rootfsB, ext4, booted)
      bootname: B
      boot status: good

  o [rootfs.0] (/dev/disk/by-partlabel/rootfsA, ext4, inactive)
      bootname: A
      boot status: good
  ```

#### **Using Ansible :**

For the update process using Ansible, you will need the previously presented github repo : [pi-manager-template](https://github.com/pyronear/pi-manager-template)

* Copy the bundle image file (`.raucb`) in the folder `bundles` of `pi-manager-example` (**sister repo**) by renaming it to "`pyronear-bundle-rpi5.raucb`"

* Start the docker as explained in the [station setup guide](docs/station-setup.md)

* Run the update command:

  ```bash
  make update-os
  ```

### Boot verification

On each boot, U-Boot decrements the counter of the slot it starts (`BOOT_A_LEFT` or `BOOT_B_LEFT`). Once Linux runs, `pyronear-health-check.service` checks the storage, NetworkManager and Docker. Only when it passes does `rauc-mark-good.service` mark the booted slot as good and set its counter back to 3.

If the health check still fails after 5 minutes, the station reboots by itself. After 3 failed boots, U-Boot falls back to the other slot.

To verify a boot, including after an OTA update or a rollback, wait for the health check to finish (up to 5 minutes), then run these commands (with `sudo` on the prod image):

* `systemctl status pyronear-health-check.service rauc-mark-good.service`: both succeeded.
* `rauc status`: `Booted from` and `Activated` show the same slot, and its `boot status` is `good`. After an update, it is the slot that was just updated.
* `fw_printenv BOOT_ORDER BOOT_A_LEFT BOOT_B_LEFT`: `BOOT_ORDER` starts with the booted slot (for example `B A` when running on B), and the counter of that slot is 3.

## 🔧 Advanced configuration

### ⚙️ Pi user login and password

A default password is set for the pi user of the Yocto image, corresponding to the base password used on Pyronear equipment.

It is stored as a SHA-512 hash (the `PASSWD` variable) in `local-layers/meta-pyronear/recipes-core/users/user-pi.bb`.

**In case you want to change the password of the pi user**

The configuration of the pi user is done :

* In the file: `local-layers/meta-pyronear/recipes-core/users/user-pi.bb`

  1. Generate the hash of the new password:

     ```bash
     openssl passwd -6 "YourPassword"
     ```

  2. Place the obtained hash in the variable:

     ```file
     PASSWD = "[HASH_OF_YOUR_NEW_PASSWORD]"
     ```

* In the Pyronear Ansible: Follow the instructions in [Password Configuration](https://github.com/pyronear/pi-manager-example#c-camera--pi-credentials--vault-files-this-repo)

### 📟 UART

**By default, the serial console is disabled on both debug connectors (J16 and GPIO14/15).** Images for devices deployed in the field must always be built this way: a serial console gives a login prompt to anyone with physical access to the board.

The serial console is meant for **development only**: debugging a boot that fails (U-Boot, RAUC slot selection, kernel, systemd), or a board that cannot be reached over the network. It is controlled by the `PYRONEAR_DEBUG_UART` variable, defined in "```pyronear-rpi5.conf```":

| Value | Connector | What you get |
| --- | --- | --- |
| `none` (default) | none | No kernel console and no login prompt on any UART. **Use it for every field device.** |
| `j16` | J16 debug connector (uart10, `ttyAMA10`) | U-Boot and kernel boot logs, then a login prompt. The best choice to debug a boot that fails. |
| `gpio` | GPIO14/15 (RP1 uart0, `ttyAMA0`) | Kernel boot logs and a login prompt only: RP1 is only reachable once Linux brings up its PCIe link, so U-Boot stays silent there. Use it if you do not have the adapter cable for the J16 connector. |

To enable it, do not edit `pyronear-rpi5.conf`: set the variable in the `conf/local.conf` file of your build directory (e.g. `bitbake-builds/pyro-wrynose-pyro-rpi5/build/conf/local.conf`), then rebuild the image:

```file
PYRONEAR_DEBUG_UART = "j16"
```

Remove the line (or set it back to `"none"`) before building an image or a RAUC bundle for a field device.

Notes:

* The setting is part of the machine configuration (it writes `cmdline.txt` and `config.txt` on the boot partition, and the systemd units of the rootfs), so it applies to both `pyronear-image-dev` and `pyronear-image-prod`. Enabling it does not make an image a dev image, and the dev image does not enable it.
* A RAUC bundle only updates the rootfs, not the boot partition. To enable or disable the console on a board, reflash the SD card rather than installing a bundle.
* `ENABLE_UART = "1"` stays set in any case: U-Boot needs `enable_uart=1` in `config.txt` to run, but it does not open a console by itself.
* With `none`, U-Boot is silent and reads no input on its console (`CONFIG_SILENT_CONSOLE`, `stdin=nulldev`). If the kernel fails to boot, U-Boot resets the board instead of showing its prompt, so that RAUC falls back to the other slot.
* Even with `none`, the Raspberry Pi 5 firmware still prints logs on J16 at every boot, before U-Boot starts: the EEPROM bootloader, the VideoCore firmware (`MESS:` lines) and the ARM Trusted Firmware (`NOTICE: BL31`). These logs do not come from the Yocto image and do not accept any input.
* To check a board, run `cat /proc/cmdline` (expected: `console=tty1`, no `ttyAMA`) and `systemctl list-units 'serial-getty@*'` (expected: no unit).

### 📡 Network configuration

* **WiFi** :

  To get the list of available WiFi networks, use the following command:

  ```bash
  sudo nmcli dev wifi list
  ```

  Then use the `nmcli` command to configure the WiFi. You just need to replace `YourWiFiNetworkName` and `YourPassword` with your WiFi network information.

  ```bash
  sudo nmcli dev wifi connect "YourWiFiNetworkName" password "YourPassword" 
  ```

## ⚠️ RAUC note

If an update turns out to be faulty, roll back to the previous slot:

```bash
sudo rauc status mark-active other
sudo reboot
```

After rebooting, check the slot as described in [Boot verification](#boot-verification).

## 🧯 Troubleshooting

### Git fetch blocked

Some recipes fetch over plain `git://` (port 9418), which is blocked on many company/ISP networks. To avoid this, the `git-https-premirrors` fragment, enabled by default in `pyro-wrynose.conf.json`, fetches every `git://` source over `https://` instead.

### DNS failures that look like mirror 404s

Symptom: fetches fail with `Temporary failure in name resolution` on hosts such as `api.github.com`, `downloads.yoctoproject.org` or `mirrors.edge.kernel.org`. BitBake then falls back to its mirrors, which answer 404, and the final error only mentions the 404.

Cause: the container uses the host resolver (often the ISP box), which may not keep up with the parallel fetches of a build.

Workaround: in your local copy of `start-docker.sh`, add public DNS servers to the `docker run` command, then restart the container:

```bash
docker run --rm -it \
    --dns 1.1.1.1 --dns 8.8.8.8 \
    ...
```

Do not commit this change: some networks block outbound DNS, and the build would then fail for everyone on them.

### Build interrupted mid-way

Symptom: a Docker daemon restart (for example during a system upgrade), a power loss or a killed build stops the build. Relaunching it resumes from where it stopped, but it may fail on a recipe with an error that no change explains, such as an `undefined reference` link error.

Cause: the interruption left partly written files in the recipe's work directory.

Fix:

1. Start the Docker container with `./start-docker.sh`, source the build environment and build the image again (see [Build the pyronear-image](#build-the-pyronear-image)). If it fails, the error names the broken recipe, in any task: `Task (.../<recipe>_<version>.bb:do_<task>) failed`.
2. Clean that recipe, then build again, either the recipe alone or the whole image:

   ```bash
   bitbake -c clean <recipe>
   bitbake <recipe>              # or the whole image: bitbake pyronear-image-prod
   ```

3. If the recipe still fails, clean its shared state too, so that it is rebuilt from scratch, then build again:

   ```bash
   bitbake -c cleansstate <recipe>
   ```

### No console on the UART

This is the expected behavior: the serial console is disabled by default (`PYRONEAR_DEBUG_UART = "none"`). To get one on a development board, set `PYRONEAR_DEBUG_UART` in `conf/local.conf` and reflash the SD card, as explained in the [UART](#-uart) section.

### A login prompt is still available on J16 or GPIO14/15

The board was probably updated with a RAUC bundle rather than reflashed. The kernel `console=` parameter lives in `cmdline.txt` on the boot partition, which bundles do not update. Check with `cat /proc/cmdline`: if it contains `ttyAMA`, reflash the SD card with an image built with `PYRONEAR_DEBUG_UART = "none"`.

### Build fails with "RPI_USE_U_BOOT requires to enable the UART in config.txt"

`ENABLE_UART = "0"` was set. U-Boot needs `enable_uart=1` on the Raspberry Pi 5, and meta-raspberrypi refuses this combination. Keep `ENABLE_UART = "1"`: it does not open a console by itself, the console is controlled by `PYRONEAR_DEBUG_UART` only.

After a U-Boot or meta-raspberrypi update, check whether this requirement still holds (see the TODO in `pyronear-rpi5.conf`). If it no longer does, `ENABLE_UART` can be set to `"0"` when no debug UART is requested, to disable the UART at firmware level as well.
