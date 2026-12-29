#!/usr/bin/bash
#
# Installs the built packages in a fresh Fedora, starts each program, and builds
# the smallest possible plugin for Hyprland with the headers. tests/beside.sh has
# the Hyprland of others.
#
# Usage:
#   tests/install.sh <packages-image>
set -euo pipefail

cd "$(dirname "$0")/.."

IMAGE="${1:?usage: $0 <packages-image>}"
BASE_IMAGE="$(sed -n 's/^ARG BASE_IMAGE=//p' Containerfile)"

podman run --rm --interactive --security-opt label=disable --mount "type=image,source=${IMAGE},destination=/packages" \
    "${BASE_IMAGE}" bash -s <<'IN'
set -euo pipefail
dnf -y -q install --setopt=install_weak_deps=False /packages/rpms/*.rpm > /dev/null

echo "== the programs start"
/usr/lib64/mgem/hyprland/bin/Hyprland --version | head -n 1
quickshell --version
gliff --version

echo "== and find their libraries"
missing="$(rpm -qlp /packages/rpms/*.rpm 2> /dev/null | while read -r file; do
    [ -f "${file}" ] && [ ! -L "${file}" ] && ldd "${file}" 2> /dev/null | grep "not found" | sed "s|^|${file}:|"
done || true)"
[ -z "${missing}" ] || { echo "${missing}"; exit 1; }
echo "all found"

echo "== a plugin can be built"
dnf -y -q install --setopt=install_weak_deps=False gcc-c++ /packages/devel/*.rpm > /dev/null
cat > /tmp/plugin.cpp <<'CPP'
#include <hyprland/src/plugins/PluginAPI.hpp>
APICALL EXPORT std::string PLUGIN_API_VERSION() { return HYPRLAND_API_VERSION; }
APICALL EXPORT PLUGIN_DESCRIPTION_INFO PLUGIN_INIT(HANDLE handle) { return {"test", "test", "test", "1"}; }
APICALL EXPORT void PLUGIN_EXIT() {}
CPP
g++ -std=c++2b -shared -fPIC -o /tmp/plugin.so /tmp/plugin.cpp \
    $(PKG_CONFIG_PATH=/usr/lib64/mgem/hyprland/lib64/pkgconfig:/usr/lib64/mgem/hyprland/share/pkgconfig pkg-config --cflags hyprland)
echo "built"
IN
