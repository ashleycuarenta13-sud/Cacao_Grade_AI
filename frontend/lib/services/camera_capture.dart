import 'package:flutter/widgets.dart';

import 'camera_capture_stub.dart'
    if (dart.library.js_interop) 'camera_capture_web.dart'
    as platform;

import 'camera_capture_types.dart';

export 'camera_capture_types.dart';

/// Seam used by widget tests to provide a fake camera.
CameraCapture cameraCapture = platform.captureCameraPhoto;

/// Restores the real platform camera implementation.
void resetCameraCapture() => cameraCapture = platform.captureCameraPhoto;

/// Opens the available camera and returns the captured photo.
Future<CapturedPhoto?> captureCameraPhoto(BuildContext context) =>
    cameraCapture(context);
