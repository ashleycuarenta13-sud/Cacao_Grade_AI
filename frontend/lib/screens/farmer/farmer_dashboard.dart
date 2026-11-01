import 'dart:typed_data';

import 'package:flutter/material.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:image_picker/image_picker.dart';

import 'package:cacao/services/api_service.dart';

import 'package:cacao/widgets/dashboard_shell.dart';

import 'package:cacao/models/models.dart';

import 'package:cacao/providers/pending_uploads.dart';

import 'package:cacao/services/pick_image.dart';

import 'package:cacao/providers/state.dart';

import 'package:cacao/theme.dart';

import 'package:cacao/widgets/widgets.dart';

import 'package:cacao/constants/app_constants.dart';

import 'package:cacao/routes/app_routes.dart';

import 'package:cacao/screens/report/report_form_screen.dart';

class FarmerDashboard extends ConsumerWidget {
  final AppUser user;

  const FarmerDashboard({super.key, required this.user});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return DashboardShell(
      brandSubtitle: 'FERMENTATION INTELLIGENCE',

      sectionLabel: 'WORKSPACE',

      breadcrumb: 'Workspace / Farmer Portal',

      footerText: 'CACAOGRADEAI · FARMER PORTAL',

      userIcon: Icons.agriculture,

      userName: user.name,

      userRole: user.role,

      items: const [
        NavItem(Icons.dashboard_outlined, 'Dashboard'),

        NavItem(Icons.photo_camera_outlined, 'Classify Beans'),

        NavItem(Icons.inventory_2_outlined, 'Batch History'),

        NavItem(Icons.person_outline, 'My Profile'),
      ],

      titles: const [
        'Farmer Dashboard',

        'Classify Cacao Beans',

        'Batch History',

        'My Profile',
      ],

      sidebarCard: const SidebarInfoCard(
        icon: Icons.support_agent,

        title: 'Need assistance?',

        body: 'Get help with cacao classification and quality assessment.\ncacaogradeai@gmail.com',
      ),

      pageBuilder: (context, i, goTo) {
        switch (i) {
          case 0:
            return _Overview(goTo: goTo);

          case 1:
            return _Classify(goTo: goTo);

          case 2:
            return const _History();

          default:
            return _Profile(user: user);
        }
      },
    );
  }
}

// ---------------- Overview ----------------

class _Overview extends ConsumerWidget {
  final void Function(int) goTo;

  const _Overview({required this.goTo});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Everything on this screen comes from the server: `GET /api/batches` for

    // the records, `GET /api/trends` for the aggregation.

    final batchesAsync = ref.watch(serverBatchesProvider);

    final batches = switch (batchesAsync) {
      AsyncData(value: final list) => list,

      _ => const <Batch>[],
    };

    final trendsAsync = ref.watch(trendsProvider);

    final trends = switch (trendsAsync) {
      AsyncData(value: final t) => t,

      _ => null,
    };

    final pending = batches.where((b) => b.status == 'Pending').length;

    final totalRecords = trends?['total_records'] is num
        ? (trends!['total_records'] as num).toInt()
        : 0;

    final totalBatches = trends?['total_batches'] is num
        ? (trends!['total_batches'] as num).toInt()
        : batches.length;

    final avgConfidence = trends?['average_confidence'];

    final p = Pal.of(context);

