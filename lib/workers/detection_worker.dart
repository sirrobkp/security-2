import 'dart:async';
import 'dart:isolate';
import 'dart:typed_data';
import 'package:image/image.dart' as img;
import 'package:securevision_flutter/services/yolo_service.dart';
import 'package:tflite_flutter/tflite_flutter.dart';

/// Detection worker that runs in a background isolate
class DetectionWorker {
  static Isolate? _isolate;
  static SendPort? _sendPort;
  static final ReceivePort _receivePort = ReceivePort();
  static bool _isInitialized = false;
  static int _requestId = 0;
  
  // Store completers with their proper types
  static final Map<int, Completer<List<Map<String, dynamic>>>> _detectCompleters = {};
  static final Map<int, Completer<bool>> _motionCompleters = {};
  
  /// Start the background isolate
  static Future<void> start() async {
    if (_isInitialized) {
      print('⚠️ Detection worker already started');
      return;
    }
    
    print('🔧 Starting detection worker isolate...');
    
    // Spawn isolate
    _isolate = await Isolate.spawn(_entryPoint, _receivePort.sendPort);
    
    // Get the send port from the isolate
    _sendPort = await _receivePort.first as SendPort;
    _isInitialized = true;
    
    // Start listening for results
    _receivePort.listen(_handleResult);
    
    print('✅ Detection worker isolate started');
  }
  
  /// Entry point for the background isolate
  static void _entryPoint(SendPort mainSendPort) {
    // Setup receive port for this isolate
    final port = ReceivePort();
    mainSendPort.send(port.sendPort);
    
    // Initialize heavy resources inside the isolate
    final worker = _IsolateWorker();
    port.listen((message) async {
      final result = await worker.handleMessage(message);
      if (result != null) {
        mainSendPort.send(result);
      }
    });
  }
  
  /// Process a frame in the background isolate
  static Future<List<Map<String, dynamic>>> detectFrame({
    required Uint8List imageBytes,
    required int width,
    required int height,
    required double motionThreshold,
  }) async {
    if (!_isInitialized || _sendPort == null) {
      print('❌ Detection worker not initialized');
      return [];
    }
    
    final id = _requestId++;
    final completer = Completer<List<Map<String, dynamic>>>();
    
    _detectCompleters[id] = completer;
    
    _sendPort!.send({
      'id': id,
      'type': 'detect',
      'imageBytes': imageBytes,
      'width': width,
      'height': height,
      'motionThreshold': motionThreshold,
    });
    
    return await completer.future.timeout(
      const Duration(seconds: 2),
      onTimeout: () {
        _detectCompleters.remove(id);
        return [];
      },
    );
  }
  
  /// Process motion detection in the background isolate
  static Future<bool> detectMotion({
    required Uint8List imageBytes,
    required int width,
    required int height,
    required double motionThreshold,
  }) async {
    if (!_isInitialized || _sendPort == null) {
      return false;
    }
    
    final id = _requestId++;
    final completer = Completer<bool>();
    
    _motionCompleters[id] = completer;
    
    _sendPort!.send({
      'id': id,
      'type': 'motion',
      'imageBytes': imageBytes,
      'width': width,
      'height': height,
      'motionThreshold': motionThreshold,
    });
    
    return await completer.future.timeout(
      const Duration(seconds: 1),
      onTimeout: () {
        _motionCompleters.remove(id);
        return false;
      },
    );
  }
  
  /// Handle results from the isolate
  static void _handleResult(dynamic result) {
    if (result is Map) {
      final id = result['id'] as int?;
      final data = result['data'];
      final type = result['type'] as String?;
      
      if (id == null) return;
      
      if (type == 'detect') {
        final completer = _detectCompleters.remove(id);
        if (completer != null && !completer.isCompleted) {
          completer.complete(data as List<Map<String, dynamic>>? ?? []);
        }
      } else if (type == 'motion') {
        final completer = _motionCompleters.remove(id);
        if (completer != null && !completer.isCompleted) {
          completer.complete(data as bool? ?? false);
        }
      }
    }
  }
  
  /// Stop the background isolate
  static void stop() {
    if (_isolate != null) {
      _isolate!.kill(priority: Isolate.immediate);
      _isolate = null;
      _sendPort = null;
      _isInitialized = false;
      _detectCompleters.clear();
      _motionCompleters.clear();
      print('🛑 Detection worker stopped');
    }
  }
}

/// Internal worker class that runs inside the isolate
class _IsolateWorker {
  late YoloService _yoloService;
  bool _isYoloInitialized = false;
  
  // Motion detection state
  img.Image? _previousFrame;
  
  _IsolateWorker() {
    _init();
  }
  
  Future<void> _init() async {
    try {
      print('🔧 Initializing YOLO in background isolate...');
      _yoloService = YoloService();
      await _yoloService.loadModel();
      _isYoloInitialized = true;
      print('✅ YOLO initialized in background isolate');
    } catch (e) {
      print('❌ Failed to load YOLO in isolate: $e');
    }
  }
  
  Future<Map<String, dynamic>?> handleMessage(dynamic message) async {
    if (message is! Map) return null;
    
    final type = message['type'] as String;
    final id = message['id'] as int;
    final imageBytes = message['imageBytes'] as Uint8List;
    final width = message['width'] as int;
    final height = message['height'] as int;
    final motionThreshold = message['motionThreshold'] as double;
    
    if (type == 'motion') {
      final hasMotion = _detectMotion(imageBytes, width, height, motionThreshold);
      return {'id': id, 'type': 'motion', 'data': hasMotion};
    } 
    else if (type == 'detect') {
      if (!_isYoloInitialized) {
        return {'id': id, 'type': 'detect', 'data': []};
      }
      final detections = await _yoloService.detect(imageBytes, width, height);
      return {'id': id, 'type': 'detect', 'data': detections};
    }
    
    return null;
  }
  
  bool _detectMotion(Uint8List imageBytes, int width, int height, double threshold) {
    try {
      final currentFrame = img.decodeImage(imageBytes);
      if (currentFrame == null) return false;
      
      if (_previousFrame == null) {
        _previousFrame = currentFrame;
        return false;
      }
      
      final motionPercentage = _calculateMotionPercentage(_previousFrame!, currentFrame);
      _previousFrame = currentFrame;
      
      return motionPercentage > threshold;
      
    } catch (e) {
      print('❌ Motion detection error in isolate: $e');
      return false;
    }
  }
  
  double _calculateMotionPercentage(img.Image frame1, img.Image frame2) {
    if (frame1.width != frame2.width || frame1.height != frame2.height) {
      return 0.0;
    }
    
    int changedPixels = 0;
    int totalSamples = 0;
    
    for (int y = 0; y < frame1.height; y += 8) {
      for (int x = 0; x < frame1.width; x += 8) {
        final p1 = frame1.getPixel(x, y);
        final p2 = frame2.getPixel(x, y);
        
        final l1 = (p1.r + p1.g + p1.b) ~/ 3;
        final l2 = (p2.r + p2.g + p2.b) ~/ 3;
        
        if ((l1 - l2).abs() > 30) {
          changedPixels++;
        }
        totalSamples++;
      }
    }
    
    return (changedPixels / totalSamples) * 100;
  }
}