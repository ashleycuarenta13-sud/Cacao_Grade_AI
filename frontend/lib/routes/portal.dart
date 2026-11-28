import 'package:flutter/widgets.dart';
import 'package:cacao/models/models.dart';
import 'package:cacao/screens/admin/admin_dashboard.dart';
import 'package:cacao/screens/farmer/farmer_dashboard.dart';

/// Builds only the two supported application portals.
Widget buildPortal(AppUser user) {
  switch (user.role.toLowerCase()) {
    case 'admin':
      return AdminDashboard(user: user);
    case 'farmer':
      return FarmerDashboard(user: user);
    default:
      throw UnsupportedError('This account role is no longer supported.');
  }
}
