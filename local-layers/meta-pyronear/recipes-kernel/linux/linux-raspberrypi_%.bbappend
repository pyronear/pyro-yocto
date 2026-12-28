FILESEXTRAPATHS:prepend := "${THISDIR}/files:"

# iptables raw table, needed by Docker bridge networks
SRC_URI:append = " file://docker-iptables-raw.cfg"

# Turn off the subsystems a Pyronear station never uses (sound, other network
# cards, exotic file systems, ...). See the fragment for what is kept on
# purpose.
SRC_URI:append = " file://pyronear-slim.cfg"

# Hardware the stations may use one day: each fragment turns one part off and
# follows a feature, so that turning the feature on is enough to get the
# Raspberry Pi defaults back.
# - Bluetooth and Wi-Fi: distro features ("bluetooth", "wifi"), which only
#   count when the machine has them too (COMBINED_FEATURES).
# - Display, GPU and video decoding: the "vc4graphics" machine feature, set
#   by meta-raspberrypi unless DISABLE_VC4GRAPHICS = "1".
SRC_URI:append = " \
    ${@bb.utils.contains('COMBINED_FEATURES', 'bluetooth', '', 'file://pyronear-no-bluetooth.cfg', d)} \
    ${@bb.utils.contains('COMBINED_FEATURES', 'wifi', '', 'file://pyronear-no-wifi.cfg', d)} \
    ${@bb.utils.contains('MACHINE_FEATURES', 'vc4graphics', '', 'file://pyronear-no-display.cfg', d)} \
"

# Kernel features added by meta-virtualization that a Raspberry Pi running
# containers does not need. They are applied after the SRC_URI fragments, so
# they would turn back on what the fragments above turn off:
# - virtio.scc: virtual machine guest drivers (it also forces DRM=y and
#   the virtio GPU)
# - vswitch.scc: Open vSwitch
KERNEL_FEATURES:remove = "cfg/virtio.scc cfg/vswitch.scc"
