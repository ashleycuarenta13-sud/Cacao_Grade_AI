import 'dart:async';

import 'dart:math' as math;

import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';

import 'package:flutter/material.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:google_fonts/google_fonts.dart';

import 'package:google_sign_in/google_sign_in.dart';

import 'package:cacao/models/models.dart';

import 'package:cacao/providers/state.dart';

import 'package:cacao/routes/app_routes.dart';

import 'package:cacao/routes/portal.dart';

import 'package:cacao/services/api_service.dart';

import 'package:cacao/widgets/modal_frame.dart';

import 'google_sign_in_button_stub.dart'
    if (dart.library.js_interop) 'google_sign_in_button_web.dart'
    as google_sign_in_button;

/// In-dialog steps for password recovery. The normal login/register form is
/// [_ResetStage.none], so no extra navigation route is needed.
enum _ResetStage { none, request, complete }

const _soft = Color(0xFFE9DCD3);

const _dim = Color(0xFFCAB8AE);

const _violet = Color(0xFFC9A8F0);

const _fieldFill = Color(0x24FFFFFF);

const _fieldLine = Color(0x55FFFFFF);

const _ok = Color(0xFF9BD18F);

const _err = Color(0xFFFFA39A);

// The Web OAuth client ID is also used as the server client ID on Android.

const _googleWebClientId =
    '103134816960-iba43l5p74gk47ldicjjfujcjsjgfpr6.apps.googleusercontent.com';

// Deliberately identical for every successful reset request so the UI never
// reveals whether the address belongs to an account.
const _resetRequestConfirmation =
    'If an account exists for that email, a reset link has been sent.';

const _rateLimitMessage = 'Too many requests. Please try again later.';

/// Login / Register dialog. Opens the role-based portal after sign-in.

class AuthDialog extends ConsumerStatefulWidget {
  const AuthDialog({super.key});

  @override
  ConsumerState<AuthDialog> createState() => _AuthDialogState();
}

class _AuthDialogState extends ConsumerState<AuthDialog> {
  static Future<void>? _googleInitialization;

  StreamSubscription<GoogleSignInAuthenticationEvent>? _googleSubscription;

  bool _googleReady = false;

  bool _login = true;

  bool _hidePw = true;

  bool _busy = false;

  bool _consent = false;

  bool _rememberMe = false;

  _ResetStage _resetStage = _ResetStage.none;

  String _error = '';

  String _info = '';

  final _lEmail = TextEditingController();

  final _lPass = TextEditingController();

  final _rName = TextEditingController();

  final _rContact = TextEditingController();

  final _rAddress = TextEditingController();

  final _rFarmName = TextEditingController();

  final _rFarmLocation = TextEditingController();

  final _rYearsExperience = TextEditingController();

  final _rEmail = TextEditingController();

  final _rPass = TextEditingController();

  final _rConfirm = TextEditingController();

  final _fEmail = TextEditingController();

  final _rtToken = TextEditingController();

  final _rtPassword = TextEditingController();

  final _rtConfirm = TextEditingController();

  @override
  void initState() {
    super.initState();

    _initializeGoogleSignIn();

    // Web reset links can land here as /?token=... . Pre-fill the token field
    // and open the completion step directly when one is present.
    final linkToken = Uri.base.queryParameters['token']?.trim() ?? '';
    if (linkToken.isNotEmpty) {
      _rtToken.text = linkToken;
      _resetStage = _ResetStage.complete;
    }
  }

  Future<void> _initializeGoogleSignIn() async {
    try {
      final initialization = _googleInitialization ??= GoogleSignIn.instance
          .initialize(
            clientId: kIsWeb ? _googleWebClientId : null,

            serverClientId: kIsWeb ? null : _googleWebClientId,
          );

      await initialization;

      if (!mounted) return;

      // Flutter Web completes sign-in through the Google-rendered button

      // and reports the selected account through authenticationEvents.

      if (kIsWeb) {
        _googleSubscription = GoogleSignIn.instance.authenticationEvents.listen(
          (event) {
            if (event is GoogleSignInAuthenticationEventSignIn) {
              unawaited(_handleGoogleAccount(event.user));
            }
          },

          onError: (Object error) {
            if (mounted) {
              setState(() {
                _error =
                    'Google sign-in could not be completed. Please try again.';
              });
            }
          },
        );
      }

      setState(() => _googleReady = true);
    } catch (_) {
      if (mounted) {
        setState(() {
          _googleReady = false;

          _error = 'Google sign-in could not be initialized. Check the OAuth configuration.';
        });
      }
    }
  }

