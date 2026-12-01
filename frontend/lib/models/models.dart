class Batch {
  final String id;
  final String name;
  final String fileName;
  final String? imageUrl;
  final String status; // Pending | Classified
  final String? stage;
  final double? confidence; // 0.0 - 1.0

  /// AI-generated quality notes from the newest classification record.
  /// Never populated from farmer-entered notes.
  final String? qualityNotes;

  /// AI-generated recommendation from the newest classification record.
  final String? recommendation;

  /// Saved batch-level notes from `batches.notes`. Never AI-generated.
  final String? batchNotes;
  final DateTime createdAt;
  final DateTime? classifiedAt;

  /// The farmer who submitted the batch, and how many classification records
  /// it holds. Both come from `GET /api/batches`; they let the Farmer and
  /// Admin views group batches without a second round-trip.
  final String farmer;
  final int recordCount;

  const Batch({
    required this.id,
    required this.name,
    this.fileName = '',
    this.imageUrl,
    this.status = 'Pending',
    this.stage,
    this.confidence,
    this.qualityNotes,
    this.recommendation,
    this.batchNotes,
    required this.createdAt,
    this.classifiedAt,
    this.farmer = '',
    this.recordCount = 0,
  });

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'fileName': fileName,
    'imageUrl': imageUrl,
    'status': status,
    'stage': stage,
    'confidence': confidence,
    'aiQualityNotes': qualityNotes,
    'aiRecommendation': recommendation,
    'batchNotes': batchNotes,
    'createdAt': createdAt.toIso8601String(),
    'classifiedAt': classifiedAt?.toIso8601String(),
    'farmer': farmer,
    'recordCount': recordCount,
  };

  factory Batch.fromJson(Map<String, dynamic> j) => Batch(
    id: '${j['id'] ?? ''}',
    name: '${j['name'] ?? 'Unnamed Batch'}',
    fileName: '${j['fileName'] ?? ''}',
    imageUrl:
        j['imageUrl'] as String? ??
        j['image_url'] as String? ??
        j['latest_image_url'] as String?,
    status: '${j['status'] ?? 'Pending'}',
    stage: j['stage'] is String ? j['stage'] as String : null,
    confidence: j['confidence'] is num
        ? (j['confidence'] as num).toDouble()
        : null,
    qualityNotes:
        j['aiQualityNotes'] as String? ?? j['latest_quality_notes'] as String?,
    recommendation:
        j['aiRecommendation'] as String? ??
        j['latest_recommendation'] as String? ??
        j['recommendation'] as String?,
    batchNotes:
        j['batchNotes'] as String? ??
        j['batch_notes'] as String? ??
        j['notes'] as String?,
    createdAt: DateTime.tryParse('${j['createdAt']}') ?? DateTime.now(),
    classifiedAt: DateTime.tryParse(
      '${j['classifiedAt'] ?? j['last_classification_at'] ?? ''}',
    ),
    farmer: '${j['farmer'] ?? ''}',
    recordCount: j['recordCount'] is num
        ? (j['recordCount'] as num).toInt()
        : 0,
  );

  String get stageLabel =>
      stage == null ? 'Awaiting classification' : stageName(stage!);
  String get confidenceLabel => confidence == null
      ? 'Unavailable'
      : '${(confidence! * 100).toStringAsFixed(1)}%';

  /// Maps a row returned by the backend's `GET /api/batches`.
  ///
  /// The server answers with `farmer`, `record_count`, and the batch's latest
  /// classification rather than with the local `fileName`/`stage` spelling.
  factory Batch.fromApi(Map<String, dynamic> j) => Batch(
    id: '${j['id'] ?? ''}',
    name: '${j['name'] ?? 'Unnamed Batch'}',
    qualityNotes: j['latest_quality_notes'] as String?,
    recommendation: j['latest_recommendation'] as String?,
    batchNotes: j['batch_notes'] as String? ?? j['notes'] as String?,
    fileName: '${j['latest_filename'] ?? ''}',
    imageUrl: j['latest_image_url'] is String
        ? j['latest_image_url'] as String
        : null,
    status: '${j['status'] ?? 'Pending'}',
    stage: j['latest_stage'] is String ? j['latest_stage'] as String : null,
    confidence: j['latest_confidence'] is num
        ? (j['latest_confidence'] as num).toDouble()
        : null,
    createdAt: DateTime.tryParse('${j['created_at']}') ?? DateTime.now(),
    classifiedAt: DateTime.tryParse('${j['last_classification_at'] ?? ''}'),
    farmer: '${j['farmer'] ?? ''}',
    recordCount: j['record_count'] is num
        ? (j['record_count'] as num).toInt()
        : 0,
  );
}

/// `'well_fermented'` -> `'Well-Fermented'`.
///
/// Lives here rather than in widgets.dart so the models can label a stage
/// without pulling in the widget tree.
String stageName(String raw) {
  final words = raw.replaceAll('_', ' ').replaceAll('-', ' ').trim();
  if (words.isEmpty) return 'Unknown stage';
  return words
      .split(' ')
      .map((w) => w.isEmpty ? w : '${w[0].toUpperCase()}${w.substring(1)}')
      .join('-');
}

