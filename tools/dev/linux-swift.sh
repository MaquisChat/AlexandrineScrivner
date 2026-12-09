#!/bin/bash
# Installs the Swift toolchain so this repository's Swift package tests can run on Linux.
# Never fails the session: if Swift cannot be installed, it says so and carries on.
V=6.4.3
D=/opt/swift
install_swift() {
  [ -x "$D/usr/bin/swift" ] && return 0
  local T B
  T="$(mktemp -d)" || return 1
  B="https://download.swift.org/swift-$V-release/ubuntu2404/swift-$V-RELEASE/swift-$V-RELEASE-ubuntu24.04.tar.gz"
  curl -fsSL --retry 3 -o "$T/swift.tar.gz" "$B" || return 1
  curl -fsSL --retry 3 -o "$T/swift.tar.gz.sig" "$B.sig" || return 1
  curl -fsSL --retry 3 -o "$T/keys.asc" https://www.swift.org/keys/all-keys.asc || return 1
  export GNUPGHOME="$T/gnupg"
  mkdir -p "$GNUPGHOME" || return 1
  chmod 700 "$GNUPGHOME" || return 1
  gpg --batch --quiet --import "$T/keys.asc" 2>/dev/null
  gpg --batch --verify "$T/swift.tar.gz.sig" "$T/swift.tar.gz" 2>/dev/null || return 1
  mkdir -p "$D" || return 1
  tar xzf "$T/swift.tar.gz" -C "$D" --strip-components=1 || return 1
  rm -rf "$T"
}
if install_swift; then
  ln -sf "$D/usr/bin/swift" /usr/local/bin/swift
  ln -sf "$D/usr/bin/swiftc" /usr/local/bin/swiftc
  swift --version
else
  echo "Swift was not installed; this repository's Swift tests will not run in this session."
fi
