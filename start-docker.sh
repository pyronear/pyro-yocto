#!/usr/bin/env bash

PROJECT_PATH=$(dirname "$(realpath "$0")")
DOCKER_DIR="${PROJECT_PATH}/support/docker"

if [[ ! -f "${DOCKER_DIR}/image-info" ]]; then
    echo "Error: 'image-info' file not found."
    exit 1
fi
source "${DOCKER_DIR}/image-info"

# (Re)builds the image only if needed: missing, or dockerfile changed.
"${DOCKER_DIR}/build-docker.sh"

# The OS version is read from git during the build. In a linked worktree the
# git metadata lives outside PROJECT_PATH, so mount it too (same path as on the
# host). In a normal clone this is PROJECT_PATH/.git, already mounted.
GIT_COMMON_DIR=$(git -C "${PROJECT_PATH}" rev-parse --path-format=absolute --git-common-dir)

# Run docker image
echo "starting docker image ${IMAGE_NAME}..."
docker run --rm -it \
    --user "$(id -u):$(id -g)" \
    -v $(readlink -f $SSH_AUTH_SOCK):/ssh-agent -e SSH_AUTH_SOCK=/ssh-agent \
    -v "${HOME}/.gitconfig:/etc/gitconfig" \
    -v "${PROJECT_PATH}:${PROJECT_PATH}" \
    -v "${GIT_COMMON_DIR}:${GIT_COMMON_DIR}" \
    -w "${PROJECT_PATH}" \
    "${IMAGE_NAME}"