/// Farmer-facing classification result wording.
///
/// The backend keeps the `partially_fermented` slug; only the display label is
/// standardized here so every Farmer Portal surface uses the same four names.
String classificationResultLabel(String raw) {
  switch (raw.trim().toLowerCase().replaceAll('-', '_').replaceAll(' ', '_')) {
    case 'over_fermented':
      return 'Over-Fermented';
    case 'well_fermented':
      return 'Well-Fermented';
    case 'partially_fermented':
      return 'Partially Fermented';
    case 'unfermented':
      return 'Unfermented';
    default:
      return stageName(raw);
  }
}

/// Roles currently supported by the application.
const List<String> kRoleLabels = ['Farmer', 'Admin'];

/// Maps a backend role slug - or a historical activity-log actor name - onto
/// the label the UI shows. `'extension_worker'` -> `'Extension Worker'`.
///
/// The retired actor labels below are display-only: they keep old audit rows
/// readable, but those roles are not assignable and the API rejects them.
String roleLabel(String raw) {
  final key = raw.trim().toLowerCase().replaceAll(RegExp('[^a-z0-9]+'), '_');
  switch (key) {
    case 'staff':
    case 'cooperative_staff':
    case 'coop_staff':
    case 'co_op_staff':
      return 'Staff';
    case 'buyer':
    case 'cacao_buyer':
      return 'Buyer';
    case 'extension_worker':
    case 'agricultural_extension_worker':
    case 'extensionist':
      return 'Extension Worker';
    case 'admin':
    case 'administrator':
      return 'Admin';
    default:
      return 'Farmer';
  }
}

/// The reverse of [roleLabel]: `'Extension Worker'` -> `'extension_worker'`.
///
/// Only `Farmer` and `Admin` map onto slugs the backend accepts; the other
/// labels identify legacy audit rows and are rejected on assignment.
String roleSlug(String label) =>
    roleLabel(label).toLowerCase().replaceAll(RegExp('[^a-z0-9]+'), '_');

class AppUser {
  final String id;
  final String name;
  final String email;
  final String role;
  final String status;
  final String? profilePicture;

  const AppUser({
    required this.id,
    required this.name,
    required this.email,
    this.role = 'Farmer',
    this.status = 'Active',
    this.profilePicture,
  });

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'email': email,
    'role': role,
    'status': status,
    'profile_picture': profilePicture,
  };

  String get roleKey => roleSlug(role);

  factory AppUser.fromJson(Map<String, dynamic> j) => AppUser(
    id: '${j['id'] ?? ''}',
    name: '${j['full_name'] ?? j['name'] ?? 'Unnamed User'}',
    email: '${j['email'] ?? ''}',
    role: roleLabel('${j['role'] ?? 'Farmer'}'),
    status:
        (j['is_active'] == false ||
            '${j['status'] ?? ''}'.toLowerCase() == 'inactive')
        ? 'Inactive'
        : 'Active',
    profilePicture: j['profile_picture'] ?? j['profilePicture'],
  );
}

class ActivityItem {
  final String action;
  final String details;
  final DateTime time;
  const ActivityItem({
    required this.action,
    required this.details,
    required this.time,
  });

  Map<String, dynamic> toJson() => {
    'action': action,
    'details': details,
    'time': time.toIso8601String(),
  };

  factory ActivityItem.fromJson(Map<String, dynamic> j) => ActivityItem(
    action: '${j['action'] ?? ''}',
    details: '${j['details'] ?? ''}',
    time: DateTime.tryParse('${j['time']}') ?? DateTime.now(),
  );
}

/// A Farmer-submitted issue report as stored in PostgreSQL.
///
/// `farmer_name` and `farmer_email` are only populated by the admin list
/// endpoint; they are never supplied by a Farmer client.
class IssueReport {
  final int id;
  final int farmerId;
  final String title;
  final String category;
  final String location;
  final String description;
  final String status;
  final DateTime createdAt;
  final DateTime updatedAt;
  final String? farmerName;
  final String? farmerEmail;

  const IssueReport({
    required this.id,
    required this.farmerId,
    required this.title,
    required this.category,
    required this.location,
    required this.description,
    required this.status,
    required this.createdAt,
    required this.updatedAt,
    this.farmerName,
    this.farmerEmail,
  });

  factory IssueReport.fromJson(Map<String, dynamic> j) {
    final created = DateTime.tryParse('${j['created_at'] ?? ''}');
    final updated = DateTime.tryParse('${j['updated_at'] ?? ''}');
    final now = DateTime.now();
    return IssueReport(
      id: int.tryParse('${j['id'] ?? ''}') ?? 0,
      farmerId: int.tryParse('${j['farmer_id'] ?? ''}') ?? 0,
      title: '${j['title'] ?? ''}',
      category: '${j['category'] ?? ''}',
      location: '${j['location'] ?? ''}',
      description: '${j['description'] ?? ''}',
      status: '${j['status'] ?? 'Open'}',
      createdAt: created ?? now,
      updatedAt: updated ?? created ?? now,
      farmerName: j['farmer_name'] ?? j['farmerName'],
      farmerEmail: j['farmer_email'] ?? j['farmerEmail'],
    );
  }
}
