import 'dart:async';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_vlc_player/flutter_vlc_player.dart';

class RtspCameraView extends StatefulWidget {
  final String rtspUrl;
  final Function(Uint8List frameBytes, int width, int height)? onFrameCaptured;

  const RtspCameraView({
    super.key,
    required this.rtspUrl,
    this.onFrameCaptured,
  });

  @override
  State<RtspCameraView> createState() => _RtspCameraViewState();
}

class _RtspCameraViewState extends State<RtspCameraView> {
  late VlcPlayerController _vlcController;
  Timer? _frameTimer;
  bool _isProcessingFrame = false;

  @override
  void initState() {
    super.initState();
    _vlcController = VlcPlayerController.network(
      widget.rtspUrl,
      hwAcc: HwAcc.full,
      autoPlay: true,
      options: VlcPlayerOptions(
        rtp: VlcRtpOptions([
          '--rtsp-tcp', // Enforce TCP connection for network stability
        ]),
        advanced: VlcAdvancedOptions([
          '--network-caching=300', // Low-latency buffer
        ]),
      ),
    );

    _vlcController.addOnInitListener(() {
      _startFrameCapture();
    });
  }

  void _startFrameCapture() {
    // Periodically extract video snapshots for detection (~3 fps). Each one is
    // a PNG that must be decoded, so a higher rate only burns battery.
    _frameTimer = Timer.periodic(const Duration(milliseconds: 300), (_) async {
      if (_isProcessingFrame || !_vlcController.value.isInitialized) return;
      _isProcessingFrame = true;

      try {
        final Uint8List? bytes = await _vlcController.takeSnapshot();
        if (bytes != null && widget.onFrameCaptured != null && mounted) {
          final width = _vlcController.value.size.width.toInt();
          final height = _vlcController.value.size.height.toInt();
          widget.onFrameCaptured!(
            bytes,
            width > 0 ? width : 640,
            height > 0 ? height : 480,
          );
        }
      } catch (e) {
        debugPrint('⚠️ Error capturing RTSP snapshot frame: $e');
      } finally {
        _isProcessingFrame = false;
      }
    });
  }

  @override
  void dispose() {
    _frameTimer?.cancel();
    _vlcController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return VlcPlayer(
      controller: _vlcController,
      aspectRatio: 16 / 9,
      placeholder: const Center(
        child: CircularProgressIndicator(color: Color(0xFF3b82f6)),
      ),
    );
  }
}