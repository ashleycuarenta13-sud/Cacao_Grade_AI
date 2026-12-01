import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import 'package:cacao/constants/app_constants.dart';
import 'package:cacao/models/models.dart';
import 'package:cacao/services/api_service.dart';
import 'package:cacao/theme.dart';

String fmtDate(DateTime d) => DateFormat('MMM d, y').format(d);

// Fermentation trend bars built from GET /api/trends.
class TrendsCard extends StatelessWidget {
  final Map<String, dynamic>? trends;
  final int totalRecords;

  const TrendsCard({
    super.key,
    required this.trends,
    required this.totalRecords,
  });

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);

    final stages = (trends?['stages'] as List? ?? const [])
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();

    Widget bar(Map<String, dynamic> s) {
      final count = (s['count'] ?? 0) as num;
      final avg = s['average_confidence'];

      final share = totalRecords > 0
          ? (count / totalRecords).clamp(0.0, 1.0)
          : 0.0;

      return Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Flexible(
                  child: Text(
                    stageName('${s['stage']}'),
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w800,
                      color: p.text,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Flexible(
                  child: Text(
                    '$count record${count == 1 ? '' : 's'}'
                    '${avg is num && count > 0 ? ' · ${(avg * 100).toStringAsFixed(0)}% avg' : ''}',
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.end,
                    style: TextStyle(fontSize: 11, color: p.muted),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 5),
            LinearProgressIndicator(
              value: share,
              minHeight: 6,
              backgroundColor: p.border,
              color: p.accent,
            ),
          ],
        ),
      );
    }

    return SurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SectionHeading(
            compact: true,
            title: 'Fermentation Trends',
            subtitle: 'Stage counts and confidence aggregated on the server.',
          ),
          if (trends == null)
            const EmptyNote('Trend data will appear once the backend responds.')
          else if (stages.isEmpty)
            const EmptyNote(
              'No classifications yet, so there is nothing to trend.',
            )
          else
            for (final s in stages) bar(s),
        ],
      ),
    );
  }
}

class ResponsiveGrid extends StatelessWidget {
  final List<Widget> children;
  final double minWidth;
  final double gap;

  const ResponsiveGrid({
    super.key,
    required this.children,
    this.minWidth = 240,
    this.gap = 16,
  });

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) {
        final maxCols = children.isEmpty ? 1 : children.length;

        final cols = (box.maxWidth / minWidth).floor().clamp(1, maxCols);

        final w = (box.maxWidth - gap * (cols - 1)) / cols;

        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: children.map((e) => SizedBox(width: w, child: e)).toList(),
        );
      },
    );
  }
}

class SurfaceCard extends StatelessWidget {
  final Widget child;
  final EdgeInsets padding;

  const SurfaceCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(22),
  });

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);

    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: p.card,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: p.border),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: p.dark ? 0.12 : 0.04),
            blurRadius: 22,
            offset: const Offset(0, 5),
          ),
        ],
      ),
      child: child,
    );
  }
}

class SectionHeading extends StatelessWidget {
  final String title;
  final String subtitle;
  final Widget? trailing;
  final bool compact;

  const SectionHeading({
    super.key,
    required this.title,
    required this.subtitle,
    this.trailing,
    this.compact = false,
  });

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);

    return Padding(
      padding: EdgeInsets.only(bottom: compact ? 14 : 18),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: compact ? 16 : 20,
                    fontWeight: FontWeight.w800,
                    color: p.text,
                  ),
                ),
                const SizedBox(height: 3),
                Text(subtitle, style: TextStyle(fontSize: 12, color: p.muted)),
              ],
            ),
          ),
          if (trailing != null) ...[const SizedBox(width: 12), trailing!],
        ],
      ),
    );
  }
}

class StatCard extends StatelessWidget {
  final String label;
  final IconData icon;
  final String value;
  final String caption;

  const StatCard({
    super.key,
    required this.label,
    required this.icon,
    required this.value,
    required this.caption,
  });

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);

    return SurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: p.muted,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Icon(icon, size: 20, color: p.accent),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            value,
            style: TextStyle(
              fontSize: 30,
              fontWeight: FontWeight.w800,
              color: p.text,
            ),
          ),
          const SizedBox(height: 2),
          Text(caption, style: TextStyle(fontSize: 11, color: p.muted)),
        ],
      ),
    );
  }
}

