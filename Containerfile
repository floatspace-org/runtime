# Floatspace runtime: QEMU + virglrenderer (Neptune) + DXVK-native on Fedora.
ARG BASE_IMAGE=registry.fedoraproject.org/fedora@sha256:e47224dc2e5474e008d24ee460bd85cc94ff0c1d746504b9e55fa5de5c34767b
FROM ${BASE_IMAGE} AS builder

ARG QEMU_REV
ARG VIRGL_REV
ARG DXVK_REV
ARG VKD3D_REV

RUN dnf install -y --setopt=install_weak_deps=False --setopt=tsflags=nodocs \
      gcc gcc-c++ make git meson ninja-build pkgconf-pkg-config python3 python3-pyyaml glslang \
      libdrm-devel libepoxy-devel mesa-libgbm-devel mesa-libEGL-devel \
      vulkan-headers vulkan-loader-devel \
      spice-server-devel spice-protocol pixman-devel glib2-devel \
      libslirp-devel libseccomp-devel libcap-ng-devel libaio-devel liburing-devel \
      zlib-ng-compat-devel gnutls-devel libusb1-devel libjpeg-turbo-devel libpng-devel \
    && dnf clean all

COPY patches /patches

# DXVK-native: D3D11 + DXGI on Vulkan, headless WSI.
RUN git clone --filter=blob:none https://github.com/osy/dxvk.git /src/dxvk \
    && git -C /src/dxvk checkout "$DXVK_REV" \
    && git -C /src/dxvk submodule update --init --recursive \
    && if ls /patches/dxvk/*.patch >/dev/null 2>&1; then git -C /src/dxvk apply /patches/dxvk/*.patch; fi \
    && LDFLAGS='-Wl,-rpath,$ORIGIN' meson setup /build/dxvk /src/dxvk \
         --buildtype=release --prefix=/opt/rt --libdir=lib \
         -Denable_d3d8=false -Denable_d3d9=false -Denable_d3d10=false \
         -Denable_d3d11=true -Denable_dxgi=true \
         -Dnative_glfw=disabled -Dnative_sdl2=disabled -Dnative_sdl3=disabled \
         -Dnative_headless=true \
    && meson compile -C /build/dxvk \
    && meson install -C /build/dxvk

# vkd3d-proton: D3D12 host backend for the Neptune render server (native Linux build).
# widl only (build tool). wine-devel 11.23 from "updates" generates headers without the base Windows
# types (IUnknown, LUID, D3D_FEATURE_LEVEL) -> vkd3d-proton fails; use the frozen release repo until fixed.
RUN dnf install -y --setopt=install_weak_deps=False --setopt=tsflags=nodocs --repo=fedora wine-devel \
    && dnf clean all \
    && git clone --filter=blob:none https://github.com/osy/vkd3d-proton.git /src/vkd3d-proton \
    && git -C /src/vkd3d-proton checkout "$VKD3D_REV" \
    && git -C /src/vkd3d-proton submodule update --init --recursive \
    && if ls /patches/vkd3d_proton/*.patch >/dev/null 2>&1; then git -C /src/vkd3d-proton apply /patches/vkd3d_proton/*.patch; fi \
    && LDFLAGS='-Wl,-rpath,$ORIGIN' meson setup /build/vkd3d-proton /src/vkd3d-proton \
         --buildtype=release --prefix=/opt/rt --libdir=lib \
    && meson compile -C /build/vkd3d-proton \
    && meson install -C /build/vkd3d-proton

# virglrenderer: Venus + Neptune render server.
RUN git clone --filter=blob:none https://github.com/utmapp/virglrenderer.git /src/virglrenderer \
    && git -C /src/virglrenderer checkout "$VIRGL_REV" \
    && if ls /patches/virglrenderer/*.patch >/dev/null 2>&1; then git -C /src/virglrenderer apply /patches/virglrenderer/*.patch; fi \
    && PKG_CONFIG_PATH=/opt/rt/lib/pkgconfig meson setup /build/virglrenderer /src/virglrenderer \
         --buildtype=release --prefix=/opt/rt --libdir=lib \
         -Dvenus=true -Dneptune=true -Drender-server-worker=process \
         -Dcheck-gl-errors=false -Dtests=false -Dvtest=false \
    && meson compile -C /build/virglrenderer \
    && meson install -C /build/virglrenderer

# QEMU (utm-edition) with SPICE, OpenGL and virglrenderer.
RUN git clone --filter=blob:none https://github.com/utmapp/qemu.git /src/qemu \
    && git -C /src/qemu checkout "$QEMU_REV" \
    && if ls /patches/qemu/*.patch >/dev/null 2>&1; then git -C /src/qemu apply /patches/qemu/*.patch; fi \
    && mkdir -p /build/qemu && cd /build/qemu \
    && PKG_CONFIG_PATH=/opt/rt/lib/pkgconfig LDFLAGS=-Wl,-rpath,/opt/rt/lib \
         /src/qemu/configure --prefix=/opt/rt --libdir=lib \
         --target-list=x86_64-softmmu --enable-kvm --enable-spice --enable-opengl \
         --enable-virglrenderer --disable-smartcard --disable-werror --disable-docs \
    && make -j"$(nproc)" \
    && make install

FROM ${BASE_IMAGE}

ARG APP=floatspace
ARG GH_ORG=floatspace-org
ARG VERSION=0.1.0
LABEL org.opencontainers.image.source="https://github.com/${GH_ORG}/runtime" \
      org.opencontainers.image.version="${VERSION}" \
      "${APP}.runtime.interface"="1"

RUN dnf install -y --setopt=install_weak_deps=False --setopt=tsflags=nodocs \
      glib2 pixman zlib-ng-compat spice-server libslirp libseccomp libcap-ng \
      libaio liburing libdrm libepoxy mesa-libgbm mesa-libEGL gnutls libusb1 \
      libjpeg-turbo libpng libatomic \
      edk2-ovmf swtpm swtpm-tools mesa-vulkan-drivers vulkan-loader vulkan-tools python3 dbus-daemon \
    && dnf clean all

COPY --from=builder /opt/rt /opt/rt
ARG LOCK=latest
COPY lock/${LOCK}.json /opt/rt/lock.json
COPY rt/rt /opt/rt/bin/rt

ENV PATH=/opt/rt/bin:$PATH \
    LD_LIBRARY_PATH=/opt/rt/lib \
    NPT_D3D11_LIBRARY_PATH=/opt/rt/lib/libdxvk_d3d11.so \
    NPT_DXGI_LIBRARY_PATH=/opt/rt/lib/libdxvk_dxgi.so \
    NPT_D3D12_LIBRARY_PATH=/opt/rt/lib/libvkd3d-proton-d3d12.so \
    DXVK_WSI_DRIVER=Headless

ENTRYPOINT ["rt"]
CMD ["version"]
