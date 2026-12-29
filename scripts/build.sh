#!/usr/bin/bash
#
# Makes the packages of this checkout available to podman as an image and prints
# its name. Progress goes to stderr.
#
# Usage:
#   scripts/build.sh                      build localhost/mgem-packages
#   scripts/build.sh <repository>         take it from there, such as from
#                                         ghcr.io/<owner>/mgem-packages, when it
#                                         has the tag of scripts/packages-key.sh,
#                                         and build it otherwise
#   scripts/build.sh <repository> --push  the same, and publish it once
#                                         tests/release.sh, tests/install.sh and tests/beside.sh
#                                         have passed
#
# A build takes the better part of an hour on a small machine. Pushing needs a
# login to the registry first.
set -euo pipefail

cd "$(dirname "$0")/.."

REPOSITORY="${1:-localhost/mgem-packages}"
PUSH="${2:-}"
REF="${REPOSITORY}:$(./scripts/packages-key.sh)"
echo "Packages: ${REF}" >&2

if [[ "${REPOSITORY}" != localhost/* ]] && podman pull --quiet "${REF}" > /dev/null 2>&1; then
    echo "Published already, so nothing is built." >&2
else
    podman build --format docker --tag "${REF}" . >&2
    if [ "${PUSH}" = "--push" ]; then
        ./tests/release.sh >&2
        ./tests/install.sh "${REF}" >&2
        ./tests/beside.sh "${REF}" >&2
        podman push "${REF}" >&2
    fi
fi
echo "${REF}"
