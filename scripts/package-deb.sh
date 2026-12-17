#!/usr/bin/env bash
set -Eeuo pipefail

SOURCE_DIR="${SOURCE_DIR:-/tmp/bambu-studio-build/BambuStudio}"
OUTPUT_DIR="${OUTPUT_DIR:-/out}"
UPSTREAM_REF="${UPSTREAM_REF:-v02.09.02.65}"
ACTUAL_COMMIT="${ACTUAL_COMMIT:-unknown}"
PROJECT_ROOT="${PROJECT_ROOT:-/project}"
source "${PROJECT_ROOT}/scripts/platform.sh"

if [[ "$(dpkg --print-architecture)" != amd64 ]]; then
    echo "Only amd64 is supported." >&2
    exit 1
fi

APPDIR="${SOURCE_DIR}/build/package"
if [[ ! -x "${APPDIR}/bin/bambu-studio" || ! -d "${APPDIR}/resources" ]]; then
    echo "Official BuildLinuxImage.sh output is missing; refusing to package an ad-hoc install tree." >&2
    exit 1
fi

PACKAGE_VERSION="$(printf '%s' "${UPSTREAM_REF#v}" | awk -F. '{printf "%d.%d.%d.%d", $1, $2, $3, $4}')"
DEB_VERSION="${PACKAGE_VERSION}-1"
PACKAGE_NAME="bambu-studio"
ARCH="amd64"
DEB_NAME="${PACKAGE_NAME}_${DEB_VERSION}_${ARCH}.deb"
STAGE="$(mktemp -d /tmp/bambu-deb-stage.XXXXXX)"
PACKAGE_TMP="${OUTPUT_DIR}/.${DEB_NAME%.deb}.tmp.deb"
trap 'rm -rf "${STAGE}"; rm -f "${PACKAGE_TMP}"' EXIT
PKGROOT="${STAGE}/root"
APP_LIB="${PKGROOT}/usr/lib/${PACKAGE_NAME}"
mkdir -p "${APP_LIB}/bin" "${PKGROOT}/usr/bin" \
    "${PKGROOT}/usr/share/BambuStudio" "${PKGROOT}/usr/share/applications" \
    "${PKGROOT}/usr/share/icons/hicolor/192x192/apps" \
    "${PKGROOT}/usr/share/icons/hicolor/128x128/apps" \
    "${PKGROOT}/usr/share/icons/hicolor/32x32/apps" \
    "${PKGROOT}/usr/share/doc/${PACKAGE_NAME}" \
    "${PKGROOT}/usr/share/lintian/overrides"

# Bambu Studio resolves its shared resources from the standard upstream path.
# Keep these under /usr/share/BambuStudio instead of an ad-hoc private path.
install -m 0755 "${APPDIR}/bin/bambu-studio" "${APP_LIB}/bin/bambu-studio"
cp -a "${APPDIR}/resources/." "${PKGROOT}/usr/share/BambuStudio/"
# Keep the upstream application-relative resource lookup functional.
ln -s /usr/share/BambuStudio "${APP_LIB}/resources"

# Upstream's pinned Linux build uses its own FFmpeg ABI. Bundle only these
# application-private FFmpeg libraries; GTK/GLib/X11/Wayland/DBus and other
# platform libraries remain Debian-managed runtime dependencies.
for stem in libavcodec libavutil libswresample libswscale; do
    compgen -G "${APPDIR}/bin/${stem}.so*" >/dev/null || continue
    cp -a ${APPDIR}/bin/${stem}.so* "${APP_LIB}/"
done

cat > "${PKGROOT}/usr/bin/${PACKAGE_NAME}" <<'WRAPPER'
#!/bin/sh
APP_LIB=/usr/lib/bambu-studio
export LD_LIBRARY_PATH="${APP_LIB}${LD_LIBRARY_PATH:+:${LD_LIBRARY_PATH}}"
exec "${APP_LIB}/bin/bambu-studio" "$@"
WRAPPER
chmod 0755 "${PKGROOT}/usr/bin/${PACKAGE_NAME}"

DESKTOP_SOURCE="${SOURCE_DIR}/src/platform/unix/BambuStudio.desktop"
if [[ ! -f "${DESKTOP_SOURCE}" ]]; then
    echo "Upstream desktop entry not found: ${DESKTOP_SOURCE}" >&2
    exit 1
fi
sed -e 's/^Exec=.*/Exec=\/usr\/bin\/bambu-studio %U/' \
    -e 's/^Icon=.*/Icon=BambuStudio/' \
    "${DESKTOP_SOURCE}" > "${PKGROOT}/usr/share/applications/${PACKAGE_NAME}.desktop"
for size in 192 128 32; do
    src="${SOURCE_DIR}/resources/images/BambuStudio_${size}px.png"
    [[ -f "${src}" ]] || continue
    case "${size}" in
        192) target=192x192 ;;
        128) target=128x128 ;;
        32) target=32x32 ;;
    esac
    install -m 0644 "${src}" \
        "${PKGROOT}/usr/share/icons/hicolor/${target}/apps/BambuStudio.png"
