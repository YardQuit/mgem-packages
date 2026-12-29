#!/usr/bin/bash
#
# Builds every package in packages/sources into RPMs, in order, using
# packages/<name>.spec when there is one (gliff.spec, a Rust project) and
# packages/cmake-project.spec for the rest. Runs in the Containerfile's
# builder stage. The patches in packages/patches/<name>/, if any, are applied by
# cmake-project.spec in the order of their names.
#
# What packages/sources marks "hyprland" is built for a folder of MGEM's own, so
# that it can be installed beside any other Hyprland. packages/mgem-hyprland.spec
# makes one package of it.
#
# Usage:
#   build-rpms.sh fetch <sources-dir>
#       Download every tarball into <sources-dir> and check its sha256.
#   build-rpms.sh vendor <sources-dir>
#       For each package with a spec of its own whose source has a
#       Cargo.lock, download the crates it pins (cargo checks each against
#       the lock file's hash) into <sources-dir>/<name>-<version>-vendor.tar.gz.
#       fetch and vendor are the only steps that need a network.
#   build-rpms.sh build <sources-dir> <out-dir> [<cache-dir>]
#       Build each package and install it (with its -devel half) into the
#       builder, so the packages after it can use it. What is installed goes to
#       <out-dir>/rpms, and what a plugin or program is built with to
#       <out-dir>/devel. Needs no network. Stops at once when something that
#       goes into mgem-hyprland has changed and its release number has not.
#   build-rpms.sh sum
#       Print the sum of what goes into mgem-hyprland, for scripts/raise-release.sh.
#
# With <cache-dir>, a package whose inputs have not changed is taken from the
# cache instead of built again. Its key covers its line in packages/sources,
# the spec, its patches, its folder, the build requirements, the Qt version in the builder
# (QuickShell uses Qt's private API) and the key of the package before it, so a
# change anywhere rebuilds that package and everything after it.
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
SOURCES_LIST="${HERE}/sources"
# The folder of MGEM's own Hyprland. bin/mgem-session and frame/CMakeLists.txt in
# mgem look for it there.
OWN_FOLDER=/usr/lib64/mgem/hyprland
spec_for() {  # $1: package name; prints the spec that builds it
    if [ -f "${HERE}/$1.spec" ]; then echo "${HERE}/$1.spec"; else echo "${HERE}/cmake-project.spec"; fi
}

patches_of() {  # $1: package name; prints its patches in the order they are applied
    if [ -d "${HERE}/patches/$1" ]; then find "${HERE}/patches/$1" -name '*.patch' | LC_ALL=C sort; fi
}

entries() {  # prints the non-comment lines of packages/sources
    grep -vE '^[[:space:]]*(#|$)' "${SOURCES_LIST}"
}

fetch() {  # $1: directory to download into
    local dir="$1" name version run url sha256 flags file
    mkdir -p "${dir}"
    while read -r name version run url sha256 flags; do
        file="${dir}/${name}-${version}.tar.gz"
        curl -fsSL --retry 3 -o "${file}" "${url}"
        echo "${sha256}  ${file}" | sha256sum -c -
    done < <(entries)
}

vendor() {  # $1: the directory fetch downloaded into
    local dir="$1" name version run url sha256 flags work
    while read -r name version run url sha256 flags; do
        [ -f "${HERE}/${name}.spec" ] || continue
        ## Unpacked first and then looked at: "tar -t | grep -q" would stop
        ## tar mid-listing, which pipefail counts as a failure.
        work="$(mktemp -d)"
        tar --strip-components=1 -xzf "${dir}/${name}-${version}.tar.gz" -C "${work}"
        if [ ! -f "${work}/Cargo.lock" ]; then
            rm -rf "${work}"
            continue
        fi
        ## Cargo keeps its cache and lock in CARGO_HOME, by default under HOME,
        ## which in a bootc builder is /root, a link to a /var/roothome that
        ## does not exist yet; so it gets a folder of its own.
        (cd "${work}" && CARGO_HOME="${work}/.cargo-home" cargo vendor --locked --versioned-dirs vendor >/dev/null)
        tar -czf "${dir}/${name}-${version}-vendor.tar.gz" -C "${work}" vendor
        rm -rf "${work}"
    done < <(entries)
}

own_sum() {  # prints the sum of what goes into mgem-hyprland; Fedora's libraries are not in it
    local name version run rest
    {
        echo "${OWN_FOLDER}"
        cat "${HERE}/cmake-project.spec" "${HERE}/mgem-hyprland.spec"
        while read -r name version run rest; do
            case "${name} ${run}" in
                glaze\ * | *\ hyprland)
                    echo "${name} ${version} ${rest}"
                    patches_of "${name}" | xargs -rd '\n' cat ;;
            esac
        done < <(entries)
    } | sha256sum | cut -c1-16
}

