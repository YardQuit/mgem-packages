## mgem-hyprland.spec - packs the Hyprland that MGEM runs, with its libraries and
## companions, into one package and a -devel half for MGEM's plugin.
##
## Everything is in a folder of MGEM's own and finds its libraries there, so any
## other Hyprland, of whatever version, can be installed, upgraded and removed
## beside it. Outside the folder are only the three small files that the desktop
## portal is found by, under names of MGEM's own.
##
## packages/build-rpms.sh has installed the parts in the folder by the time it
## builds this, and passes:
##
##   own_folder  own_version  own_release  own_parts (names and versions)

%global debug_package %{nil}
## The scripts that rpm runs after %%install have done their work on each part.
%global __os_install_post %{nil}

## Nobody else is to link with these libraries, or to get them by asking for
## Hyprland's, and what is in here finds them without rpm's help.
%global __provides_exclude_from ^%{own_folder}/.*$
%global own_names (lib)?(hypr[a-z-]*|aquamarine)
%global __requires_exclude ^(%{own_names}\\.so.*|pkgconfig\\(%{own_names}\\).*)$

## What the headers need from Fedora. rpm looks for that itself only in the usual
## folders, so its own script is asked here.
%global own_needs %(ls %{own_folder}/{lib64,share}/pkgconfig/*.pc | grep -v hyprtoolkit |
    /usr/lib/rpm/pkgconfigdeps.sh --requires | grep '^pkgconfig' | grep -vE '%{own_names}' | sort -u | paste -sd,)

Name:           mgem-hyprland
Version:        %{own_version}
## From packages/mgem-hyprland.release: mgem-frame asks for this very build.
Release:        %{own_release}%{?dist}
Summary:        The Hyprland that MGEM runs, beside any other
License:        BSD-3-Clause AND LGPL-3.0-only
URL:            https://github.com/YardQuit/mgem-packages

## For those who look for a fault in a library. No package can ask for these.
%(sed -E 's/, /\n/g; s/([^ \n]+) ([^ \n]+)/Provides: bundled(\1) = \2/g' <<< '%{own_parts}')

## What MGEM ran before, which had Hyprland's own place and login entries. Left
## behind, the libraries would keep out newer ones that another Hyprland needs.
## Only those very builds, which were made for Fedora 45 alone: packages from
## elsewhere have other releases and stay.
Obsoletes:      aquamarine = 0.16.0-1.mgem.fc45
Obsoletes:      hyprcursor = 0.1.14-1.mgem.fc45
Obsoletes:      hyprgraphics = 0.8.0-1.mgem.fc45
Obsoletes:      hyprland = 0.57.2-1.mgem.fc45
Obsoletes:      hyprland-guiutils = 0.2.2-1.mgem.fc45
Obsoletes:      hyprlang = 0.6.8-1.mgem.fc45
Obsoletes:      hyprtoolkit = 0.8.0-1.mgem.fc45
Obsoletes:      hyprutils = 0.14.5-1.mgem.fc45
Obsoletes:      hyprwire = 0.3.1-1.mgem.fc45
Obsoletes:      xdg-desktop-portal-hyprland = 1.5.0-1.mgem.fc45

%description
Hyprland with its libraries, dialogs and desktop portal, in the versions that
MGEM is tested with and in a folder of its own. It adds no session to the login
screen and no command to the usual places, and does not touch a Hyprland that is
installed from elsewhere.

It holds %{own_parts}.

%package devel
Summary:        Headers and build files of mgem-hyprland
Requires:       %{name}%{?_isa} = %{version}-%{release}
Requires:       %{own_needs}

%description devel
What MGEM's plugin for Hyprland is built with.

%install
install -d %{buildroot}%{own_folder}
cp -a %{own_folder}/. %{buildroot}%{own_folder}/
cd %{buildroot}%{own_folder}

## The portal is looked up by files in the usual folders.
install -Dpm 0644 share/xdg-desktop-portal/portals/hyprland.portal \
    %{buildroot}%{_datadir}/xdg-desktop-portal/portals/mgem.portal
install -Dpm 0644 share/dbus-1/services/org.freedesktop.impl.portal.desktop.hyprland.service \
    %{buildroot}%{_datadir}/dbus-1/services/org.freedesktop.impl.portal.desktop.mgem.service
install -Dpm 0644 lib/systemd/user/xdg-desktop-portal-hyprland.service \
    %{buildroot}%{_userunitdir}/mgem-portal.service

## Nothing reads these here: login entries, units and the files copied above.
rm -r share/wayland-sessions share/xdg-desktop-portal share/dbus-1 lib/systemd lib64/systemd
rmdir lib
## Only the dialogs and the portal are built with this one.
rm -r include/hyprtoolkit lib64/libhyprtoolkit.so lib64/pkgconfig/hyprtoolkit.pc
## Three wallpapers take 48 MB, and MGEM shows none. Hyprland takes one by chance
## when it starts without MGEM's settings after a crash, so one stands for all.
ln -f share/hypr/wall1.png share/hypr/wall0.png
ln -f share/hypr/wall1.png share/hypr/wall2.png

%check
## Nothing may have been taken from the usual places while building.
cd %{buildroot}%{own_folder}
[ -x bin/start-hyprland ] && [ -x bin/hyprctl ] && [ -x bin/hyprland-dialog ]
for file in bin/* libexec/* lib64/*.so.*; do
    if ldd "${file}" 2> /dev/null | grep -E 'lib(hypr|aquamarine)' | grep -v '=> %{own_folder}/lib64/'; then
        echo "${file} takes a library from elsewhere" >&2
        exit 1
    fi
done

%files
%dir %{_prefix}/lib64/mgem
%dir %{own_folder}
%dir %{own_folder}/lib64
%dir %{own_folder}/share
%{own_folder}/bin
%{own_folder}/libexec
%{own_folder}/lib64/*.so.*
%{own_folder}/share/hypr
%{own_folder}/share/licenses
%{own_folder}/share/man
%{_datadir}/xdg-desktop-portal/portals/mgem.portal
%{_datadir}/dbus-1/services/org.freedesktop.impl.portal.desktop.mgem.service
%{_userunitdir}/mgem-portal.service
%exclude %{own_folder}/bin/*-scanner
%exclude %{own_folder}/bin/hyprcursor-util

%files devel
%{own_folder}/bin/*-scanner
%{own_folder}/bin/hyprcursor-util
%{own_folder}/include
%{own_folder}/lib64/*.so
%{own_folder}/lib64/cmake
%{own_folder}/lib64/pkgconfig
%{own_folder}/share/pkgconfig
%{own_folder}/share/hyprland-protocols
