#!/usr/bin/bash
#
# Gives mgem-hyprland a new release number: one more, or 1 for a new Hyprland.
#
# Usage:
#   scripts/raise-release.sh
#
# Run it when a part, a patch or a spec of mgem-hyprland has changed; the build
# stops until that is done. Run it also when Fedora has a new version of a library
# that Hyprland links to and the package only has to be built again, which the
# build cannot tell. A computer takes a new package only when its number is higher,
# and mgem-frame has to be built again for each.
#
# packages/mgem-hyprland.release has Hyprland's version, the number and the sum of
# what went into the package.
set -euo pipefail

cd "$(dirname "$0")/.."

FILE=packages/mgem-hyprland.release
version="$(awk '$1 == "hyprland" { print $2 }' packages/sources)"
read -r before release _ < "${FILE}"
if [ "${version}" != "${before}" ]; then release=0; fi
echo "${version} $((release + 1)) $(packages/build-rpms.sh sum)" > "${FILE}"
