import 'package:flutter/material.dart';

class MotionOverlay extends StatelessWidget {
  final bool isMotionDetected;
  final double motionIntensity;

  const MotionOverlay({
    super.key,
    required this.isMotionDetected,
    this.motionIntensity = 0.0,
  });

  @override
  Widget build(BuildContext context) {
    if (!isMotionDetected) return const SizedBox.shrink();

    return AnimatedOpacity(
      duration: const Duration(milliseconds: 300),
      opacity: motionIntensity,
      child: Container(
        decoration: BoxDecoration(
          border: Border.all(
            color: Colors.orange.withOpacity(0.8),
            width: 3,
          ),
          color: Colors.orange.withOpacity(0.1),
        ),
        child: Center(
          child: Container(
            padding: const EdgeInsets.symmetric(
              horizontal: 16,
              vertical: 8,
            ),
            decoration: BoxDecoration(
              color: Colors.orange,
              borderRadius: BorderRadius.circular(20),
            ),
            child: const Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.warning,
                  color: Colors.white,
                  size: 16,
                ),
                SizedBox(width: 8),
                Text(
                  'MOTION DETECTED',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}