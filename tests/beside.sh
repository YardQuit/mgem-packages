#!/usr/bin/bash
#
# Installs mgem-hyprland beside a Hyprland from elsewhere, older and newer, and
# checks that neither changes, stops or replaces the other: installed in either
# order, upgraded and removed. The other one is made up, with the file names that
# Hyprland and its companions have. Also that what MGEM ran before moves over, with
# the packages of that time, which are published, and then leaves room for a
# Hyprland with newer libraries.
#
# Usage:
#   tests/beside.sh <packages-image>
set -euo pipefail

cd "$(dirname "$0")/.."

IMAGE="${1:?usage: $0 <packages-image>}"
BEFORE=ghcr.io/yardquit/mgem-packages:5c019bacbbd6f462@sha256:a0e98447ccfe0389fc07ee71e33b95a980e0e612bfa5fdff7e90e90f0175d332
podman image exists "${BEFORE}" || podman pull --quiet "${BEFORE}" > /dev/null
BASE_IMAGE="$(sed -n 's/^ARG BASE_IMAGE=//p' Containerfile)"

podman run --rm --interactive --security-opt label=disable --mount "type=image,source=${IMAGE},destination=/packages" \
    --mount "type=image,source=${BEFORE},destination=/before" --volume "${PWD}/packages/sources:/sources:ro" \
    "${BASE_IMAGE}" bash -s <<'IN'
set -uo pipefail
failed=0
OWN=/usr/lib64/mgem/hyprland
check() {
    if [ "$2" = "$3" ]; then echo "PASS $1"; else echo "FAIL $1: $2, not $3"; failed=1; fi
}
install() { dnf -y -q install --setopt=install_weak_deps=False "$@" > /tmp/log 2>&1 < /dev/null || { cat /tmp/log; return 1; }; }
remove() { dnf -y -q remove "$@" > /tmp/log 2>&1 < /dev/null || { cat /tmp/log; return 1; }; }
version() { rpm -q --qf '%{VERSION}-%{RELEASE}' "$1"; }
# What rpm finds changed in a package since it was installed.
changed() { rpm -V "$@" 2>&1; }
logins() { ls /usr/share/wayland-sessions 2> /dev/null | paste -sd' '; }

install rpm-build || exit 1

## Every name that a package of Hyprland, its libraries, dialogs or portal takes.
made_up() {  # $1: version, $2: release, $3: number of the library
    cat > /tmp/hyprland.spec <<SPEC
Name: hyprland
Version: $1
Release: $2%{?dist}
Summary: made up
License: MIT
BuildArch: x86_64
%global debug_package %{nil}
Provides: hyprlang = $1 hyprcursor = $1 hyprgraphics = $1 aquamarine = $1 hyprtoolkit = $1
Provides: hyprland-guiutils = $1 xdg-desktop-portal-hyprland = $1 libhyprutils.so.$3()(64bit)
%description
Made up.
%install
cd %{buildroot}
for file in usr/bin/{Hyprland,hyprland,hyprctl,start-hyprland,hyprpm,hyprland-dialog,hyprland-share-picker} \
    usr/lib64/lib{hyprutils,hyprlang,hyprcursor,hyprgraphics,hyprwire,aquamarine,hyprtoolkit}.so.$3 \
    usr/lib/systemd/user/{hyprland-session.target,xdg-desktop-portal-hyprland.service} \
    usr/libexec/xdg-desktop-portal-hyprland usr/share/hypr/{hyprland.lua,lockdead.png,wall0.png} \
    usr/share/dbus-1/services/org.freedesktop.impl.portal.desktop.hyprland.service \
    usr/share/wayland-sessions/{hyprland,hyprland-uwsm}.desktop \
    usr/share/xdg-desktop-portal/hyprland-portals.conf usr/share/xdg-desktop-portal/portals/hyprland.portal; do
    mkdir -p "\${file%/*}"; printf '#!/bin/sh\necho foreign $1\n' > "\$file"; chmod 755 "\$file"; echo "/\$file"
done > %{_builddir}/files
%files -f %{_builddir}/files
SPEC
    rpmbuild -bb --quiet --define "_rpmdir /tmp/made" --define "_build_name_fmt %%{NAME}-%%{VERSION}-%%{RELEASE}.rpm" \
        /tmp/hyprland.spec > /tmp/log 2>&1 || { cat /tmp/log; exit 1; }
}
made_up 0.50.0 1 6
made_up 0.57.2 1 13
made_up 0.99.0 1 40
older=/tmp/made/hyprland-0.50.0-1.fc45.rpm
same=/tmp/made/hyprland-0.57.2-1.fc45.rpm
newer=/tmp/made/hyprland-0.99.0-1.fc45.rpm
## A library in a package of its own, as they are elsewhere.
cat > /tmp/hyprutils.spec <<'SPEC'
Name: hyprutils
Version: 0.99.0
Release: 1%{?dist}
Summary: made up
License: MIT
Provides: libhyprutils.so.40()(64bit)
%description
Made up.
%files
SPEC
rpmbuild -bb --quiet --define "_rpmdir /tmp/made" --define "_build_name_fmt %%{NAME}-%%{VERSION}-%%{RELEASE}.rpm" \
    /tmp/hyprutils.spec > /tmp/log 2>&1 || { cat /tmp/log; exit 1; }
