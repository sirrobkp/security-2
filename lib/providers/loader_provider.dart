import 'package:flutter/material.dart';

class LoaderProvider extends ChangeNotifier {
  double _progress = 0.0;
  int _messageIndex = 0;
  bool _isComplete = false;
  
  final List<String> _messages = [
    "Loading SecureVision…",
    "Connecting to Database…",
    "Verifying your account…",
    "Loading subscription…",
  ];

  double get progress => _progress;
  int get messageIndex => _messageIndex;
  String get currentMessage => _messages[_messageIndex];
  bool get isComplete => _isComplete;

  void updateProgress(double progress) {
    _progress = progress.clamp(0.0, 1.0);
    notifyListeners();
  }

  void updateMessageIndex(int index) {
    _messageIndex = index.clamp(0, _messages.length - 1);
    notifyListeners();
  }

  void setComplete() {
    _isComplete = true;
    _progress = 1.0;
    notifyListeners();
  }

  void reset() {
    _progress = 0.0;
    _messageIndex = 0;
    _isComplete = false;
    notifyListeners();
  }
}