done

# Remove the build-host RUNPATH; the wrapper supplies the private FFmpeg directory.
if ! command -v patchelf >/dev/null 2>&1; then
    sudo apt-get update -qq
    sudo apt-get install -y --no-install-recommends patchelf
fi
patchelf --remove-rpath "${APP_LIB}/bin/bambu-studio"
if [[ -n "$(patchelf --print-rpath "${APP_LIB}/bin/bambu-studio")" ]]; then
    echo "Build-host RPATH/RUNPATH remains in the package binary." >&2
    exit 1
fi
# Shared objects are data files, not executable programs.
find "${APP_LIB}" -maxdepth 1 -type f -name '*.so*' -exec chmod 0644 {} +
# Strip release binaries without changing the upstream build tree.
strip --strip-unneeded "${APP_LIB}/bin/bambu-studio"
find "${APP_LIB}" -maxdepth 1 -type f -name '*.so*' -exec strip --strip-unneeded {} +
install -m 0644 "${SOURCE_DIR}/LICENSE" "${PKGROOT}/usr/share/doc/${PACKAGE_NAME}/AGPL-3.0"
cat > "${PKGROOT}/usr/share/doc/${PACKAGE_NAME}/copyright" <<COPYRIGHT
Format: https://www.debian.org/doc/packaging-manuals/copyright-format/1.0/
Upstream-Name: Bambu Studio
Source: https://github.com/bambulab/BambuStudio

Files: *
Copyright: 2022-2026 Bambu Lab and contributors
License: AGPL-3.0-or-later
 This package is licensed under the GNU Affero General Public License,
 version 3 or (at your option) any later version. The complete license
 text is installed in AGPL-3.0 in this directory. Individual source files
 may contain additional copyright notices and license terms.
COPYRIGHT

# Derive ELF dependencies from the packaged executable, resolving only the
# private FFmpeg libraries from the package's private library directory.
META_DIR="${STAGE}/meta"
mkdir -p "${META_DIR}/debian"
cat > "${META_DIR}/debian/control" <<'DEBIAN_CONTROL'
Source: bambu-studio
Section: graphics
Priority: optional
Maintainer: Bambu Studio Debian Packaging <noreply@github.com>
Standards-Version: 4.7.0

Package: bambu-studio
Architecture: any
Depends: ${shlibs:Depends}, ${misc:Depends}
Description: 3D printing slicer for Bambu Lab printers
 Bambu Studio prepares, slices and previews 3D models for printing.
DEBIAN_CONTROL
SHLIBS_OUTPUT="$(cd "${META_DIR}" && dpkg-shlibdeps --ignore-missing-info -xlibavcodec61 -xlibavutil59 -xlibswscale8 -O -l"${APP_LIB}" -e"${APP_LIB}/bin/bambu-studio")"
SHLIBS_DEPENDS="$(printf '%s\n' "${SHLIBS_OUTPUT}" | sed -n 's/^shlibs:Depends=//p' | tail -n 1)"
if [[ -z "${SHLIBS_DEPENDS}" ]]; then
    echo "dpkg-shlibdeps did not produce runtime dependencies:" >&2
    printf '%s\n' "${SHLIBS_OUTPUT}" >&2
    exit 1
fi
EXTRA_DEPENDS="libudev1, gstreamer1.0-plugins-good, gstreamer1.0-gl, zenity"
DEPENDS="${SHLIBS_DEPENDS}, ${EXTRA_DEPENDS}"
INSTALLED_SIZE="$(du -sk "${PKGROOT}/usr" | awk '{print $1}')"

