# Expose the git commit the image was built from in /etc/os-release
OS_RELEASE_FIELDS += "BUILD_ID"
BUILD_ID = "${PYRONEAR_COMMIT}"
