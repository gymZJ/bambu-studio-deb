#!/usr/bin/env bash
set -Eeuo pipefail
export DEBIAN_FRONTEND=noninteractive
source "${PROJECT_ROOT:-/project}/scripts/platform.sh"
source "${PROJECT_ROOT:-/project}/config/upstream.env"
ref="${UPSTREAM_REF_OVERRIDE:-$UPSTREAM_REF}"
[[ "$ref" =~ ^v[0-9]+(\.[0-9]+){3}$ ]]
expected_version=$(printf '%s' "${ref#v}" | awk -F. '{printf "%d.%d.%d.%d", $1, $2, $3, $4}')
for f in /etc/apt/sources.list /etc/apt/sources.list.d/*.sources /etc/apt/sources.list.d/*.list; do
    [[ -f "$f" ]] || continue
    sed -i 's#http://deb.debian.org/debian-security#http://mirrors.ustc.edu.cn/debian-security#g; s#http://deb.debian.org/debian#http://mirrors.ustc.edu.cn/debian#g' "$f"
done
printf '%s\n' 'Acquire::ForceIPv4 "true";' 'Acquire::Retries "3";' 'Acquire::http::Timeout "60";' > /etc/apt/apt.conf.d/99build-test
shopt -s nullglob
pkgs=(/out/bambu-studio_*_amd64.deb)
[[ ${#pkgs[@]} == 1 ]]
pkg="${pkgs[0]}"
[[ "$(dpkg-deb -f "$pkg" Version)" == "$expected_version-1" ]]
apt-get update
apt-get install -y --no-install-recommends "$pkg"
dpkg-query -W -f='${Status} ${Version}\n' bambu-studio | grep '^install ok installed '
apt-get check
launcher="$(command -v bambu-studio)"
real_binary=/usr/lib/bambu-studio/bin/bambu-studio
test -x "$launcher"
test -x "$real_binary"
LD_LIBRARY_PATH=/usr/lib/bambu-studio ldd "$real_binary" | tee /tmp/bambu-ldd.txt
! grep -q 'not found' /tmp/bambu-ldd.txt
test -f /usr/share/applications/bambu-studio.desktop
test -d /usr/share/BambuStudio
test -r /usr/lib/bambu-studio/resources/fonts/HarmonyOS_Sans_SC_Bold.ttf
test -d /usr/share/icons/hicolor
apt-get install -y --no-install-recommends xvfb xauth x11-utils libgl1-mesa-dri dbus-daemon
useradd --create-home --shell /bin/bash bambutest
runuser -u bambutest -- env HOME=/home/bambutest LIBGL_ALWAYS_SOFTWARE=1 LD_LIBRARY_PATH=/usr/lib/bambu-studio xvfb-run -a timeout 90s "$launcher" --help > /tmp/bambu-cli.txt 2>&1
cat /tmp/bambu-cli.txt
grep -Eiq 'bambu.?studio' /tmp/bambu-cli.txt
version_regex=$(printf '%s' "$expected_version" | awk -F. '{printf "(^|[^0-9])0*%s[.]0*%s[.]0*%s[.]0*%s([^0-9]|$)",$1,$2,$3,$4}')
grep -Eq "$version_regex" /tmp/bambu-cli.txt
echo CLI_TEST_PASSED
runuser -u bambutest -- env HOME=/home/bambutest LIBGL_ALWAYS_SOFTWARE=1 LD_LIBRARY_PATH=/usr/lib/bambu-studio GDK_BACKEND=x11 xvfb-run -a dbus-run-session -- bash -c '
    set -eu
    xdpyinfo >/dev/null
    "$1" > /tmp/bambu-gui.txt 2>&1 &
    pid=$!
    trap "kill $pid 2>/dev/null || true" EXIT
    for i in $(seq 1 45); do
        kill -0 "$pid" 2>/dev/null || { cat /tmp/bambu-gui.txt; exit 1; }
        if xwininfo -root -tree 2>/dev/null | grep -Ei "(BambuStudio|Bambu Studio|bambu-studio)" ; then
            echo GUI_WINDOW_TEST_PASSED
            exit 0
        fi
        sleep 2
    done
    cat /tmp/bambu-gui.txt
    echo "No Bambu Studio window detected" >&2
    exit 1
' bash "$launcher"
apt-get remove -y bambu-studio
! command -v bambu-studio
printf '%s INSTALL_CLI_GUI_UNINSTALL_PASSED\n' "$COPLO_DIST"
