FILESEXTRAPATHS:prepend := "${THISDIR}/files:"

SRC_URI:append:raspberrypi5 = " file://rpi5-fix-uart.cfg"

# No serial debug console requested (PYRONEAR_DEBUG_UART, machine conf):
# U-Boot prints nothing and reads no input on its console.
SRC_URI:append:raspberrypi5 = "${@oe.utils.conditional( \
    'PYRONEAR_DEBUG_UART', 'none', \
    ' file://silent-console.cfg' \
    ' file://0001-rpi-silent-console-by-default.patch', \
    '', d)}"
