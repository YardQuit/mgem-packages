# Builds every package in packages/sources into RPMs. The result is an image that
# holds only those: /rpms, what is installed, and /devel, the headers and tools
# that others, such as a plugin for Hyprland, are built with.

ARG BASE_IMAGE=registry.fedoraproject.org/fedora:45

FROM ${BASE_IMAGE} AS build
# Copied first, so that a change to the other files does not install every
# compiler again.
COPY packages/build-requires /packages/build-requires
RUN --mount=type=cache,dst=/var/cache/libdnf5 \
    dnf -y install --setopt=install_weak_deps=False \
        $(grep -vE '^[[:space:]]*(#|$)' /packages/build-requires)
COPY packages /packages
RUN /packages/build-rpms.sh fetch /sources && /packages/build-rpms.sh vendor /sources
# Without a network, so that nothing unpinned can be fetched on the way. The
# cache keeps finished RPMs between builds on one machine.
RUN --network=none \
    --mount=type=cache,id=mgem-rpms,dst=/var/cache/mgem-rpms \
    /packages/build-rpms.sh build /sources /out /var/cache/mgem-rpms

FROM scratch
COPY --from=build /out/rpms /rpms
COPY --from=build /out/devel /devel