class StatusBadge extends StatelessWidget {
  final String status;
  final bool adminContrast;

  const StatusBadge(this.status, {super.key, this.adminContrast = false});

  @override
  Widget build(BuildContext context) {
    final normalized = status.trim().toLowerCase();
    final p = Pal.of(context);
    final c =
        {'classified', 'verified', 'active', 'completed'}.contains(normalized)
        ? AppColors.green
        : {'flagged', 'inactive', 'rejected', 'failed'}.contains(normalized)
        ? AppColors.red
        : AppColors.amber;
    final foreground = !adminContrast
        ? c
        : p.dark
        ? {'classified', 'verified', 'active', 'completed'}.contains(normalized)
              ? const Color(0xFFA7D39B)
              : {
                  'flagged',
                  'inactive',
                  'rejected',
                  'failed',
                }.contains(normalized)
              ? const Color(0xFFFF9C92)
              : AppColors.gold
        : {'classified', 'verified', 'active', 'completed'}.contains(normalized)
        ? const Color(0xFF3B6334)
        : {'flagged', 'inactive', 'rejected', 'failed'}.contains(normalized)
        ? const Color(0xFF8F302A)
        : const Color(0xFF795000);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: c.withValues(alpha: adminContrast && p.dark ? 0.24 : 0.16),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        status,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w800,
          color: foreground,
        ),
      ),
    );
  }
}

/// Restrained, distinct styling for the three issue-report review states.
///
/// The regular [StatusBadge] is tuned for batch classification states; issue
/// reports have a smaller, calmer pill so they read well in compact lists.
class IssueReportStatusBadge extends StatelessWidget {
  final String status;

  const IssueReportStatusBadge(this.status, {super.key});

  @override
  Widget build(BuildContext context) {
    final normalized = status.trim().toLowerCase();
    final color = switch (normalized) {
      'open' => AppColors.amber,
      'in progress' => AppColors.violet,
      'resolved' => AppColors.green,
      _ => AppColors.brown700,
    };

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 6),
          Text(
            status,
            style: TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w800,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}

class EmptyNote extends StatelessWidget {
  final String message;

  const EmptyNote(this.message, {super.key});

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 26, horizontal: 8),
      child: Center(
        child: Text(
          message,
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 12, color: p.muted, height: 1.6),
        ),
      ),
    );
  }
}

class RecordTile extends StatelessWidget {
  final Batch batch;
  final VoidCallback? onTap;

  const RecordTile({super.key, required this.batch, this.onTap});

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: p.soft,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: p.border),
        ),
        child: Row(
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: p.card,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(
                batch.status == 'Classified' ? Icons.task_alt : Icons.schedule,
                size: 20,
                color: p.accent,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    batch.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 13,
                      color: p.text,
                    ),
                  ),
                  Text(
                    '${batch.fileName.isEmpty ? 'Image unavailable' : batch.fileName} · ${fmtDate(batch.createdAt)}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 11, color: p.muted),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            StatusBadge(batch.status),
          ],
        ),
      ),
    );
  }
}

class PrimaryButton extends StatelessWidget {
  final String label;
  final IconData? icon;
  final VoidCallback? onPressed;

  const PrimaryButton({
    super.key,
    required this.label,
    this.icon,
    this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);

    return FilledButton(
      onPressed: onPressed,
      style: FilledButton.styleFrom(
        backgroundColor: p.dark ? AppColors.gold : AppColors.violet,
        foregroundColor: p.dark ? AppColors.brown950 : Colors.white,
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        textStyle: const TextStyle(fontWeight: FontWeight.w800),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[Icon(icon, size: 18), const SizedBox(width: 8)],
          Flexible(child: Text(label)),
        ],
      ),
    );
  }
}

class DetailRow extends StatelessWidget {
  final String label;
  final String? value;

  const DetailRow(this.label, this.value, {super.key});

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);

    final v = (value == null || value!.trim().isEmpty)
        ? 'Not provided'
        : value!;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label.toUpperCase(),
            style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w800,
              letterSpacing: .6,
              color: p.muted,
            ),
          ),
          const SizedBox(height: 2),
          Text(v, style: TextStyle(fontSize: 13, color: p.text)),
        ],
      ),
    );
  }
}

