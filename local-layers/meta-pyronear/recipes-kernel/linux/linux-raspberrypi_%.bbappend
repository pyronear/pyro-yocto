FILESEXTRAPATHS:prepend := "${THISDIR}/files:"

# Turn off the subsystems a Pyronear station never uses (sound, Bluetooth,
# display, other network cards, exotic file systems, ...). See the fragment
# for what is kept on purpose.
SRC_URI:append = " file://pyronear-slim.cfg"

# Kernel features added by meta-virtualization that a Raspberry Pi running
# containers does not need. They are applied after the SRC_URI fragments, so
# they would turn back on what pyronear-slim.cfg turns off:
# - virtio.scc: virtual machine guest drivers (it also forces DRM=y and
#   the virtio GPU)
# - vswitch.scc: Open vSwitch
KERNEL_FEATURES:remove = "cfg/virtio.scc cfg/vswitch.scc"
