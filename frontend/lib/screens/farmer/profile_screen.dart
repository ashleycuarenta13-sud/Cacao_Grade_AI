import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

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

  Future<void> _saveProfile() async {
    if (!_formKey.currentState!.validate()) return;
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
      if (!mounted) return;
      ref.read(authProvider.notifier).signIn(CacaoApi.userFromApi(updated));
      _showMessage('Profile updated successfully.');
    } catch (error) {
      if (!mounted) return;
      _showMessage(error.toString(), isError: true);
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

      setState(() {
        _profilePicture = result['profile_picture']?.toString();
      });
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
        title: const Text('Change Password'),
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

  Widget _sectionTitle(String title, IconData icon) {
    return Padding(
      padding: const EdgeInsets.only(top: 24, bottom: 12),
      child: Row(
        children: [
          Icon(icon, color: const Color(0xFF4FD1C5)),
          const SizedBox(width: 10),
          Text(
            title,
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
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
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
        ),
      ),
    );
  }

  Widget _profileHeader() {
    final imageUrl = _imageUrl();
    return Center(
      child: Column(
        children: [
          Stack(
            children: [
              CircleAvatar(
                radius: 55,
                backgroundColor: const Color(0xFF4FD1C5),
                backgroundImage: imageUrl == null
                    ? null
                    : NetworkImage(imageUrl),
                child: imageUrl == null
                    ? const Icon(Icons.person, size: 60, color: Colors.white)
                    : null,
              ),
              Positioned(
                bottom: 0,
                right: 0,
                child: IconButton.filled(
                  onPressed: _uploadingPhoto ? null : _changePhoto,
                  icon: _uploadingPhoto
                      ? const SizedBox(
                          height: 18,
                          width: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.camera_alt),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            _name.text.isEmpty ? 'Farmer' : _name.text,
            style: const TextStyle(fontSize: 21, fontWeight: FontWeight.bold),
          ),
          Text(_email ?? '', style: TextStyle(color: Colors.grey.shade600)),
          const SizedBox(height: 6),
          const Chip(
            label: Text('Farmer Account'),
            avatar: Icon(Icons.agriculture, size: 18),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }

    // DashboardShell already provides the page Scaffold and scrolling area.
    // This widget must not create another Scaffold or AppBar.
    return SafeArea(
      child: Form(
        key: _formKey,
        child: ListView(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          padding: const EdgeInsets.all(20),
          children: [
            Row(
              children: [
                const Expanded(
                  child: Text(
                    'Farmer Profile',
                    style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold),
                  ),
                ),
                IconButton(
                  tooltip: 'Refresh profile',
                  onPressed: _loadProfile,
                  icon: const Icon(Icons.refresh),
                ),
              ],
            ),
            _profileHeader(),
            _sectionTitle('Personal Information', Icons.person_outline),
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
            _sectionTitle('Address Information', Icons.location_on_outlined),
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
            const SizedBox(height: 10),
            FilledButton.icon(
              onPressed: _saving ? null : _saveProfile,
              icon: _saving
                  ? const SizedBox(
                      height: 18,
                      width: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.save),
              label: Text(_saving ? 'Saving...' : 'Save Profile'),
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(52),
                backgroundColor: const Color(0xFF168F83),
              ),
            ),
            _sectionTitle('Account Settings', Icons.security),
            Card(
              child: ListTile(
                leading: const Icon(Icons.email_outlined),
                title: const Text('Change Email'),
                subtitle: Text(_email ?? ''),
                trailing: const Icon(Icons.chevron_right),
                onTap: _changeEmail,
              ),
            ),
            Card(
              child: ListTile(
                leading: const Icon(Icons.lock_outline),
                title: const Text('Change Password'),
                subtitle: const Text('Update your account password'),
                trailing: const Icon(Icons.chevron_right),
                onTap: _changePassword,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