    const cats = [
      (
        'Unfermented',

        'Fermentation is not yet sufficiently developed.',

        'unfermented-cacao.png',
      ),

      (
        'Partially Fermented',

        'Fermentation is incomplete or uneven.',

        'partially-fermented.png',
      ),

      (
        'Well-Fermented',

        'Fermentation appears well developed.',

        'well-fermented.png',
      ),

      (
        'Over-Fermented',

        'Possible over-fermentation; verify with quality checks.',

        'over-fermented.png',
      ),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,

      children: [
        // Welcome banner

        Container(
          padding: const EdgeInsets.all(26),

          decoration: BoxDecoration(
            gradient: const LinearGradient(
              colors: [AppColors.forest, AppColors.forestLight],
            ),

            borderRadius: BorderRadius.circular(22),
          ),

          child: Row(
            children: [
              Expanded(
                flex: 3,

                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,

                  children: [
                    const Text(
                      'CACAO QUALITY MANAGEMENT',

                      style: TextStyle(
                        fontSize: 11,

                        letterSpacing: 1.4,

                        color: AppColors.dashGold,

                        fontWeight: FontWeight.w800,
                      ),
                    ),

                    const SizedBox(height: 8),

                    const Text(
                      'Good day, Farmer.',

                      style: TextStyle(
                        fontSize: 28,

                        fontWeight: FontWeight.w800,

                        color: Colors.white,
                      ),
                    ),

                    const SizedBox(height: 8),

                    const Text(
                      'Track your cacao batches, review fermentation stages, and organize your quality records in one place.',

                      style: TextStyle(color: Colors.white70, height: 1.6),
                    ),

                    const SizedBox(height: 18),

                    Wrap(
                      spacing: 12,

                      runSpacing: 12,

                      children: [
                        PrimaryButton(
                          label: 'Classify Cacao Beans',

                          icon: Icons.add_a_photo_outlined,

                          onPressed: () => goTo(1),
                        ),

                        PrimaryButton(
                          label: 'Report an Issue',

                          icon: Icons.report_problem_outlined,

                          onPressed: () => Navigator.push(
                            context,

                            AppRoutes.page(const ReportFormScreen()),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),

              if (MediaQuery.of(context).size.width > 760) ...[
                const SizedBox(width: 20),

                Expanded(
                  flex: 2,

                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(16),

                    child: Image.asset(
                      'assets/images/cacao-hero.png',

                      height: 170,

                      fit: BoxFit.cover,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),

        const SizedBox(height: 26),

        SectionHeading(
          title: 'Overview',

          subtitle: 'Summary of your cacao classification activity.',

          trailing: Text(
            fmtDate(DateTime.now()),

            style: const TextStyle(color: Colors.white70, fontSize: 12),
          ),
        ),

        ResponsiveGrid(
          minWidth: 240,

          children: [
            StatCard(
              label: 'Total Batches',

              icon: Icons.inventory_2_outlined,

              value: '$totalBatches',

              caption: 'Batch records stored in PostgreSQL',
            ),

            StatCard(
              label: 'AI Classifications',

              icon: Icons.image_search,

              value: '$totalRecords',

              caption: 'Results saved by the classification API',
            ),

            StatCard(
              label: 'Pending Records',

              icon: Icons.schedule,

              value: '$pending',

              caption: 'Batches awaiting classification',
            ),

            if (avgConfidence is num)
              StatCard(
                label: 'Average Confidence',

                icon: Icons.speed_outlined,

                value: '${(avgConfidence * 100).toStringAsFixed(1)}%',

                caption: 'Server-side mean across your classifications',
              ),
          ],
        ),

        const SizedBox(height: 26),

        _FermentationDonutCard(trends: trends, totalRecords: totalRecords),

        const SizedBox(height: 26),

        ResponsiveGrid(
          minWidth: 460,

          children: [
            SurfaceCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,

                children: [
                  const SectionHeading(
                    compact: true,

                    title: 'Fermentation Categories',

                    subtitle: 'Classification stages supported by the system.',
                  ),

                  for (final c in cats)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),

                      child: Row(
                        children: [
                          ClipRRect(
                            borderRadius: BorderRadius.circular(10),

                            child: Image.asset(
                              'assets/images/${c.$3}',

                              width: 54,

                              height: 54,

                              fit: BoxFit.cover,
                            ),
                          ),

                          const SizedBox(width: 12),

                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,

                              children: [
                                Text(
                                  c.$1,

                                  style: TextStyle(
                                    fontWeight: FontWeight.w800,

                                    color: p.text,
                                  ),
                                ),

                                Text(
                                  c.$2,

                                  style: TextStyle(
                                    fontSize: 11.5,

                                    color: p.muted,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),

            SurfaceCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,

                children: [
                  SectionHeading(
                    compact: true,

                    title: 'Recent Batch Activity',

                    subtitle: 'Your latest batch records.',

                    trailing: TextButton(
                      onPressed: () => goTo(2),

                      child: const Text('View All'),
                    ),
                  ),

                  if (batches.isEmpty)
                    const EmptyNote(
                      'No batch records yet. Submit a cacao batch to get started.',
                    )
                  else
                    for (final b in batches.take(4)) RecordTile(batch: b),
                ],
              ),
            ),

            TrendsCard(trends: trends, totalRecords: totalRecords),
          ],
        ),
      ],
    );
  }
}

class _FermentationDonutCard extends StatelessWidget {
  final Map<String, dynamic>? trends;

  final int totalRecords;

  const _FermentationDonutCard({
    required this.trends,

    required this.totalRecords,
  });

  static const _colors = [
    Color(0xFFB77945),

    Color(0xFF8B6AAB),

    Color(0xFF39866B),

    Color(0xFFCB9146),
  ];

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);

    final stages = (trends?['stages'] as List? ?? const [])
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();

    final values = stages.map((s) {
      final value = s['count'];

      return value is num ? value.toDouble() : 0.0;
    }).toList();

    final total = values.fold<double>(0, (a, b) => a + b);

    return SurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,

        children: [
          SectionHeading(
            compact: true,

            title: 'Fermentation Distribution',

            subtitle: 'Breakdown of your actual AI classifications.',
          ),

          const SizedBox(height: 22),

          if (stages.isEmpty || total <= 0)
            const EmptyNote('No classification data available yet.')
          else
            LayoutBuilder(
              builder: (context, constraints) {
                final compact = constraints.maxWidth < 420;

                final chart = SizedBox(
                  width: 190,

                  height: 190,

                  child: CustomPaint(
                    painter: _DonutPainter(
                      values: values,

                      colors: _colors,

                      background: p.border,
                    ),

                    child: Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,

                        children: [
                          Text(
                            '${total.toInt()}',

                            style: TextStyle(
                              fontSize: 27,

                              fontWeight: FontWeight.w900,

                              color: p.text,
                            ),
                          ),

                          Text(
                            'Classifications',

                            style: TextStyle(fontSize: 11, color: p.muted),
                          ),
                        ],
                      ),
                    ),
                  ),
                );

                final legend = Column(
                  crossAxisAlignment: CrossAxisAlignment.start,

                  children: [
                    for (int i = 0; i < stages.length; i++)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 14),

                        child: Row(
                          children: [
                            Container(
                              width: 11,

                              height: 11,

                              decoration: BoxDecoration(
                                color: _colors[i % _colors.length],

                                shape: BoxShape.circle,
                              ),
                            ),

                            const SizedBox(width: 9),

                            Expanded(
                              child: Text(
                                stageName('${stages[i]['stage']}'),

                                style: TextStyle(
                                  color: p.text,

                                  fontSize: 12,

                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),

                            Text(
                              '${values[i].toInt()}',

                              style: TextStyle(
                                color: p.text,

                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                );

                if (compact) {
                  return Column(
                    children: [chart, const SizedBox(height: 24), legend],
                  );
                }

                return Row(
                  children: [
                    chart,

                    const SizedBox(width: 28),

                    Expanded(child: legend),
                  ],
                );
              },
            ),
        ],
      ),
    );
  }
}

class _DonutPainter extends CustomPainter {
  final List<double> values;

  final List<Color> colors;

  final Color background;

  _DonutPainter({
    required this.values,

    required this.colors,

    required this.background,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);

    final radius = size.width / 2 - 10;

    final rect = Rect.fromCircle(center: center, radius: radius);

    final total = values.fold<double>(0, (a, b) => a + b);

    final backgroundPaint = Paint()
      ..color = background
      ..style = PaintingStyle.stroke
      ..strokeWidth = 22;

    canvas.drawCircle(center, radius, backgroundPaint);

    if (total <= 0) return;

    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 22
      ..strokeCap = StrokeCap.butt;

    double start = -1.5708;

    for (int i = 0; i < values.length; i++) {
      if (values[i] <= 0) continue;

      final sweep = (values[i] / total) * 6.283185;

      paint.color = colors[i % colors.length];

      canvas.drawArc(rect, start, sweep, false, paint);

      start += sweep;
    }
  }

  @override
  bool shouldRepaint(covariant _DonutPainter oldDelegate) {
    return oldDelegate.values != values ||
        oldDelegate.colors != colors ||
        oldDelegate.background != background;
  }
}

// ---------------- Classify ----------------

class _Classify extends ConsumerStatefulWidget {
  final void Function(int) goTo;

  const _Classify({required this.goTo});

  @override
  ConsumerState<_Classify> createState() => _ClassifyState();
}

class _ClassifyState extends ConsumerState<_Classify> {
  final _name = TextEditingController();

  final _notes = TextEditingController();

  Uint8List? _bytes;

  String? _fileName;

  int _size = 0;

  String _message = '';

  bool _isError = false;

  bool _busy = false;

  /// The payload the backend answered with, straight out of [*CacaoApi*.classify].

  Map<String, dynamic>? _result;

  String? _draftId;

  @override
  void dispose() {
    _name.dispose();

    _notes.dispose();

    super.dispose();
  }

  void _msg(String m, {bool error = false}) => setState(() {
    _message = m;

    _isError = error;
  });

  void _clearDraft() {
    if (_draftId == null && _result == null) return;

    setState(() {
      _draftId = null;

      _result = null;
    });
  }

  String _fmtSize(int b) => b < 1024 * 1024
      ? '${(b / 1024).toStringAsFixed(1)} KB'
      : '${(b / (1024 * 1024)).toStringAsFixed(2)} MB';

  /// Part C's `ImagePickerButton` - the single path every way of getting a

  /// photo in (camera or gallery) takes, so validation cannot be bypassed by

  /// choosing one entry point over the other.

  Future<void> _pick(ImageSource source) async {
    try {
      final picked = await pickCacaoImage(source);

      if (picked == null) return; // user cancelled - not a failure

      setState(() {
        _draftId = null;

        _result = null;

        _bytes = picked.bytes;

        _fileName = picked.fileName;

        _size = picked.size;
      });

      _msg('Image ready for submission.');
    } on ImagePickException catch (error) {
      _msg(error.message, error: true);
    } catch (_) {
      _msg('Could not read that image. Please try another one.', error: true);
    }
  }

  void _remove() {
    setState(() {
      _draftId = null;

      _result = null;

      _bytes = null;

      _fileName = null;

      _size = 0;
    });

    _msg('Selected image removed.');
  }

  String _stageLabel(String raw) => stageName(raw);

  Future<void> _analyze() async {
    final name = _name.text.trim();

    if (name.isEmpty) return _msg('Please enter a batch name.', error: true);

    final bytes = _bytes;

    if (bytes == null) {
      return _msg('Please choose a valid cacao photo.', error: true);
    }

    setState(() {
      _busy = true;

      _result = null;

      _draftId = null;
    });

    _msg('Analyzing cacao photo using CNN and AI...');

    try {
      final result = await CacaoApi.analyze(
        bytes: bytes,

        fileName: _fileName ?? 'cut-test.jpg',

        batchName: name,

        notes: _notes.text.trim(),
      );

      if (!mounted) return;

      final draftId = result['draft_id']?.toString();

      if (draftId == null || draftId.isEmpty) {
        throw const ApiException(
          'Analysis completed, but no draft ID was returned.',
        );
      }

      setState(() {
        _busy = false;

        _result = result;

        _draftId = draftId;
      });

      _msg('Analysis complete! Review the quality notes and recommendation.');
    } on ApiException catch (exc) {
      if (!mounted) return;

      setState(() => _busy = false);

      _msg(exc.message, error: true);
    } catch (_) {
      if (!mounted) return;

      setState(() => _busy = false);

      _msg('Could not analyze this photo. Please try again.', error: true);
    }
  }

  Future<void> _submitAnalysis() async {
    final draftId = _draftId;

    if (draftId == null || draftId.isEmpty) {
      return _msg('Please analyze the cacao photo first.', error: true);
    }

    setState(() => _busy = true);

    _msg('Saving your reviewed analysis...');

    try {
      final saved = await CacaoApi.submitAnalysis(draftId: draftId);

      if (!mounted) return;

      final merged = <String, dynamic>{...?_result, ...saved};

      final stage = '${merged['predicted_class'] ?? ''}';

      final confidence = merged['confidence'];

      ref.invalidate(serverBatchesProvider);

      ref.invalidate(trendsProvider);

      ref
          .read(activityProvider.notifier)
          .log(
            'Cacao batch submitted',

            '${_name.text.trim()} -> ${_stageLabel(stage)}'
                '${confidence is num ? ' · ${(confidence * 100).toStringAsFixed(1)}%' : ''}',
          );

      setState(() {
        _busy = false;

        _draftId = null;

        _result = merged;
      });

      _msg('Batch successfully saved to your history.');
    } on ApiException catch (exc) {
      if (!mounted) return;

      setState(() => _busy = false);

      _msg(exc.message, error: true);
    } catch (_) {
      if (!mounted) return;

      setState(() => _busy = false);

      _msg('Could not save the analysis. Please try again.', error: true);
    }
  }

  Widget _resultCard(Pal p) {
    final result = _result;

    final stage = result == null ? null : '${result['predicted_class']}';

    final confidence = result != null && result['confidence'] is num
        ? (result['confidence'] as num).toDouble()
        : null;

    final imageUrl = '${result?['image_url'] ?? ''}';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,

      children: [
        Text(
          'Classification Result',

          style: TextStyle(
            fontSize: 18,

            fontWeight: FontWeight.w800,

            color: p.text,
          ),
        ),

        Text(
          _draftId == null ? 'CNN classification and AI quality assessment.' : 'Preview only. Review this AI analysis before saving the batch.',

          style: TextStyle(fontSize: 12, color: p.muted),
        ),

        const SizedBox(height: 16),

        if (result == null)
          Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 24),

              child: Column(
                children: [
                  Icon(Icons.find_in_page_outlined, size: 44, color: p.muted),

                  const SizedBox(height: 8),

                  Text(
                    'No Result Available',

                    style: TextStyle(
                      fontWeight: FontWeight.w800,

                      color: p.text,
                    ),
                  ),

                  const SizedBox(height: 4),

                  Text(
                    'Analyze a cacao photo to preview its fermentation stage and AI quality assessment.',

                    textAlign: TextAlign.center,

                    style: TextStyle(fontSize: 12, color: p.muted),
                  ),
                ],
              ),
            ),
          )
        else ...[
          Container(
            width: double.infinity,

            padding: const EdgeInsets.all(16),

            decoration: BoxDecoration(
              color: p.soft,

              borderRadius: BorderRadius.circular(16),

              border: Border.all(color: p.border),
            ),

            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,

              children: [
                Text(
                  'FERMENTATION STAGE',

                  style: TextStyle(
                    fontSize: 11,

                    letterSpacing: 1.1,

                    fontWeight: FontWeight.w800,

                    color: p.muted,
                  ),
                ),

                Text(
                  _stageLabel(stage!),

                  style: TextStyle(
                    fontSize: 22,

                    fontWeight: FontWeight.w900,

                    color: p.text,
                  ),
                ),

                if (confidence != null) ...[
                  const SizedBox(height: 8),

                  LinearProgressIndicator(
                    value: confidence.clamp(0.0, 1.0),

                    minHeight: 6,

                    backgroundColor: p.border,

                    color: p.accent,
                  ),

                  const SizedBox(height: 4),

                  Text(
                    'Confidence ${(confidence * 100).toStringAsFixed(1)}%',

                    style: TextStyle(fontSize: 12, color: p.muted),
                  ),
                ],
              ],
            ),
          ),

          if ('${result['quality_notes'] ?? ''}'.isNotEmpty) ...[
            const SizedBox(height: 14),

            DetailRow('Quality notes', '${result['quality_notes']}'),
          ],

          if ('${result['recommendation'] ?? ''}'.isNotEmpty) ...[
            const SizedBox(height: 8),

            DetailRow('Recommendation', '${result['recommendation']}'),
          ],

          if (imageUrl.isNotEmpty) ...[
            const SizedBox(height: 8),

            DetailRow('Stored photo', imageUrl),
          ],

          if ('${result['engine'] ?? ''}'.isNotEmpty) ...[
            const SizedBox(height: 8),

            DetailRow('Inference engine', '${result['engine']}'),
          ],
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,

      children: [
        const SectionHeading(
          title: 'Classify Cacao Beans',

          subtitle: 'Upload a cut-test photo to submit it for classification.',
        ),

        ResponsiveGrid(
          minWidth: 460,

          children: [
            SurfaceCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,

                children: [
                  Text(
                    'Photo Submission',

                    style: TextStyle(
                      fontSize: 18,

                      fontWeight: FontWeight.w800,

                      color: p.text,
                    ),
                  ),

                  Text(
                    'Provide your batch information and cacao image.',

                    style: TextStyle(fontSize: 12, color: p.muted),
                  ),

                  const SizedBox(height: 16),

                  TextField(
                    controller: _name,

                    onChanged: (_) => _clearDraft(),

                    maxLength: 80,

                    decoration: const InputDecoration(
                      labelText: 'Batch Name *',

                      hintText: 'e.g. Cacao Batch 001',

                      border: OutlineInputBorder(),
                    ),
                  ),

                  const SizedBox(height: 10),

                  TextField(
                    controller: _notes,

                    onChanged: (_) => _clearDraft(),

                    maxLines: 3,

                    decoration: const InputDecoration(
                      labelText: 'Batch Notes (optional)',

                      hintText: 'Add location or fermentation notes',

                      border: OutlineInputBorder(),
                    ),
                  ),

                  const SizedBox(height: 14),

                  InkWell(
                    onTap: () => _pick(ImageSource.gallery),

                    borderRadius: BorderRadius.circular(16),

                    child: Container(
                      width: double.infinity,

                      padding: const EdgeInsets.all(22),

                      decoration: BoxDecoration(
                        color: p.soft,

                        borderRadius: BorderRadius.circular(16),

                        border: Border.all(color: p.border, width: 1.5),
                      ),

                      child: Column(
                        children: [
                          Icon(
                            Icons.cloud_upload_outlined,

                            size: 38,

                            color: p.accent,
                          ),

                          const SizedBox(height: 6),

                          Text(
                            'Upload Cut-Test Photo',

                            style: TextStyle(
                              fontWeight: FontWeight.w800,

                              color: p.text,
                            ),
                          ),

                          Text(
                            'Choose a clear image of the cut cacao beans.',

                            style: TextStyle(fontSize: 12, color: p.muted),
                          ),

                          Text(
                            'JPG or PNG · Maximum 10 MB',

                            style: TextStyle(fontSize: 11, color: p.muted),
                          ),

                          const SizedBox(height: 12),

                          // Part C names this screen "Upload / Capture Bean Photo", so

                          // both ways of getting a photo in are offered side by side

                          // rather than hiding capture behind the file dialog.
                          Row(
                            children: [
                              Expanded(
                                child: FilledButton.icon(
                                  onPressed: () => _pick(ImageSource.camera),

                                  icon: const Icon(
                                    Icons.photo_camera_outlined,

                                    size: 18,
                                  ),

                                  label: const Text('Capture Photo'),
                                ),
                              ),

                              const SizedBox(width: 10),

                              Expanded(
                                child: OutlinedButton.icon(
                                  onPressed: () => _pick(ImageSource.gallery),

                                  icon: const Icon(
                                    Icons.photo_library_outlined,

                                    size: 18,
                                  ),

                                  label: const Text('Choose Image'),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),

                  if (_bytes != null) ...[
                    const SizedBox(height: 12),

                    Row(
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(10),

                          child: Image.memory(
                            _bytes!,

                            width: 64,

                            height: 64,

                            fit: BoxFit.cover,
                          ),
                        ),

                        const SizedBox(width: 12),

                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,

                            children: [
                              Text(
                                _fileName ?? '',

                                maxLines: 1,

                                overflow: TextOverflow.ellipsis,

                                style: TextStyle(
                                  fontWeight: FontWeight.w800,

                                  color: p.text,
                                ),
                              ),

                              Text(
                                _fmtSize(_size),

                                style: TextStyle(fontSize: 11, color: p.muted),
                              ),
                            ],
                          ),
                        ),

                        IconButton(
                          onPressed: _remove,

                          icon: const Icon(Icons.close),
                        ),
                      ],
                    ),
                  ],

                  if (_message.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 10),

                      child: Text(
                        _message,

                        style: TextStyle(
                          fontSize: 12,

                          color: _isError ? AppColors.red : AppColors.green,
                        ),
                      ),
                    ),

                  const SizedBox(height: 14),

                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: _busy ? null : _analyze,

                          icon: const Icon(Icons.auto_awesome),

                          label: Text(
                            _busy ? 'Processing...' : 'Analyze First',
                          ),
                        ),
                      ),

                      const SizedBox(width: 10),

                      Expanded(
                        child: FilledButton.icon(
                          onPressed: _busy || _draftId == null
                              ? null
                              : _submitAnalysis,

                          icon: const Icon(Icons.save_outlined),

                          label: const Text('Submit Batch'),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),

            // Result panel, filled in by POST /api/classify.
            SurfaceCard(child: _resultCard(p)),
          ],
        ),

        // Part E + reflection Q2: what the queue is holding, said plainly.
        const SizedBox(height: 18),

        const _PendingQueuePanel(),
      ],
    );
  }
}

/// Shows every cut-test photo the classifier has not been able to take yet.

///

/// Activity 2, Part E asks that an unavailable inference service results in

/// uploads being "queued or clearly flagged as pending rather than silently

/// lost", and the reflection adds "show a clear offline/pending status to

/// the user". This is that status.

class _PendingQueuePanel extends ConsumerWidget {
  const _PendingQueuePanel();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = Pal.of(context);

    final queue = ref.watch(pendingUploadsProvider);

    if (queue.isEmpty) return const SizedBox.shrink();

    final waiting = queue.where((item) => !item.permanent).length;

    final rejected = queue.length - waiting;

    final unpersisted = queue.any((item) => !item.persisted);

    Future<void> retryNow() async {
      final submitted = await ref.read(pendingUploadsProvider.notifier).flush();

      if (submitted == 0) return;

      ref.invalidate(serverBatchesProvider);

      ref.invalidate(trendsProvider);

      ref
          .read(activityProvider.notifier)
          .log(
            'Pending uploads sent',

            '$submitted queued photo${submitted == 1 ? '' : 's'} '
                'classified once the service came back.',
          );
    }

    return SurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,

        children: [
          Row(
            children: [
              Icon(Icons.cloud_off_outlined, color: p.accent, size: 20),

              const SizedBox(width: 8),

              Expanded(
                child: Text(
                  'Pending Uploads',

                  style: TextStyle(
                    fontSize: 15,

                    fontWeight: FontWeight.w800,

                    color: p.text,
                  ),
                ),
              ),

              TextButton.icon(
                onPressed: queue.isEmpty ? null : retryNow,

                icon: const Icon(Icons.refresh, size: 18),

                label: const Text('Retry now'),
              ),
            ],
          ),

          Text(
            waiting == 0
                ? '$rejected photo${rejected == 1 ? '' : 's'} could not be '
                      'classified. Nothing has been deleted — review and discard '
                      'them below when you are ready.'
                : '$waiting photo${waiting == 1 ? '' : 's'} waiting for the '
                      'classifier.'
                      '${rejected > 0 ? ' $rejected more could not be read.' : ''} '
                      'They are kept here and retried automatically.',

            style: TextStyle(fontSize: 12, height: 1.5, color: p.muted),
          ),

          if (unpersisted)
            Padding(
              padding: const EdgeInsets.only(top: 6),

              child: Text(
                'This device has no room left to store them, so they will only '
                'survive until the app is closed.',

                style: TextStyle(
                  fontSize: 11,

                  height: 1.5,

                  color: AppColors.red,
                ),
              ),
            ),

          const SizedBox(height: 10),

          for (final item in queue)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),

              child: Container(
                padding: const EdgeInsets.all(12),

                decoration: BoxDecoration(
                  color: p.soft,

                  borderRadius: BorderRadius.circular(12),

                  border: Border.all(
                    color: item.permanent ? AppColors.red : p.border,
                  ),
                ),

                child: Row(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(8),

                      child: Image.memory(
                        item.imageBytes,

                        width: 42,

                        height: 42,

                        fit: BoxFit.cover,
                      ),
                    ),

                    const SizedBox(width: 12),

                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,

                        children: [
                          Text(
                            item.batchName,

                            maxLines: 1,

                            overflow: TextOverflow.ellipsis,

                            style: TextStyle(
                              fontWeight: FontWeight.w800,

                              fontSize: 13,

                              color: p.text,
                            ),
                          ),

                          Text(
                            item.permanent
                                ? 'Rejected: ${item.lastError ?? 'could not be read'}'
                                : 'Waiting · attempt ${item.attempts}'
                                      '${item.lastError == null ? '' : ' · ${item.lastError}'}',

                            maxLines: 2,

                            overflow: TextOverflow.ellipsis,

                            style: TextStyle(
                              fontSize: 11,

                              height: 1.4,

                              color: item.permanent ? AppColors.red : p.muted,
                            ),
                          ),
                        ],
                      ),
                    ),

                    IconButton(
                      tooltip: 'Discard this photo',

                      onPressed: () => ref
                          .read(pendingUploadsProvider.notifier)
                          .discard(item.id),

                      icon: const Icon(Icons.delete_outline, size: 20),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

// ---------------- History ----------------

class _History extends ConsumerWidget {
  const _History();

  Future<void> _confirmDelete(
    BuildContext context,

    WidgetRef ref,

    Batch b,
  ) async {
    final ok = await showDialog<bool>(
      context: context,

      builder: (c) => AlertDialog(
        title: const Text('Delete batch?'),

        content: Text(
          'Remove "${b.name}" and its classification records from the server?',
        ),

        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),

            child: const Text('Cancel'),
          ),

          TextButton(
            onPressed: () => Navigator.pop(c, true),

            child: const Text('Delete'),
          ),
        ],
      ),
    );

    if (ok != true) return;

    final id = int.tryParse(b.id);

    if (id == null) return;

    try {
      await CacaoApi.deleteBatch(id);

      ref.invalidate(serverBatchesProvider);

      ref.invalidate(trendsProvider);
    } on ApiException catch (exc) {
      if (!context.mounted) return;

      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(exc.message)));
    }
  }

  /// Opens one batch with every classification record it holds

  /// (`GET /api/batches/{id}`), so the recommendation of an old test can

  /// still be read. Delete stays available from here.

  Future<void> _openDetail(BuildContext context, WidgetRef ref, Batch b) async {
    final id = int.tryParse(b.id);

    if (id == null) return;

    final action = await showDialog<String>(
      context: context,

      builder: (c) => AlertDialog(
        title: Text(b.name),

        content: SizedBox(
          width: 460,

          child: FutureBuilder<Map<String, dynamic>>(
            future: CacaoApi.fetchBatchDetail(id),

            builder: (c, snap) {
              if (snap.connectionState != ConnectionState.done) {
                return const Padding(
                  padding: EdgeInsets.all(24),

                  child: Center(child: CircularProgressIndicator()),
                );
              }

              if (snap.hasError) return Text('${snap.error}');

              final data = snap.data ?? const <String, dynamic>{};

              final raw =
                  data['records'] ??
                  data['classifications'] ??
                  data['classification_records'];

              final records = raw is List
                  ? raw
                        .whereType<Map>()
                        .map((e) => Map<String, dynamic>.from(e))
                        .toList()
                  : <Map<String, dynamic>>[];

              if (records.isEmpty) {
                return const Text('No classification records in this batch.');
              }

              return SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,

                  children: [
                    for (final r in records) ...[
                      Text(
                        stageName(
                          '${r['predicted_class'] ?? r['label'] ?? r['stage'] ?? ''}',
                        ),

                        style: const TextStyle(
                          fontSize: 18,

                          fontWeight: FontWeight.w800,
                        ),
                      ),

                      if (r['confidence'] is num)
                        Text(
                          'Confidence ${((r['confidence'] as num) * 100).toStringAsFixed(1)}%',
                        ),

                      if ('${r['image_url'] ?? ''}'.isNotEmpty) ...[
                        const SizedBox(height: 8),

                        ClipRRect(
                          borderRadius: BorderRadius.circular(10),

                          child: Image.network(
                            '$kApiBaseUrl${r['image_url']}',

                            height: 140,

                            fit: BoxFit.cover,

                            errorBuilder: (_, _, _) => const SizedBox.shrink(),
                          ),
                        ),
                      ],

                      if ('${r['quality_notes'] ?? ''}'.isNotEmpty) ...[
                        const SizedBox(height: 8),

                        DetailRow('Quality notes', '${r['quality_notes']}'),
                      ],

                      if ('${r['recommendation'] ?? ''}'.isNotEmpty) ...[
                        const SizedBox(height: 8),

                        DetailRow('Recommendation', '${r['recommendation']}'),
                      ],

                      const Divider(height: 24),
                    ],
                  ],
                ),
              );
            },
          ),
        ),

        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, 'delete'),

            child: const Text('Delete'),
          ),

          TextButton(
            onPressed: () => Navigator.pop(c),

            child: const Text('Close'),
          ),
        ],
      ),
    );

    if (action == 'delete' && context.mounted) {
      await _confirmDelete(context, ref, b);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(serverBatchesProvider);

    final batches = switch (async) {
      AsyncData(value: final list) => list,

      _ => const <Batch>[],
    };

    final error = async.error;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,

      children: [
        SectionHeading(
          title: 'Batch History',

          subtitle: 'Batch records stored in PostgreSQL.',

          trailing: OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              foregroundColor: Colors.white,

              side: const BorderSide(color: Colors.white54),
            ),

            icon: const Icon(Icons.refresh, size: 18),

            label: const Text('Refresh'),

            onPressed: () {
              ref.invalidate(serverBatchesProvider);

              ref.invalidate(trendsProvider);
            },
          ),
        ),

        SurfaceCard(
          child: async.isLoading
              ? const EmptyNote('Loading batch history from the server...')
              : error != null
              ? EmptyNote('$error')
              : batches.isEmpty
              ? const EmptyNote(
                  'No batch records found. Your submitted batches will appear here.',
                )
              : Column(
                  children: [
                    for (final b in batches)
                      RecordTile(
                        batch: b,

                        onTap: () => _openDetail(context, ref, b),
                      ),
                  ],
                ),
        ),
      ],
    );
  }
}

// ---------------- Profile ----------------

class _Profile extends StatelessWidget {
  final AppUser user;

  const _Profile({required this.user});

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);

    Widget row(String l, String v) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),

      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,

        children: [
          Text(l, style: TextStyle(color: p.muted, fontSize: 13)),

          Text(
            v,

            style: TextStyle(
              color: p.text,

              fontWeight: FontWeight.w800,

              fontSize: 13,
            ),
          ),
        ],
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,

      children: [
        const SectionHeading(
          title: 'My Profile',

          subtitle: 'Farmer account information.',
        ),

        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),

            child: SurfaceCard(
              child: Column(
                children: [
                  CircleAvatar(
                    radius: 38,

                    backgroundColor: AppColors.forest,

                    child: const Icon(
                      Icons.agriculture,

                      size: 36,

                      color: Colors.white,
                    ),
                  ),

                  const SizedBox(height: 12),

                  Text(
                    user.name,

                    style: TextStyle(
                      fontSize: 20,

                      fontWeight: FontWeight.w800,

                      color: p.text,
                    ),
                  ),

                  Text(user.email, style: TextStyle(color: p.muted)),

                  Divider(height: 28, color: p.border),

                  row('Account Role', user.role),

                  row('System', 'CacaoGradeAI'),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

