SUMMARY = "Keep the systemd journal across reboots"
DESCRIPTION = "Binds /data/journal over /var/log/journal so journald writes to \
the persistent data partition instead of the volatile /var/log."
LICENSE = "Apache-2.0"
LIC_FILES_CHKSUM = "file://${COMMON_LICENSE_DIR}/Apache-2.0;md5=89aea4e17d99a7cacdbeed46a0096b10"

inherit systemd

SRC_URI = " \
    file://var-volatile-log-journal.mount \
    file://10-persistent.conf \
    file://journal-flush-mounts.conf \
"

S = "${UNPACKDIR}"

do_configure[noexec] = "1"
do_compile[noexec] = "1"

SYSTEMD_SERVICE:${PN} = "var-volatile-log-journal.mount"
SYSTEMD_AUTO_ENABLE = "enable"

do_install() {
    install -d ${D}${systemd_system_unitdir}
    install -m 0644 ${UNPACKDIR}/var-volatile-log-journal.mount ${D}${systemd_system_unitdir}/var-volatile-log-journal.mount

    install -d ${D}${systemd_system_unitdir}/systemd-journal-flush.service.d
    install -m 0644 ${UNPACKDIR}/journal-flush-mounts.conf ${D}${systemd_system_unitdir}/systemd-journal-flush.service.d/10-persistent-journal.conf

    install -d ${D}${sysconfdir}/systemd/journald.conf.d
    install -m 0644 ${UNPACKDIR}/10-persistent.conf ${D}${sysconfdir}/systemd/journald.conf.d/10-persistent.conf
}

FILES:${PN} += " \
    ${systemd_system_unitdir}/var-volatile-log-journal.mount \
    ${systemd_system_unitdir}/systemd-journal-flush.service.d/10-persistent-journal.conf \
    ${sysconfdir}/systemd/journald.conf.d/10-persistent.conf \
"