Future<void> showDetailsDialog(
  BuildContext context,
  String title,
  List<DetailRow> rows, {
  Widget? header,
  String? sectionTitle,
}) {
  final p = Pal.of(context);

  return showDialog(
    context: context,
    builder: (dialogContext) => Dialog(
      backgroundColor: p.card,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: Padding(
          padding: const EdgeInsets.all(22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      title,
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        color: p.text,
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.of(dialogContext).pop(),
                    icon: Icon(Icons.close, color: p.text),
                  ),
                ],
              ),
              Flexible(
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (header != null) ...[
                        header,
                        const SizedBox(height: 18),
                      ],
                      if (sectionTitle != null) ...[
                        Text(
                          sectionTitle,
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w800,
                            color: p.text,
                          ),
                        ),
                        const SizedBox(height: 4),
                      ],
                      ...rows,
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

/// Opens the admin batch dialog with the photo attached to that exact batch.
///
/// The image URL is resolved through the existing authenticated batch-detail
/// endpoint. The loader is injectable so the preview can be tested without a
/// live backend.
Future<void> showBatchDetailsDialog(
  BuildContext context,
  Batch batch, {
  Future<String?> Function(Batch)? imageUrlLoader,
}) {
  return showDetailsDialog(
    context,
    'Batch Record Details',
    batchDetailRows(batch, includeAiNotes: true),
    header: BatchImagePreview(batch: batch, imageUrlLoader: imageUrlLoader),
    sectionTitle: 'Batch Information',
  );
}

/// Finds the newest stored photo path in `GET /api/batches/{id}`.
Future<String?> fetchBatchImageUrl(Batch batch) async {
  final id = int.tryParse(batch.id.trim());
  if (id == null) return null;

  final detail = await CacaoApi.fetchBatchDetail(id);
  final records = detail['records'];
  if (records is! List) return null;

  for (final record in records) {
    if (record is! Map) continue;
    final path = '${record['image_url'] ?? ''}'.trim();
    if (path.isNotEmpty) return path;
  }
  return null;
}

String _resolveBatchImageUrl(String path) {
  final value = path.trim();
  if (value.startsWith('http://') || value.startsWith('https://')) {
    return value;
  }
  if (value.startsWith('/')) return '$kApiBaseUrl$value';
  return '$kApiBaseUrl/$value';
}

/// Batch-specific image preview with loading, missing, and error states.
class BatchImagePreview extends StatefulWidget {
  final Batch batch;
  final Future<String?> Function(Batch)? imageUrlLoader;

  const BatchImagePreview({
    super.key,
    required this.batch,
    this.imageUrlLoader,
  });

  @override
  State<BatchImagePreview> createState() => _BatchImagePreviewState();
}

class _BatchImagePreviewState extends State<BatchImagePreview> {
  late final Future<String?> _imageUrlFuture;

  @override
  void initState() {
    super.initState();
    _imageUrlFuture = (widget.imageUrlLoader ?? fetchBatchImageUrl)(
      widget.batch,
    );
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<String?>(
      future: _imageUrlFuture,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const _BatchImageFrame(
            child: _BatchImageStatus(
              icon: Icons.image_outlined,
              label: 'Loading image…',
              subtitle: 'Fetching the photo attached to this batch.',
            ),
          );
        }

        if (snapshot.hasError ||
            !snapshot.hasData ||
            snapshot.data!.trim().isEmpty) {
          return const _BatchImageFrame(
            child: _BatchImageStatus(
              icon: Icons.image_not_supported_outlined,
              label: 'Image not available',
              subtitle: 'The batch details can still be reviewed below.',
            ),
          );
        }

        return _BatchNetworkImage(url: _resolveBatchImageUrl(snapshot.data!));
      },
    );
  }
}

class _BatchImageFrame extends StatelessWidget {
  final Widget child;

