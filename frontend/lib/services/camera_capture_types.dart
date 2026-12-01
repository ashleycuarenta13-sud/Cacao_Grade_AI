import 'dart:typed_data';

import 'package:flutter/widgets.dart';

/// A photo produced by a platform camera implementation.
class CapturedPhoto {
  const CapturedPhoto({required this.bytes, required this.fileName});

  final Uint8List bytes;
  final String fileName;
}

/// Raised when a camera cannot be reached or is not supported.
class CameraUnavailableException implements Exception {
  const CameraUnavailableException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Signature of the platform camera entry point.
typedef CameraCapture = Future<CapturedPhoto?> Function(BuildContext context);
