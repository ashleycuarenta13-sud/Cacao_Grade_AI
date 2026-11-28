import 'package:flutter/widgets.dart';
import 'package:google_sign_in_web/web_only.dart';

/// Displays Google's official Google Identity Services sign-in button.
Widget buildGoogleSignInButton() {
  return SizedBox(
    width: 325,
    height: 48,
    child: renderButton(
      configuration: GSIButtonConfiguration(
        type: GSIButtonType.standard,
        theme: GSIButtonTheme.outline,
        size: GSIButtonSize.large,
        text: GSIButtonText.continueWith,
        shape: GSIButtonShape.rectangular,
        logoAlignment: GSIButtonLogoAlignment.left,
        minimumWidth: 325,
      ),
    ),
  );
}