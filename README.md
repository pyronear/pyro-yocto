# Pyro Yocto

This repository is the manual for building, flashing, provisioning, and updating the Yocto image used to run Pyro-Engine on a Raspberry Pi 5. It covers:

* Setting up the Yocto build environment and building the `pyronear-image` (dev or prod)
* Flashing the image onto a microSD card
* Provisioning the Raspberry Pi 5 with Ansible (network, credentials, Docker services)
* Building and deploying RAUC OTA update bundles, and managing OS updates

For the end-to-end procedure, from a blank SD card to a running engine deployed with pi-manager-template, see [docs/station-setup.md](docs/station-setup.md).

For what was tested on a real board, and what is still open, see [docs/validation-1.0.1.md](docs/validation-1.0.1.md).

## ✅ Prerequisites

### Hardware

#### Host

Follow Yocto's official [system requirements](https://docs.yoctoproject.org/ref-manual/system-requirements.html):

* At least 140 GB of free disk space (more for complex images, running multiple builds, or caching build artifacts)
* As much RAM and as many CPU cores as possible (builds can technically run with 32 GB of RAM on a 4-core machine, but will be much faster with more)

#### Target

* You will need a Raspberry Pi 5 (minimum 2 GB RAM)
* You will need a micro SD card (minimum 4 GB)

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

Start the compilation of the `pyronear-image` custom image:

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

The build needs the tags: fetch them with `git fetch --tags` if your clone does not have them.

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

**If you used prod mode during image creation, you will need to log in with the "pi" user. Information about the default password and how to change it is available in the [Pi user login and password](#️-pi-user-login-and-password) section.**

**You can connect to the Raspberry Pi 5 via SSH or via the UART to finish configuring the system. To do this, please follow the steps in the [Debug connection](#-debug-connection) section.**

## 🔌 Debug connection

You need access to your Raspberry Pi 5 to finish configuring it. For the first connection, it is recommended to use Ethernet.

### UART

Connect your Raspberry Pi 5 to your PC using a USB-to-TTL (3.3V) adapter. This gives you access to the debug console without a screen or a network connection, and is the way to retrieve the Ethernet IP address when the target is configured for DHCP (see SSH below).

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

The target ships with two possible Ethernet configurations:

* **Fixed IP** : connect directly, the address is **10.0.0.10** :

  ```bash
  ssh your-user@10.0.0.10
  ```

* **DHCP** : connect via UART (see above) and run `ip a` to retrieve the IP address assigned by your DHCP server, then SSH to it.

**For the future** if you want to connect the raspberry pi in wifi, you can refer to the [Network configuration](#-network-configuration) section.

## 🧩 Target configuration

This section explains how to provision the Raspberry Pi 5 with Ansible. It allows you to provide the essential files for setting up the Pyronear solution (Docker images: **pyro-engine** and **pyro-camera-api**).

Then configure these two repo folders using their respective documentation :

* [pi-manager-template](https://github.com/pyronear/pi-manager-template#setup)
* [pi-manager-example](https://github.com/pyronear/pi-manager-example#step-2--configure-the-api-url-and-credentials) (It is not necessary to perform step 1 because the Yocto image already embeds the elements)

### 🤖 Ansible

Once the environment is configured, we need to install all the essential elements for the operation of Pyronear's AI.

* Create a folder for the Ansible configuration.

  ```bash
  mkdir Ansible-conf
  cd Ansible-conf
  ```

* Install the "pi-manager-template" repo inside this Ansible configuration folder:

  ```bash
  git clone https://github.com/pyronear/pi-manager-template.git
  ```

* Also install the "pi-manager-example" repo in this Ansible configuration folder:

  ```bash
  git clone https://github.com/pyronear/pi-manager-example.git
  ```

* To configure Ansible, we must first place ourselves in a Python venv environment:
  * We navigate to the same directory as the two folders we just cloned:

  ```bash
  python3 -m venv venv
  source venv/bin/activate
  ```

## ▶️ Provisioning

We will now launch the Ansible configured previously.

* Verify that we are in the Python virtual environment:

* Go to the "pi-manager-template" folder

  ```bash
  cd pi-manager-template
  ```

* Launch the following command to set up docker:

  ```bash
  make ansible-up
  ```

* Deploy Ansible on the Raspberry Pi(s) with:

  ```bash
  make deploy-all-engines
  ```

## 🛠️ Test

Once provisioning is complete, Ansible has installed all the configuration on the target and pulled the `pyro-engine` Docker image. The system then reboots.

* Reconnect via SSH, either with the fixed IP or the DHCP-assigned IP (see [Debug connection](#-debug-connection)).
* Run this command in the Pi 5 terminal to check that everything is working properly:

  ```bash
  docker logs -f engine
  ```

## 🔄 OS Update

The system uses a symmetric A/B rootfs scheme managed by RAUC: an update is installed on the currently inactive slot while the other one keeps running, then the device boots on the newly updated slot, which makes rollback straightforward if something goes wrong.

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
  scp pyronear-bundle-dev-pyronear-rpi5.raucb your-user@X.X.X.X:/tmp/
  ```

  ```bash
  # bundle prod
  scp pyronear-bundle-prod-pyronear-rpi5.raucb your-user@X.X.X.X:/tmp/
  ```

* Connect to the Pi 5 via SSH

* Run the update command:

  ```bash
  rauc install /tmp/pyronear-bundle-*.raucb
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

To finish, you just need to restart the Raspberry Pi 5 in order to boot on the new image.

* Once rebooted, check that the update was successful:

  ```bash
  rauc status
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

* Start the docker as explained in the [Provisioning](#️-provisioning) section

* Run the update command:

  ```bash
  make update-os
  ```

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

In the machine configuration file "```pyronear-rpi5.conf```", you can choose the serial port to use for debugging:

```file
# Enable serial port for debugging and communication
# Choice of console UART:
# - ENABLE_UART_UART0 = "1" : console on GPIO14/15 (RP1 uart0, via the uart0-pi5 overlay).
#   RP1 is only reachable once Linux brings up it PCIe link,
#   so U-Boot itself stays silent on this uart, only the kernel console works there.
# - ENABLE_UART_UART0 = "0": console on the J16 debug connector (uart10, SoC-native, always available).
#   Both U-Boot's and the kernel's boot logs become visible there.
```

* If you want to have U-boot debugging, you must set ```ENABLE_UART_UART0 = "0"```.

* If you don't have the adapter cable for the J16 port, use the GPIO ports (14/15) by setting ```ENABLE_UART_UART0 = "1"```.
  However, note that the kernel console will be available, but not U-Boot.

### 📡 Network configuration

* **WiFi** :

  To get the list of available WiFi networks, use the following command:

  ```bash
  nmcli dev wifi list
  ```

  Then use the `nmcli` command to configure the WiFi. You just need to replace `YourWiFiNetworkName` and `YourPassword` with your WiFi network information.

  ```bash
  nmcli dev wifi connect "YourWiFiNetworkName" password "YourPassword" 
  ```

## ⚠️ RAUC note

If an update turns out to be faulty, you can roll back to the previous slot:

```bash
# You must replace "X" by the number of the targeted slot.
rauc status mark-active rootfs.X
```

It is then recommended to restart the Raspberry Pi 5 in order to boot on the previous image.

```bash
reboot
```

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