ours=(/packages/rpms/mgem-hyprland-*.rpm)

echo "== the package"
check "one package holds it" "${#ours[@]}" 1
check "no part of it is published beside it" "$(ls /packages/rpms /packages/devel | grep -E '^(hypr|aquamarine|xdg)')" ""
check "outside its folder are only the portal's files" \
    "$(rpm -qp --nosignature --qf '[%{FILENAMES}\n]' "${ours[@]}" | grep -vE "^($OWN(/.*)?|/usr/lib64/mgem)$" | paste -sd' ')" \
    "/usr/lib/systemd/user/mgem-portal.service /usr/share/dbus-1/services/org.freedesktop.impl.portal.desktop.mgem.service /usr/share/xdg-desktop-portal/portals/mgem.portal"
all=("${ours[@]}" /packages/devel/mgem-hyprland-devel-*.rpm)
check "it gives nothing but its own name" \
    "$(rpm -qp --nosignature --provides "${all[@]}" | grep -vE '^(mgem-hyprland(-devel)?(\(x86-64\))?|bundled\(.*\)) = ')" ""
check "it tells which parts are in it" "$(rpm -qp --nosignature --provides "${ours[@]}" | grep '^bundled' | sort)" \
    "$(awk '$3 == "hyprland" { print "bundled(" $1 ") = " $2 }' /sources | sort)"
check "it asks for no library of Hyprland's" \
    "$(rpm -qp --nosignature --requires "${all[@]}" | grep -iE 'hypr|aquamarine' | grep -v '^mgem-hyprland(x86-64) = ')" ""
check "it stands in the way of no package" "$(rpm -qp --nosignature --conflicts "${all[@]}")" ""
former=(/before/rpms/{hypr,aquamarine,xdg-desktop-portal-hyprland}*.rpm)
check "it replaces only the packages that MGEM had before" "$(rpm -qp --nosignature --obsoletes "${all[@]}" | sort)" \
    "$(rpm -qp --nosignature --qf '%{NAME} = %{VERSION}-%{RELEASE}\n' "${former[@]}" | sort)"

runs() { "$OWN/bin/Hyprland" --version 2>&1 | head -n 1 | cut -d' ' -f1,2; }
sound() {  # $1: what was done, $2: the other version, or nothing
    check "$1: MGEM's is whole" "$(changed mgem-hyprland)" ""
    check "$1: it runs" "$(runs)" "Hyprland 0.57.2"
    check "$1: with its own libraries" "$(ldd "$OWN"/bin/* "$OWN"/libexec/* "$OWN"/lib64/*.so.* 2> /dev/null |
        grep -P '^\t.*(lib(hypr|aquamarine)|not found)' | grep -v "=> $OWN/lib64/")" ""
    if [ -n "$2" ]; then
        check "$1: the other is whole" "$(changed hyprland)" ""
        check "$1: its commands are the usual ones" "$(Hyprland) $(hyprctl)" "foreign $2 foreign $2"
        check "$1: only it can be logged in to" "$(logins)" "hyprland-uwsm.desktop hyprland.desktop"
    else
        check "$1: no login of it is there" "$(logins)" ""
    fi
}

echo "== MGEM's first"
install "${ours[@]}"
own="$(version mgem-hyprland)"
sound "alone" ""
install "$older"; sound "an older one is added" 0.50.0
install "$newer"; sound "that is upgraded" 0.99.0
remove hyprland; sound "and removed" ""

echo "== the other first"
for other in "$older" "$same" "$newer"; do
    remove mgem-hyprland
    install "$other"
    install "${ours[@]}"
    number="$(version hyprland)"
    sound "beside ${number%-*}" "${number%-*}"
    check "beside ${number%-*}: that is still there" "$number" "$(rpm -qp --nosignature --qf '%{VERSION}-%{RELEASE}' "$other")"
    remove mgem-hyprland
    check "MGEM's is removed: ${number%-*} is whole" "$(changed hyprland) $(Hyprland)" " foreign ${number%-*}"
    check "and nothing of MGEM's is left" "$(ls -d /usr/lib64/mgem 2> /dev/null)" ""
    remove hyprland
done

echo "== what MGEM ran before"
remove mgem-hyprland
install "${former[@]}"
check "it was there, with its logins" "$(logins)" "hyprland-uwsm.desktop hyprland.desktop"
install "${ours[@]}"
check "it is gone, with its libraries and logins" "$(rpm -qa --qf '%{NAME} %{RELEASE}\n' | grep 'mgem' | grep -v '^mgem-') $(logins)" " "
sound "moved over" ""
install /tmp/made/hyprutils-0.99.0-1.fc45.rpm "$newer"
check "then one with newer libraries is added" "$(version hyprutils) $(version hyprland)" "0.99.0-1.fc45 0.99.0-1.fc45"
sound "beside newer libraries" 0.99.0
exit "$failed"
IN
