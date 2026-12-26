# FlClash iOS

FlClash on iOS runs Concord inside two processes:

- `Runner` (`com.follow.clash`): Flutter UI plus an in-process Concord core for config validation, preview, and proxy-only mode.
- `PacketTunnel` (`com.follow.clash.PacketTunnel`): `NEPacketTunnelProvider` Network Extension hosting Concord with a 44 MiB memory limit / 6 MiB safety margin (below iOS's 50 MiB Jetsam limit).

Both targets share the App Group container (`group.com.follow.clash`) and communicate over an authenticated Unix domain socket (`concord-ipc/1`).

## Prerequisites

1. Xcode with the iOS SDK installed.
2. Flutter 3.50+.
3. Rust targets for `concord-ios`:
   ```bash
   rustup target add aarch64-apple-ios aarch64-apple-ios-sim
   ```
4. An Apple Developer account with Network Extension (`packet-tunnel-provider`) and App Groups capabilities enabled.

## Local Signing Override

Create `ios/Flutter/Signing.local.xcconfig` (gitignored) with your own values:

```xcconfig
DEVELOPMENT_TEAM = YOUR_TEAM_ID
FLCLASH_BUNDLE_ID = com.example.flclash
FLCLASH_TUNNEL_BUNDLE_ID = com.example.flclash.PacketTunnel
FLCLASH_APP_GROUP = group.com.example.flclash
```

## Build

```bash
# Release device build (unsigned)
./tool/build_ios.sh --release --no-codesign

# Debug simulator build (arm64)
./tool/build_ios.sh --debug --simulator --no-codesign
```
