#!/usr/bin/env bash
# shellcheck shell=bash
source /etc/os-release
case "${ID}:${VERSION_ID}" in
    debian:13) COPLO_DIST=debian13; COPLO_SUITE=trixie ;;
    ubuntu:24.04) COPLO_DIST=ubuntu24.04; COPLO_SUITE=noble ;;
    ubuntu:26.04) COPLO_DIST=ubuntu26.04; COPLO_SUITE=resolute ;;
    ubuntu:26.10) COPLO_DIST=ubuntu26.10; COPLO_SUITE=stonking ;;
    *) printf 'Unsupported build platform: %s %s\n' "$ID" "$VERSION_ID" >&2; return 1 ;;
esac
COPLO_TARGET="${PRETTY_NAME}, amd64"
export COPLO_DIST COPLO_SUITE COPLO_TARGET
