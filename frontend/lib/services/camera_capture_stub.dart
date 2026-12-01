import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:image_picker/image_picker.dart';

import 'camera_capture_types.dart';

/// Native camera entry point.
///
/// Android and iOS have a real device camera through `image_picker`. Desktop
/// targets do not provide a camera implementation here, so they fail clearly
/// rather than falling through to `ImageSource.gallery`'s file picker.
Future<CapturedPhoto?> captureCameraPhoto(BuildContext context) async {
  if (!Platform.isAndroid && !Platform.isIOS) {
    throw const CameraUnavailableException(
      'Camera capture is not available in this desktop app. '
      'Try Choose Image instead.',
    );
  }

  final XFile? file = await ImagePicker().pickImage(source: ImageSource.camera);
  if (file == null) return null;

  return CapturedPhoto(bytes: await file.readAsBytes(), fileName: file.name);
}
