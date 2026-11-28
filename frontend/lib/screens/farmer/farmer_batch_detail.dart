import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:cacao/models/models.dart';
import 'package:cacao/providers/state.dart';
import 'package:cacao/services/api_service.dart';
import 'package:cacao/services/farmer_batch_report.dart';
import 'package:cacao/theme.dart';
import 'package:cacao/widgets/widgets.dart';

/// First stored photo belonging to one already-loaded batch detail payload.
///
/// Passing the payload into [BatchImagePreview] avoids a second
/// `GET /api/batches/{id}` just to draw the image.
Future<String?> farmerBatchImageUrlFrom(Map<String, dynamic>? detail) async =>
    FarmerBatchReport.imageUrlFrom(detail);

/// Deletes a batch the signed-in farmer owns.
Future<void> deleteFarmerBatch(
  BuildContext context,
  WidgetRef ref,
  Batch batch,
) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: const Text('Delete batch?'),
      content: Text(
        'Remove "${batch.name}" and its classification records from the server?',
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

  if (confirmed != true) return;

  final id = int.tryParse(batch.id.trim());
  if (id == null) return;

  try {
    await CacaoApi.deleteBatch(id);
    if (!context.mounted) return;
    ref.invalidate(serverBatchesProvider);
    ref.invalidate(trendsProvider);
  } on ApiException catch (error) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(error.message)));
  }
}

