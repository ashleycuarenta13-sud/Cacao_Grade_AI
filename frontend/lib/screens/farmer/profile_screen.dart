import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import 'package:cacao/models/models.dart';
import 'package:cacao/providers/state.dart';
import 'package:cacao/services/api_service.dart';
import 'package:cacao/services/pick_image.dart';

class ProfileScreen extends ConsumerStatefulWidget {
  const ProfileScreen({super.key});

  @override
  ConsumerState<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends ConsumerState<ProfileScreen> {
  final _formKey = GlobalKey<FormState>();

  final _name = TextEditingController();
  final _contact = TextEditingController();
  final _dob = TextEditingController();
  final _gender = TextEditingController();
  final _address = TextEditingController();
  final _barangay = TextEditingController();
  final _municipality = TextEditingController();
  final _province = TextEditingController();

  final _farmName = TextEditingController();
  final _farmLocation = TextEditingController();
  final _farmSize = TextEditingController();
  final _cacaoVariety = TextEditingController();
  final _treeCount = TextEditingController();
  final _experience = TextEditingController();
  final _farmingMethod = TextEditingController();

  bool _loading = true;
  bool _saving = false;
  bool _uploadingPhoto = false;

  String? _email;
  String? _profilePicture;
  String? _memberSince;

  @override
  void initState() {
    super.initState();
    _loadProfile();
  }

  @override
  void dispose() {
    _name.dispose();
    _contact.dispose();
    _dob.dispose();
    _gender.dispose();
    _address.dispose();
    _barangay.dispose();
    _municipality.dispose();
    _province.dispose();
    _farmName.dispose();
    _farmLocation.dispose();
    _farmSize.dispose();
    _cacaoVariety.dispose();
    _treeCount.dispose();
    _experience.dispose();
    _farmingMethod.dispose();
    super.dispose();
  }

  Future<void> _loadProfile() async {
    try {
      final data = await CacaoApi.fetchProfile();
      if (!mounted) return;

      setState(() {
        _name.text = '${data['full_name'] ?? ''}';
        _contact.text = '${data['contact'] ?? ''}';
        _dob.text = '${data['date_of_birth'] ?? ''}';
        _gender.text = '${data['gender'] ?? ''}';
        _address.text = '${data['address'] ?? ''}';
        _barangay.text = '${data['barangay'] ?? ''}';
        _municipality.text = '${data['municipality'] ?? ''}';
        _province.text = '${data['province'] ?? ''}';
        _farmName.text = '${data['farm_name'] ?? ''}';
        _farmLocation.text = '${data['farm_location'] ?? ''}';
        _farmSize.text = '${data['farm_size'] ?? ''}';
        _cacaoVariety.text = '${data['cacao_variety'] ?? ''}';
        _treeCount.text = '${data['tree_count'] ?? ''}';
        _experience.text = '${data['years_experience'] ?? ''}';
        _farmingMethod.text = '${data['farming_method'] ?? ''}';
        _email = data['email']?.toString();
        _profilePicture = data['profile_picture']?.toString();
        _memberSince = _formatMemberSince(
          data['created_at'] ?? data['createdAt'],
        );
        _loading = false;
      });

      ref.read(authProvider.notifier).signIn(CacaoApi.userFromApi(data));
    } catch (error) {
      if (!mounted) return;
      setState(() => _loading = false);
      _showMessage(error.toString(), isError: true);
    }
  }

  String? _imageUrl() {
    final path = _profilePicture;
    if (path == null || path.isEmpty) return null;
    if (path.startsWith('http://') || path.startsWith('https://')) {
      return path;
    }
    return Uri.parse(CacaoApi.client.options.baseUrl).resolve(path).toString();
  }

  Future<bool> _saveProfile() async {
    if (!_formKey.currentState!.validate()) return false;
    setState(() => _saving = true);

    try {
      final fields = <String, String>{
        'full_name': _name.text.trim(),
        'contact': _contact.text.trim(),
        'date_of_birth': _dob.text.trim(),
        'gender': _gender.text.trim(),
        'address': _address.text.trim(),
        'barangay': _barangay.text.trim(),
        'municipality': _municipality.text.trim(),
        'province': _province.text.trim(),
        'farm_name': _farmName.text.trim(),
        'farm_location': _farmLocation.text.trim(),
        'cacao_variety': _cacaoVariety.text.trim(),
        'farming_method': _farmingMethod.text.trim(),
      };

      if (_farmSize.text.trim().isNotEmpty) {
        final size = double.tryParse(_farmSize.text.trim());
        if (size == null || size < 0) {
          throw const ApiException('Enter a valid farm size.');
        }
        fields['farm_size'] = size.toString();
      }

      if (_treeCount.text.trim().isNotEmpty) {
        final count = int.tryParse(_treeCount.text.trim());
        if (count == null || count < 0) {
          throw const ApiException('Enter a valid number of trees.');
        }
        fields['tree_count'] = count.toString();
      }

      if (_experience.text.trim().isNotEmpty) {
        final years = int.tryParse(_experience.text.trim());
        if (years == null || years < 0) {
          throw const ApiException('Enter valid years of experience.');
        }
        fields['years_experience'] = years.toString();
      }

      final updated = await CacaoApi.updateProfile(fields);
      if (!mounted) return false;
      ref.read(authProvider.notifier).signIn(CacaoApi.userFromApi(updated));
      _showMessage('Profile updated successfully.');
      return true;
    } catch (error) {
      if (!mounted) return false;
      _showMessage(error.toString(), isError: true);
      return false;
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _changePhoto() async {
    try {
      final PickedImage? image = await pickCacaoImage(ImageSource.gallery);
      if (image == null) return;

      if (image.size > 5 * 1024 * 1024) {
        _showMessage('Profile picture must not exceed 5 MB.', isError: true);
        return;
      }

      setState(() => _uploadingPhoto = true);
      final result = await CacaoApi.uploadProfilePicture(
        bytes: image.bytes,
        fileName: image.fileName,
      );
      if (!mounted) return;

      final picturePath = result['profile_picture']?.toString();

      setState(() {
        _profilePicture = picturePath;
      });

      final currentUser = ref.read(authProvider);

      if (currentUser != null && picturePath != null) {
        ref
            .read(authProvider.notifier)
            .signIn(
              AppUser(
                id: currentUser.id,
                name: currentUser.name,
                email: currentUser.email,
                role: currentUser.role,
                status: currentUser.status,
                profilePicture: picturePath,
              ),
            );
      }

      _showMessage('Profile picture updated.');
    } catch (error) {
      if (!mounted) return;
      _showMessage(error.toString(), isError: true);
    } finally {
      if (mounted) setState(() => _uploadingPhoto = false);
    }
  }

  Future<void> _changeEmail() async {
    final currentPassword = TextEditingController();
    final newEmail = TextEditingController();

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Change Email'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: currentPassword,
              obscureText: true,
              decoration: const InputDecoration(labelText: 'Current password'),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: newEmail,
              keyboardType: TextInputType.emailAddress,
              decoration: const InputDecoration(labelText: 'New email address'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Update'),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      try {
        final result = await CacaoApi.changeEmail(
          currentPassword: currentPassword.text,
          newEmail: newEmail.text.trim(),
        );
        final user = result['user'];
        if (user is Map) {
          ref
              .read(authProvider.notifier)
              .signIn(CacaoApi.userFromApi(Map<String, dynamic>.from(user)));
        }
        await _loadProfile();
        if (mounted) _showMessage('Email changed successfully.');
      } catch (error) {
        if (mounted) _showMessage(error.toString(), isError: true);
      }
    }

    currentPassword.dispose();
    newEmail.dispose();
  }

  Future<void> _changePassword() async {
    final currentPassword = TextEditingController();
    final newPassword = TextEditingController();
    final confirmPassword = TextEditingController();

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Update Password'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: currentPassword,
                obscureText: true,
                decoration: const InputDecoration(
                  labelText: 'Current password',
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: newPassword,
                obscureText: true,
                decoration: const InputDecoration(labelText: 'New password'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: confirmPassword,
                obscureText: true,
                decoration: const InputDecoration(
                  labelText: 'Confirm new password',
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Update'),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      try {
        await CacaoApi.changePassword(
          currentPassword: currentPassword.text,
          newPassword: newPassword.text,
          confirmPassword: confirmPassword.text,
        );
        if (mounted) _showMessage('Password changed successfully.');
      } catch (error) {
        if (mounted) _showMessage(error.toString(), isError: true);
      }
    }

    currentPassword.dispose();
    newPassword.dispose();
    confirmPassword.dispose();
  }

  void _showMessage(String message, {bool isError = false}) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: isError ? Colors.red.shade700 : Colors.green.shade700,
      ),
    );
  }

