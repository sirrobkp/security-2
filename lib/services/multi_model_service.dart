import 'dart:async';
import 'dart:typed_data';
import 'package:tflite_flutter/tflite_flutter.dart';
import 'package:image/image.dart' as img;

enum DetectionType { person, fire, weapon }

class MultiModelService {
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
      print('⚠️ Person model not found: $e');
    }
  }

  Future<void> _loadFireModel() async {
    try {
      _fireInterpreter = await Interpreter.fromAsset(fireModelPath);
      _isFireModelLoaded = true;
      print('✅ Fire detection model loaded');
    } catch (e) {
      print('⚠️ Fire model not found: $e');
    }
  }

  Future<void> _loadWeaponModel() async {
    try {
      _weaponInterpreter = await Interpreter.fromAsset(weaponModelPath);
      _isWeaponModelLoaded = true;
      print('✅ Weapon detection model loaded');
    } catch (e) {
      print('⚠️ Weapon model not found: $e');
    }
  }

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
        if (!_isPersonModelLoaded) return [];
        break;
      case DetectionType.fire:
        interpreter = _fireInterpreter;
        threshold = fireThreshold;
        if (!_isFireModelLoaded) return [];
        break;
      case DetectionType.weapon:
        interpreter = _weaponInterpreter;
        threshold = weaponThreshold;
        if (!_isWeaponModelLoaded) return [];
        break;
    }
    
    if (interpreter == null) return [];
    
    try {
      // Get input size from model
      var inputShape = interpreter.getInputTensor(0).shape;
      int inputSize = inputShape[1] >= 224 ? inputShape[1] : 224;
      
      // Preprocess image
      var input = _preprocessImage(imageBytes, inputSize);
      if (input.isEmpty) return [];
      
      // Prepare output buffer
      var outputShape = interpreter.getOutputTensor(0).shape;
      var output = List.filled(
        outputShape.reduce((a, b) => a * b),
        0.0,
      ).reshape(outputShape);
      
      // Run inference
      interpreter.run(input, output);
      
      // Process results
      return _processDetections(output, type, threshold);
      
    } catch (e) {
      print('❌ Detection error for $type: $e');
      return [];
    }
  }

  Future<Map<DetectionType, List<Detection>>> detectAll(Uint8List imageBytes) async {
    final results = <DetectionType, List<Detection>>{};
    
    results[DetectionType.person] = await detectWithModel(imageBytes, DetectionType.person);
    results[DetectionType.fire] = await detectWithModel(imageBytes, DetectionType.fire);
    results[DetectionType.weapon] = await detectWithModel(imageBytes, DetectionType.weapon);
    
    int totalDetections = results.values.fold(0, (sum, list) => sum + list.length);
    if (totalDetections > 0) {
      print('🎯 Total detections: person=${results[DetectionType.person]!.length}, fire=${results[DetectionType.fire]!.length}, weapon=${results[DetectionType.weapon]!.length}');
    }
    
    return results;
  }

  List<List<List<List<double>>>> _preprocessImage(Uint8List imageBytes, int inputSize) {
    try {
      img.Image? image = img.decodeImage(imageBytes);
      if (image == null) return [];
      
      img.Image resized = img.copyResize(image, width: inputSize, height: inputSize);
      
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
    } catch (e) {
      print('❌ Image preprocessing error: $e');
      return [];
    }
  }

  List<Detection> _processDetections(List output, DetectionType type, double threshold) {
    final detections = <Detection>[];
    
    try {
      // Handle different output formats
      if (output is List && output.isNotEmpty) {
        var detectionsData = output[0];
        
        if (detectionsData is List) {
          for (var detection in detectionsData) {
            if (detection is List && detection.length >= 5) {
              double confidence = detection[4] is double ? detection[4] : (detection[4] as num).toDouble();
              
              if (confidence > threshold) {
                detections.add(Detection(
                  bbox: [
                    detection[0] is num ? (detection[0] as num).toDouble() : 0.0,
                    detection[1] is num ? (detection[1] as num).toDouble() : 0.0,
                    detection[2] is num ? (detection[2] as num).toDouble() : 0.0,
                    detection[3] is num ? (detection[3] as num).toDouble() : 0.0,
                  ],
                  confidence: confidence,
                  type: type,
                ));
              }
            }
          }
        }
      }
    } catch (e) {
      // Silently handle - model output format may vary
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
        return confidence > 0.7;
      case DetectionType.fire:
        return confidence > 0.5;
      case DetectionType.weapon:
        return confidence > 0.5;
    }
  }
}