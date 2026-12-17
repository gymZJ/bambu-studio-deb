#!/usr/bin/env bash
set -Eeuo pipefail
export DEBIAN_FRONTEND=noninteractive
PROJECT_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$PROJECT_ROOT/config/upstream.env"
source "$PROJECT_ROOT/scripts/platform.sh"
[[ "$COPLO_DIST" == ubuntu24.04 && "$(dpkg --print-architecture)" == amd64 ]]
UPSTREAM_REF="${UPSTREAM_REF_OVERRIDE:-$UPSTREAM_REF}"
UPSTREAM_COMMIT="${UPSTREAM_COMMIT_OVERRIDE:-$UPSTREAM_COMMIT}"
[[ "$UPSTREAM_REF" =~ ^v[0-9]+([.][0-9]+){3}$ && "$UPSTREAM_COMMIT" =~ ^[a-f0-9]{40}$ ]]
WORK_ROOT=$(mktemp -d)
trap 'rm -rf -- "$WORK_ROOT"' EXIT
SOURCE_DIR="$WORK_ROOT/BambuStudio"
OUTPUT_DIR="$PROJECT_ROOT/dist"
mkdir -p "$OUTPUT_DIR"
export CMAKE_BUILD_PARALLEL_LEVEL="${BUILD_JOBS:-2}" BUILD_JOBS="${BUILD_JOBS:-2}"
export SLIC3R_BUILD_TYPE=Release INTERNAL_TESTING=0
sudo apt-get update
sudo apt-get install -y --no-install-recommends ca-certificates git git-lfs lintian patchelf
git lfs install --skip-repo
    git clone --branch "${UPSTREAM_REF}" --depth 1 --recurse-submodules --shallow-submodules \
        "https://github.com/${UPSTREAM_REPO}.git" "${SOURCE_DIR}"
    git -C "${SOURCE_DIR}" lfs pull
    ACTUAL_COMMIT="$(git -C "${SOURCE_DIR}" rev-parse HEAD)"
if [[ "${ACTUAL_COMMIT}" != "${UPSTREAM_COMMIT}" ]]; then
    echo "Upstream commit mismatch: expected ${UPSTREAM_COMMIT}, got ${ACTUAL_COMMIT}." >&2
    exit 1
fi
export PROJECT_ROOT SOURCE_DIR OUTPUT_DIR UPSTREAM_REF ACTUAL_COMMIT

# Preserve the exact AGPL-covered source corresponding to the packaged binary.
tar --exclude='.git' --exclude='*/.git' -C "${SOURCE_DIR}" \
    -czf "${OUTPUT_DIR}/BambuStudio-${UPSTREAM_REF}-source.tar.gz" .

cd "${SOURCE_DIR}"
printf 'Building %s at %s for %s with %s jobs.\n' \
    "${UPSTREAM_REF}" "${ACTUAL_COMMIT}" "${COPLO_TARGET}" "${BUILD_JOBS}"

# The locked upstream release probes GTK before its dependency installer
# runs, and lists a nonexistent GStreamer development package on Debian-like
# systems. Keep the upstream build itself, patch only the distro dependency bootstrap.
if grep -Fq 'FOUND_GTK3=$(dpkg -l libgtk* | grep gtk-3)' linux.d/debian; then
    sed -i 's/grep gtk-3)$/grep gtk-3 || true)/' linux.d/debian
fi
sed -i 's/^[[:space:]]*libgstreamerd-3-dev$/    libgstreamer1.0-dev\n    libgstreamer-plugins-base1.0-dev/; s/^[[:space:]]*libfuse2$/    libfuse2t64/' linux.d/debian

# Use the upstream-supported dependency and application build path. Do not
# replace it with a hand-written CMake install tree.
./BuildLinux.sh -u
./BuildLinux.sh -f -d -s

# Generate the same package tree used by the upstream Linux packaging flow.
(cd build && bash src/BuildLinuxImage.sh)

# Convert the upstream package tree to a Debian-native FHS package, derive
# system dependencies, remove build-host RPATHs, strip release binaries, and
# require Lintian to report no errors.
bash "${PROJECT_ROOT}/scripts/package-deb.sh"

(cd "${OUTPUT_DIR}" && sha256sum -c SHA256SUMS)
dpkg-deb --info "${OUTPUT_DIR}/bambu-studio_$(printf '%s' "${UPSTREAM_REF#v}" | awk -F. '{printf "%d.%d.%d.%d", $1, $2, $3, $4}')-1_amd64.deb" >/dev/null
printf '\nBuild and package checks completed.\n'
