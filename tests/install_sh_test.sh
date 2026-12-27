#!/usr/bin/env sh
# SPDX-FileCopyrightText: 2026 AminBlg
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Checks the distribution detection in scripts/install.sh without touching the
# system: a fake os-release, a fake PATH, and KALLER_DETECT_ONLY=1.
#
#   sh tests/install_sh_test.sh scripts/install.sh

set -eu
# The installer passes its own environment to ctest. A user on an unknown
# distribution runs it with KALLER_SKIP_PACKAGES=1, and that must not change
# what these cases expect.
unset KALLER_SKIP_PACKAGES KALLER_YES KALLER_PREFIX KALLER_REF
unset FONER_SKIP_PACKAGES FONER_YES FONER_PREFIX FONER_REF
SCRIPT=${1:?path to install.sh}
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT INT TERM
FAILED=0

# Only sh and coreutils on the PATH, so no real package manager is visible.
mkdir -p "$WORK/bin"
for tool in sh uname id cat printf sed head command; do
    p=$(command -v "$tool" 2>/dev/null) && [ -f "$p" ] && ln -sf "$p" "$WORK/bin/$tool"
done

run() { # name, os-release body, extra PATH dir, expected exit, expected text
    printf '%s\n' "$2" > "$WORK/os-release"
    out=$(PATH="$3:$WORK/bin" KALLER_OS_RELEASE="$WORK/os-release" KALLER_DETECT_ONLY=1 \
          sh "$SCRIPT" 2>&1) && rc=0 || rc=$?
    if [ "$rc" -eq "$4" ] && printf '%s' "$out" | grep -q -- "$5"; then
        printf 'ok   %s\n' "$1"
    else
        printf 'FAIL %s (exit %s)\n%s\n' "$1" "$rc" "$out"; FAILED=1
    fi
}

run "derivative via ID_LIKE" 'ID=cachyos
ID_LIKE=arch' "" 0 "family=arch"

run "ubuntu via ID" 'ID=ubuntu' "" 0 "family=debian"

# No known ID, but zypper on the PATH.
mkdir -p "$WORK/suse"; printf '#!/bin/sh\n' > "$WORK/suse/zypper"; chmod +x "$WORK/suse/zypper"
run "unknown ID, zypper on PATH" 'ID=somesuse' "$WORK/suse" 0 "family=suse"

run "unknown, no package manager" 'ID=voidish' "" 1 "KALLER_SKIP_PACKAGES=1"

out=$(PATH="$WORK/bin" KALLER_OS_RELEASE="$WORK/os-release" KALLER_DETECT_ONLY=1 \
      KALLER_SKIP_PACKAGES=1 sh "$SCRIPT" 2>&1) && rc=0 || rc=$?
if [ "$rc" -eq 0 ] && printf '%s' "$out" | grep -q "family=none"; then
    printf 'ok   unknown with KALLER_SKIP_PACKAGES=1 continues\n'
else
    printf 'FAIL unknown with KALLER_SKIP_PACKAGES=1 (exit %s)\n%s\n' "$rc" "$out"; FAILED=1
fi

# A command line copied from a post that predates the rename.
out=$(PATH="$WORK/bin" KALLER_OS_RELEASE="$WORK/os-release" KALLER_DETECT_ONLY=1 \
      FONER_SKIP_PACKAGES=1 sh "$SCRIPT" 2>&1) && rc=0 || rc=$?
if [ "$rc" -eq 0 ] && printf '%s' "$out" | grep -q "family=none"; then
    printf 'ok   the old FONER_SKIP_PACKAGES=1 still works\n'
else
    printf 'FAIL the old FONER_SKIP_PACKAGES=1 (exit %s)\n%s\n' "$rc" "$out"; FAILED=1
fi

# Packages skipped and cmake absent: the message must not blame a package install.
# This case runs past detection, where the script refuses root, and CI runs as root.
if [ "$(id -u)" -eq 0 ]; then
    printf 'skip skipped packages and no cmake: needs a non-root user\n'
else
printf 'ID=debian\n' > "$WORK/os-release"
out=$(PATH="$WORK/bin" KALLER_OS_RELEASE="$WORK/os-release" KALLER_SKIP_PACKAGES=1 \
      sh "$SCRIPT" 2>&1) && rc=0 || rc=$?
if [ "$rc" -eq 1 ] && printf '%s' "$out" | grep -q "skipped the package install" \
   && ! printf '%s' "$out" | grep -q "even after"; then
    printf 'ok   skipped packages and no cmake: the message says why\n'
else
    printf 'FAIL skipped packages and no cmake (exit %s)\n%s\n' "$rc" "$out"; FAILED=1
fi
fi

# A dnf query that fails says nothing about which packages exist. The fake sudo
# refuses, so no case can install anything.
if [ "$(id -u)" -eq 0 ]; then
    printf 'skip dnf answers: needs a non-root user\n'
else
mkdir -p "$WORK/fedora"
printf '#!/bin/sh\nexit 1\n' > "$WORK/fedora/sudo"
printf '#!/bin/sh\n[ -z "$FAKE_DNF_OUT" ] || echo "$FAKE_DNF_OUT"\nexit "$FAKE_DNF_RC"\n' > "$WORK/fedora/dnf"
chmod +x "$WORK/fedora/sudo" "$WORK/fedora/dnf"
printf 'ID=fedora\n' > "$WORK/os-release"
dnf_case() { # name, dnf output, dnf exit, expected text
    out=$(PATH="$WORK/fedora:$WORK/bin" KALLER_OS_RELEASE="$WORK/os-release" KALLER_YES=1 \
          FAKE_DNF_OUT="$2" FAKE_DNF_RC="$3" sh "$SCRIPT" 2>&1) && rc=0 || rc=$?
    if [ "$rc" -eq 1 ] && printf '%s' "$out" | grep -q -- "$4"; then
        printf 'ok   %s\n' "$1"
    else
        printf 'FAIL %s (exit %s)\n%s\n' "$1" "$rc" "$out"; FAILED=1
    fi
}
dnf_case "dnf interrupted or offline" "" 1 "dnf could not read the package list"
dnf_case "dnf finds no Frameworks 6" "" 0 "has no KDE Frameworks 6 packages"
dnf_case "dnf finds Frameworks 6" "kf6-kcoreaddons-devel" 0 "The package manager refused"
fi

run "no os-release at all, no package manager" '' "" 1 "Unrecognised distribution"

exit $FAILED