build() {  # $1: sources dir, $2: output dir, $3: optional cache dir
    local src="$1" out="$2" cache="${3:-}"
    local name version run url sha256 flags cmake_flags key="" qt topdir rpms rpm spec vendored vendor_define patches prefix
    local own_release own_known
    read -r _ own_release own_known < "${HERE}/mgem-hyprland.release"
    if [ "$(own_sum)" != "${own_known}" ]; then
        echo "What goes into mgem-hyprland has changed: run scripts/raise-release.sh" >&2
        exit 1
    fi
    qt="$(rpm -q --qf '%{VERSION}-%{RELEASE}' qt6-qtbase)"
    mkdir -p "${out}/rpms" "${out}/devel"
    while read -r name version run url sha256 flags; do
        spec="$(spec_for "${name}")"
        mapfile -t patches < <(patches_of "${name}")
        vendored="${name}-${version}-vendor.tar.gz"
        [ -f "${src}/${vendored}" ] || vendored=""
        prefix=/usr
        [ "${run}" != hyprland ] || prefix="${OWN_FOLDER}"
        key="$(printf '%s\n' "${key}" "${prefix}" "${name} ${version} ${run} ${url} ${sha256} ${flags}" "${qt}" \
                   | cat - "${spec}" "${patches[@]}" "${HERE}/build-requires" | sha256sum | cut -c1-16)"
        topdir="$(mktemp -d)"
        if [ -n "${cache}" ] && [ -d "${cache}/${name}-${version}-${key}" ]; then
            echo "== ${name} ${version}: unchanged, taken from the cache"
            mkdir -p "${topdir}/RPMS"
            cp "${cache}/${name}-${version}-${key}"/*.rpm "${topdir}/RPMS/"
        else
            echo "== ${name} ${version}: building"
            ## rpm refuses a define with an empty body, so no flags is %{nil}.
            cmake_flags="${flags:-}"
            [ -n "${cmake_flags}" ] || cmake_flags='%{nil}'
            vendor_define="${vendored}"
            [ -n "${vendor_define}" ] || vendor_define='%{nil}'
            mkdir -p "${topdir}/SOURCES"
            cp "${src}/${name}-${version}.tar.gz" "${topdir}/SOURCES/"
            [ -z "${vendored}" ] || cp "${src}/${vendored}" "${topdir}/SOURCES/"
            [ "${#patches[@]}" = 0 ] || cp "${patches[@]}" "${topdir}/SOURCES/"
            rpmbuild -bb "${spec}" \
                --define "_topdir ${topdir}" \
                --define "_rpmdir ${topdir}/RPMS" \
                --define "_build_name_fmt %%{NAME}-%%{VERSION}-%%{RELEASE}.%%{ARCH}.rpm" \
                --define "pkg_name ${name}" \
                --define "pkg_version ${version}" \
                --define "pkg_url ${url}" \
                --define "pkg_source ${name}-${version}.tar.gz" \
                --define "pkg_vendor ${vendor_define}" \
                --define "pkg_prefix ${prefix}" \
                --define "pkg_cmake_flags ${cmake_flags}"
            if [ -n "${cache}" ]; then
                rm -rf "${cache:?}/${name}-${version}-"*
                mkdir -p "${cache}/${name}-${version}-${key}"
                cp "${topdir}/RPMS"/*.rpm "${cache}/${name}-${version}-${key}/"
            fi
        fi
        ## Fedora's rpm refuses unsigned packages. These were built a moment ago
        ## in this same stage, so a signature would vouch for nothing.
        rpms=("${topdir}/RPMS"/*.rpm)
        rpm -U --replacepkgs --nosignature "${rpms[@]}"
        [ "${run}" != yes ] || publish "${out}" "${rpms[@]}"
        rm -rf "${topdir}"
    done < <(entries)
    gather "${out}" "${own_release}"
}

publish() {  # $1: output dir, then RPMs
    local out="$1" rpm
    shift
    for rpm in "$@"; do
        case "${rpm##*/}" in
            *-devel-*) cp "${rpm}" "${out}/devel/" ;;
            *) cp "${rpm}" "${out}/rpms/" ;;
        esac
    done
}

gather() {  # $1: output dir, $2: release number; makes mgem-hyprland of what is installed in the builder
    local topdir version
    topdir="$(mktemp -d)"
    version="$(entries | awk '$1 == "hyprland" { print $2 }')"
    rpmbuild -bb "${HERE}/mgem-hyprland.spec" \
        --define "_topdir ${topdir}" \
        --define "_build_name_fmt %%{NAME}-%%{VERSION}-%%{RELEASE}.%%{ARCH}.rpm" \
        --define "own_folder ${OWN_FOLDER}" \
        --define "own_version ${version}" \
        --define "own_release $2" \
        --define "own_parts $(entries | awk '$3 == "hyprland" { printf "%s%s %s", sep, $1, $2; sep = ", " }')"
    publish "$1" "${topdir}/RPMS"/*.rpm
    rm -rf "${topdir}"
}

case "${1:-}" in
    fetch) fetch "$2" ;;
    vendor) vendor "$2" ;;
    build) build "$2" "$3" "${4:-}" ;;
    sum) own_sum ;;
    *) echo "Usage: $0 sum | fetch <sources-dir> | vendor <sources-dir> | build <sources-dir> <out-dir> [<cache-dir>]" >&2
       exit 2 ;;
esac
