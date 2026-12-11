# Tix VPN — Engine build

This Flutter Android app uses the `sing_box` Flutter package, which embeds the sing-box core and manages Android `VpnService`.

## Included
- Actual tunnel lifecycle: initialize, request Android VPN consent, connect, disconnect.
- Live connection state from the engine.
- Guided config builder for VLESS, VMess, Trojan and Shadowsocks (server, port, identity, TLS/SNI, TCP/WS/gRPC fields).
- Advanced JSON editor for SSH/sing-box configurations.
- Tix-owned `.tix` JSON profile container.
- Import/export `.tix`.
- Accepts sing-box supported share links and sing-box outbound/full configuration JSON.
- Protocol support depends on the bundled sing-box core; see the official package documentation:
  https://pub.dev/documentation/sing_box/latest/

Supported share links include VLESS, VMess, Trojan, Shadowsocks, Hysteria/Hysteria2, TUIC, AnyTLS, WireGuard, SOCKS and HTTP. SSH can be supplied as a valid sing-box SSH outbound JSON if supported by the bundled core; it is not represented as a standard `ssh://` share link by the package parser.

## TIX file
A `.tix` file is a UTF-8 JSON object:
```json
{
  "format": "TIX",
  "formatVersion": 1,
  "name": "My server",
  "connection": "vless://..."
}
```
The `connection` field can also contain a sing-box outbound JSON object or a complete sing-box config encoded as JSON text.

## Build
Push to GitHub and run **Actions → Build Tix VPN APK**. The workflow uploads `app-release.apk` as an artifact.

The first build downloads the native sing-box library, so the GitHub Actions job needs internet access. The app does not include VPN servers; add a configuration for a server you own or are authorized to use.

## Credits
Telegram: @nouh_lcf  
Instagram: @zentix_off

## Source review notes
The Android workflow generates the platform project from the Flutter SDK, applies the app label and API 24 minimum, formats the Dart source, runs static analysis, then builds the release APK. The sing-box plugin supplies its own Android VPN service and required manifest permissions; the workflow does not duplicate those declarations.
