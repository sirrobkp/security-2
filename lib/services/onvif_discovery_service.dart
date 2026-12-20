import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:xml/xml.dart' as xml;

/// A camera found on the local WiFi network via ONVIF WS-Discovery.
class DiscoveredCamera {
  final String uuid;
  final String ipAddress;
  final String deviceServiceUrl;
  String manufacturer;
  String model;

  DiscoveredCamera({
    required this.uuid,
    required this.ipAddress,
    required this.deviceServiceUrl,
    this.manufacturer = 'Unknown',
    this.model = 'IP Camera',
  });

  String get displayName =>
      manufacturer == 'Unknown' ? 'Camera ($ipAddress)' : '$manufacturer $model';
}

/// Finds ONVIF-compliant IP cameras on the phone's current WiFi network and
/// pulls their real RTSP stream URL, so the user only has to pick a camera
/// from a list instead of typing an rtsp:// link.
///
/// How it works:
/// 1. `scanForCameras` broadcasts a WS-Discovery "Probe" over UDP multicast
///    (239.255.255.250:3702) — the standard ONVIF discovery mechanism that
///    virtually every modern IP camera (Hikvision, Dahua, Reolink, TP-Link,
///    Tapo, generic NVR-brand cameras, etc.) answers to automatically.
/// 2. Each camera replies with its device service address.
/// 3. `resolveStreamUri` then calls that camera's ONVIF Media service
///    (GetProfiles + GetStreamUri) to fetch its actual RTSP URL — the app
///    never needs the user to know or type it.
///
/// Note: WS-Discovery only works when the phone is on the *same* WiFi
/// network as the cameras (standard limitation of local network discovery,
/// same as Chromecast/AirPlay/Sonos discovery). Scanning should happen
/// during setup while connected to the home WiFi.
class OnvifDiscoveryService {
  static const _multicastAddress = '239.255.255.250';
  static const _multicastPort = 3702;

  Future<List<DiscoveredCamera>> scanForCameras({
    Duration timeout = const Duration(seconds: 5),
  }) async {
    final found = <String, DiscoveredCamera>{};
    RawDatagramSocket? socket;

    try {
      socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
      socket.broadcastEnabled = true;
      try {
        socket.joinMulticast(InternetAddress(_multicastAddress));
      } catch (_) {
        // Some Android/iOS network configs restrict multicast join; probes
        // sent below still reach most cameras on the LAN via broadcast.
      }

      final probe = _buildProbeMessage('uuid:${_generateUuid()}');
      final data = utf8.encode(probe);

      // Send a few times — WS-Discovery runs over unreliable UDP and WiFi
      // drops packets; repeating the probe is the standard mitigation.
      for (var i = 0; i < 3; i++) {
        socket.send(data, InternetAddress(_multicastAddress), _multicastPort);
        await Future.delayed(const Duration(milliseconds: 200));
      }

      final done = Completer<void>();
      final sub = socket.listen((event) {
        if (event != RawSocketEvent.read) return;
        final datagram = socket!.receive();
        if (datagram == null) return;
        try {
          final camera = _parseProbeMatch(
            utf8.decode(datagram.data),
            datagram.address.address,
          );
          if (camera != null) found[camera.uuid] = camera;
        } catch (_) {
          // Ignore unrelated/malformed multicast traffic.
        }
      });

      await Future.any([Future.delayed(timeout), done.future]);
      await sub.cancel();
    } finally {
      socket?.close();
    }

    return found.values.toList();
  }