  const _BatchImageFrame({required this.child});

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);

    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 150, maxHeight: 200),
      child: AspectRatio(
        aspectRatio: 1.6,
        child: Container(
          width: double.infinity,
          decoration: BoxDecoration(
            color: p.soft,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: p.border),
          ),
          clipBehavior: Clip.antiAlias,
          child: child,
        ),
      ),
    );
  }
}

class _BatchImageStatus extends StatelessWidget {
  final IconData icon;
  final String label;
  final String subtitle;

  const _BatchImageStatus({
    required this.icon,
    required this.label,
    required this.subtitle,
  });

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);

    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 26, color: p.muted),
            const SizedBox(height: 8),
            Text(
              label,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: p.text,
              ),
            ),
            const SizedBox(height: 3),
            Text(
              subtitle,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 10.5, color: p.muted),
            ),
          ],
        ),
      ),
    );
  }
}

class _BatchNetworkImage extends StatelessWidget {
  final String url;

  const _BatchNetworkImage({required this.url});

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: 'Enlarge batch image',
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: () => showBatchImagePreview(context, url),
          child: Image.network(
            url,
            fit: BoxFit.contain,
            filterQuality: FilterQuality.high,
            loadingBuilder: (context, child, progress) {
              if (progress == null) return child;
              final expected = progress.expectedTotalBytes;
              return Center(
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  value: expected == null
                      ? null
                      : progress.cumulativeBytesLoaded / expected,
                ),
              );
            },
            errorBuilder: (_, _, _) => const _BatchImageStatus(
              icon: Icons.broken_image_outlined,
              label: 'Image not available',
              subtitle: 'The uploaded photo could not be loaded.',
            ),
          ),
        ),
      ),
    );
  }
}

