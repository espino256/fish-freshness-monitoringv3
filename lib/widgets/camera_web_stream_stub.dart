import 'package:flutter/widgets.dart';

/// Native platforms use CameraService's incremental JPEG frame stream instead.
class CameraWebStreamPreview extends StatelessWidget {
  const CameraWebStreamPreview({
    required this.url,
    required this.onFirstFrame,
    required this.onError,
    super.key,
  });

  final String url;
  final VoidCallback onFirstFrame;
  final ValueChanged<Object> onError;

  @override
  Widget build(BuildContext context) => const SizedBox.expand();
}