  /// Given a camera the user picked and its credentials, resolves the real
  /// playable RTSP URL (with credentials embedded) via ONVIF Media service.
  /// Returns null if the camera rejected the credentials or doesn't support
  /// the calls — caller should let the user re-enter credentials.
  Future<String?> resolveStreamUri({
    required DiscoveredCamera camera,
    required String username,
    required String password,
  }) async {
    try {
      // Media calls belong on the camera's Media service address, which is
      // often different from the device-service address from discovery.
      final mediaUrl = await _resolveMediaServiceUrl(camera, username, password);

      final profilesResp = await http
          .post(
            Uri.parse(mediaUrl),
            headers: {'Content-Type': 'application/soap+xml; charset=utf-8'},
            body: _buildGetProfilesRequest(username, password),
          )
          .timeout(const Duration(seconds: 6));

      final profilesDoc = xml.XmlDocument.parse(profilesResp.body);
      final profileEl = profilesDoc.descendants
          .whereType<xml.XmlElement>()
          .firstWhere((e) => e.name.local == 'Profiles');
      final token = profileEl.getAttribute('token');
      if (token == null) return null;

      final streamResp = await http
          .post(
            Uri.parse(mediaUrl),
            headers: {'Content-Type': 'application/soap+xml; charset=utf-8'},
            body: _buildGetStreamUriRequest(username, password, token),
          )
          .timeout(const Duration(seconds: 6));

      final streamDoc = xml.XmlDocument.parse(streamResp.body);
      final uriEl = streamDoc.descendants
          .whereType<xml.XmlElement>()
          .firstWhere((e) => e.name.local == 'Uri');
      final rawUri = Uri.parse(uriEl.innerText.trim());

      // Embed credentials directly in the rtsp:// URL so the existing VLC
      // player (RtspCameraView) needs no changes at all.
      // Percent-encode so passwords containing @ : / # don't break the URL.
      return rawUri
          .replace(
              userInfo:
                  '${Uri.encodeComponent(username)}:${Uri.encodeComponent(password)}')
          .toString();
    } catch (_) {
      return null;
    }
  }

  /// Asks the device service where the Media service lives. Falls back to the
  /// device-service address (which works on many cameras) if that fails.
  Future<String> _resolveMediaServiceUrl(
    DiscoveredCamera camera,
    String username,
    String password,
  ) async {
    try {
      final resp = await http
          .post(
            Uri.parse(camera.deviceServiceUrl),
            headers: {'Content-Type': 'application/soap+xml; charset=utf-8'},
            body: '''<?xml version="1.0" encoding="UTF-8"?>
<s:Envelope xmlns:s="http://www.w3.org/2003/05/soap-envelope">
  <s:Header>${_wsSecurityHeader(username, password)}</s:Header>
  <s:Body>
    <GetCapabilities xmlns="http://www.onvif.org/ver10/device/wsdl">
      <Category>Media</Category>
    </GetCapabilities>
  </s:Body>
</s:Envelope>''',
          )
          .timeout(const Duration(seconds: 4));
      final doc = xml.XmlDocument.parse(resp.body);
      final media = doc.descendants
          .whereType<xml.XmlElement>()
          .firstWhere((e) => e.name.local == 'Media');
      final xaddr = media.descendants
          .whereType<xml.XmlElement>()
          .firstWhere((e) => e.name.local == 'XAddr')
          .innerText
          .trim();
      if (xaddr.isNotEmpty) return xaddr;
    } catch (_) {}
    return camera.deviceServiceUrl;
  }

  /// Best-effort device info fetch (manufacturer/model) purely for display
  /// in the picker — failures here don't block camera selection.
  Future<void> fetchDeviceInfo(DiscoveredCamera camera) async {
    try {
      final resp = await http
          .post(
            Uri.parse(camera.deviceServiceUrl),
            headers: {'Content-Type': 'application/soap+xml; charset=utf-8'},
            body: '''<?xml version="1.0" encoding="UTF-8"?>
<s:Envelope xmlns:s="http://www.w3.org/2003/05/soap-envelope">
  <s:Body>
    <GetDeviceInformation xmlns="http://www.onvif.org/ver10/device/wsdl"/>
  </s:Body>
</s:Envelope>''',
          )
          .timeout(const Duration(seconds: 3));
      final doc = xml.XmlDocument.parse(resp.body);
      String textOf(String tag) => doc.descendants
          .whereType<xml.XmlElement>()
          .firstWhere((e) => e.name.local == tag, orElse: () => xml.XmlElement(xml.XmlName(tag)))
          .innerText;
      final manufacturer = textOf('Manufacturer');
      final model = textOf('Model');
      if (manufacturer.isNotEmpty) camera.manufacturer = manufacturer;
      if (model.isNotEmpty) camera.model = model;
    } catch (_) {
      // Leave defaults — non-critical.
    }
  }

  String _buildProbeMessage(String messageId) => '''<?xml version="1.0" encoding="UTF-8"?>
<e:Envelope xmlns:e="http://www.w3.org/2003/05/soap-envelope"
  xmlns:w="http://schemas.xmlsoap.org/ws/2004/08/addressing"
  xmlns:d="http://schemas.xmlsoap.org/ws/2005/04/discovery"
  xmlns:dn="http://www.onvif.org/ver10/network/wsdl">
  <e:Header>
    <w:MessageID>$messageId</w:MessageID>
    <w:To e:mustUnderstand="1">urn:schemas-xmlsoap-org:ws:2005:04:discovery</w:To>
    <w:Action e:mustUnderstand="1">http://schemas.xmlsoap.org/ws/2005/04/discovery/Probe</w:Action>
  </e:Header>
  <e:Body>
    <d:Probe>
      <d:Types>dn:NetworkVideoTransmitter</d:Types>
    </d:Probe>
  </e:Body>
</e:Envelope>''';

