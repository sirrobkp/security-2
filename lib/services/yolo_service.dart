import 'dart:typed_data';
import 'package:tflite_flutter/tflite_flutter.dart';
import 'package:image/image.dart' as img;

class YoloService {
  Interpreter? _interpreter;
  List<String>? _labels;
  
  static const int INPUT_SIZE = 640;
  static const double CONFIDENCE_THRESHOLD = 0.5;
  static const double IOU_THRESHOLD = 0.45;

  Future<void> loadModel() async {
    try {
      print('🔍 YOLO: Loading model from assets/models/person_detection.tflite');
      _interpreter = await Interpreter.fromAsset('assets/models/person_detection.tflite');
      
      // Load labels (COCO dataset + custom threats)
      _labels = [
        'person', 'bicycle', 'car', 'motorcycle', 'airplane', 'bus', 'train', 'truck',
        'boat', 'traffic light', 'fire hydrant', 'stop sign', 'parking meter', 'bench',
        'bird', 'cat', 'dog', 'horse', 'sheep', 'cow', 'elephant', 'bear', 'zebra',
        'giraffe', 'backpack', 'umbrella', 'handbag', 'tie', 'suitcase', 'frisbee',
        'skis', 'snowboard', 'sports ball', 'kite', 'baseball bat', 'baseball glove',
        'skateboard', 'surfboard', 'tennis racket', 'bottle', 'wine glass', 'cup',
        'fork', 'knife', 'spoon', 'bowl', 'banana', 'apple', 'sandwich', 'orange',
        'broccoli', 'carrot', 'hot dog', 'pizza', 'donut', 'cake', 'chair', 'couch',
        'potted plant', 'bed', 'dining table', 'toilet', 'tv', 'laptop', 'mouse',
        'remote', 'keyboard', 'cell phone', 'microwave', 'oven', 'toaster', 'sink',
        'refrigerator', 'book', 'clock', 'vase', 'scissors', 'teddy bear', 'hair drier',
        'toothbrush', 'gun', 'weapon', 'fire', 'smoke', 'flame'
      ];
      
      final inputShape = _interpreter!.getInputTensor(0).shape;
      final outputShape = _interpreter!.getOutputTensor(0).shape;
      print('✅ YOLO model loaded successfully');
      print('📊 Input shape: $inputShape');
      print('📊 Output shape: $outputShape');
      
    } catch (e) {
      print('❌ Error loading YOLO model: $e');
      rethrow;
    }
  }

  Future<List<Map<String, dynamic>>> detect(Uint8List imageBytes, int width, int height) async {
    if (_interpreter == null) {
      print('❌ YOLO: Model not loaded');
      throw Exception('Model not loaded');
    }

    try {
      // Decode image
      img.Image? image = img.decodeImage(imageBytes);
      if (image == null) {
        print('❌ YOLO: Failed to decode image');
        return [];
      }

      // Resize to model input size
      img.Image resizedImage = img.copyResize(
        image,
        width: INPUT_SIZE,
        height: INPUT_SIZE,
      );

      // Prepare input tensor
      var input = _imageToByteListFloat32(resizedImage);

      // Get output shape
      var outputShape = _interpreter!.getOutputTensor(0).shape;
      print('🔍 YOLO: Output shape: $outputShape');
      
      List<Map<String, dynamic>> detections = [];
      
      // Handle YOLOv8 format [1, 84, 8400]
      if (outputShape.length >= 3 && outputShape[1] == 84) {
        print('📊 Detected YOLOv8 output format [${outputShape[1]}, ${outputShape[2]}]');
        
        // Create output with correct shape
        var output = List.filled(outputShape[1] * outputShape[2], 0.0);
        var outputReshaped = List.generate(
          outputShape[1],
          (i) => List.filled(outputShape[2], 0.0),
        );
        
        _interpreter!.run(input, output);
        
        for (int i = 0; i < outputShape[1]; i++) {
          for (int j = 0; j < outputShape[2]; j++) {
            outputReshaped[i][j] = output[i * outputShape[2] + j];
          }
        }
        
        detections = _processYoloV8Output(outputReshaped);
      }
      // Handle YOLOv5 format [1, 25200, 85]
      else if (outputShape.length >= 3 && outputShape[2] == 85) {
        print('📊 Detected YOLOv5 output format [${outputShape[1]}, ${outputShape[2]}]');
        
        var output = List.filled(outputShape[1] * outputShape[2], 0.0);
        var outputReshaped = List.generate(
          outputShape[1],
          (i) => List.filled(outputShape[2], 0.0),
        );
        
        _interpreter!.run(input, output);
        
        for (int i = 0; i < outputShape[1]; i++) {
          for (int j = 0; j < outputShape[2]; j++) {
            outputReshaped[i][j] = output[i * outputShape[2] + j];
          }
        }
        
        detections = _processYoloV5Output(outputReshaped);
      }
      else {
        print('⚠️ Unknown output format, trying fallback...');
        // Try generic approach
        var output = List.filled(outputShape.reduce((a, b) => a * b), 0.0);
        _interpreter!.run(input, output);
        // Reshape for processing
        if (outputShape.length == 3) {
          var reshaped = List.generate(
            outputShape[1],
            (i) => List.generate(
              outputShape[2],
              (j) => output[i * outputShape[2] + j],
            ),
          );
          if (outputShape[2] == 85) {
            detections = _processYoloV5Output(reshaped);
          } else {
            detections = _parseGenericOutput(reshaped);
          }
        }
      }
      
      // Apply NMS
      detections = _applyNMS(detections);
      
      if (detections.isNotEmpty) {
        print('🎯 YOLO: ${detections.length} detections found');
      }
      
      return detections;
      
    } catch (e) {
      print('❌ YOLO detection error: $e');
      return [];
    }
  }
  
