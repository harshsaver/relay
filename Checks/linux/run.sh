#!/bin/bash
# Runs the Swift checks on Linux, where CryptoKit and the Keychain don't exist:
#   docker run --rm --network host -v "$PWD":/repo:ro swift:6.2-noble /repo/Checks/linux/run.sh
# CryptoKit.swift and Security.swift here are stand-ins for those two frameworks. SHA-256 and the
# Ed25519 offer signature are real (the signature through openssl, so the Relay API can verify it);
# ML-DSA and HPKE are fakes with the same shapes. They exist only for these checks. The app never
# compiles them. With RELAY_URL, HARSH_TOKEN and RICH_TOKEN set, it also runs Checks/LiveChecks.swift.
set -euo pipefail
out=$(mktemp -d)
cd /repo
swiftc -swift-version 5 -parse-as-library -emit-library -emit-module -module-name CryptoKit Checks/linux/CryptoKit.swift -o "$out/libCryptoKit.so" -emit-module-path "$out/CryptoKit.swiftmodule"
swiftc -swift-version 5 -parse-as-library -emit-library -emit-module -module-name Security Checks/linux/Security.swift -o "$out/libSecurity.so" -emit-module-path "$out/Security.swiftmodule"
export LD_LIBRARY_PATH="$out"
app=(Relay/Receipts.swift Relay/Backend.swift Relay/RelaySession.swift Relay/LiveClient.swift)
swiftc -parse Relay/*.swift
swiftc -swift-version 5 -j 1 -I "$out" -L "$out" -lCryptoKit -lSecurity "${app[@]}" Checks/main.swift -o "$out/relay-checks"
"$out/relay-checks"
if [ -n "${RELAY_URL:-}" ]; then
  swiftc -swift-version 5 -parse-as-library -j 1 -I "$out" -L "$out" -lCryptoKit -lSecurity "${app[@]}" Checks/LiveChecks.swift -o "$out/live-checks"
  "$out/live-checks"
fi