  DiscoveredCamera? _parseProbeMatch(String response, String ipAddress) {
    final doc = xml.XmlDocument.parse(response);
    final matches = doc.descendants
        .whereType<xml.XmlElement>()
        .where((e) => e.name.local == 'ProbeMatch');
    if (matches.isEmpty) return null;
    final match = matches.first;

    final xaddrsEl = match.descendants
        .whereType<xml.XmlElement>()
        .firstWhere((e) => e.name.local == 'XAddrs');
    // Cameras can list several addresses (incl. IPv6); prefer a plain IPv4 one.
    final addrList = xaddrsEl.innerText.trim().split(RegExp(r'\s+'));
    final xaddrs = addrList.firstWhere((a) => !a.contains('['), orElse: () => addrList.first);

    final addressEl = match.descendants
        .whereType<xml.XmlElement>()
        .firstWhere((e) => e.name.local == 'Address');
    final uuid = addressEl.innerText.trim();

    return DiscoveredCamera(
      uuid: uuid,
      ipAddress: ipAddress,
      deviceServiceUrl: xaddrs,
    );
  }

  String _wsSecurityHeader(String username, String password) {
    final nonce = List<int>.generate(16, (_) => Random.secure().nextInt(256));
    final created = DateTime.now().toUtc().toIso8601String();
    final digestInput = <int>[...nonce, ...utf8.encode(created), ...utf8.encode(password)];
    final digest = base64.encode(sha1.convert(digestInput).bytes);
    final nonceB64 = base64.encode(nonce);

    return '''
<Security xmlns="http://docs.oasis-open.org/wss/2004/01/oasis-200401-wss-wssecurity-secext-1.0.xsd">
  <UsernameToken>
    <Username>$username</Username>
    <Password Type="http://docs.oasis-open.org/wss/2004/01/oasis-200401-wss-username-token-profile-1.0#PasswordDigest">$digest</Password>
    <Nonce EncodingType="http://docs.oasis-open.org/wss/2004/01/oasis-200401-wss-soap-message-security-1.0#Base64Binary">$nonceB64</Nonce>
    <Created xmlns="http://docs.oasis-open.org/wss/2004/01/oasis-200401-wss-wssecurity-utility-1.0.xsd">$created</Created>
  </UsernameToken>
</Security>''';
  }

  String _buildGetProfilesRequest(String username, String password) => '''<?xml version="1.0" encoding="UTF-8"?>
<s:Envelope xmlns:s="http://www.w3.org/2003/05/soap-envelope">
  <s:Header>${_wsSecurityHeader(username, password)}</s:Header>
  <s:Body>
    <GetProfiles xmlns="http://www.onvif.org/ver10/media/wsdl"/>
  </s:Body>
</s:Envelope>''';

  String _buildGetStreamUriRequest(String username, String password, String token) =>
      '''<?xml version="1.0" encoding="UTF-8"?>
<s:Envelope xmlns:s="http://www.w3.org/2003/05/soap-envelope">
  <s:Header>${_wsSecurityHeader(username, password)}</s:Header>
  <s:Body>
    <GetStreamUri xmlns="http://www.onvif.org/ver10/media/wsdl">
      <StreamSetup>
        <Stream xmlns="http://www.onvif.org/ver10/schema">RTP-Unicast</Stream>
        <Transport xmlns="http://www.onvif.org/ver10/schema">
          <Protocol>RTSP</Protocol>
        </Transport>
      </StreamSetup>
      <ProfileToken>$token</ProfileToken>
    </GetStreamUri>
  </s:Body>
</s:Envelope>''';

  String _generateUuid() {
    final rand = Random.secure();
    final bytes = List<int>.generate(16, (_) => rand.nextInt(256));
    bytes[6] = (bytes[6] & 0x0F) | 0x40;
    bytes[8] = (bytes[8] & 0x3F) | 0x80;
    final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-'
        '${hex.substring(16, 20)}-${hex.substring(20)}';
  }
}
