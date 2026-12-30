# TensorFlow Lite (tflite_flutter): keep its classes and ignore the optional GPU ones,
# otherwise the release build can stop with "Missing class" errors.
-keep class org.tensorflow.** { *; }
-dontwarn org.tensorflow.lite.gpu.**