  static const Color _cocoa = Color(0xFF4A2418);
  static const Color _cocoaDark = Color(0xFF35180F);
  static const Color _cream = Color(0xFFFFF9F0);
  static const Color _page = Color(0xFFF4E7D6);
  static const Color _violet = Color(0xFF57245F);

  String _display(String value) =>
      value.trim().isEmpty ? 'Not provided' : value.trim();

  String _formatMemberSince(dynamic raw) {
    if (raw == null || raw.toString().trim().isEmpty) return 'Farmer account';
    final parsed = DateTime.tryParse(raw.toString());
    if (parsed == null) return 'Farmer account';
    const months = [
      'January',
      'February',
      'March',
      'April',
      'May',
      'June',
      'July',
      'August',
      'September',
      'October',
      'November',
      'December',
    ];
    return 'Member since ${months[parsed.month - 1]} ${parsed.year}';
  }

  Widget _sectionHeader(String title, IconData icon) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
      decoration: const BoxDecoration(
        color: Color(0xFFF7EBDD),
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      child: Row(
        children: [
          Icon(icon, color: _violet, size: 23),
          const SizedBox(width: 12),
          Text(
            title,
            style: const TextStyle(
              color: _cocoaDark,
              fontSize: 17,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
    );
  }

  Widget _infoCard({
    required String title,
    required IconData icon,
    required List<Widget> children,
  }) {
    return Container(
      decoration: BoxDecoration(
        color: _cream,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFFE3D4C3)),
        boxShadow: [
          BoxShadow(
            color: _cocoa.withValues(alpha: .06),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _sectionHeader(title, icon),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
            child: Column(children: children),
          ),
        ],
      ),
    );
  }

  Widget _infoRow(
    IconData icon,
    String label,
    String value, {
    bool last = false,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Column(
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, size: 21, color: _violet),
              const SizedBox(width: 14),
              SizedBox(
                width: 142,
                child: Text(
                  label,
                  style: const TextStyle(
                    color: Color(0xFF573747),
                    fontWeight: FontWeight.w700,
                    fontSize: 13,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  value,
                  style: const TextStyle(
                    color: _cocoaDark,
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ],
          ),
          if (!last)
            const Padding(
              padding: EdgeInsets.only(top: 12),
              child: Divider(height: 1, color: Color(0xFFE8DED3)),
            ),
        ],
      ),
    );
  }

  Widget _profileSummary() {
    final imageUrl = _imageUrl();
    return Container(
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        color: _cream,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: const Color(0xFFE3D4C3)),
        boxShadow: [
          BoxShadow(
            color: _cocoa.withValues(alpha: .07),
            blurRadius: 14,
            offset: const Offset(0, 5),
          ),
        ],
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final compact = constraints.maxWidth < 520;
          final identity = Row(
            children: [
              Stack(
                children: [
                  CircleAvatar(
                    radius: 43,
                    backgroundColor: const Color(0xFFE7D9D9),
                    backgroundImage: imageUrl == null
                        ? null
                        : NetworkImage(imageUrl),
                    child: imageUrl == null
                        ? const Icon(
                            Icons.person,
                            color: Color(0xFF806B68),
                            size: 48,
                          )
                        : null,
                  ),
                  Positioned(
                    bottom: 0,
                    right: 0,
                    child: Material(
                      color: _violet,
                      shape: const CircleBorder(),
                      child: InkWell(
                        customBorder: const CircleBorder(),
                        onTap: _uploadingPhoto ? null : _changePhoto,
                        child: Padding(
                          padding: const EdgeInsets.all(7),
                          child: _uploadingPhoto
                              ? const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.white,
                                  ),
                                )
                              : const Icon(
                                  Icons.camera_alt,
                                  size: 16,
                                  color: Colors.white,
                                ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(width: 20),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _name.text.isEmpty ? 'Farmer' : _name.text,
                      style: const TextStyle(
                        fontSize: 25,
                        fontWeight: FontWeight.w800,
                        color: _cocoaDark,
                      ),
                    ),
                    const SizedBox(height: 7),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: _violet,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.eco, size: 15, color: Colors.white),
                            SizedBox(width: 6),
                            Text(
                              'Farmer Account',
                              style: TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 9),
                    Row(
                      children: [
                        const Icon(
                          Icons.calendar_month_outlined,
                          size: 17,
                          color: _cocoa,
                        ),
                        const SizedBox(width: 7),
                        Flexible(
                          child: Text(
                            _memberSince ?? 'Farmer account',
                            style: const TextStyle(color: _cocoa, fontSize: 13),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          );
          final editButton = FilledButton.icon(
            onPressed: _editProfile,
            icon: const Icon(Icons.edit_outlined, size: 18),
            label: const Text('Edit Profile'),
            style: FilledButton.styleFrom(
              backgroundColor: _violet,
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 15),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
          );
          if (compact) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                identity,
                const SizedBox(height: 18),
                SizedBox(width: double.infinity, child: editButton),
              ],
            );
          }
          return Row(
            children: [
              Expanded(child: identity),
              const SizedBox(width: 16),
              editButton,
            ],
          );
        },
      ),
    );
  }

  Future<void> _editProfile() async {
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => Dialog(
        backgroundColor: _cream,
        insetPadding: const EdgeInsets.all(20),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760, maxHeight: 760),
          child: Form(
            key: _formKey,
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(22, 18, 12, 14),
                  child: Row(
                    children: [
                      const Expanded(
                        child: Text(
                          'Edit Farmer Profile',
                          style: TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w800,
                            color: _cocoaDark,
                          ),
                        ),
                      ),
                      IconButton(
                        onPressed: () => Navigator.pop(dialogContext),
                        icon: const Icon(Icons.close),
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.all(22),
                    children: [
                      _sectionTitle('Personal Details', Icons.person_outline),
                      _field('Full name', _name, icon: Icons.badge_outlined),
                      _field(
                        'Date of birth (YYYY-MM-DD)',
                        _dob,
                        icon: Icons.calendar_today,
                      ),
                      _field('Gender', _gender, icon: Icons.people_outline),
                      _field(
                        'Contact number',
                        _contact,
                        icon: Icons.phone,
                        keyboardType: TextInputType.phone,
                      ),
                      _sectionTitle(
                        'Address Information',
                        Icons.location_on_outlined,
                      ),
                      _field('House / Street Address', _address),
                      _field('Barangay', _barangay),
                      _field('Municipality / City', _municipality),
                      _field('Province', _province),
                      _sectionTitle('Farm Information', Icons.agriculture),
                      _field('Farm name', _farmName),
                      _field('Farm location', _farmLocation),
                      _field(
                        'Farm size (hectares)',
                        _farmSize,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                      ),
                      _field('Cacao variety', _cacaoVariety),
                      _field(
                        'Number of cacao trees',
                        _treeCount,
                        keyboardType: TextInputType.number,
                      ),
                      _field(
                        'Years of farming experience',
                        _experience,
                        keyboardType: TextInputType.number,
                      ),
                      _field('Farming method', _farmingMethod),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(22, 12, 22, 18),
                  child: Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed: () => Navigator.pop(dialogContext),
                          child: const Text('Cancel'),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: FilledButton.icon(
                          onPressed: _saving
                              ? null
                              : () async {
                                  final success = await _saveProfile();
                                  if (success && dialogContext.mounted) {
                                    Navigator.pop(dialogContext);
                                  }
                                },
                          icon: _saving
                              ? const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.white,
                                  ),
                                )
                              : const Icon(Icons.save_outlined),
                          label: Text(_saving ? 'Saving...' : 'Save Changes'),
                          style: FilledButton.styleFrom(
                            backgroundColor: _violet,
                            foregroundColor: Colors.white,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _sectionTitle(String title, IconData icon) {
    return Padding(
      padding: const EdgeInsets.only(top: 18, bottom: 12),
      child: Row(
        children: [
          Icon(icon, color: _violet),
          const SizedBox(width: 10),
          Text(
            title,
            style: const TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.bold,
              color: _cocoaDark,
            ),
          ),
        ],
      ),
    );
  }

  Widget _field(
    String label,
    TextEditingController controller, {
    IconData? icon,
    TextInputType keyboardType = TextInputType.text,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: TextFormField(
        controller: controller,
        keyboardType: keyboardType,
        decoration: InputDecoration(
          labelText: label,
          prefixIcon: icon == null ? null : Icon(icon),
          filled: true,
          fillColor: Colors.white,
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());

    final fullAddress = [
      _address.text.trim(),
      _barangay.text.trim(),
      _municipality.text.trim(),
      _province.text.trim(),
    ].where((part) => part.isNotEmpty).join(', ');

    return SafeArea(
      child: Container(
        color: _page,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final wide = constraints.maxWidth >= 980;
            final personalCard = _infoCard(
              title: 'Personal Details',
              icon: Icons.person_outline,
              children: [
                _infoRow(
                  Icons.person_outline,
                  'Full Name',
                  _display(_name.text),
                ),
                _infoRow(
                  Icons.email_outlined,
                  'Email Address',
                  _display(_email ?? ''),
                ),
                _infoRow(
                  Icons.phone_outlined,
                  'Contact Number',
                  _display(_contact.text),
                ),
                _infoRow(
                  Icons.location_on_outlined,
                  'Address',
                  _display(fullAddress),
                  last: true,
                ),
              ],
            );
            final farmCard = _infoCard(
              title: 'Farm Information',
              icon: Icons.spa_outlined,
              children: [
                _infoRow(
                  Icons.home_work_outlined,
                  'Farm Name',
                  _display(_farmName.text),
                ),
                _infoRow(
                  Icons.location_on_outlined,
                  'Farm Location',
                  _display(_farmLocation.text),
                ),
                _infoRow(
                  Icons.calendar_month_outlined,
                  'Years of Cacao Farming',
                  _experience.text.trim().isEmpty
                      ? 'Not provided'
                      : '${_experience.text.trim()} years',
                ),
                _infoRow(
                  Icons.landscape_outlined,
                  'Farm Size',
                  _farmSize.text.trim().isEmpty
                      ? 'Not provided'
                      : '${_farmSize.text.trim()} hectares',
                  last: true,
                ),
              ],
            );

            return SingleChildScrollView(
              padding: EdgeInsets.all(wide ? 28 : 16),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1500),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            width: 5,
                            height: 24,
                            decoration: BoxDecoration(
                              color: _violet,
                              borderRadius: BorderRadius.circular(8),
                            ),
                          ),
                          const SizedBox(width: 14),
                          const Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Manage your personal and farm information',
                                  style: TextStyle(
                                    fontSize: 14,
                                    color: Color(0xFF796B60),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            tooltip: 'Refresh profile',
                            onPressed: _loadProfile,
                            icon: const Icon(Icons.refresh, color: _cocoa),
                          ),
                        ],
                      ),
                      const SizedBox(height: 24),
                      _profileSummary(),
                      const SizedBox(height: 22),
                      if (wide)
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(child: personalCard),
                            const SizedBox(width: 20),
                            Expanded(child: farmCard),
                          ],
                        )
                      else ...[
                        personalCard,
                        const SizedBox(height: 18),
                        farmCard,
                      ],
                      const SizedBox(height: 22),
                      _infoCard(
                        title: 'Account Details',
                        icon: Icons.settings_outlined,
                        children: [
                          _settingsTile(
                            icon: Icons.lock_outline,
                            title: 'Update Password',
                            subtitle: 'Update your account password',
                            onTap: _changePassword,
                          ),
                          const SizedBox(height: 10),
                          _settingsTile(
                            icon: Icons.shield_outlined,
                            title: 'Account Security',
                            subtitle: 'Manage your account email and access',
                            onTap: _changeEmail,
                            last: true,
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _settingsTile({
    required IconData icon,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
    bool last = false,
  }) {
    return Material(
      color: const Color(0xFFFFFCF8),
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
          decoration: BoxDecoration(
            border: Border.all(color: const Color(0xFFE8DED3)),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Row(
            children: [
              Icon(icon, color: _violet, size: 29),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: _cocoaDark,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      subtitle,
                      style: const TextStyle(
                        fontSize: 12,
                        color: Color(0xFF796B60),
                      ),
                    ),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right, color: _cocoa, size: 25),
            ],
          ),
        ),
      ),
    );
  }
}
