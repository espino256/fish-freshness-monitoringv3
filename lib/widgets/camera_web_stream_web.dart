import 'dart:js_interop';
import 'dart:ui_web' as ui_web;

import 'package:flutter/widgets.dart';
import 'package:web/web.dart' as web;

/// Lets the browser decode multipart/x-mixed-replace as a native image stream.
class CameraWebStreamPreview extends StatefulWidget {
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
  State<CameraWebStreamPreview> createState() => _CameraWebStreamPreviewState();
}

class _CameraWebStreamPreviewState extends State<CameraWebStreamPreview> {
  static int _nextView = 0;

  late final String _viewType;
  web.HTMLImageElement? _image;
  late final JSFunction _loadListener = ((web.Event _) {
    if (mounted) widget.onFirstFrame();
  }).toJS;
  late final JSFunction _errorListener = ((web.Event _) {
    if (mounted) {
      widget.onError(
        StateError('Browser could not render the MJPEG image stream.'),
      );
    }
  }).toJS;

  @override
  void initState() {
    super.initState();
    _viewType = 'aquasense-camera-mjpeg-${_nextView++}';
    ui_web.platformViewRegistry.registerViewFactory(_viewType, (int _) {
      final image = web.HTMLImageElement()
        ..alt = 'Live ESP32-CAM MJPEG preview'
        ..style.width = '100%'
        ..style.height = '100%'
        ..style.objectFit = 'contain'
        ..style.backgroundColor = '#0A202C';
      image.addEventListener('load', _loadListener);
      image.addEventListener('error', _errorListener);
      _image = image;
      image.src = widget.url;
      return image;
    });
  }

  @override
  void didUpdateWidget(covariant CameraWebStreamPreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.url != widget.url && _image != null) {
      _image!.src = widget.url;
    }
  }

  @override
  void dispose() {
    final image = _image;
    if (image != null) {
      image.removeEventListener('load', _loadListener);
      image.removeEventListener('error', _errorListener);
      image.removeAttribute('src');
      image.remove();
      _image = null;
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => HtmlElementView(viewType: _viewType);
}