  @override
  void dispose() {
    for (final controller in [
      _lEmail,

      _lPass,

      _rName,

      _rContact,

      _rAddress,

      _rFarmName,

      _rFarmLocation,

      _rYearsExperience,

      _rEmail,

      _rPass,

      _rConfirm,

      _fEmail,

      _rtToken,

      _rtPassword,

      _rtConfirm,
    ]) {
      controller.dispose();
    }

    final subscription = _googleSubscription;

    if (subscription != null) {
      unawaited(subscription.cancel());
    }

    super.dispose();
  }

  void _openPortal(NavigatorState nav, AppUser user) {
    nav.pop();

    nav.push(AppRoutes.page(buildPortal(user)));
  }

  Future<void> _loadAdminUsers() async {
    try {
      await refreshUsers(ref);
    } catch (_) {
      // The admin list can refresh the next time the portal is opened.
    }
  }

  Future<void> _doLogin() async {
    final email = _lEmail.text.trim();

    if (email.isEmpty || _lPass.text.isEmpty) {
      setState(() => _error = 'Enter your email and password.');

      return;
    }

    setState(() {
      _busy = true;

      _error = '';

      _info = '';
    });

    try {
      final user = await CacaoApi.login(email: email, password: _lPass.text);

      if (!mounted) return;

      ref.read(authProvider.notifier).signIn(user);

      if (user.role == 'Admin') {
        _loadAdminUsers();
      }

      _openPortal(Navigator.of(context), user);
    } on ApiException catch (error) {
      if (mounted) {
        setState(() => _error = error.message);
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _doGoogleSignIn() async {
    if (_busy) return;

    if (!_googleReady) {
      setState(() {
        _error = 'Google sign-in is not ready yet. Please try again.';
      });

      return;
    }

    setState(() {
      _busy = true;

      _error = '';

      _info = '';
    });

    try {
      // This interactive method is used on supported native platforms.

      // On Web, Google requires its own rendered sign-in button instead.

      final account = await GoogleSignIn.instance.authenticate();

      await _completeGoogleLogin(account);
    } catch (_) {
      if (mounted) {
        setState(() {
          _error = 'Google sign-in was cancelled or could not be completed.';
        });
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _handleGoogleAccount(GoogleSignInAccount account) async {
    if (!mounted || _busy) return;

    setState(() {
      _busy = true;

      _error = '';

      _info = '';
    });

    try {
      await _completeGoogleLogin(account);
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _completeGoogleLogin(GoogleSignInAccount account) async {
    final idToken = account.authentication.idToken;

    if (idToken == null || idToken.isEmpty) {
      if (mounted) {
        setState(() {
          _error = 'Google did not return an ID token. Please try again.';
        });
      }

      return;
    }

    try {
      final user = await CacaoApi.loginWithGoogle(idToken: idToken);

      if (!mounted) return;

      ref.read(authProvider.notifier).signIn(user);

      if (user.role == 'Admin') {
        _loadAdminUsers();
      }

      _openPortal(Navigator.of(context), user);
    } on ApiException catch (error) {
      if (mounted) {
        setState(() => _error = error.message);
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _error = 'Google sign-in failed. Please try again.';
        });
      }
    }
  }

  Future<void> _doRegister() async {
    final name = _rName.text.trim();
    final email = _rEmail.text.trim();
    final contact = _rContact.text.trim();
    final address = _rAddress.text.trim();
    final farmName = _rFarmName.text.trim();
    final farmLocation = _rFarmLocation.text.trim();
    final yearsText = _rYearsExperience.text.trim();
    final yearsExperience = yearsText.isEmpty ? null : int.tryParse(yearsText);

    if (name.isEmpty || !email.contains('@')) {
      setState(() => _error = 'Enter your full name and a valid email.');
      return;
    }

    if (contact.isEmpty || address.isEmpty || farmLocation.isEmpty) {
      setState(
        () => _error =
            'Please complete your contact number, address, and farm location.',
      );
      return;
    }

    if (yearsText.isNotEmpty &&
        (yearsExperience == null ||
            yearsExperience < 0 ||
            yearsExperience > 100)) {
      setState(
        () => _error =
            'Enter a valid number of farming experience years (0–100).',
      );
      return;
    }

    if (_rPass.text.length < 8) {
      setState(() => _error = 'Password must be at least 8 characters.');
      return;
    }

    if (_rPass.text != _rConfirm.text) {
      setState(() => _error = 'Passwords do not match.');
      return;
    }

    if (!_consent) {
      setState(() => _error = 'Please accept the terms and privacy notice.');
      return;
    }

    setState(() {
      _busy = true;
      _error = '';
      _info = '';
    });

    try {
      await CacaoApi.register(
        fullName: name,
        email: email,
        password: _rPass.text,
        contact: contact,
        address: address,
        farmName: farmName,
        farmLocation: farmLocation,
        yearsExperience: yearsExperience,
      );

      if (!mounted) return;

      setState(() {
        _login = true;
        _lEmail.text = email;
        _lPass.clear();
        _rName.clear();
        _rContact.clear();
        _rAddress.clear();
        _rFarmName.clear();
        _rFarmLocation.clear();
        _rYearsExperience.clear();
        _rEmail.clear();
        _rPass.clear();
        _rConfirm.clear();
        _consent = false;
        _info = 'Account created! Please log in.';
      });
    } on ApiException catch (error) {
      if (mounted) {
        setState(() => _error = error.message);
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  void _backToLogin() {
    setState(() {
      _resetStage = _ResetStage.none;
      _login = true;
      _error = '';
      _info = '';
    });
  }

  String _resetErrorText(Object error) {
    if (error is ApiException && error.statusCode == 429) {
      return _rateLimitMessage;
    }
    if (error is ApiException && error.message.isNotEmpty) {
      return error.message;
    }
    return 'Something went wrong. Please try again.';
  }

  Future<void> _doRequestPasswordReset() async {
    if (_busy) return;

    final email = _fEmail.text.trim();
    if (!email.contains('@')) {
      setState(() => _error = 'Enter a valid email address.');
      return;
    }

    setState(() {
      _busy = true;
      _error = '';
      _info = '';
    });

    try {
      await CacaoApi.requestPasswordReset(email: email);

      if (!mounted) return;

      // Always the same message, whatever the backend's generic response.
      setState(() => _info = _resetRequestConfirmation);
    } on Object catch (error) {
      if (mounted) {
        setState(() => _error = _resetErrorText(error));
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _doResetPassword() async {
    if (_busy) return;

    final token = _rtToken.text.trim();
    final password = _rtPassword.text;

    if (token.isEmpty) {
      setState(() => _error = 'Enter the reset token from your email.');
      return;
    }

    if (password.length < 8) {
      setState(() => _error = 'Password must be at least 8 characters.');
      return;
    }

    if (password != _rtConfirm.text) {
      setState(() => _error = 'Passwords do not match.');
      return;
    }

    setState(() {
      _busy = true;
      _error = '';
      _info = '';
    });

    try {
      await CacaoApi.resetPassword(
        token: token,
        newPassword: password,
        confirmPassword: _rtConfirm.text,
      );

      if (!mounted) return;

      setState(() {
        _resetStage = _ResetStage.none;
        _login = true;
        _rtToken.clear();
        _rtPassword.clear();
        _rtConfirm.clear();
        _lPass.clear();
        _error = '';
        _info = 'Password updated. Please log in with your new password.';
      });
    } on Object catch (error) {
      if (mounted) {
        setState(() => _error = _resetErrorText(error));
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  Widget _resetActionButton(String label, VoidCallback onPressed) {
    return SizedBox(
      width: double.infinity,
      height: 39,
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            colors: [Color(0xFF9D4CC0), Color(0xFF70308F)],
          ),
          borderRadius: BorderRadius.circular(30),
          boxShadow: const [
            BoxShadow(
              color: Color(0x4058327C),
              blurRadius: 16,
              offset: Offset(0, 5),
            ),
          ],
        ),
        child: FilledButton(
          onPressed: _busy ? null : onPressed,
          style: FilledButton.styleFrom(
            backgroundColor: Colors.transparent,
            disabledBackgroundColor: Colors.transparent,
            shadowColor: Colors.transparent,
            shape: const StadiumBorder(),
          ),
          child: _busy
              ? const SizedBox(
                  width: 17,
                  height: 17,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white,
                  ),
                )
              : Text(
                  label,
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                    fontSize: 12,
                  ),
                ),
        ),
      ),
    );
  }

  Widget _resetLink(String label, VoidCallback onPressed) {
    return TextButton(
      onPressed: _busy ? null : onPressed,
      style: TextButton.styleFrom(
        padding: EdgeInsets.zero,
        minimumSize: Size.zero,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
      child: Text(label, style: const TextStyle(color: _violet, fontSize: 10)),
    );
  }

  Widget _resetRequestView(bool desktop) {
    return Padding(
      padding: EdgeInsets.fromLTRB(
        desktop ? 25 : 22,
        22,
        desktop ? 25 : 22,
        18,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            'Reset password',
            style: GoogleFonts.playfairDisplay(
              fontSize: 25,
              fontWeight: FontWeight.w700,
              color: Colors.white,
            ),
          ),
          const SizedBox(height: 4),
          const Text(
            "Enter your email and we'll send reset instructions if an account exists.",
            style: TextStyle(color: _soft, fontSize: 10.5, height: 1.4),
          ),
          const SizedBox(height: 16),
          _buildTextField(
            label: 'Email Address',
            hint: 'you@example.com',
            icon: Icons.mail_outline,
            controller: _fEmail,
            keyboardType: TextInputType.emailAddress,
          ),
          if (_info.isNotEmpty) ...[
            const SizedBox(height: 7),
            Text(_info, style: const TextStyle(color: _ok, fontSize: 10)),
          ],
          if (_error.isNotEmpty) ...[
            const SizedBox(height: 7),
            Text(_error, style: const TextStyle(color: _err, fontSize: 10)),
          ],
          const SizedBox(height: 11),
          _resetActionButton(
            'Send Reset Instructions',
            _doRequestPasswordReset,
          ),
          const SizedBox(height: 9),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              _resetLink('Already have a reset token?', () {
                setState(() {
                  _error = '';
                  _info = '';
                  _resetStage = _ResetStage.complete;
                });
              }),
              _resetLink('Back to login', _backToLogin),
            ],
          ),
        ],
      ),
    );
  }

  Widget _resetCompleteView(bool desktop, Widget eye) {
    return Padding(
      padding: EdgeInsets.fromLTRB(
        desktop ? 25 : 22,
        22,
        desktop ? 25 : 22,
        18,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            'Choose a new password',
            style: GoogleFonts.playfairDisplay(
              fontSize: 25,
              fontWeight: FontWeight.w700,
              color: Colors.white,
            ),
          ),
          const SizedBox(height: 4),
          const Text(
            'Paste the token from your reset email and choose a new password.',
            style: TextStyle(color: _soft, fontSize: 10.5, height: 1.4),
          ),
          const SizedBox(height: 16),
          _buildTextField(
            label: 'Reset Token',
            hint: 'Paste the token from your email',
            icon: Icons.key_outlined,
            controller: _rtToken,
          ),
          const SizedBox(height: 11),
          _buildTextField(
            label: 'New Password',
            hint: 'At least 8 characters',
            icon: Icons.lock_outline,
            controller: _rtPassword,
            obscure: _hidePw,
            suffix: eye,
          ),
          const SizedBox(height: 11),
          _buildTextField(
            label: 'Confirm New Password',
            hint: 'Repeat new password',
            icon: Icons.lock_outline,
            controller: _rtConfirm,
            obscure: _hidePw,
          ),
          if (_info.isNotEmpty) ...[
            const SizedBox(height: 7),
            Text(_info, style: const TextStyle(color: _ok, fontSize: 10)),
          ],
          if (_error.isNotEmpty) ...[
            const SizedBox(height: 7),
            Text(_error, style: const TextStyle(color: _err, fontSize: 10)),
          ],
          const SizedBox(height: 11),
          _resetActionButton('Update Password', _doResetPassword),
          const SizedBox(height: 9),
          _resetLink('Back to login', _backToLogin),
        ],
      ),
    );
  }

  InputDecoration _dec(String hint, IconData icon, {Widget? suffix}) {
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(11),

      borderSide: const BorderSide(color: _fieldLine),
    );

    return InputDecoration(
      hintText: hint,

      hintStyle: const TextStyle(color: _dim, fontSize: 12),

      prefixIcon: Icon(icon, size: 18, color: _violet),

      suffixIcon: suffix,

      filled: true,

      fillColor: _fieldFill,

      contentPadding: const EdgeInsets.symmetric(horizontal: 13, vertical: 12),

      border: border,

      enabledBorder: border,

      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(11),

        borderSide: const BorderSide(color: _violet, width: 1.3),
      ),

      isDense: true,
    );
  }

  Widget _fieldLabel(String text) {
    return Padding(
      padding: const EdgeInsets.only(left: 2, bottom: 5),

      child: Text(
        text,

        style: const TextStyle(
          color: _soft,

          fontSize: 10,

          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }

  Widget _sectionHeading(String text) {
    return Padding(
      padding: const EdgeInsets.only(top: 5, bottom: 2),
      child: Text(
        text.toUpperCase(),
        style: const TextStyle(
          color: Color(0xFFE6AD67),
          fontSize: 9,
          fontWeight: FontWeight.w800,
          letterSpacing: 1.1,
        ),
      ),
    );
  }

  Widget _buildTextField({
    required String label,

    required String hint,

    required IconData icon,

    required TextEditingController controller,

    TextInputType keyboardType = TextInputType.text,

    bool obscure = false,

    Widget? suffix,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,

      children: [
        _fieldLabel(label),

        TextField(
          controller: controller,

          keyboardType: keyboardType,

          obscureText: obscure,

          style: const TextStyle(color: Colors.white, fontSize: 12),

          cursorColor: _violet,

          decoration: _dec(hint, icon, suffix: suffix),
        ),
      ],
    );
  }

  Widget _googleButton() {
    if (kIsWeb) {
      return Expanded(
        child: SizedBox(
          height: 40,

          child: IgnorePointer(
            ignoring: !_googleReady || _busy,

            child: _googleReady
                ? google_sign_in_button.buildGoogleSignInButton()
                : const Center(
                    child: SizedBox(
                      width: 17,

                      height: 17,

                      child: CircularProgressIndicator(
                        strokeWidth: 2,

                        color: Colors.white,
                      ),
                    ),
                  ),
          ),
        ),
      );
    }

    return Expanded(
      child: OutlinedButton.icon(
        onPressed: (_busy || !_googleReady) ? null : _doGoogleSignIn,

        icon: const Icon(Icons.g_mobiledata, size: 19),

        label: const Text('Google', style: TextStyle(fontSize: 11)),

        style: OutlinedButton.styleFrom(
          foregroundColor: Colors.white,

          side: const BorderSide(color: _fieldLine),

          backgroundColor: const Color(0x22FFFFFF),

          padding: const EdgeInsets.symmetric(vertical: 11),

          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
        ),
      ),
    );
  }

  Widget _tab(String label, bool loginTab) {
    final selected = _login == loginTab;

    return InkWell(
      borderRadius: BorderRadius.circular(20),

      onTap: () {
        setState(() {
          _login = loginTab;

          _error = '';

          _info = '';
        });
      },

      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),

        padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 7),

        decoration: BoxDecoration(
          color: selected ? const Color(0x665F3A63) : Colors.transparent,

          borderRadius: BorderRadius.circular(20),

          border: Border.all(
            color: selected ? const Color(0x99C9A8F0) : _fieldLine,
          ),
        ),

        child: Text(
          label,

          style: TextStyle(
            color: selected ? Colors.white : _dim,

            fontSize: 11,

            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }

  Widget _glassPanel(Widget child) {
    return ClipRect(
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(sigmaX: 13, sigmaY: 13),

        child: Container(
          decoration: BoxDecoration(
            color: const Color(0xB34A2B25),

            border: Border.all(color: const Color(0x66FFFFFF), width: 0.8),
          ),

          child: child,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);

    final desktop = media.size.width >= 760;

    final eye = IconButton(
      visualDensity: VisualDensity.compact,

      icon: Icon(
        _hidePw ? Icons.visibility_outlined : Icons.visibility_off_outlined,

        size: 18,

        color: _violet,
      ),

      onPressed: () {
        setState(() => _hidePw = !_hidePw);
      },
    );

    final formContent = Padding(
      padding: EdgeInsets.fromLTRB(
        desktop ? 25 : 22,

        22,

        desktop ? 25 : 22,

        18,
      ),

      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,

        mainAxisSize: MainAxisSize.min,

        children: [
          Row(
            children: [
              _tab('Login', true),

              const SizedBox(width: 5),

              _tab('Register', false),
            ],
          ),

          const SizedBox(height: 17),

          Text(
            _login ? 'Welcome back.' : 'Create account.',

            style: GoogleFonts.playfairDisplay(
              fontSize: 25,

              fontWeight: FontWeight.w700,

              color: Colors.white,
            ),
          ),

          const SizedBox(height: 4),

          Text(
            _login
                ? 'Sign in to analyze cacao and manage your batch records.'
                : 'Create your CacaoGrade AI account to save analysis records.',

            style: const TextStyle(color: _soft, fontSize: 10.5, height: 1.4),
          ),

          const SizedBox(height: 16),

          if (_login) ...[
            _buildTextField(
              label: 'Email address',

              hint: 'you@example.com',

              icon: Icons.mail_outline,

              controller: _lEmail,

              keyboardType: TextInputType.emailAddress,
            ),

            const SizedBox(height: 11),

            _buildTextField(
              label: 'Password',

              hint: 'Enter password',

              icon: Icons.lock_outline,

              controller: _lPass,

              obscure: _hidePw,

              suffix: eye,
            ),

            const SizedBox(height: 7),

            Row(
              children: [
                SizedBox(
                  height: 30,

                  child: Row(
                    children: [
                      SizedBox(
                        width: 19,

                        height: 19,

                        child: Checkbox(
                          value: _rememberMe,

                          onChanged: (value) {
                            setState(() {
                              _rememberMe = value ?? false;
                            });
                          },

                          activeColor: _violet,

                          checkColor: const Color(0xFF29130C),

                          side: const BorderSide(color: _dim),

                          materialTapTargetSize:
                              MaterialTapTargetSize.shrinkWrap,
                        ),
                      ),

                      const SizedBox(width: 7),

                      const Text(
                        'Remember me',

                        style: TextStyle(color: _soft, fontSize: 10),
                      ),
                    ],
                  ),
                ),

                const Spacer(),

                TextButton(
                  onPressed: () {
                    setState(() {
                      _resetStage = _ResetStage.request;
                      _fEmail.text = _lEmail.text.trim();
                      _error = '';
                      _info = '';
                    });
                  },

                  style: TextButton.styleFrom(
                    padding: EdgeInsets.zero,

                    minimumSize: Size.zero,

                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),

                  child: const Text(
                    'Forgot password?',

                    style: TextStyle(color: _violet, fontSize: 10),
                  ),
                ),
              ],
            ),
          ] else ...[
            _sectionHeading('Personal Information'),
            const SizedBox(height: 8),
            _buildTextField(
              label: 'Full name',
              hint: 'Enter your full name',
              icon: Icons.person_outline,
              controller: _rName,
            ),
            const SizedBox(height: 9),
            _buildTextField(
              label: 'Email address',
              hint: 'you@example.com',
              icon: Icons.mail_outline,
              controller: _rEmail,
              keyboardType: TextInputType.emailAddress,
            ),
            const SizedBox(height: 9),
            _buildTextField(
              label: 'Contact number',
              hint: 'Enter your mobile number',
              icon: Icons.phone_outlined,
              controller: _rContact,
              keyboardType: TextInputType.phone,
            ),
            const SizedBox(height: 9),
            _buildTextField(
              label: 'Home address',
              hint: 'House / street, barangay, municipality',
              icon: Icons.home_outlined,
              controller: _rAddress,
            ),
            const SizedBox(height: 13),
            _sectionHeading('Farm Information'),
            const SizedBox(height: 8),
            _buildTextField(
              label: 'Farm name (optional)',
              hint: 'Enter your farm name',
              icon: Icons.agriculture_outlined,
              controller: _rFarmName,
            ),
            const SizedBox(height: 9),
            _buildTextField(
              label: 'Farm location',
              hint: 'Barangay, municipality, province',
              icon: Icons.location_on_outlined,
              controller: _rFarmLocation,
            ),
            const SizedBox(height: 9),
            _buildTextField(
              label: 'Years of cacao farming (optional)',
              hint: 'e.g. 5',
              icon: Icons.calendar_today_outlined,
              controller: _rYearsExperience,
              keyboardType: TextInputType.number,
            ),
            const SizedBox(height: 13),
            _sectionHeading('Account Credentials'),
            const SizedBox(height: 8),
            _buildTextField(
              label: 'Password',
              hint: 'At least 8 characters',
              icon: Icons.lock_outline,
              controller: _rPass,
              obscure: _hidePw,
              suffix: eye,
            ),
            const SizedBox(height: 9),
            _buildTextField(
              label: 'Confirm password',
              hint: 'Repeat password',
              icon: Icons.lock_outline,
              controller: _rConfirm,
              obscure: _hidePw,
            ),
            const SizedBox(height: 8),
            Material(
              color: Colors.transparent,
              child: CheckboxListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                visualDensity: VisualDensity.compact,
                value: _consent,
                onChanged: (value) {
                  setState(() {
                    _consent = value ?? false;
                  });
                },
                checkColor: const Color(0xFF29130C),
                activeColor: _violet,
                side: const BorderSide(color: Color(0x8CFFFFFF)),
                title: const Text(
                  'I agree to the system terms and privacy notice.',
                  style: TextStyle(fontSize: 10, color: _soft),
                ),
              ),
            ),
          ],

          if (_info.isNotEmpty) ...[
            const SizedBox(height: 7),

            Text(_info, style: const TextStyle(color: _ok, fontSize: 10)),
          ],

          if (_error.isNotEmpty) ...[
            const SizedBox(height: 7),

            Text(_error, style: const TextStyle(color: _err, fontSize: 10)),
          ],

          const SizedBox(height: 11),

          SizedBox(
            width: double.infinity,

            height: 39,

            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [Color(0xFF9D4CC0), Color(0xFF70308F)],
                ),

                borderRadius: BorderRadius.circular(30),

                boxShadow: const [
                  BoxShadow(
                    color: Color(0x4058327C),

                    blurRadius: 16,

                    offset: Offset(0, 5),
                  ),
                ],
              ),

              child: FilledButton(
                onPressed: _busy ? null : (_login ? _doLogin : _doRegister),

                style: FilledButton.styleFrom(
                  backgroundColor: Colors.transparent,

                  disabledBackgroundColor: Colors.transparent,

                  shadowColor: Colors.transparent,

                  shape: const StadiumBorder(),
                ),

                child: _busy
                    ? const SizedBox(
                        width: 17,

                        height: 17,

                        child: CircularProgressIndicator(
                          strokeWidth: 2,

                          color: Colors.white,
                        ),
                      )
                    : Text(
                        _login ? 'Log In' : 'Create Account',

                        style: const TextStyle(
                          fontWeight: FontWeight.w700,

                          color: Colors.white,

                          fontSize: 12,
                        ),
                      ),
              ),
            ),
          ),

          if (_login) ...[
            const SizedBox(height: 13),

            Row(
              children: const [
                Expanded(child: Divider(color: _fieldLine, height: 1)),

                Padding(
                  padding: EdgeInsets.symmetric(horizontal: 9),

                  child: Text(
                    'OR CONTINUE WITH',

                    style: TextStyle(color: _dim, fontSize: 8),
                  ),
                ),

                Expanded(child: Divider(color: _fieldLine, height: 1)),
              ],
            ),

            const SizedBox(height: 10),

            Row(children: [_googleButton()]),
          ],

          const SizedBox(height: 11),

          Center(
            child: Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,

              children: [
                Text(
                  _login
                      ? "Don't have an account? "
                      : 'Already have an account? ',

                  style: const TextStyle(color: _soft, fontSize: 9),
                ),

                GestureDetector(
                  onTap: () {
                    setState(() {
                      _login = !_login;

                      _error = '';

                      _info = '';
                    });
                  },

                  child: Text(
                    _login ? 'Register' : 'Login',

                    style: const TextStyle(
                      color: _violet,

                      fontSize: 9,

                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );

    // Password recovery stays inside this dialog: swap the form body instead
    // of pushing a new route, so login/register state is left untouched.
    Widget content = formContent;
    if (_resetStage == _ResetStage.request) {
      content = _resetRequestView(desktop);
    } else if (_resetStage == _ResetStage.complete) {
      content = _resetCompleteView(desktop, eye);
    }

    // MOBILE LAYOUT

    if (!desktop) {
      return ModalFrame(
        maxWidth: 440,

        child: ClipRRect(
          borderRadius: BorderRadius.circular(22),

          child: _glassPanel(SingleChildScrollView(child: content)),
        ),
      );
    }

    // DESKTOP LAYOUT

    final desiredHeight = _login ? 475.0 : 720.0;

    final availableHeight = media.size.height - media.viewInsets.bottom - 36;

    final dialogHeight = math
        .min(desiredHeight, availableHeight)
        .clamp(400.0, desiredHeight)
        .toDouble();

    return ModalFrame(
      maxWidth: 650,

      child: ClipRRect(
        borderRadius: BorderRadius.circular(22),

        child: SizedBox(
          width: 650,

          height: dialogHeight,

          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,

            children: [
              // LEFT SIDE - CACAO IMAGE

              Expanded(
                flex: 42,

                child: Stack(
                  fit: StackFit.expand,

                  children: [
                    Image.asset(
                      'assets/images/cacao-beans.png',

                      fit: BoxFit.cover,

                      errorBuilder: (context, error, stack) {
                        return Container(color: const Color(0xFF35180F));
                      },
                    ),

                    Container(
                      decoration: const BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,

                          end: Alignment.bottomCenter,

                          colors: [Color(0x44300F08), Color(0xDD1B0B06)],
                        ),
                      ),
                    ),

                    Padding(
                      padding: const EdgeInsets.all(20),

                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,

                        children: [
                          Row(
                            children: [
                              Image.asset(
                                'assets/images/cacaograde_app_icon.png',

                                width: 29,

                                height: 29,

                                errorBuilder: (context, error, stack) {
                                  return const Icon(
                                    Icons.eco,

                                    color: Color(0xFFE6AD67),

                                    size: 27,
                                  );
                                },
                              ),

                              const SizedBox(width: 8),

                              const Flexible(
                                child: Text(
                                  'CacaoGrade AI',

                                  style: TextStyle(
                                    color: Colors.white,

                                    fontWeight: FontWeight.w700,

                                    fontSize: 12,
                                  ),
                                ),
                              ),
                            ],
                          ),

                          const Spacer(),

                          Text(
                            'Better cacao today,',

                            style: GoogleFonts.playfairDisplay(
                              color: Colors.white,

                              fontSize: 18,

                              fontWeight: FontWeight.w700,
                            ),
                          ),

                          Text(
                            'brighter harvests tomorrow.',

                            style: GoogleFonts.playfairDisplay(
                              color: const Color(0xFFE6AD67),

                              fontSize: 17,

                              fontStyle: FontStyle.italic,

                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),

              // RIGHT SIDE - GLASS LOGIN / REGISTER FORM
              Expanded(
                flex: 58,

                child: _glassPanel(SingleChildScrollView(child: content)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