/// Opens one farmer-owned batch: batch fields, the original image, and the
/// newest AI classification record with its quality notes and recommendation.
///
/// [detail] is optional. Supplying it when the caller already fetched
/// `GET /api/batches/{id}` keeps the dialog to a single request.
Future<void> showFarmerBatchDetail(
  BuildContext context,
  WidgetRef ref,
  Batch batch, {
  Map<String, dynamic>? detail,
}) async {
  Map<String, dynamic>? loaded = detail;
  Object? loadError;

  if (loaded == null) {
    final id = int.tryParse(batch.id.trim());
    if (id == null) return;
    try {
      loaded = await CacaoApi.fetchBatchDetail(id);
    } catch (error) {
      loadError = error;
    }
  }

  if (!context.mounted) return;

  final p = Pal.of(context);
  final shown = loaded == null ? batch : Batch.fromApi(loaded);
  final imageUrl = FarmerBatchReport.imageUrlFrom(loaded);
  final farmer = ref.read(authProvider);

  await showDialog<void>(
    context: context,
    builder: (dialogContext) => StatefulBuilder(
      builder: (dialogContext, setState) {
        final width = MediaQuery.of(dialogContext).size.width;
        var downloading = false;

        Future<void> downloadReport() async {
          if (downloading) return;
          setState(() => downloading = true);
          try {
            await FarmerBatchReport.download(
              FarmerBatchReportData(
                batch: shown,
                detail: loaded,
                farmer: farmer,
                imageUrl: imageUrl,
              ),
            );
            if (!dialogContext.mounted) return;
            ScaffoldMessenger.of(dialogContext).showSnackBar(
              const SnackBar(content: Text('Report downloaded successfully.')),
            );
          } on Object catch (error) {
            if (!dialogContext.mounted) return;
            final message = error is ApiException ? error.message : '$error';
            ScaffoldMessenger.of(dialogContext).showSnackBar(
              SnackBar(
                content: Text('Could not generate the report: $message'),
              ),
            );
          } finally {
            if (dialogContext.mounted) {
              setState(() => downloading = false);
            }
          }
        }

        return Dialog(
          backgroundColor: p.card,
          insetPadding: EdgeInsets.symmetric(
            horizontal: width < 600 ? 12 : 28,
            vertical: 18,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720, maxHeight: 820),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 18, 12, 12),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              shown.name,
                              style: TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.w800,
                                color: p.text,
                              ),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              'Batch ID ${shown.id}',
                              style: TextStyle(fontSize: 11, color: p.muted),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        tooltip: 'Close',
                        onPressed: () => Navigator.pop(dialogContext),
                        icon: Icon(Icons.close, color: p.text),
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1),
                Flexible(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(20),
                    child: loadError != null
                        ? Column(
                            children: [
                              const Icon(Icons.error_outline, size: 36),
                              const SizedBox(height: 8),
                              Text(
                                'Could not load this batch.',
                                style: TextStyle(
                                  fontWeight: FontWeight.w800,
                                  color: p.text,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                '$loadError',
                                textAlign: TextAlign.center,
                                style: TextStyle(fontSize: 12, color: p.muted),
                              ),
                            ],
                          )
                        : Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              BatchImagePreview(
                                batch: shown,
                                imageUrlLoader: (_) async => imageUrl,
                              ),
                              const SizedBox(height: 20),
                              _DetailSection(
                                title: 'Batch Information',
                                children: batchDetailRows(shown),
                              ),
                              const SizedBox(height: 20),
                              _DetailSection(
                                title: 'Classification Result',
                                children: _classificationRows(loaded, shown),
                              ),
                            ],
                          ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 18),
                  child: LayoutBuilder(
                    builder: (context, box) {
                      final buttonWidth = box.maxWidth < 520
                          ? box.maxWidth
                          : (box.maxWidth - 20) / 3;
                      return Wrap(
                        spacing: 10,
                        runSpacing: 10,
                        children: [
                          SizedBox(
                            width: buttonWidth,
                            child: OutlinedButton.icon(
                              onPressed: () async {
                                final navigator = Navigator.of(dialogContext);
                                navigator.pop();
                                await deleteFarmerBatch(context, ref, shown);
                              },
                              icon: const Icon(Icons.delete_outline, size: 18),
                              label: const Text('Delete'),
                            ),
                          ),
                          SizedBox(
                            width: buttonWidth,
                            child: FilledButton.icon(
                              onPressed: downloading ? null : downloadReport,
                              icon: downloading
                                  ? const SizedBox(
                                      width: 16,
                                      height: 16,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: Colors.white,
                                      ),
                                    )
                                  : const Icon(
                                      Icons.download_outlined,
                                      size: 18,
                                    ),
                              label: Text(
                                downloading
                                    ? 'Generating report...'
                                    : 'Download Report',
                              ),
                            ),
                          ),
                          SizedBox(
                            width: buttonWidth,
                            child: OutlinedButton(
                              onPressed: () => Navigator.pop(dialogContext),
                              child: const Text('Close'),
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        );
      },
    ),
  );
}

List<Widget> _classificationRows(Map<String, dynamic>? detail, Batch batch) {
  final map = FarmerBatchReport.newestRecord(detail);
  if (map == null) {
    return const [EmptyNote('No classification records for this batch yet.')];
  }

  final rawStage = '${map['predicted_class'] ?? map['stage'] ?? ''}';
  final confidence = map['confidence'];
  final created =
      DateTime.tryParse('${map['created_at'] ?? ''}') ??
      batch.classifiedAt ??
      batch.createdAt;

  return [
    DetailRow(
      'Classification Result',
      rawStage.trim().isEmpty
          ? 'Unavailable'
          : classificationResultLabel(rawStage),
    ),
    DetailRow(
      'Image Quality Validation',
      FarmerBatchReport.validationStatus(map),
    ),
    DetailRow(
      'Confidence',
      confidence is num
          ? '${(confidence * 100).toStringAsFixed(1)}%'
          : 'Unavailable',
    ),
    DetailRow('Date Classified', fmtDate(created)),
    DetailRow('Classification Status', 'Completed'),
    if ('${map['quality_notes'] ?? ''}'.trim().isNotEmpty)
      DetailRow('AI Quality Assessment', '${map['quality_notes']}'),
    if ('${map['recommendation'] ?? ''}'.trim().isNotEmpty)
      DetailRow('AI Recommendations', '${map['recommendation']}'),
  ];
}

class _DetailSection extends StatelessWidget {
  final String title;
  final List<Widget> children;

  const _DetailSection({required this.title, required this.children});

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w800,
            color: p.text,
          ),
        ),
        const SizedBox(height: 6),
        ...children,
      ],
    );
  }
}