mkdir -p "${PKGROOT}/DEBIAN"
cat > "${PKGROOT}/DEBIAN/control" <<CONTROL
Package: ${PACKAGE_NAME}
Version: ${DEB_VERSION}
Section: graphics
Priority: optional
Architecture: ${ARCH}
Maintainer: Bambu Studio Debian Packaging <noreply@github.com>
Homepage: https://github.com/bambulab/BambuStudio
Installed-Size: ${INSTALLED_SIZE}
Depends: ${DEPENDS}
Description: 3D printing slicer for Bambu Lab printers
 Bambu Studio prepares, slices and previews 3D models for printing.
 This unofficial package is built from upstream source.
CONTROL

# These static libraries are part of the upstream SLIC3R_STATIC build. The
# upstream Linux build does not expose a supported dynamic-linking configuration
# for these components; all GTK/GLib/X11/Wayland/DBus platform libraries still
# resolve to Debian packages.
cat > "${PKGROOT}/usr/share/lintian/overrides/${PACKAGE_NAME}" <<'OVERRIDES'
bambu-studio: embedded-library curl [usr/lib/bambu-studio/bin/bambu-studio]
bambu-studio: embedded-library expat [usr/lib/bambu-studio/bin/bambu-studio]
bambu-studio: embedded-library freetype [usr/lib/bambu-studio/bin/bambu-studio]
bambu-studio: embedded-library glew [usr/lib/bambu-studio/bin/bambu-studio]
bambu-studio: embedded-library gmp [usr/lib/bambu-studio/bin/bambu-studio]
bambu-studio: embedded-library libjpeg [usr/lib/bambu-studio/bin/bambu-studio]
bambu-studio: embedded-library libpng [usr/lib/bambu-studio/bin/bambu-studio]
bambu-studio: embedded-library mpfr [usr/lib/bambu-studio/bin/bambu-studio]
bambu-studio: embedded-library zlib [usr/lib/bambu-studio/bin/bambu-studio]
# The pinned FFmpeg shared objects are application-private and live only in
# /usr/lib/bambu-studio, loaded through the wrapper, not the global linker path.
bambu-studio: embedded-library libavutil [usr/lib/bambu-studio/libavutil.so.59.8.100]
bambu-studio: embedded-library libavutil [usr/lib/bambu-studio/libavutil.so.59]
bambu-studio: embedded-library libavutil [usr/lib/bambu-studio/libavutil.so]
bambu-studio: embedded-library libswscale [usr/lib/bambu-studio/libswscale.so.8.1.100]
bambu-studio: embedded-library libswscale [usr/lib/bambu-studio/libswscale.so.8]
bambu-studio: embedded-library libswscale [usr/lib/bambu-studio/libswscale.so]
OVERRIDES

CHANGELOG_DATE="$(date -R)"
printf 'bambu-studio (%s) unstable; urgency=medium\n\n  * Build native DEB from the upstream Linux package tree.\n\n -- Bambu Studio Debian Packaging <noreply@github.com>  %s\n' \
    "${DEB_VERSION}" "${CHANGELOG_DATE}" | gzip -n -9 > \
    "${PKGROOT}/usr/share/doc/${PACKAGE_NAME}/changelog.Debian.gz"
(
    cd "${PKGROOT}"
    find usr -type f -print0 | sort -z | xargs -0 -r md5sum > DEBIAN/md5sums
)

mkdir -p "${OUTPUT_DIR}"
rm -f "${PACKAGE_TMP}"
dpkg-deb --build --root-owner-group "${PKGROOT}" "${PACKAGE_TMP}"
lintian --fail-on error "${PACKAGE_TMP}"
mv -f "${PACKAGE_TMP}" "${OUTPUT_DIR}/${DEB_NAME}"

cat > "${OUTPUT_DIR}/build-info.txt" <<BUILD_INFO
Package: ${DEB_NAME}
Upstream repository: https://github.com/bambulab/BambuStudio
Upstream tag: ${UPSTREAM_REF}
Upstream commit: ${ACTUAL_COMMIT}
Build host: ${COPLO_TARGET}
Build method: upstream BuildLinux.sh + BuildLinuxImage.sh; native Debian package staging
Private runtime libraries: FFmpeg (upstream-pinned ABI)
System libraries: declared via dpkg-shlibdeps and explicit runtime components
BUILD_INFO
(cd "${OUTPUT_DIR}" && sha256sum "${DEB_NAME}" "BambuStudio-${UPSTREAM_REF}-source.tar.gz" > SHA256SUMS)

echo "Package created: ${OUTPUT_DIR}/${DEB_NAME}"
echo "Runtime dependencies: ${DEPENDS}"
