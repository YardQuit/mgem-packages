#!/usr/bin/bash
#
# Checks that the build stops when something that goes into mgem-hyprland has
# changed without a new release number, and how scripts/raise-release.sh counts.
# Works on a copy and needs neither podman nor a network.
set -uo pipefail

cd "$(dirname "$0")/.." || exit 1

work="$(mktemp -d)"
trap 'rm -rf "${work}"' EXIT
failed=0
check() {
    if [ "$2" = "$3" ]; then echo "PASS $1"; else echo "FAIL $1: $2, not $3"; failed=1; fi
}
afresh() { rm -rf "${work:?}"/*; cp -r packages scripts "${work}/"; }
number() { cut -d' ' -f1,2 "${work}/packages/mgem-hyprland.release"; }
# Whether the build goes on. rpm is a stand-in that ends it right after the check.
export ON="${work}/on"
rpm() { echo "goes on" > "${ON}"; return 1; }
export -f rpm
goes_on() {
    rm -f "${ON}"
    "${work}/packages/build-rpms.sh" build "${work}/none" "${work}/out" > /dev/null 2>&1
    cat "${ON}" 2> /dev/null || echo stops
}

afresh
check "as it is" "$(goes_on)" "goes on"
read -r version release _ < packages/mgem-hyprland.release
for change in 's/^\(hyprutils \)[^ ]*/\19.9.9/ sources' 's/^\(glaze \)[^ ]*/\19.9.9/ sources' 's/MGEM/Mgem/ mgem-hyprland.spec' \
    's/MGEM/Mgem/ cmake-project.spec' 's/MGEM/Mgem/ patches/xdg-desktop-portal-hyprland/own-names.patch' 's|^OWN_FOLDER=.*|OWN_FOLDER=/opt/x| build-rpms.sh'; do
    afresh
    sed -i "${change% *}" "${work}/packages/${change##* }"
    check "a change in ${change##* }" "$(goes_on)" stops
    "${work}/scripts/raise-release.sh"
    check "with a new number" "$(number) $(goes_on)" "${version} $((release + 1)) goes on"
done
afresh
sed -i 's/^\(gliff \)[^ ]*/\19.9.9/' "${work}/packages/sources"
check "a change of Gliff" "$(goes_on)" "goes on"
sed -i 's/^\(hyprland \)[^ ]*/\19.9.9/' "${work}/packages/sources"
"${work}/scripts/raise-release.sh"
check "a new Hyprland begins at 1" "$(number)" "9.9.9 1"
"${work}/scripts/raise-release.sh"
check "and can be built again" "$(number)" "9.9.9 2"
exit "${failed}"