/// Opens the enlarged, proportions-preserving batch image overlay.
Future<void> showBatchImagePreview(BuildContext context, String url) {
  final p = Pal.of(context);

  return showDialog(
    context: context,
    builder: (previewContext) => Dialog(
      backgroundColor: p.card,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: 900,
          maxHeight: MediaQuery.of(previewContext).size.height * 0.85,
        ),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Batch Image',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        color: p.text,
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.of(previewContext).pop(),
                    icon: Icon(Icons.close, color: p.text),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Flexible(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: Container(
                    color: p.soft,
                    child: Image.network(
                      url,
                      fit: BoxFit.contain,
                      filterQuality: FilterQuality.high,
                      loadingBuilder: (context, child, progress) {
                        if (progress == null) return child;
                        final expected = progress.expectedTotalBytes;
                        return Center(
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            value: expected == null
                                ? null
                                : progress.cumulativeBytesLoaded / expected,
                          ),
                        );
                      },
                      errorBuilder: (_, _, _) => const _BatchImageStatus(
                        icon: Icons.broken_image_outlined,
                        label: 'Image not available',
                        subtitle: 'The uploaded photo could not be loaded.',
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

List<DetailRow> batchDetailRows(Batch b, {bool includeAiNotes = false}) {
  final rows = <DetailRow>[
    DetailRow('Batch Name', b.name),
    DetailRow('Batch ID', b.id),
    DetailRow('Image Filename', b.fileName),
    DetailRow('Date Submitted', fmtDate(b.createdAt)),
    DetailRow('Fermentation Classification', b.stageLabel),
    DetailRow('Status', b.status),
    DetailRow('Prediction Confidence', b.confidenceLabel),
  ];

  // These come from the classification record, never from a farmer input.
  if (includeAiNotes && (b.qualityNotes ?? '').trim().isNotEmpty) {
    rows.add(DetailRow('AI Quality Notes', b.qualityNotes ?? ''));
  }
  if (includeAiNotes && (b.recommendation ?? '').trim().isNotEmpty) {
    rows.add(DetailRow('AI Recommendation', b.recommendation ?? ''));
  }

  return rows;
}

// Search + status filter + table.
// Used by the farmer and admin batch pages.
class BatchBrowser extends StatefulWidget {
  final List<Batch> batches;
  final void Function(Batch) onView;
  final bool adminTableLayout;

  const BatchBrowser({
    super.key,
    required this.batches,
    required this.onView,
    this.adminTableLayout = false,
  });

  @override
  State<BatchBrowser> createState() => _BatchBrowserState();
}

class _BatchBrowserState extends State<BatchBrowser> {
  String _q = '';
  String _status = 'all';
  String _classification = 'all';
  DateTime? _startDate;
  DateTime? _endDate;
  int _page = 0;
  final ScrollController _tableScrollController = ScrollController();

  static const _pageSize = 10;
  static const _statusOptions = ['Classified', 'Pending'];

  @override
  void dispose() {
    _tableScrollController.dispose();
    super.dispose();
  }

  static String _stageKey(String raw) => raw
      .trim()
      .toLowerCase()
      .replaceAll('-', '_')
      .replaceAll(RegExp(r'\s+'), '_');

  static bool _isCompletedBatch(Batch b) {
    final status = b.status.trim().toLowerCase();
    return b.recordCount > 0 &&
        !{'pending', 'failed', 'unclassified'}.contains(status) &&
        (b.stage ?? '').trim().isNotEmpty;
  }

  Widget _summaryCard(
    Pal p, {
    required IconData icon,
    required String label,
    required int value,
  }) {
    return SurfaceCard(
      padding: const EdgeInsets.all(14),
      child: Row(
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: AppColors.violet.withValues(alpha: p.dark ? .20 : .10),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(
              icon,
              size: 17,
              color: p.dark ? AppColors.gold : AppColors.violet,
            ),
          ),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 10.5, color: p.muted),
                ),
                const SizedBox(height: 2),
                Text(
                  '$value',
                  style: TextStyle(
                    fontSize: 19,
                    fontWeight: FontWeight.w800,
                    color: p.text,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _pickDate({required bool start}) async {
    final picked = await showDatePicker(
      context: context,
      initialDate: (start ? _startDate : _endDate) ?? DateTime.now(),
      firstDate: DateTime(2020),
      lastDate: DateTime.now().add(const Duration(days: 365)),
    );
    if (picked == null || !mounted) return;
    setState(() {
      if (start) {
        _startDate = picked;
      } else {
        _endDate = picked;
      }
      _page = 0;
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);

    Widget tableValue(
      String value, {
      required TextStyle style,
      int maxLines = 2,
    }) {
      final text = Text(
        value,
        maxLines: maxLines,
        overflow: TextOverflow.ellipsis,
        style: style,
      );
      if (!widget.adminTableLayout || value.trim().isEmpty) return text;
      return Tooltip(message: value, child: text);
    }

    final totalBatches = widget.batches.length;
    final classifiedBatches = widget.batches.where(_isCompletedBatch).length;
    final pendingBatches = widget.batches
        .where((b) => b.status.trim().toLowerCase() == 'pending')
        .length;
    final farmerCount = widget.batches
        .map((b) => b.farmer.trim())
        .where((name) => name.isNotEmpty)
        .toSet()
        .length;

    final stageOptions = <String>{
      for (final b in widget.batches)
        if ((b.stage ?? '').trim().isNotEmpty) _stageKey(b.stage!),
    }.toList()..sort((a, b) => stageName(a).compareTo(stageName(b)));
    final selectedStatus = _statusOptions.firstWhere(
      (status) => status.toLowerCase() == _status.trim().toLowerCase(),
      orElse: () => 'all',
    );
    final hasFilters =
        _q.trim().isNotEmpty ||
        selectedStatus != 'all' ||
        _classification != 'all' ||
        _startDate != null ||
        _endDate != null;

    final list = widget.batches.where((b) {
      final q = _q.toLowerCase();
      final matchesQuery =
          q.isEmpty ||
          b.name.toLowerCase().contains(q) ||
          b.id.toLowerCase().contains(q) ||
          b.farmer.toLowerCase().contains(q) ||
          b.fileName.toLowerCase().contains(q);
      final matchesStatus =
          selectedStatus == 'all' ||
          b.status.trim().toLowerCase() == selectedStatus.toLowerCase();
      final matchesClassification =
          _classification == 'all' ||
          _stageKey(b.stage ?? '') == _classification;
      final submitted = b.createdAt;
      final matchesStart =
          _startDate == null ||
          (submitted.year > _startDate!.year ||
              (submitted.year == _startDate!.year &&
                  (submitted.month > _startDate!.month ||
                      (submitted.month == _startDate!.month &&
                          submitted.day >= _startDate!.day))));
      final matchesEnd =
          _endDate == null ||
          (submitted.year < _endDate!.year ||
              (submitted.year == _endDate!.year &&
                  (submitted.month < _endDate!.month ||
                      (submitted.month == _endDate!.month &&
                          submitted.day <= _endDate!.day))));
      return matchesQuery &&
          matchesStatus &&
          matchesClassification &&
          matchesStart &&
          matchesEnd;
    }).toList();

    final pageCount = (list.length / _pageSize).ceil().clamp(1, 1 << 30);
    final effectivePage = _page.clamp(0, pageCount - 1);
    final start = effectivePage * _pageSize;
    final pageRows = list.skip(start).take(_pageSize).toList();

    Widget dateButton(DateTime? value, bool isStart) {
      return SizedBox(
        height: 46,
        child: OutlinedButton.icon(
          style: OutlinedButton.styleFrom(
            foregroundColor: p.text,
            side: BorderSide(color: p.border),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
            ),
          ),
          onPressed: () => _pickDate(start: isStart),
          icon: const Icon(Icons.date_range, size: 16),
          label: Text(
            value == null
                ? (isStart ? 'From Date' : 'To Date')
                : fmtDate(value),
          ),
        ),
      );
    }

    return SurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ResponsiveGrid(
            minWidth: 150,
            gap: 10,
            children: [
              _summaryCard(
                p,
                icon: Icons.inventory_2_outlined,
                label: 'Total Batch Records',
                value: totalBatches,
              ),
              _summaryCard(
                p,
                icon: Icons.check_circle_outline,
                label: 'Completed Classifications',
                value: classifiedBatches,
              ),
              _summaryCard(
                p,
                icon: Icons.hourglass_empty,
                label: 'Pending Classifications',
                value: pendingBatches,
              ),
              _summaryCard(
                p,
                icon: Icons.people_outline,
                label: 'Submitting Producers',
                value: farmerCount,
              ),
            ],
          ),
          const SizedBox(height: 16),
          LayoutBuilder(
            builder: (context, box) {
              final narrow = box.maxWidth < 860;
              return Wrap(
                spacing: 10,
                runSpacing: 12,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  SizedBox(
                    width: narrow ? box.maxWidth : 280,
                    height: 46,
                    child: TextField(
                      onChanged: (v) => setState(() {
                        _q = v;
                        _page = 0;
                      }),
                      decoration: InputDecoration(
                        prefixIcon: const Icon(Icons.search, size: 19),
                        hintText: 'Search batch name, ID, producer, or file',
                        isDense: true,
                        filled: true,
                        fillColor: p.soft.withValues(alpha: .55),
                        contentPadding: const EdgeInsets.symmetric(
                          vertical: 13,
                          horizontal: 14,
                        ),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(10),
                          borderSide: BorderSide(color: p.border),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(10),
                          borderSide: BorderSide(color: p.border),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(10),
                          borderSide: BorderSide(
                            color: AppColors.violet,
                            width: 1.5,
                          ),
                        ),
                      ),
                    ),
                  ),
                  SizedBox(
                    width: narrow ? box.maxWidth : 180,
                    height: 46,
                    child: DropdownButtonFormField<String>(
                      initialValue: stageOptions.contains(_classification)
                          ? _classification
                          : 'all',
                      isDense: true,
                      isExpanded: true,
                      decoration: InputDecoration(
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 12,
                        ),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(10),
                          borderSide: BorderSide(color: p.border),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(10),
                          borderSide: BorderSide(color: p.border),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(10),
                          borderSide: const BorderSide(
                            color: AppColors.violet,
                            width: 1.5,
                          ),
                        ),
                      ),
                      items: [
                        const DropdownMenuItem(
                          value: 'all',
                          child: Text('All Categories'),
                        ),
                        for (final stage in stageOptions)
                          DropdownMenuItem(
                            value: stage,
                            child: Text(
                              stageName(stage),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                      ],
                      onChanged: (v) => setState(() {
                        _classification = v ?? 'all';
                        _page = 0;
                      }),
                    ),
                  ),
                  SizedBox(
                    width: narrow ? box.maxWidth : 160,
                    height: 46,
                    child: DropdownButtonFormField<String>(
                      initialValue: selectedStatus,
                      isDense: true,
                      isExpanded: true,
                      decoration: InputDecoration(
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 12,
                        ),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(10),
                          borderSide: BorderSide(color: p.border),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(10),
                          borderSide: BorderSide(color: p.border),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(10),
                          borderSide: const BorderSide(
                            color: AppColors.violet,
                            width: 1.5,
                          ),
                        ),
                      ),
                      items: [
                        const DropdownMenuItem(
                          value: 'all',
                          child: Text('All Statuses'),
                        ),
                        for (final status in _statusOptions)
                          DropdownMenuItem(value: status, child: Text(status)),
                      ],
                      onChanged: (v) => setState(() {
                        _status = v ?? 'all';
                        _page = 0;
                      }),
                    ),
                  ),
                  dateButton(_startDate, true),
                  dateButton(_endDate, false),
                  if (hasFilters)
                    SizedBox(
                      height: 46,
                      child: TextButton.icon(
                        style: TextButton.styleFrom(foregroundColor: p.muted),
                        onPressed: () => setState(() {
                          _q = '';
                          _status = 'all';
                          _classification = 'all';
                          _startDate = null;
                          _endDate = null;
                          _page = 0;
                        }),
                        icon: const Icon(Icons.close, size: 15),
                        label: const Text('Clear Filters'),
                      ),
                    ),
                ],
              );
            },
          ),
          const SizedBox(height: 16),
          if (list.isEmpty)
            EmptyNote(
              hasFilters
                  ? 'No batches match the current filters.'
                  : 'No batch records found.',
            )
          else ...[
            LayoutBuilder(
              builder: (context, box) {
                // Keep header labels and badges readable; narrower viewports
                // scroll the table horizontally instead of squeezing columns.
                final minTableWidth = widget.adminTableLayout ? 1600.0 : 1320.0;
                final tableScroll = SingleChildScrollView(
                  controller: widget.adminTableLayout
                      ? _tableScrollController
                      : null,
                  scrollDirection: Axis.horizontal,
                  child: SizedBox(
                    width: box.maxWidth < minTableWidth
                        ? minTableWidth
                        : box.maxWidth,
                    child: DataTable(
                      headingRowColor: WidgetStateProperty.all(p.soft),
                      headingRowHeight: 44,
                      dataRowMinHeight: 60,
                      dataRowMaxHeight: 70,
                      horizontalMargin: 16,
                      columnSpacing: 14,
                      border: TableBorder(
                        horizontalInside: BorderSide(
                          color: p.border.withValues(alpha: .7),
                        ),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      headingTextStyle: TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.6,
                        color: p.muted,
                      ),
                      dataTextStyle: TextStyle(fontSize: 12, color: p.text),
                      columns: [
                        DataColumn(
                          columnWidth: FlexColumnWidth(
                            widget.adminTableLayout ? 2.2 : 2.3,
                          ),
                          label: Text(
                            'BATCH RECORD',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        DataColumn(
                          columnWidth: FlexColumnWidth(
                            widget.adminTableLayout ? 1.6 : 1.5,
                          ),
                          label: Text(
                            'PRODUCER',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        DataColumn(
                          columnWidth: FlexColumnWidth(
                            widget.adminTableLayout ? 1.1 : 1.2,
                          ),
                          label: Text(
                            'BATCH ID',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        DataColumn(
                          columnWidth: FlexColumnWidth(
                            widget.adminTableLayout ? 2.7 : 2.0,
                          ),
                          label: Text(
                            'IMAGE FILE',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        DataColumn(
                          columnWidth: FlexColumnWidth(
                            widget.adminTableLayout ? 1.5 : 1.8,
                          ),
                          label: Text(
                            'DATE SUBMITTED',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        DataColumn(
                          columnWidth: FlexColumnWidth(
                            widget.adminTableLayout ? 2.3 : 1.8,
                          ),
                          label: Text(
                            widget.adminTableLayout
                                ? 'CLASSIFICATION'
                                : 'ASSESSMENT',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        DataColumn(
                          columnWidth: FlexColumnWidth(
                            widget.adminTableLayout ? 1.3 : 1.1,
                          ),
                          label: Text(
                            'STATUS',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        DataColumn(
                          columnWidth: FlexColumnWidth(
                            widget.adminTableLayout ? 1.3 : 0.9,
                          ),
                          label: Text(
                            'ACTIONS',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                      rows: pageRows.map((b) {
                        final fileName = b.fileName.isEmpty
                            ? 'No Image'
                            : b.fileName;
                        final fileCell = Row(
                          children: [
                            Icon(
                              Icons.image_outlined,
                              size: 14,
                              color: p.muted,
                            ),
                            const SizedBox(width: 5),
                            Expanded(
                              child: Text(
                                fileName,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 10.5,
                                  color: p.muted,
                                ),
                              ),
                            ),
                          ],
                        );
                        return DataRow(
                          cells: [
                            DataCell(
                              tableValue(
                                b.name,
                                style: TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 12.5,
                                  color: p.text,
                                ),
                              ),
                            ),
                            DataCell(
                              tableValue(
                                b.farmer.isEmpty ? 'Unassigned' : b.farmer,
                                style: TextStyle(fontSize: 11.5, color: p.text),
                              ),
                            ),
                            DataCell(
                              tableValue(
                                b.id.isEmpty ? '—' : b.id,
                                maxLines: 1,
                                style: TextStyle(fontSize: 11, color: p.muted),
                              ),
                            ),
                            DataCell(
                              widget.adminTableLayout && b.fileName.isNotEmpty
                                  ? Tooltip(
                                      message: b.fileName,
                                      child: fileCell,
                                    )
                                  : fileCell,
                            ),
                            DataCell(
                              Text(
                                fmtDate(b.createdAt),
                                style: const TextStyle(fontSize: 11),
                              ),
                            ),
                            DataCell(
                              tableValue(
                                b.stageLabel,
                                style: const TextStyle(fontSize: 11.5),
                              ),
                            ),
                            DataCell(
                              widget.adminTableLayout
                                  ? Tooltip(
                                      message: b.status,
                                      child: Center(
                                        child: StatusBadge(b.status),
                                      ),
                                    )
                                  : Center(child: StatusBadge(b.status)),
                            ),
                            DataCell(
                              Center(
                                child: TextButton(
                                  style: TextButton.styleFrom(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 6,
                                    ),
                                    minimumSize: const Size(0, 32),
                                    tapTargetSize:
                                        MaterialTapTargetSize.shrinkWrap,
                                  ),
                                  onPressed: () => widget.onView(b),
                                  child: Text(
                                    'View Record',
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                      color: p.dark
                                          ? AppColors.gold
                                          : AppColors.violetDark,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        );
                      }).toList(),
                    ),
                  ),
                );
                if (!widget.adminTableLayout) return tableScroll;
                return Scrollbar(
                  controller: _tableScrollController,
                  thumbVisibility: true,
                  child: tableScroll,
                );
              },
            ),
            if (list.length > _pageSize)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: LayoutBuilder(
                  builder: (context, pagerBox) {
                    final summary = Text(
                      'Showing ${start + 1}–${start + pageRows.length} of ${list.length} records',
                      style: TextStyle(fontSize: 11.5, color: p.muted),
                    );
                    final controls = Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          tooltip: 'Previous Page',
                          icon: const Icon(Icons.chevron_left, size: 20),
                          onPressed: effectivePage > 0
                              ? () => setState(() => _page = effectivePage - 1)
                              : null,
                        ),
                        Text(
                          '${effectivePage + 1} / $pageCount',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: p.text,
                          ),
                        ),
                        IconButton(
                          tooltip: 'Next Page',
                          icon: const Icon(Icons.chevron_right, size: 20),
                          onPressed: effectivePage < pageCount - 1
                              ? () => setState(() => _page = effectivePage + 1)
                              : null,
                        ),
                      ],
                    );

                    if (pagerBox.maxWidth < 420) {
                      return Wrap(
                        alignment: WrapAlignment.end,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 4,
                        runSpacing: 2,
                        children: [summary, controls],
                      );
                    }

                    return Row(children: [summary, const Spacer(), controls]);
                  },
                ),
              ),
          ],
        ],
      ),
    );
  }
}
