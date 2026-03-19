import 'dart:async';
import 'dart:typed_data';
import 'package:camera/camera.dart';
import 'package:tflite_flutter/tflite_flutter.dart';
import 'package:image/image.dart' as img;

enum DetectionType { person, fire, weapon }

class MultiModelService {
  // Separate interpreters for each model
  Interpreter? _personInterpreter;
  Interpreter? _fireInterpreter;
  Interpreter? _weaponInterpreter;
  
  bool _isPersonModelLoaded = false;
  bool _isFireModelLoaded = false;
  bool _isWeaponModelLoaded = false;
  
  // Model paths
  static const String personModelPath = 'assets/models/person_detection.tflite';
  static const String fireModelPath = 'assets/models/fire_detection.tflite';
  static const String weaponModelPath = 'assets/models/weapon_detection.tflite';
  
  // Detection thresholds
  static const double personThreshold = 0.6;
  static const double fireThreshold = 0.5;
  static const double weaponThreshold = 0.5;

  Future<void> loadAllModels() async {
    try {
      print('🔄 Loading all detection models...');
      
      // Load models in parallel for faster startup
      await Future.wait([
        _loadPersonModel(),
        _loadFireModel(),
        _loadWeaponModel(),
      ]);
      
      print('✅ All models loaded successfully');
    } catch (e) {
      print('❌ Failed to load models: $e');
    }
  }

  Future<void> _loadPersonModel() async {
    try {
      _personInterpreter = await Interpreter.fromAsset(personModelPath);
      _isPersonModelLoaded = true;
      print('✅ Person detection model loaded');
    } catch (e) {
      print('❌ Failed to load person model: $e');
    }
  }

  Future<void> _loadFireModel() async {
    try {
      _fireInterpreter = await Interpreter.fromAsset(fireModelPath);
      _isFireModelLoaded = true;
      print('✅ Fire detection model loaded');
    } catch (e) {
      print('❌ Failed to load fire model: $e');
    }
  }

  Future<void> _loadWeaponModel() async {
    try {
      _weaponInterpreter = await Interpreter.fromAsset(weaponModelPath);
      _isWeaponModelLoaded = true;
      print('✅ Weapon detection model loaded');
    } catch (e) {
      print('❌ Failed to load weapon model: $e');
    }
  }

  // Run detection with specific model
  Future<List<Detection>> detectWithModel(
    Uint8List imageBytes,
    DetectionType type,
  ) async {
    Interpreter? interpreter;
    double threshold;
    
    switch (type) {
      case DetectionType.person:
        interpreter = _personInterpreter;
        threshold = personThreshold;
        break;
      case DetectionType.fire:
        interpreter = _fireInterpreter;
        threshold = fireThreshold;
        break;
      case DetectionType.weapon:
        interpreter = _weaponInterpreter;
        threshold = weaponThreshold;
        break;
    }
    
    if (interpreter == null) return [];
    
    try {
      // Preprocess image for model input
      var input = _preprocessImage(imageBytes, interpreter);
      
      // Run inference
      var output = _prepareOutputBuffer(interpreter);
      interpreter.run(input, output);
      
      // Process results
      return _processDetections(output, type, threshold);
      
    } catch (e) {
      print('❌ Detection error for $type: $e');
      return [];
    }
  }

  // Run all detections sequentially (for a single camera)
  Future<Map<DetectionType, List<Detection>>> detectAll(Uint8List imageBytes) async {
    final results = <DetectionType, List<Detection>>{};
    
    // Run detections in sequence to avoid overwhelming CPU
    results[DetectionType.person] = await detectWithModel(imageBytes, DetectionType.person);
    results[DetectionType.fire] = await detectWithModel(imageBytes, DetectionType.fire);
    results[DetectionType.weapon] = await detectWithModel(imageBytes, DetectionType.weapon);
    
    return results;
  }

  // Optimized version that runs models in parallel when CPU can handle it
  Future<Map<DetectionType, List<Detection>>> detectAllParallel(Uint8List imageBytes) async {
    final results = <DetectionType, List<Detection>>{};
    
    final futures = [
      detectWithModel(imageBytes, DetectionType.person),
      detectWithModel(imageBytes, DetectionType.fire),
      detectWithModel(imageBytes, DetectionType.weapon),
    ];
    
    final detections = await Future.wait(futures);
    
    results[DetectionType.person] = detections[0];
    results[DetectionType.fire] = detections[1];
    results[DetectionType.weapon] = detections[2];
    
    return results;
  }

  List<List<List<List<double>>>> _preprocessImage(Uint8List imageBytes, Interpreter interpreter) {
    // Get model input shape
    var inputShape = interpreter.getInputTensor(0).shape;
    int inputSize = inputShape[1]; // Usually 224, 320, or 640
    
    // Decode and resize image
    img.Image? image = img.decodeImage(imageBytes);
    if (image == null) return [];
    
    img.Image resized = img.copyResize(image, width: inputSize, height: inputSize);
    
    // Convert to normalized tensor
    var input = List.generate(
      1,
      (_) => List.generate(
        inputSize,
        (_) => List.generate(
          inputSize,
          (_) => List.filled(3, 0.0),
        ),
      ),
    );

    for (int y = 0; y < inputSize; y++) {
      for (int x = 0; x < inputSize; x++) {
        final pixel = resized.getPixel(x, y);
        input[0][y][x][0] = pixel.r / 255.0;
        input[0][y][x][1] = pixel.g / 255.0;
        input[0][y][x][2] = pixel.b / 255.0;
      }
    }

    return input;
  }

  List _prepareOutputBuffer(Interpreter interpreter) {
    var outputShape = interpreter.getOutputTensor(0).shape;
    return List.filled(
      outputShape.reduce((a, b) => a * b),
      0.0,
    ).reshape(outputShape);
  }

  List<Detection> _processDetections(List output, DetectionType type, double threshold) {
    // This processing depends on your model's output format
    // You'll need to adapt this to match your specific models
    List<Detection> detections = [];
    
    // Example for YOLO-like output
    // [batch, boxes, coordinates + classes]
    try {
      // Parse output based on model architecture
      // This is a simplified example - adjust to your model
      for (var detection in output[0]) {
        double confidence = detection[4]; // objectness score
        if (confidence > threshold) {
          detections.add(Detection(
            bbox: [detection[0], detection[1], detection[2], detection[3]],
            confidence: confidence,
            type: type,
          ));
        }
      }
    } catch (e) {
      print('❌ Error processing $type detections: $e');
    }
    
    return detections;
  }

  void dispose() {
    _personInterpreter?.close();
    _fireInterpreter?.close();
    _weaponInterpreter?.close();
  }
}

class Detection {
  final List<double> bbox;
  final double confidence;
  final DetectionType type;
  
  Detection({
    required this.bbox,
    required this.confidence,
    required this.type,
  });
  
  String get label {
    switch (type) {
      case DetectionType.person:
        return 'person';
      case DetectionType.fire:
        return 'fire';
      case DetectionType.weapon:
        return 'weapon';
    }
  }
  
  bool get isThreat {
    switch (type) {
      case DetectionType.person:
        return confidence > 0.7; // Higher threshold for persons
      case DetectionType.fire:
        return confidence > 0.5;
      case DetectionType.weapon:
        return confidence > 0.5;
    }
  }
}