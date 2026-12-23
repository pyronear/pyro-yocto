SUMMARY = "Health check gating RAUC's mark-good"
DESCRIPTION = "Holds boot-complete.target until the OS is known to work, so a broken \
slot is never marked good and U-Boot falls back to the other one."
LICENSE = "Apache-2.0"
LIC_FILES_CHKSUM = "file://${COMMON_LICENSE_DIR}/Apache-2.0;md5=89aea4e17d99a7cacdbeed46a0096b10"

inherit systemd

# rauc-mark-good provides the unit that waits on boot-complete.target
# coreutils: the script needs timeout, which the busybox defconfig does not enable
RDEPENDS:${PN} += "rauc rauc-mark-good docker-moby coreutils"

SRC_URI = " \
    file://pyronear-health-check.sh \
    file://pyronear-health-check.service \
"

S = "${UNPACKDIR}"

do_configure[noexec] = "1"
do_compile[noexec] = "1"

SYSTEMD_SERVICE:${PN} = "pyronear-health-check.service"
SYSTEMD_AUTO_ENABLE = "enable"

do_install() {
    install -d ${D}${bindir}
    install -m 0755 ${UNPACKDIR}/pyronear-health-check.sh ${D}${bindir}/pyronear-health-check.sh

    install -d ${D}${systemd_system_unitdir}
    install -m 0644 ${UNPACKDIR}/pyronear-health-check.service ${D}${systemd_system_unitdir}/pyronear-health-check.service
}

FILES:${PN} += " \
    ${bindir}/pyronear-health-check.sh \
    ${systemd_system_unitdir}/pyronear-health-check.service \
"
