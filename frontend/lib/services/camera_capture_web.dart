import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';
import 'dart:typed_data';
import 'dart:ui_web' as ui_web;

import 'package:flutter/material.dart';
import 'package:web/web.dart' as web;

import 'camera_capture_types.dart';

int _cameraViewCounter = 0;

const String _cameraUnavailableMessage =
    'Camera is unavailable or access was denied. Try Choose Image instead.';

/// Opens a live webcam preview and returns the captured PNG.
///
/// The browser's camera API, not a file input, backs Capture Photo on web.
Future<CapturedPhoto?> captureCameraPhoto(BuildContext context) async {
  if (!web.window.isSecureContext) {
    throw const CameraUnavailableException(
      'Camera access requires HTTPS or localhost. Try Choose Image instead.',
    );
  }

  late final web.MediaStream stream;
  try {
    stream = await web.window.navigator.mediaDevices
        .getUserMedia(
          web.MediaStreamConstraints(video: true.toJS, audio: false.toJS),
        )
        .toDart;
  } on CameraUnavailableException {
    rethrow;
  } catch (_) {
    throw const CameraUnavailableException(_cameraUnavailableMessage);
  }

  final video = web.HTMLVideoElement()
    ..autoplay = true
    ..muted = true
    ..playsInline = true;
  video.style
    ..width = '100%'
    ..height = '100%'
    ..objectFit = 'contain'
    ..backgroundColor = '#17120f';

  final viewType = 'CacaoGradeAI__CameraPreview__${_cameraViewCounter++}';
  ui_web.platformViewRegistry.registerViewFactory(
    viewType,
    (int viewId, {Object? params}) => video,
  );

  try {
    if (!context.mounted) return null;

    final result = await showDialog<Uint8List>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _CameraPreviewDialog(
        stream: stream,
        video: video,
        viewType: viewType,
      ),
    );

    if (result == null) return null;
    return CapturedPhoto(bytes: result, fileName: 'camera-photo.png');
  } finally {
    _stopStream(stream);
    video.srcObject = null;
  }
}

void _stopStream(web.MediaStream stream) {
  for (final track in stream.getTracks().toDart) {
    track.stop();
  }
}

class _CameraPreviewDialog extends StatefulWidget {
  const _CameraPreviewDialog({
    required this.stream,
    required this.video,
    required this.viewType,
  });

  final web.MediaStream stream;
  final web.HTMLVideoElement video;
  final String viewType;

  @override
  State<_CameraPreviewDialog> createState() => _CameraPreviewDialogState();
}

class _CameraPreviewDialogState extends State<_CameraPreviewDialog> {
  String? _error;
  bool _capturing = false;

  @override
  void initState() {
    super.initState();
    widget.video.srcObject = widget.stream;
    unawaited(widget.video.play().toDart);
  }

  @override
  void dispose() {
    _stopStream(widget.stream);
    widget.video.srcObject = null;
    super.dispose();
  }

  Future<void> _capture() async {
    if (_capturing) return;

    setState(() {
      _capturing = true;
      _error = null;
    });

    try {
      final width = widget.video.videoWidth;
      final height = widget.video.videoHeight;
      if (width <= 0 || height <= 0) {
        throw const CameraUnavailableException(
          'The camera preview is not ready yet. Please try again.',
        );
      }

      final canvas = web.HTMLCanvasElement()
        ..width = width
        ..height = height;
      final canvasContext =
          canvas.getContext('2d') as web.CanvasRenderingContext2D?;
      if (canvasContext == null) {
        throw const CameraUnavailableException(
          'This browser could not capture a photo. Try Choose Image instead.',
        );
      }

      canvasContext.drawImage(widget.video, 0, 0, width, height);
      final dataUrl = canvas.toDataURL('image/png');
      final bytes = base64Decode(dataUrl.split(',').last);

      if (!mounted) return;
      Navigator.of(context).pop<Uint8List>(bytes);
    } on CameraUnavailableException catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error.message;
        _capturing = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _error = 'Could not capture the photo. Please try again.';
        _capturing = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(
                    Icons.photo_camera_outlined,
                    color: theme.colorScheme.primary,
                  ),
                  const SizedBox(width: 10),
                  Text(
                    'Take Photo',
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                'Position the camera, then capture the cut-test photo.',
                style: theme.textTheme.bodySmall,
              ),
              const SizedBox(height: 16),
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: AspectRatio(
                  aspectRatio: 4 / 3,
                  child: HtmlElementView(viewType: widget.viewType),
                ),
              ),
              if (_error != null) ...[
                const SizedBox(height: 12),
                Text(
                  _error!,
                  style: TextStyle(
                    color: theme.colorScheme.error,
                    fontSize: 12,
                  ),
                ),
              ],
              const SizedBox(height: 20),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('Cancel'),
                  ),
                  const SizedBox(width: 8),
                  FilledButton.icon(
                    onPressed: _capturing ? null : _capture,
                    icon: const Icon(Icons.camera_alt_outlined, size: 18),
                    label: Text(_capturing ? 'Capturing…' : 'Capture'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