  // Generic fallback parser
  List<Map<String, dynamic>> _parseGenericOutput(List<List<double>> output) {
    List<Map<String, dynamic>> detections = [];
    
    for (var detection in output) {
      if (detection.length < 5) continue;
      double confidence = detection[4];
      if (confidence < CONFIDENCE_THRESHOLD) continue;
      if (detection.length > 5) {
        List<double> classScores = detection.sublist(5);
        double maxScore = classScores.reduce((a, b) => a > b ? a : b);
        int classId = classScores.indexOf(maxScore);
        if (maxScore > CONFIDENCE_THRESHOLD && classId < _labels!.length) {
          detections.add({
            'bbox': [detection[0], detection[1], detection[2], detection[3]],
            'confidence': maxScore,
            'class': classId,
            'label': _labels![classId],
          });
        }
      }
    }
    
    return detections;
  }
  
  List<Map<String, dynamic>> _processYoloV8Output(List<List<double>> output) {
    List<Map<String, dynamic>> detections = [];
    
    if (output.isEmpty || output[0].isEmpty) return detections;
    
    int numDetections = output[0].length;
    
    for (int i = 0; i < numDetections; i++) {
      double maxConfidence = 0.0;
      int maxClassId = -1;
      
      for (int j = 4; j < output.length; j++) {
        double confidence = output[j][i];
        if (confidence > maxConfidence) {
          maxConfidence = confidence;
          maxClassId = j - 4;
        }
      }
      
      if (maxConfidence > CONFIDENCE_THRESHOLD && maxClassId >= 0 && maxClassId < _labels!.length) {
        detections.add({
          'bbox': [output[0][i], output[1][i], output[2][i], output[3][i]],
          'confidence': maxConfidence,
          'class': maxClassId,
          'label': _labels![maxClassId],
        });
      }
    }
    
    return detections;
  }
  
  List<Map<String, dynamic>> _processYoloV5Output(List<List<double>> output) {
    List<Map<String, dynamic>> detections = [];
    
    for (var detection in output) {
      if (detection.length < 5) continue;
      
      double objectness = detection[4];
      if (objectness < CONFIDENCE_THRESHOLD) continue;
      
      if (detection.length > 5) {
        List<double> classScores = detection.sublist(5);
        double maxConfidence = classScores.reduce((a, b) => a > b ? a : b);
        int classId = classScores.indexOf(maxConfidence);
        double confidence = objectness * maxConfidence;
        
        if (confidence > CONFIDENCE_THRESHOLD && classId < _labels!.length) {
          detections.add({
            'bbox': [detection[0], detection[1], detection[2], detection[3]],
            'confidence': confidence,
            'class': classId,
            'label': _labels![classId],
          });
        }
      }
    }
    
    return detections;
  }

  List<List<List<List<double>>>> _imageToByteListFloat32(img.Image image) {
    var convertedBytes = List.generate(
      1,
      (i) => List.generate(
        INPUT_SIZE,
        (j) => List.generate(
          INPUT_SIZE,
          (k) => List.filled(3, 0.0),
        ),
      ),
    );

    for (var i = 0; i < INPUT_SIZE; i++) {
      for (var j = 0; j < INPUT_SIZE; j++) {
        var pixel = image.getPixel(j, i);
        convertedBytes[0][i][j][0] = pixel.r / 255.0;
        convertedBytes[0][i][j][1] = pixel.g / 255.0;
        convertedBytes[0][i][j][2] = pixel.b / 255.0;
      }
    }

    return convertedBytes;
  }

  List<Map<String, dynamic>> _applyNMS(List<Map<String, dynamic>> detections) {
    if (detections.isEmpty) return [];

    detections.sort((a, b) => b['confidence'].compareTo(a['confidence']));

    List<Map<String, dynamic>> selected = [];

    while (detections.isNotEmpty) {
      var best = detections.removeAt(0);
      selected.add(best);

      detections.removeWhere((detection) {
        double iou = _calculateIOU(best['bbox'], detection['bbox']);
        return iou > IOU_THRESHOLD;
      });
    }

    return selected;
  }

  double _calculateIOU(List<double> box1, List<double> box2) {
    double x1 = box1[0].clamp(0.0, INPUT_SIZE.toDouble());
    double y1 = box1[1].clamp(0.0, INPUT_SIZE.toDouble());
    double x2 = (box1[0] + box1[2]).clamp(0.0, INPUT_SIZE.toDouble());
    double y2 = (box1[1] + box1[3]).clamp(0.0, INPUT_SIZE.toDouble());

    double x3 = box2[0].clamp(0.0, INPUT_SIZE.toDouble());
    double y3 = box2[1].clamp(0.0, INPUT_SIZE.toDouble());
    double x4 = (box2[0] + box2[2]).clamp(0.0, INPUT_SIZE.toDouble());
    double y4 = (box2[1] + box2[3]).clamp(0.0, INPUT_SIZE.toDouble());

    double intersectionX1 = x1 > x3 ? x1 : x3;
    double intersectionY1 = y1 > y3 ? y1 : y3;
    double intersectionX2 = x2 < x4 ? x2 : x4;
    double intersectionY2 = y2 < y4 ? y2 : y4;

    double intersectionArea = (intersectionX2 - intersectionX1).clamp(0.0, double.infinity) *
        (intersectionY2 - intersectionY1).clamp(0.0, double.infinity);

    double box1Area = (x2 - x1) * (y2 - y1);
    double box2Area = (x4 - x3) * (y4 - y3);

    double unionArea = box1Area + box2Area - intersectionArea;

    return intersectionArea / unionArea;
  }

  void dispose() {
    _interpreter?.close();
  }
}