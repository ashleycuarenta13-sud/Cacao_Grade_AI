import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:intl/intl.dart';

import 'package:image_picker/image_picker.dart';

import 'package:cacao/services/api_service.dart';
import 'package:cacao/services/farmer_batch_report.dart';

import 'package:cacao/widgets/dashboard_shell.dart';

import 'package:cacao/widgets/farmer_ui.dart';

import 'package:cacao/models/models.dart';

import 'package:cacao/providers/pending_uploads.dart';

import 'package:cacao/services/camera_capture.dart';
import 'package:cacao/services/pick_image.dart';

import 'package:cacao/providers/state.dart';

import 'package:cacao/theme.dart';

import 'package:cacao/widgets/widgets.dart';

import 'package:cacao/screens/report/report_form_screen.dart';

import 'package:cacao/screens/farmer/farmer_batch_detail.dart';
import 'package:cacao/screens/farmer/profile_screen.dart';

class FarmerDashboard extends ConsumerWidget {
  final AppUser user;

  const FarmerDashboard({super.key, required this.user});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final effectiveUser = ref.watch(authProvider) ?? user;

    return DashboardShell(
      brandSubtitle: 'FERMENTATION INTELLIGENCE',

      sectionLabel: 'WORKSPACE',

      breadcrumb: 'Workspace / Farmer Portal',

      footerText: 'CACAOGRADEAI · FARMER PORTAL',

      userIcon: Icons.agriculture,

      userName: effectiveUser.name,

      userRole: effectiveUser.role,

      items: const [
        NavItem(Icons.dashboard_outlined, 'Dashboard'),

        NavItem(Icons.photo_camera_outlined, 'Classify Beans'),

        NavItem(Icons.inventory_2_outlined, 'Batch History'),

        NavItem(Icons.report_problem_outlined, 'Report an Issue'),

        NavItem(Icons.person_outline, 'Account Settings'),
      ],

      titles: const [
        'Dashboard',

        'Classify Beans',

        'Batch History',

        // Uses the same shell header (breadcrumb + title) as Batch History.
        'Report an Issue',

        'Account Settings',
      ],

      pageBuilder: (context, i, goTo) {
        switch (i) {
          case 0:
            return _Overview(user: effectiveUser, goTo: (index) => goTo(index));

          case 1:
            return _Classify(goTo: (index) => goTo(index));

          case 2:
            return _History(goTo: (index) => goTo(index));

          case 3:
            return const ReportFormScreen();

          default:
            return const ProfileScreen();
        }
      },
    );
  }
}

// ---------------- Overview ----------------

class _StageMeta {
  const _StageMeta(this.key, this.label, this.color);

  final String key;
  final String label;
  final Color color;
}

/// Fixed, backend-backed fermentation stages. A missing stage is still shown
/// with a zero count so the farmer always sees the whole distribution.
const _kStages = [
  _StageMeta('well_fermented', 'Well-Fermented', AppColors.green),
  _StageMeta('over_fermented', 'Over-Fermented', AppColors.red),
  _StageMeta('partially_fermented', 'Partially Fermented', AppColors.brown700),
  _StageMeta('unfermented', 'Unfermented', AppColors.amber),
];

const _kProgressSteps = [
  'Uploading image...',
  'Validating image...',
  'Analyzing cacao beans...',
  'Preparing classification result...',
];

String _greeting() => 'Good day';

String _stageKey(String raw) => raw
    .trim()
    .toLowerCase()
    .replaceAll('-', '_')
    .replaceAll(RegExp(r'\s+'), '_');

String _shortStageLabel(String key) {
  switch (key) {
    case 'well_fermented':
      return 'Well-Fermented';
    case 'over_fermented':
      return 'Over-Fermented';
    case 'partially_fermented':
      return 'Partially Fermented';
    case 'unfermented':
      return 'Unfermented';
    default:
      return 'Unknown';
  }
}

String _shortInsight(String text, {int maxLength = 120}) {
  final clean = text.replaceAll(RegExp(r'\s+'), ' ').trim();
  if (clean.length <= maxLength) return clean;
  return '${clean.substring(0, maxLength).trimRight()}…';
}

bool _isCompletedBatch(Batch batch) {
  final status = batch.status.trim().toLowerCase();
  if (status == 'pending' || status == 'failed' || status == 'unclassified') {
    return false;
  }
  final stage = (batch.stage ?? '').trim();
  return batch.recordCount > 0 &&
      stage.isNotEmpty &&
      _stageKey(stage) != 'unclassified';
}

bool _isPendingBatch(Batch batch) => !_isCompletedBatch(batch);

/// Counts only the signed-in farmer's completed classifications.
///
/// `/api/trends` is already scoped to the session user by the backend. When it
/// has not answered yet, the latest stage on each owned batch is a safe
/// fallback; pending and failed records never contribute.
Map<String, int> _stageCounts(
  Map<String, dynamic> trends,
  List<Batch> batches,
) {
  final counts = <String, int>{for (final stage in _kStages) stage.key: 0};

  final stages = trends['stages'];
  if (stages is List) {
    for (final item in stages) {
      if (item is! Map) continue;
      final key = _stageKey('${item['stage'] ?? ''}');
      if (!counts.containsKey(key)) continue;
      final value = item['count'];
      if (value is num && value > 0) {
        counts[key] = counts[key]! + value.toInt();
      }
    }
  }

  if (counts.values.every((value) => value == 0)) {
    for (final batch in batches) {
      if (!_isCompletedBatch(batch)) continue;
      final key = _stageKey(batch.stage!);
      if (counts.containsKey(key)) counts[key] = counts[key]! + 1;
    }
  }

  return counts;
}

({_StageMeta? stage, int count}) _mostCommonStage(Map<String, int> counts) {
  var best = _kStages.first;
  var count = counts[best.key] ?? 0;
  for (final stage in _kStages.skip(1)) {
    final candidate = counts[stage.key] ?? 0;
    if (candidate > count) {
      best = stage;
      count = candidate;
    }
  }
  return (stage: count > 0 ? best : null, count: count);
}

enum _TrendRange { sevenDays, thirtyDays, allTime }

extension _TrendRangeLabel on _TrendRange {
  String get label => switch (this) {
    _TrendRange.sevenDays => '7 Days',
    _TrendRange.thirtyDays => '30 Days',
    _TrendRange.allTime => 'All Time',
  };

  String get summaryLabel => switch (this) {
    _TrendRange.sevenDays => 'in the last 7 days',
    _TrendRange.thirtyDays => 'in the last 30 days',
    _TrendRange.allTime => 'across your history',
  };
}

class _TrendBucket {
  const _TrendBucket({
    required this.label,
    required this.tooltip,
    required this.counts,
  });

  final String label;
  final String tooltip;
  final Map<String, int> counts;

  int get total => counts.values.fold<int>(0, (sum, value) => sum + value);
}

const _shortMonths = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

String _shortMonthDay(DateTime date) =>
    '${_shortMonths[date.month - 1]} ${date.day}';

DateTime _monthStart(DateTime date) => DateTime(date.year, date.month);

DateTime _addMonths(DateTime date, int months) => DateTime(
  date.year + ((date.month - 1 + months) ~/ 12),
  ((date.month - 1 + months) % 12) + 1,
);

/// Completed batch classifications owned by the signed-in farmer, bounded to
/// the selected historical window. The latest stage on each batch is the real
/// classification result returned by `GET /api/batches`.
List<Batch> _trendRecords(
  List<Batch> batches,
  _TrendRange range,
  DateTime now,
) {
  final records =
      batches.where((batch) {
        if (!_isCompletedBatch(batch)) return false;
        final date = batch.classifiedAt ?? batch.createdAt;
        if (date.isAfter(now)) return false;
        return switch (range) {
          _TrendRange.sevenDays => !date.isBefore(
            now.subtract(const Duration(days: 7)),
          ),
          _TrendRange.thirtyDays => !date.isBefore(
            now.subtract(const Duration(days: 30)),
          ),
          _TrendRange.allTime => true,
        };
      }).toList()..sort((a, b) {
        final left = a.classifiedAt ?? a.createdAt;
        final right = b.classifiedAt ?? b.createdAt;
        return left.compareTo(right);
      });
  return records;
}

Map<String, int> _trendCountsFor(
  List<Batch> records,
  DateTime start,
  DateTime endExclusive,
) {
  final counts = <String, int>{for (final stage in _kStages) stage.key: 0};
  for (final batch in records) {
    final date = batch.classifiedAt ?? batch.createdAt;
    if (date.isBefore(start) || !date.isBefore(endExclusive)) continue;
    final key = _stageKey(batch.stage ?? '');
    if (counts.containsKey(key)) counts[key] = counts[key]! + 1;
  }
  return counts;
}

/// Real chronological buckets; no interpolated or fabricated results. The
/// all-time view groups months into at most eight buckets so old records are
/// still included without making the chart unreadable.
List<_TrendBucket> _trendBuckets(
  List<Batch> batches,
  _TrendRange range,
  DateTime now,
) {
  final records = _trendRecords(batches, range, now);
  if (records.isEmpty) return const <_TrendBucket>[];

  switch (range) {
    case _TrendRange.sevenDays:
      final start = DateTime(
        now.year,
        now.month,
        now.day,
      ).subtract(const Duration(days: 6));
      return List.generate(7, (index) {
        final day = start.add(Duration(days: index));
        final next = day.add(const Duration(days: 1));
        final isToday = index == 6;
        return _TrendBucket(
          label: isToday ? 'Today' : '${day.day}/${day.month}',
          tooltip: _shortMonthDay(day),
          counts: _trendCountsFor(records, day, next),
        );
      });

    case _TrendRange.thirtyDays:
      final start = DateTime(
        now.year,
        now.month,
        now.day,
      ).subtract(const Duration(days: 29));
      return List.generate(6, (index) {
        final bucketStart = start.add(Duration(days: index * 5));
        final bucketEnd = bucketStart.add(const Duration(days: 5));
        return _TrendBucket(
          label: '${bucketStart.day}/${bucketStart.month}',
          tooltip:
              '${_shortMonthDay(bucketStart)} – '
              '${_shortMonthDay(bucketStart.add(const Duration(days: 4)))}',
          counts: _trendCountsFor(records, bucketStart, bucketEnd),
        );
      });

    case _TrendRange.allTime:
      final first = _monthStart(
        records.first.classifiedAt ?? records.first.createdAt,
      );
      final thisMonth = _monthStart(now);
      final totalMonths =
          (thisMonth.year - first.year) * 12 +
          thisMonth.month -
          first.month +
          1;
      final groupSize = (totalMonths / 8).ceil();
      final groupCount = (totalMonths / groupSize).ceil();
      return List.generate(groupCount, (index) {
        final bucketStart = _addMonths(first, index * groupSize);
        final endOffset = index * groupSize + groupSize;
        final bucketEnd = _addMonths(
          first,
          endOffset > totalMonths ? totalMonths : endOffset,
        );
        return _TrendBucket(
          label:
              '${_shortMonths[bucketStart.month - 1]} ${bucketStart.year % 100}',
          tooltip:
              '${_shortMonths[bucketStart.month - 1]} ${bucketStart.year} – '
              '${_shortMonths[bucketEnd.month - 1]} ${bucketEnd.year}',
          counts: _trendCountsFor(records, bucketStart, bucketEnd),
        );
      });
  }
}

class _Overview extends ConsumerWidget {
  final AppUser user;
  final void Function(int) goTo;

  const _Overview({required this.user, required this.goTo});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = Pal.of(context);
    final batchesAsync = ref.watch(serverBatchesProvider);
    final trendsAsync = ref.watch(trendsProvider);
    final reportsAsync = ref.watch(myIssueReportsProvider);

    final batches = switch (batchesAsync) {
      AsyncData(value: final value) => value,
      _ => const <Batch>[],
    };
    final trends = switch (trendsAsync) {
      AsyncData(value: final value) => value,
      _ => const <String, dynamic>{},
    };

    final counts = _stageCounts(trends, batches);
    final totalResults = counts.values.fold<int>(
      0,
      (sum, value) => sum + value,
    );
    final classified = batches.where(_isCompletedBatch).length;
    final pending = batches.where(_isPendingBatch).length;
    final mostCommon = _mostCommonStage(counts);
    final batchesOrdered = [...batches]
      ..sort(
        (a, b) => (b.classifiedAt ?? b.createdAt).compareTo(
          a.classifiedAt ?? a.createdAt,
        ),
      );
    final averageConfidence = trends['average_confidence'] is num
        ? (trends['average_confidence'] as num).toDouble()
        : null;

    Batch? latestAiBatch;
    for (final batch in batchesOrdered) {
      if (!_isCompletedBatch(batch)) continue;
      final hasNotes = (batch.qualityNotes?.trim() ?? '').isNotEmpty;
      final hasRecommendation = (batch.recommendation?.trim() ?? '').isNotEmpty;
      if (hasNotes || hasRecommendation) {
        latestAiBatch = batch;
        break;
      }
    }

    void retryBatches() => ref.invalidate(serverBatchesProvider);

    void retryTrends() => ref.invalidate(trendsProvider);

    // The same panels are composed differently by width: phone/tablet keeps
    // the original story, while web pairs related content so the page does not
    // become one long column of identical cards.
    Widget? distributionPanel;
    if (trendsAsync.isLoading) {
      distributionPanel = const FarmerStateCard(
        icon: Icons.hourglass_empty,
        title: 'Loading your fermentation results...',
        detail: 'Reading your classification summary.',
        loading: true,
      );
    }
    if (trendsAsync.error != null) {
      distributionPanel = _recordsFailureCard(
        context: context,
        ref: ref,
        error: trendsAsync.error!,
        onRetry: retryTrends,
        subject: 'your fermentation results',
      );
    }
    if (trendsAsync is AsyncData) {
      distributionPanel = _FermentationDonutCard(
        counts: counts,
        total: totalResults,
      );
    }

    final issuePanel = _IssueReportsSummaryCard(
      reportsAsync: reportsAsync,
      onOpen: () => goTo(3),
      onRetry: () => ref.invalidate(myIssueReportsProvider),
    );

    Widget? recentPanel;
    Widget? trendsPanel;
    Widget? insightsPanel;
    if (batchesAsync is AsyncData && batches.isNotEmpty) {
      recentPanel = SurfaceCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            FarmerPanelHeader(
              icon: Icons.history_toggle_off_outlined,
              title: 'Recent Classifications',
              subtitle: 'Your three most recent classified batches.',
              trailing: TextButton(
                onPressed: () => goTo(2),
                child: const Text('View All'),
              ),
            ),
            for (final batch in batchesOrdered.take(3))
              _RecentBatchTile(
                batch: batch,
                onView: () => showFarmerBatchDetail(context, ref, batch),
              ),
          ],
        ),
      );
      trendsPanel = _FermentationTrendsCard(batches: batchesOrdered);
      insightsPanel = _QualityInsightsCard(
        averageConfidence: averageConfidence,
        latestAiBatch: latestAiBatch,
      );
    }

    List<Widget> spaced(List<Widget?> panels) {
      final available = panels.whereType<Widget>().toList();
      return [
        for (var i = 0; i < available.length; i++) ...[
          if (i > 0) const SizedBox(height: FarmerSpacing.section),
          available[i],
        ],
      ];
    }

    final dashboardColumns = FarmerDashboardColumns(
      primary: spaced([distributionPanel, recentPanel, trendsPanel]),
      secondary: spaced([issuePanel, insightsPanel]),
      narrow: spaced([
        distributionPanel,
        issuePanel,
        recentPanel,
        trendsPanel,
        insightsPanel,
      ]),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          // A full-width constraint stops the stacked summary from shrinking
          // to its content and leaving the card background uncovered.
          width: double.infinity,
          // The card grows with its content on phone-width layouts; a fixed
          // height overflowed the wrapped buttons and copy.
          constraints: const BoxConstraints(minHeight: 245),
          decoration: BoxDecoration(
            color: AppColors.brown900,
            borderRadius: BorderRadius.circular(FarmerRadius.card),
            boxShadow: [
              BoxShadow(
                color: AppColors.brown950.withValues(alpha: 0.18),
                blurRadius: 24,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(FarmerRadius.card),
            child: Stack(
              // Background layers fill whatever height the hero content needs.
              alignment: Alignment.centerLeft,
              children: [
                // Full hero background image; cover crops instead of stretching.
                Positioned.fill(
                  child: Image.asset(
                    'assets/images/cacao-beans.png',
                    alignment: Alignment.center,
                    fit: BoxFit.cover,
                  ),
                ),
                // The historical hero overlay darkens the left edge for the
                // copy but stays light enough on the right for the cacao
                // photograph to remain visible across the card.
                Positioned.fill(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.centerLeft,
                        end: Alignment.centerRight,
                        colors: [
                          AppColors.brown950.withValues(alpha: 0.90),
                          AppColors.brown950.withValues(alpha: 0.70),
                          AppColors.brown950.withValues(alpha: 0.35),
                        ],
                      ),
                    ),
                  ),
                ),
                LayoutBuilder(
                  builder: (context, heroBox) {
                    final heroPadding = heroBox.maxWidth < 480 ? 20.0 : 28.0;
                    final showSnapshot = heroBox.maxWidth >= 820;

                    Widget heroValue(String label, String value) {
                      return Padding(
                        padding: const EdgeInsets.symmetric(vertical: 5),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                label,
                                style: const TextStyle(
                                  fontSize: 10,
                                  letterSpacing: 0.7,
                                  fontWeight: FontWeight.w800,
                                  color: Colors.white70,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              value,
                              style: const TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w900,
                                color: Colors.white,
                              ),
                            ),
                          ],
                        ),
                      );
                    }

                    final copy = Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Row(
                          children: [
                            Container(
                              width: 30,
                              height: 30,
                              decoration: BoxDecoration(
                                color: AppColors.gold.withValues(alpha: 0.16),
                                borderRadius: BorderRadius.circular(
                                  FarmerRadius.control,
                                ),
                              ),
                              child: const Icon(
                                Icons.agriculture_outlined,
                                size: 17,
                                color: AppColors.gold,
                              ),
                            ),
                            const SizedBox(width: FarmerSpacing.md),
                            Expanded(
                              child: Text(
                                'CACAO QUALITY MANAGEMENT',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 10,
                                  letterSpacing: 1.2,
                                  fontWeight: FontWeight.w800,
                                  color: AppColors.gold,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: FarmerSpacing.lg),
                        Text(
                          '${_greeting()}, ${user.name.trim().isEmpty ? 'Farmer' : user.name.trim()}',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 22,
                            letterSpacing: 0.2,
                            fontWeight: FontWeight.w800,
                            color: AppColors.gold,
                            height: 1.25,
                          ),
                        ),
                        const SizedBox(height: FarmerSpacing.sm + 2),
                        Container(
                          width: 42,
                          height: 3,
                          decoration: BoxDecoration(
                            color: AppColors.gold,
                            borderRadius: BorderRadius.circular(4),
                          ),
                        ),
                        const SizedBox(height: FarmerSpacing.md),
                        Text(
                          'Monitor your cacao batches and track their fermentation quality.',
                          style: const TextStyle(
                            color: Colors.white70,
                            fontSize: 13,
                            height: 1.45,
                          ),
                        ),
                        const SizedBox(height: FarmerSpacing.lg),
                        Wrap(
                          spacing: 10,
                          runSpacing: 10,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            PrimaryButton(
                              label: 'Classify New Image',
                              icon: Icons.add_a_photo_outlined,
                              onPressed: () => goTo(1),
                            ),
                            OutlinedButton.icon(
                              onPressed: () => goTo(3),
                              icon: const Icon(
                                Icons.report_problem_outlined,
                                size: 17,
                              ),
                              label: const Text('Report an Issue'),
                              style: OutlinedButton.styleFrom(
                                foregroundColor: Colors.white,
                                side: BorderSide(
                                  color: Colors.white.withValues(alpha: 0.45),
                                ),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: FarmerSpacing.lg,
                                  vertical: 14,
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(
                                    FarmerRadius.inner,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    );

                    if (!showSnapshot) {
                      return Padding(
                        padding: EdgeInsets.all(heroPadding),
                        child: copy,
                      );
                    }

                    final hasBatchData = batchesAsync is AsyncData;
                    return Padding(
                      padding: EdgeInsets.all(heroPadding),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          Expanded(child: copy),
                          const SizedBox(width: FarmerSpacing.xl),
                          Container(
                            width: 230,
                            padding: const EdgeInsets.all(FarmerSpacing.lg),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.10),
                              borderRadius: BorderRadius.circular(
                                FarmerRadius.inner,
                              ),
                              border: Border.all(
                                color: Colors.white.withValues(alpha: 0.22),
                              ),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                const Text(
                                  'YOUR WORKSPACE',
                                  style: TextStyle(
                                    fontSize: 10,
                                    letterSpacing: 1.1,
                                    fontWeight: FontWeight.w800,
                                    color: AppColors.gold,
                                  ),
                                ),
                                const SizedBox(height: FarmerSpacing.sm),
                                heroValue(
                                  'BATCHES',
                                  hasBatchData ? '${batches.length}' : '—',
                                ),
                                heroValue(
                                  'CLASSIFIED',
                                  hasBatchData ? '$classified' : '—',
                                ),
                                heroValue(
                                  'PENDING',
                                  hasBatchData ? '$pending' : '—',
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ],
            ),
          ),
        ),

        const SizedBox(height: FarmerSpacing.section),

        Padding(
          padding: const EdgeInsets.only(bottom: FarmerSpacing.lg),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 4,
                height: 32,
                decoration: BoxDecoration(
                  color: p.accent,
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
              const SizedBox(width: FarmerSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'My Overview',
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                        color: p.text,
                        height: 1.2,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Personal summary of your own cacao records.',
                      style: TextStyle(fontSize: 12, color: p.muted),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),

        if (batchesAsync.isLoading)
          const FarmerStateCard(
            icon: Icons.hourglass_empty,
            title: 'Loading your batch records...',
            detail: 'Reading the batches you submitted.',
            loading: true,
          ),
        if (batchesAsync.error != null)
          _recordsFailureCard(
            context: context,
            ref: ref,
            error: batchesAsync.error!,
            onRetry: retryBatches,
            subject: 'your batches',
          ),
        if (batchesAsync is AsyncData && batches.isEmpty)
          FarmerStateCard(
            icon: Icons.inventory_2_outlined,
            title: "You haven't submitted any cacao batches yet.",
            detail: 'Classify a cut-test photo to create your first record.',
            actionLabel: 'Classify New Image',
            actionIcon: Icons.add_a_photo_outlined,
            onAction: () => goTo(1),
          ),
        if (batchesAsync is AsyncData && batches.isNotEmpty) ...[
          _KpiGrid(
            cards: [
              _WorkspaceKpiCard(
                label: 'Total Batches',
                icon: Icons.inventory_2_outlined,
                value: '${batches.length}',
                caption: 'Batch records submitted by you',
              ),
              _WorkspaceKpiCard(
                label: 'Classified Batches',
                icon: Icons.task_alt_outlined,
                value: '$classified',
                caption: 'Batches with a completed result',
              ),
              _WorkspaceKpiCard(
                label: 'Pending Batches',
                icon: Icons.schedule_outlined,
                value: '$pending',
                caption: 'Batches waiting for classification',
              ),
              _WorkspaceKpiCard(
                label: 'Most Common Result',
                icon: Icons.bar_chart_outlined,
                value: mostCommon.stage == null
                    ? 'No results yet'
                    : _shortStageLabel(mostCommon.stage!.key),
                caption: mostCommon.stage == null
                    ? 'Complete a classification to see results'
                    : '${mostCommon.count} of $classified classified batches',
              ),
            ],
          ),
        ],

        const SizedBox(height: FarmerSpacing.section),

        dashboardColumns,
      ],
    );
  }
}

/// Compact issue-report summary on the Farmer dashboard. It stays small even
/// when there are many reports: only the three newest titles are shown.
class _IssueReportsSummaryCard extends StatelessWidget {
  final AsyncValue<List<IssueReport>> reportsAsync;
  final VoidCallback onOpen;
  final VoidCallback onRetry;

  const _IssueReportsSummaryCard({
    required this.reportsAsync,
    required this.onOpen,
    required this.onRetry,
  });

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    final reports = reportsAsync.value ?? const <IssueReport>[];

    return SurfaceCard(
      padding: FarmerSpacing.cardPadding,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          FarmerPanelHeader(
            icon: Icons.report_problem_outlined,
            title: 'Issue Reports',
            subtitle: 'Your recently submitted reports.',
            trailing: TextButton(
              onPressed: onOpen,
              child: const Text('View All'),
            ),
          ),
          if (reportsAsync.isLoading)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 8),
              child: EmptyNote('Loading your reports…'),
            )
          else if (reportsAsync.hasError)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(
                children: [
                  const Expanded(
                    child: EmptyNote('Your reports could not be loaded.'),
                  ),
                  TextButton(
                    onPressed: onRetry,
                    child: const Text('Try Again'),
                  ),
                ],
              ),
            )
          else if (reports.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 4),
              child: EmptyNote('No reports submitted yet.'),
            )
          else
            for (final report in reports.take(3))
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            report.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color: p.text,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '${report.category} · ${fmtDate(report.createdAt)}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 10.5, color: p.muted),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 10),
                    IssueReportStatusBadge(report.status),
                  ],
                ),
              ),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: onOpen,
              icon: const Icon(Icons.north_east, size: 15),
              label: const Text('Report an Issue'),
              style: TextButton.styleFrom(
                foregroundColor: p.accent,
                padding: const EdgeInsets.symmetric(horizontal: 8),
                minimumSize: const Size(0, 32),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Equal-width, equal-height grid used only by the four My Overview KPI cards.
class _KpiGrid extends StatelessWidget {
  final List<Widget> cards;

  const _KpiGrid({required this.cards});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) {
        final columns = box.maxWidth >= 900
            ? 4
            : box.maxWidth >= 400
            ? 2
            : 1;
        const gap = 14.0;
        final rows = <Widget>[];

        for (var i = 0; i < cards.length; i += columns) {
          final row = cards.skip(i).take(columns).toList();
          rows.add(
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (var j = 0; j < row.length; j++) ...[
                  if (j > 0) const SizedBox(width: gap),
                  Expanded(child: row[j]),
                ],
              ],
            ),
          );
          if (i + columns < cards.length) {
            rows.add(const SizedBox(height: gap));
          }
        }

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: rows,
        );
      },
    );
  }
}

/// Fixed-height KPI card so wrapped captions or long stage names can never
/// make one card taller than the others in its row.
class _WorkspaceKpiCard extends StatelessWidget {
  final String label;
  final IconData icon;
  final String value;
  final String caption;

  const _WorkspaceKpiCard({
    required this.label,
    required this.icon,
    required this.value,
    required this.caption,
  });

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    final compactValue = value.length > 10;

    return SizedBox(
      height: 148,
      child: SurfaceCard(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: SizedBox(
                    height: 30,
                    child: Text(
                      label,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11.5,
                        letterSpacing: 0.2,
                        fontWeight: FontWeight.w800,
                        color: p.muted,
                        height: 1.3,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  width: 30,
                  height: 30,
                  decoration: BoxDecoration(
                    color: p.accent.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(FarmerRadius.control),
                  ),
                  child: Icon(icon, size: 16, color: p.accent),
                ),
              ],
            ),
            const SizedBox(height: 6),
            SizedBox(
              height: 46,
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  value,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: compactValue ? 17 : 28,
                    fontWeight: FontWeight.w900,
                    color: p.text,
                    height: 1.1,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 4),
            SizedBox(
              height: 30,
              child: Text(
                caption,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 11, color: p.muted, height: 1.25),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

const _donutChartSize = 184.0;

/// Shared readable tooltip for both charts. It is painted above the chart and
/// does not intercept further taps, so the user can keep exploring segments.
class _ChartTooltip extends StatelessWidget {
  final String title;
  final List<String> details;
  final Color accent;

  const _ChartTooltip({
    required this.title,
    required this.details,
    required this.accent,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: const BoxConstraints(maxWidth: 170),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: AppColors.brown950,
        borderRadius: BorderRadius.circular(9),
        border: Border.all(color: accent.withValues(alpha: 0.8)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.18),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 7,
                height: 7,
                decoration: BoxDecoration(
                  color: accent,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          for (final detail in details)
            Padding(
              padding: const EdgeInsets.only(top: 1),
              child: Text(
                detail,
                style: const TextStyle(color: Colors.white70, fontSize: 10),
              ),
            ),
        ],
      ),
    );
  }
}

class _FermentationDonutCard extends StatefulWidget {
  final Map<String, int> counts;
  final int total;

  const _FermentationDonutCard({required this.counts, required this.total});

  @override
  State<_FermentationDonutCard> createState() => _FermentationDonutCardState();
}

class _FermentationDonutCardState extends State<_FermentationDonutCard> {
  int? _activeIndex;
  Offset? _activeOffset;

  List<double> get _values => [
    for (final stage in _kStages) (widget.counts[stage.key] ?? 0).toDouble(),
  ];

  void _showSegment(Offset position) {
    final index = _donutSegmentAt(position, _values);
    if (mounted) {
      setState(() {
        _activeIndex = index;
        _activeOffset = position;
      });
    }
  }

  void _clearHover() {
    if (_activeOffset == null || !mounted) return;
    setState(() {
      _activeIndex = null;
      _activeOffset = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    final values = _values;
    final activeStage = _activeIndex == null ? null : _kStages[_activeIndex!];

    return SurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const FarmerPanelHeader(
            icon: Icons.pie_chart_outline,
            title: 'Fermentation Distribution',
            subtitle: 'Distribution of your completed classifications only.',
          ),
          if (widget.total <= 0)
            const EmptyNote(
              'No completed classifications yet. Analyze a cacao photo to see '
              'your personal fermentation results.',
            )
          else
            LayoutBuilder(
              builder: (context, constraints) {
                final compact = constraints.maxWidth < 430;
                final chart = SizedBox(
                  key: const Key('fermentation-distribution-chart'),
                  width: _donutChartSize,
                  height: _donutChartSize,
                  child: Stack(
                    children: [
                      MouseRegion(
                        onHover: (event) => _showSegment(event.localPosition),
                        onExit: (_) => _clearHover(),
                        child: Listener(
                          behavior: HitTestBehavior.opaque,
                          onPointerDown: (details) =>
                              _showSegment(details.localPosition),
                          child: SizedBox.expand(
                            child: CustomPaint(
                              painter: _DonutPainter(
                                values: values,
                                colors: [
                                  for (final stage in _kStages) stage.color,
                                ],
                                background: p.border,
                                selectedIndex: _activeIndex,
                              ),
                            ),
                          ),
                        ),
                      ),
                      IgnorePointer(
                        child: Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                '${widget.total}',
                                style: TextStyle(
                                  fontSize: 26,
                                  fontWeight: FontWeight.w900,
                                  color: p.text,
                                ),
                              ),
                              Text(
                                'Results',
                                style: TextStyle(fontSize: 11, color: p.muted),
                              ),
                            ],
                          ),
                        ),
                      ),
                      if (activeStage != null)
                        Positioned(
                          left:
                              ((_activeOffset?.dx ?? _donutChartSize / 2) - 80)
                                  .clamp(0.0, _donutChartSize - 170)
                                  .toDouble(),
                          top: ((_activeOffset?.dy ?? 12) - 72)
                              .clamp(0.0, _donutChartSize - 72)
                              .toDouble(),
                          child: IgnorePointer(
                            child: _ChartTooltip(
                              title: activeStage.label,
                              accent: activeStage.color,
                              details: [
                                '${widget.counts[activeStage.key] ?? 0} '
                                    '${(widget.counts[activeStage.key] ?? 0) == 1 ? 'batch' : 'batches'}',
                                '${((widget.counts[activeStage.key] ?? 0) / widget.total * 100).toStringAsFixed(1)}% of classified batches',
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                );

                final legend = Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final stage in _kStages)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: Row(
                          children: [
                            Container(
                              width: 11,
                              height: 11,
                              decoration: BoxDecoration(
                                color: stage.color,
                                shape: BoxShape.circle,
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                stage.label,
                                style: TextStyle(
                                  color: p.text,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            Text(
                              widget.total > 0
                                  ? '${widget.counts[stage.key] ?? 0} · '
                                        '${(((widget.counts[stage.key] ?? 0) / widget.total) * 100).toStringAsFixed(1)}%'
                                  : '0',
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
                    children: [chart, const SizedBox(height: 20), legend],
                  );
                }
                return Row(
                  children: [
                    chart,
                    const SizedBox(width: 26),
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

/// Returns the donut segment under a local pointer position, or null for the
/// hole/background. Angles start at 12 o'clock and follow the painter's sweep.
int? _donutSegmentAt(Offset position, List<double> values) {
  const center = Offset(_donutChartSize / 2, _donutChartSize / 2);
  const radius = _donutChartSize / 2 - 10;
  final offset = position - center;
  final distance = offset.distance;
  if (distance < radius - 11 || distance > radius + 11) return null;

  final total = values.fold<double>(0, (sum, value) => sum + value);
  if (total <= 0) return null;

  var angle = math.atan2(offset.dy, offset.dx) + math.pi / 2;
  if (angle < 0) angle += math.pi * 2;

  var start = 0.0;
  for (var i = 0; i < values.length; i++) {
    final sweep = (values[i] / total) * math.pi * 2;
    if (values[i] > 0 && angle >= start && angle < start + sweep) return i;
    start += sweep;
  }
  return null;
}

class _DonutPainter extends CustomPainter {
  final List<double> values;
  final List<Color> colors;
  final Color background;
  final int? selectedIndex;

  _DonutPainter({
    required this.values,
    required this.colors,
    required this.background,
    this.selectedIndex,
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
      ..strokeWidth = 20;
    canvas.drawCircle(center, radius, backgroundPaint);

    if (total <= 0) return;

    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.butt;
    var start = -math.pi / 2;
    for (var i = 0; i < values.length; i++) {
      if (values[i] <= 0) continue;
      final sweep = (values[i] / total) * math.pi * 2;
      paint
        ..color = colors[i % colors.length]
        ..strokeWidth = selectedIndex == i ? 26 : 20;
      canvas.drawArc(rect, start, sweep, false, paint);
      start += sweep;
    }
  }

  @override
  bool shouldRepaint(covariant _DonutPainter oldDelegate) =>
      oldDelegate.values != values ||
      oldDelegate.colors != colors ||
      oldDelegate.background != background ||
      oldDelegate.selectedIndex != selectedIndex;
}

class _RecentBatchTile extends StatelessWidget {
  final Batch batch;
  final VoidCallback onView;

  const _RecentBatchTile({required this.batch, required this.onView});

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);

    return LayoutBuilder(
      builder: (context, box) {
        final compact = box.maxWidth < 420;
        final info = Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              batch.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w800,
                color: p.text,
              ),
            ),
            const SizedBox(height: 3),
            Text(
              fmtDate(batch.classifiedAt ?? batch.createdAt),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 11, color: p.muted),
            ),
            const SizedBox(height: 5),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                StatusBadge(batch.status),
                _ResultBadge(stage: batch.stage),
              ],
            ),
          ],
        );

        final details = TextButton.icon(
          onPressed: onView,
          icon: const Icon(Icons.visibility_outlined, size: 17),
          label: const Text('View Details'),
        );

        final statusIcon = Container(
          width: 34,
          height: 34,
          decoration: BoxDecoration(
            color: p.accent.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(FarmerRadius.control),
          ),
          child: Icon(
            _isCompletedBatch(batch) ? Icons.task_alt : Icons.schedule,
            color: p.accent,
            size: 18,
          ),
        );

        if (compact) {
          return InkWell(
            onTap: onView,
            borderRadius: BorderRadius.circular(12),
            child: Container(
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: p.soft,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: p.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      statusIcon,
                      const SizedBox(width: 10),
                      Expanded(child: info),
                    ],
                  ),
                  Align(alignment: Alignment.centerLeft, child: details),
                ],
              ),
            ),
          );
        }

        return InkWell(
          onTap: onView,
          borderRadius: BorderRadius.circular(12),
          child: Container(
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: p.soft,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: p.border),
            ),
            child: Row(
              children: [
                statusIcon,
                const SizedBox(width: 12),
                Expanded(child: info),
                details,
              ],
            ),
          ),
        );
      },
    );
  }
}

class _FermentationTrendsCard extends StatefulWidget {
  final List<Batch> batches;

  const _FermentationTrendsCard({required this.batches});

  @override
  State<_FermentationTrendsCard> createState() =>
      _FermentationTrendsCardState();
}

class _FermentationTrendsCardState extends State<_FermentationTrendsCard> {
  _TrendRange _range = _TrendRange.sevenDays;

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    final buckets = _trendBuckets(widget.batches, _range, DateTime.now());
    final total = buckets.fold<int>(0, (sum, bucket) => sum + bucket.total);
    final rangeLabel = _range.summaryLabel;

    return SurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const FarmerPanelHeader(
            icon: Icons.trending_up_outlined,
            title: 'Classification Trends',
            subtitle: 'How your completed classifications changed over time.',
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final range in _TrendRange.values)
                _TrendFilterButton(
                  label: range.label,
                  selected: range == _range,
                  onTap: () => setState(() => _range = range),
                ),
            ],
          ),
          const SizedBox(height: 16),
          if (total <= 0)
            EmptyNote(
              _range == _TrendRange.allTime
                  ? 'No completed classifications yet. Analyze a cacao photo '
                        'to start your history.'
                  : 'No completed classifications $rangeLabel. Try a longer '
                        'period.',
            )
          else ...[
            Text(
              '$total ${total == 1 ? 'classification' : 'classifications'} '
              '$rangeLabel',
              style: TextStyle(fontSize: 11, color: p.muted),
            ),
            const SizedBox(height: 12),
            _TrendChart(buckets: buckets),
            const SizedBox(height: 12),
            const _TrendLegend(),
          ],
        ],
      ),
    );
  }
}

class _TrendFilterButton extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _TrendFilterButton({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final style = ButtonStyle(
      minimumSize: WidgetStateProperty.all(const Size(74, 32)),
      padding: WidgetStateProperty.all(
        const EdgeInsets.symmetric(horizontal: 12),
      ),
      textStyle: WidgetStateProperty.all(
        const TextStyle(fontSize: 11, fontWeight: FontWeight.w800),
      ),
    );

    if (selected) {
      return FilledButton(style: style, onPressed: null, child: Text(label));
    }
    return OutlinedButton(style: style, onPressed: onTap, child: Text(label));
  }
}

class _TrendChart extends StatelessWidget {
  final List<_TrendBucket> buckets;

  const _TrendChart({required this.buckets});

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);

    return LayoutBuilder(
      key: const Key('classification-trends-chart'),
      builder: (context, box) {
        final compact = box.maxWidth < 520;
        final chartHeight = compact ? 108.0 : 128.0;
        final barWidth = compact ? 20.0 : 28.0;
        final stackHeight = chartHeight - 28;

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              height: chartHeight,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  for (final bucket in buckets)
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 3),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            Text(
                              '${bucket.total}',
                              style: TextStyle(
                                fontSize: compact ? 9 : 10,
                                fontWeight: FontWeight.w800,
                                color: p.text,
                              ),
                            ),
                            const SizedBox(height: 4),
                            SizedBox(
                              width: barWidth,
                              height: stackHeight,
                              child: _TrendStack(bucket: bucket),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                for (final bucket in buckets)
                  Expanded(
                    child: Text(
                      bucket.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: compact ? 9 : 10,
                        color: p.muted,
                      ),
                    ),
                  ),
              ],
            ),
          ],
        );
      },
    );
  }
}

class _TrendStack extends StatefulWidget {
  final _TrendBucket bucket;

  const _TrendStack({required this.bucket});

  @override
  State<_TrendStack> createState() => _TrendStackState();
}

class _TrendStackState extends State<_TrendStack> {
  final Set<String> _activeSegments = <String>{};

  void _setActive(String key, bool active) {
    if (!mounted) return;
    setState(() {
      if (active) {
        _activeSegments.add(key);
      } else {
        _activeSegments.remove(key);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    if (widget.bucket.total <= 0) {
      return Align(
        alignment: Alignment.bottomCenter,
        child: Container(
          key: Key('trend-segment-${widget.bucket.tooltip}-empty'),
          height: 3,
          color: p.border.withValues(alpha: 0.7),
        ),
      );
    }

    return Column(
      mainAxisAlignment: MainAxisAlignment.end,
      children: [
        for (final stage in _kStages.reversed)
          if ((widget.bucket.counts[stage.key] ?? 0) > 0)
            Expanded(
              flex: widget.bucket.counts[stage.key]!,
              child: _TrendSegment(
                key: Key('trend-segment-${widget.bucket.tooltip}-${stage.key}'),
                bucket: widget.bucket,
                stage: stage,
                count: widget.bucket.counts[stage.key]!,
                active: _activeSegments.contains(stage.key),
                onActiveChanged: (active) => _setActive(stage.key, active),
              ),
            ),
      ],
    );
  }
}

class _TrendSegment extends StatelessWidget {
  final _TrendBucket bucket;
  final _StageMeta stage;
  final int count;
  final bool active;
  final ValueChanged<bool> onActiveChanged;

  const _TrendSegment({
    super.key,
    required this.bucket,
    required this.stage,
    required this.count,
    required this.active,
    required this.onActiveChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Stack(
      clipBehavior: Clip.none,
      alignment: Alignment.bottomCenter,
      children: [
        MouseRegion(
          onEnter: (_) => onActiveChanged(true),
          onHover: (_) => onActiveChanged(true),
          onExit: (_) => onActiveChanged(false),
          child: Listener(
            behavior: HitTestBehavior.opaque,
            onPointerDown: (_) => onActiveChanged(true),
            child: Container(width: double.infinity, color: stage.color),
          ),
        ),
        if (active)
          IgnorePointer(
            child: Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: OverflowBox(
                alignment: Alignment.bottomCenter,
                maxWidth: 170,
                maxHeight: double.infinity,
                child: SizedBox(
                  width: 170,
                  child: _ChartTooltip(
                    title: stage.label,
                    accent: stage.color,
                    details: [
                      bucket.tooltip,
                      '$count '
                          '${count == 1 ? 'classification' : 'classifications'}',
                      '${bucket.total} in this period',
                    ],
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _TrendLegend extends StatelessWidget {
  const _TrendLegend();

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    return Wrap(
      spacing: 12,
      runSpacing: 6,
      children: [
        for (final stage in _kStages)
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  color: stage.color,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 5),
              Text(stage.label, style: TextStyle(fontSize: 10, color: p.muted)),
            ],
          ),
      ],
    );
  }
}

class _QualityInsightsCard extends StatelessWidget {
  final double? averageConfidence;
  final Batch? latestAiBatch;

  const _QualityInsightsCard({
    required this.averageConfidence,
    required this.latestAiBatch,
  });

  @override
  Widget build(BuildContext context) {
    final notes = (latestAiBatch?.qualityNotes ?? '').trim();
    final recommendation = (latestAiBatch?.recommendation ?? '').trim();

    return SurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const FarmerPanelHeader(
            icon: Icons.auto_awesome_outlined,
            title: 'AI Quality Insights',
            subtitle: 'Brief findings from your own classification history.',
          ),
          _InsightRow(
            icon: Icons.insights_outlined,
            label: 'Average confidence',
            value: averageConfidence == null
                ? 'Confidence will appear after your first classification.'
                : '${(averageConfidence! * 100).toStringAsFixed(1)}% across '
                      'your classified records',
          ),
          if (notes.isNotEmpty)
            _InsightRow(
              icon: Icons.visibility_outlined,
              label: 'AI quality observation',
              value: _shortInsight(notes),
            ),
          if (recommendation.isNotEmpty)
            _InsightRow(
              icon: Icons.auto_awesome,
              label: 'AI recommendation',
              value: _shortInsight(recommendation),
            ),
          if (averageConfidence == null &&
              notes.isEmpty &&
              recommendation.isEmpty)
            const EmptyNote(
              'Insights will appear after your first classification.',
            ),
        ],
      ),
    );
  }
}

class _InsightRow extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;

  const _InsightRow({
    required this.icon,
    required this.label,
    required this.value,
  });

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: p.soft.withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(FarmerRadius.inner),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 28,
            height: 28,
            decoration: BoxDecoration(
              color: p.accent.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(FarmerRadius.control),
            ),
            child: Icon(icon, color: p.accent, size: 16),
          ),
          const SizedBox(width: FarmerSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 11,
                    letterSpacing: 0.3,
                    fontWeight: FontWeight.w800,
                    color: p.text,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  value,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11, color: p.muted, height: 1.35),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

enum _RecordsFailureKind { connection, authentication, server }

_RecordsFailureKind _recordsFailureKind(Object error) {
  if (error is ApiException) {
    if (error.statusCode == 401) return _RecordsFailureKind.authentication;

    final message = error.message.toLowerCase();
    if (error.statusCode == null &&
        (message.contains('cannot reach the backend server') ||
            message.contains('certificate') ||
            message.contains('cancelled'))) {
      return _RecordsFailureKind.connection;
    }

    return _RecordsFailureKind.server;
  }

  return _RecordsFailureKind.server;
}

Future<void> _endSession(WidgetRef ref, BuildContext context) async {
  if (ref.read(authProvider) == null) return;
  await ref.read(authProvider.notifier).signOut(clearServerSession: true);
  if (context.mounted) {
    Navigator.of(context).popUntil((route) => route.isFirst);
  }
}

Widget _recordsFailureCard({
  required BuildContext context,
  required WidgetRef ref,
  required Object error,
  required VoidCallback onRetry,
  String subject = 'your personal records',
}) {
  switch (_recordsFailureKind(error)) {
    case _RecordsFailureKind.connection:
      return FarmerStateCard(
        icon: Icons.cloud_off_outlined,
        title: 'Cannot reach the backend server.',
        detail:
            'Check your connection or confirm the backend is running, '
            'then try again.',
        onRetry: onRetry,
      );
    case _RecordsFailureKind.authentication:
      return FarmerStateCard(
        icon: Icons.lock_outline,
        title: 'Your session has expired.',
        detail: 'Sign in again to load your personal records.',
        actionLabel: 'Sign In Again',
        onAction: () => _endSession(ref, context),
      );
    case _RecordsFailureKind.server:
      return FarmerStateCard(
        icon: Icons.error_outline,
        title: 'Could not load $subject.',
        detail: 'The server could not complete the request. Please try again.',
        onRetry: onRetry,
      );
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

  Uint8List? _bytes;
  String? _fileName;
  int _size = 0;

  String _message = '';
  bool _isError = false;
  bool _busy = false;

  String _progressStep = '';
  int? _uploadPercent;

  Map<String, dynamic>? _result;
  String? _draftId;
  bool _saved = false;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _msg(String message, {bool error = false}) {
    if (!mounted) return;
    setState(() {
      _message = message;
      _isError = error;
    });
  }

  /// A changed field or photo makes an earlier preview stale.
  void _clearDraft() {
    if (_busy || (_draftId == null && _result == null)) return;
    setState(() {
      _draftId = null;
      _result = null;
      _saved = false;
    });
  }

  String _fmtSize(int bytes) => bytes < 1024 * 1024
      ? '${(bytes / 1024).toStringAsFixed(1)} KB'
      : '${(bytes / (1024 * 1024)).toStringAsFixed(2)} MB';

  String _stageLabel(String raw) => classificationResultLabel(raw);

  Future<void> _pick(ImageSource source) async {
    if (_busy) return;

    try {
      final picked = await pickCacaoImage(source);
      if (picked == null) return;
      _applyPickedImage(picked);
    } on ImagePickException catch (error) {
      _msg(error.message, error: true);
    } catch (_) {
      _msg('Could not read that image. Please try another one.', error: true);
    }
  }

  Future<void> _pickCamera() async {
    if (_busy) return;

    try {
      final picked = await captureCacaoImage(context);
      if (picked == null) return;
      _applyPickedImage(picked);
    } on ImagePickException catch (error) {
      _msg(error.message, error: true);
    } on CameraUnavailableException catch (error) {
      _msg(error.message, error: true);
    } catch (_) {
      _msg(
        'Camera is unavailable or access was denied. Try Choose Image instead.',
        error: true,
      );
    }
  }

  void _applyPickedImage(PickedImage picked) {
    setState(() {
      _bytes = picked.bytes;
      _fileName = picked.fileName;
      _size = picked.size;
      _draftId = null;
      _result = null;
      _saved = false;
      _progressStep = '';
    });
    _msg('Image ready for submission.');
  }

  void _remove() {
    if (_busy) return;
    setState(() {
      _bytes = null;
      _fileName = null;
      _size = 0;
      _draftId = null;
      _result = null;
      _saved = false;
      _progressStep = '';
    });
    _msg('Selected image removed.');
  }

  void _resetForm() {
    if (_busy) return;
    _name.clear();
    setState(() {
      _bytes = null;
      _fileName = null;
      _size = 0;
      _draftId = null;
      _result = null;
      _saved = false;
      _progressStep = '';
      _uploadPercent = null;
      _message = '';
      _isError = false;
    });
  }

  Future<void> _saveDraft({
    required String draftId,
    required Map<String, dynamic> analyzed,
  }) async {
    var aiResult = <String, dynamic>{};

    // Wait for the backend's background AI notes.
    for (var attempt = 0; attempt < 30; attempt++) {
      if (!mounted) return;

      try {
        final status = await CacaoApi.getAnalysisDraft(draftId: draftId);

        if (status['ai_ready'] == true) {
          aiResult = status;
          break;
        }
      } catch (_) {
        // Retry temporarily if the status request fails.
      }

      await Future.delayed(const Duration(seconds: 2));
    }

    if (!mounted) return;

    // Do not submit fallback notes if AI is still processing.
    if (aiResult.isEmpty) {
      setState(() {
        _busy = false;
        _draftId = draftId;
        _result = analyzed;
        _saved = false;
        _progressStep = '';
        _uploadPercent = null;
      });

      _msg(
        'AI notes are still processing. Please try saving again shortly.',
        error: true,
      );
      return;
    }

    // Merge the actual AI-generated results into the analysis.
    final updatedAnalysis = <String, dynamic>{
      ...analyzed,
      'quality_notes': aiResult['quality_notes'],
      'recommendation': aiResult['recommendation'],
      'engine': aiResult['engine'],
      'ai_engine': aiResult['engine'],
    };

    final saved = await CacaoApi.submitAnalysis(draftId: draftId);

    if (!mounted) return;

    final merged = <String, dynamic>{...updatedAnalysis, ...saved};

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
      _saved = true;
      _progressStep = '';
      _uploadPercent = null;
    });

    _msg('Batch successfully saved to your history.');
  }

  Future<void> _classify() async {
    // One request at a time, including the immediate save that follows it.
    if (_busy) return;

    final name = _name.text.trim();
    if (name.isEmpty) {
      return _msg('Please enter a batch name.', error: true);
    }

    final bytes = _bytes;
    if (bytes == null) {
      return _msg('Please choose a valid cacao photo.', error: true);
    }

    setState(() {
      _busy = true;
      _result = null;
      _draftId = null;
      _saved = false;
      _progressStep = 'Uploading image...';
      _uploadPercent = null;
    });
    _msg('Uploading image...');

    try {
      final analyzed = await CacaoApi.analyze(
        bytes: bytes,
        fileName: _fileName ?? 'cut-test.jpg',
        batchName: name,
        onSendProgress: (sent, total) {
          if (!mounted || total <= 0) return;
          final percent = (sent * 100 / total).round().clamp(0, 100);
          if (percent == _uploadPercent) return;
          setState(() {
            _uploadPercent = percent;
            _progressStep = percent >= 100
                ? 'Validating image...'
                : 'Uploading image...';
          });
        },
      );

      if (!mounted) return;

      if ('${analyzed['status']}' == 'waiting') {
        throw ApiException(
          '${analyzed['message'] ?? 'The CNN model is not ready yet.'}',
        );
      }

      final draftId = '${analyzed['draft_id'] ?? ''}';
      if (draftId.isEmpty) {
        throw const ApiException(
          'Analysis completed, but no draft ID was returned.',
        );
      }

      // Validation and inference both happen behind the same POST. Once the
      // bytes are sent, both steps are active; the backend response moves us
      // straight to preparing the result.
      setState(() {
        _result = analyzed;
        _draftId = draftId;
        _progressStep = 'Validating image...';
        _uploadPercent = null;
      });
      _msg('Validating image and analyzing cacao beans...');

      try {
        await _saveDraft(draftId: draftId, analyzed: analyzed);
      } on ApiException catch (error) {
        if (!mounted) return;
        setState(() {
          _busy = false;
          _progressStep = '';
        });
        _msg(
          'Result ready, but it could not be saved: ${error.message} '
          'Use Retry Save.',
          error: true,
        );
      } catch (_) {
        if (!mounted) return;
        setState(() {
          _busy = false;
          _progressStep = '';
        });
        _msg(
          'Result ready, but it could not be saved. Use Retry Save.',
          error: true,
        );
      }
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _progressStep = '';
        _uploadPercent = null;
      });

      if (isRetryable(error)) {
        await ref
            .read(pendingUploadsProvider.notifier)
            .enqueue(
              imageBytes: bytes,
              fileName: _fileName ?? 'cut-test.jpg',
              batchName: name,
              reason: error.message,
            );
        _msg(
          '${error.message} Your photo was saved to Pending Uploads.',
          error: true,
        );
      } else {
        _msg(error.message, error: true);
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _progressStep = '';
        _uploadPercent = null;
      });
      _msg('Could not analyze this photo. Please try again.', error: true);
    }
  }

  Future<void> _retrySave() async {
    final draftId = _draftId;
    final analyzed = _result;
    if (_busy || draftId == null || draftId.isEmpty || analyzed == null) return;

    setState(() {
      _busy = true;
      _progressStep = 'Preparing classification result...';
    });

    try {
      await _saveDraft(draftId: draftId, analyzed: analyzed);
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _progressStep = '';
      });
      _msg(error.message, error: true);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _progressStep = '';
      });
      _msg('Could not save the analysis. Please try again.', error: true);
    }
  }

  Future<void> _viewResultDetails() async {
    final result = _result;
    if (result == null) {
      return _msg('Analyze a cacao image first.', error: true);
    }

    final stage = '${result['predicted_class'] ?? ''}';
    final confidence = result['confidence'];
    final batchId = '${result['batch_id'] ?? ''}';
    final date = DateTime.tryParse('${result['created_at'] ?? ''}');

    if (_saved && batchId.isNotEmpty) {
      final detail = <String, dynamic>{
        'id': batchId,
        'name': '${result['batch_name'] ?? _name.text.trim()}',
        'latest_quality_notes': '${result['quality_notes'] ?? ''}',
        'latest_recommendation': '${result['recommendation'] ?? ''}',
        'status': 'Classified',
        'created_at': date?.toIso8601String(),
        'latest_filename': '${result['filename'] ?? _fileName ?? ''}',
        'latest_stage': stage,
        'latest_confidence': confidence,
        'record_count': 1,
        'records': [result],
      };
      await showFarmerBatchDetail(
        context,
        ref,
        Batch.fromApi(detail),
        detail: detail,
      );
      return;
    }

    await showDetailsDialog(context, 'Classification Result', [
      DetailRow('Batch Name', '${result['batch_name'] ?? _name.text.trim()}'),
      DetailRow('Fermentation Stage', _stageLabel(stage)),
      DetailRow(
        'Confidence Score',
        confidence is num
            ? '${(confidence * 100).toStringAsFixed(1)}%'
            : 'Unavailable',
      ),
      DetailRow('Status', _saved ? 'Saved to your history' : 'Not saved yet'),
      DetailRow('AI Quality Assessment', '${result['quality_notes'] ?? ''}'),
      DetailRow('AI Recommendations', '${result['recommendation'] ?? ''}'),
    ]);
  }

  Widget _resultCard(Pal p) {
    final result = _result;
    final stage = result == null ? '' : '${result['predicted_class'] ?? ''}';
    final confidence = result != null && result['confidence'] is num
        ? (result['confidence'] as num).toDouble()
        : null;
    final validation = result?['validation'] is Map
        ? Map<String, dynamic>.from(result!['validation'] as Map)
        : null;
    final validationValid = validation?['valid'] == true;
    final batchId = '${result?['batch_id'] ?? ''}';
    final date = DateTime.tryParse('${result?['created_at'] ?? ''}');
    final hasAiNotes =
        '${result?['quality_notes'] ?? ''}'.trim().isNotEmpty ||
        '${result?['recommendation'] ?? ''}'.trim().isNotEmpty;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        FarmerPanelHeader(
          icon: Icons.analytics_outlined,
          title: 'Classification Summary',
          subtitle: _saved
              ? 'Saved to your personal Batch History.'
              : 'Your result appears here immediately after analysis.',
        ),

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
                    'Analyze a cacao photo to preview its fermentation stage '
                    'and receive the result immediately.',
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
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: validationValid
                  ? AppColors.green.withValues(alpha: 0.12)
                  : AppColors.red.withValues(alpha: 0.10),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: validationValid ? AppColors.green : AppColors.red,
              ),
            ),
            child: Row(
              children: [
                Icon(
                  validationValid
                      ? Icons.verified_user_outlined
                      : Icons.warning_amber_outlined,
                  color: validationValid ? AppColors.green : AppColors.red,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Image Quality Validation',
                        style: TextStyle(fontWeight: FontWeight.w800),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        validation == null
                            ? 'Validation information unavailable.'
                            : validationValid
                            ? 'Valid cut-test image.'
                            : 'The image was rejected: ${validation['detail'] ?? validation['message'] ?? validation['reason'] ?? 'not a valid cut-test photo'}.',
                        style: TextStyle(fontSize: 11.5, color: p.muted),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),

          if (_bytes != null)
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: Stack(
                alignment: Alignment.topLeft,
                children: [
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 240),
                    child: Image.memory(
                      _bytes!,
                      width: double.infinity,
                      fit: BoxFit.contain,
                    ),
                  ),
                  Container(
                    margin: const EdgeInsets.all(10),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: validationValid ? AppColors.green : AppColors.red,
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      validationValid
                          ? 'VALID CUT-TEST IMAGE'
                          : 'IMAGE REJECTED',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.4,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 14),

          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: p.soft,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: p.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'FERMENTATION CLASSIFICATION RESULT',
                  style: TextStyle(
                    fontSize: 10,
                    letterSpacing: 1,
                    fontWeight: FontWeight.w800,
                    color: p.muted,
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  _stageLabel(stage),
                  style: TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w900,
                    color: p.text,
                  ),
                ),
                if (confidence != null) ...[
                  const SizedBox(height: 10),
                  LinearProgressIndicator(
                    value: confidence.clamp(0.0, 1.0),
                    minHeight: 6,
                    backgroundColor: p.border,
                    color: p.accent,
                  ),
                  const SizedBox(height: 5),
                  Text(
                    'Classification Confidence ${(confidence * 100).toStringAsFixed(1)}%',
                    style: TextStyle(fontSize: 12, color: p.muted),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 12),

          Container(
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(14, 8, 14, 10),
            decoration: BoxDecoration(
              color: p.soft,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: p.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                DetailRow(
                  'Batch Name',
                  '${result['batch_name'] ?? _name.text.trim()}',
                ),
                if (batchId.isNotEmpty) DetailRow('Batch ID', batchId),
                DetailRow(
                  'Date Classified',
                  date == null ? 'Unavailable' : fmtDate(date),
                ),
                DetailRow(
                  'Status',
                  _saved ? 'Saved to your history' : 'Not saved yet',
                ),
                if (hasAiNotes) const Divider(height: 18),
                if ('${result['quality_notes'] ?? ''}'.trim().isNotEmpty)
                  DetailRow(
                    'AI Quality Assessment',
                    '${result['quality_notes']}',
                  ),
                if ('${result['recommendation'] ?? ''}'.trim().isNotEmpty)
                  DetailRow(
                    'AI Recommendations',
                    '${result['recommendation']}',
                  ),
                if ('${result['ai_engine'] ?? ''}' == 'rule_based_fallback')
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(
                      'The AI service was unavailable, so this guidance is '
                      'based on the classification result.',
                      style: TextStyle(fontSize: 11, color: p.muted),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 14),

          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton.icon(
                onPressed: _viewResultDetails,
                icon: const Icon(Icons.visibility_outlined, size: 17),
                label: const Text('View Result Details'),
              ),
              OutlinedButton.icon(
                onPressed: () => widget.goTo(2),
                icon: const Icon(Icons.inventory_2_outlined, size: 17),
                label: const Text('View Batch History'),
              ),
              OutlinedButton.icon(
                onPressed: _resetForm,
                icon: const Icon(Icons.add_a_photo_outlined, size: 17),
                label: const Text('Classify Another Image'),
              ),
              if (!_saved && _draftId != null)
                OutlinedButton.icon(
                  onPressed: _busy ? null : _retrySave,
                  icon: const Icon(Icons.refresh, size: 17),
                  label: const Text('Retry Save'),
                ),
            ],
          ),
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
        Padding(
          padding: const EdgeInsets.only(bottom: 16),
          child: Text(
            'Upload a cut-test photo to receive an immediate result.',
            style: TextStyle(fontSize: 12, color: p.muted),
          ),
        ),
        LayoutBuilder(
          builder: (context, workspaceBox) {
            final uploadCard = SizedBox(
              width: double.infinity,
              child: SurfaceCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const FarmerPanelHeader(
                      icon: Icons.add_a_photo_outlined,
                      title: 'Submit Cut-Test Image',
                      subtitle:
                          'Name your batch and upload a clear cut-test photo.',
                    ),
                    const FarmerFormSectionLabel(
                      label: 'Batch details',
                      icon: Icons.edit_outlined,
                    ),

                    SizedBox(
                      width: double.infinity,
                      child: TextField(
                        controller: _name,
                        enabled: !_busy,
                        onChanged: (_) => _clearDraft(),
                        maxLength: 80,
                        decoration: const InputDecoration(
                          labelText: 'Batch Name *',
                          hintText: 'e.g. Cacao Batch 001',
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),

                    const FarmerFormSectionLabel(
                      label: 'Cut-test photo',
                      icon: Icons.image_outlined,
                    ),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(20),
                      decoration: BoxDecoration(
                        color: p.soft.withValues(alpha: 0.55),
                        borderRadius: BorderRadius.circular(FarmerRadius.inner),
                        border: Border.all(
                          color: p.accent.withValues(alpha: 0.35),
                          width: 1.5,
                        ),
                      ),
                      child: Column(
                        children: [
                          if (_bytes == null) ...[
                            Icon(
                              Icons.cloud_upload_outlined,
                              size: 38,
                              color: p.accent,
                            ),
                            const SizedBox(height: 5),
                            Text(
                              'Upload Cut-Test Photo',
                              style: TextStyle(
                                fontWeight: FontWeight.w800,
                                color: p.text,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              'Choose a clear image of the cut cacao beans.',
                              style: TextStyle(fontSize: 12, color: p.muted),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              'JPG or PNG · Maximum 10 MB',
                              style: TextStyle(fontSize: 11, color: p.muted),
                            ),
                            const SizedBox(height: 12),
                            Wrap(
                              alignment: WrapAlignment.center,
                              spacing: 10,
                              runSpacing: 10,
                              children: [
                                FilledButton.icon(
                                  onPressed: _busy ? null : _pickCamera,
                                  icon: const Icon(
                                    Icons.photo_camera_outlined,
                                    size: 18,
                                  ),
                                  label: const Text('Capture Photo'),
                                ),
                                OutlinedButton.icon(
                                  onPressed: _busy
                                      ? null
                                      : () => _pick(ImageSource.gallery),
                                  icon: const Icon(
                                    Icons.photo_library_outlined,
                                    size: 18,
                                  ),
                                  label: const Text('Choose Image'),
                                ),
                              ],
                            ),
                          ] else ...[
                            LayoutBuilder(
                              builder: (context, previewBox) {
                                final sideBySide = previewBox.maxWidth >= 660;
                                final imageWidth = sideBySide
                                    ? (previewBox.maxWidth * 0.46)
                                          .clamp(320.0, 392.0)
                                          .toDouble()
                                    : math
                                          .min(previewBox.maxWidth, 392.0)
                                          .toDouble();
                                final imageHeight = (imageWidth * 0.68)
                                    .clamp(220.0, 280.0)
                                    .toDouble();

                                final fileName = _fileName ?? '';
                                final dot = fileName.lastIndexOf('.');
                                final fileType =
                                    dot >= 0 && dot < fileName.length - 1
                                    ? fileName.substring(dot + 1).toUpperCase()
                                    : 'IMAGE';

                                // A contain-fit frame keeps the whole cut-test
                                // photo visible without stretching or upscaling it.
                                final preview = Container(
                                  width: imageWidth,
                                  height: imageHeight,
                                  decoration: BoxDecoration(
                                    color: p.card,
                                    borderRadius: BorderRadius.circular(14),
                                  ),
                                  child: Center(
                                    child: ConstrainedBox(
                                      constraints: BoxConstraints(
                                        maxWidth: imageWidth,
                                        maxHeight: imageHeight,
                                      ),
                                      child: ClipRRect(
                                        borderRadius: BorderRadius.circular(10),
                                        child: Image.memory(
                                          _bytes!,
                                          fit: BoxFit.contain,
                                        ),
                                      ),
                                    ),
                                  ),
                                );

                                final details = Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Icon(
                                          Icons.image_outlined,
                                          size: 16,
                                          color: p.accent,
                                        ),
                                        const SizedBox(width: 8),
                                        Text(
                                          'Selected Photo',
                                          style: TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w800,
                                            color: p.accent,
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 8),
                                    Text(
                                      fileName,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 14,
                                        fontWeight: FontWeight.w700,
                                        color: p.text,
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      '${_fmtSize(_size)} · $fileType',
                                      style: TextStyle(
                                        fontSize: 11,
                                        color: p.muted,
                                      ),
                                    ),
                                    const SizedBox(height: 14),
                                    Wrap(
                                      spacing: 8,
                                      runSpacing: 8,
                                      children: [
                                        FilledButton.icon(
                                          onPressed: _busy
                                              ? null
                                              : () =>
                                                    _pick(ImageSource.gallery),
                                          icon: const Icon(
                                            Icons.upload_outlined,
                                            size: 18,
                                          ),
                                          label: const Text('Upload Another'),
                                        ),
                                        TextButton.icon(
                                          onPressed: _busy ? null : _remove,
                                          icon: const Icon(
                                            Icons.delete_outline,
                                            size: 18,
                                          ),
                                          label: const Text('Remove'),
                                          style: TextButton.styleFrom(
                                            foregroundColor: AppColors.red,
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 12),
                                    Text(
                                      'JPG or PNG · Maximum 10 MB',
                                      style: TextStyle(
                                        fontSize: 11,
                                        color: p.muted,
                                      ),
                                    ),
                                  ],
                                );

                                if (sideBySide) {
                                  return Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.center,
                                    children: [
                                      preview,
                                      const SizedBox(width: 18),
                                      Container(
                                        width: 1,
                                        height: imageHeight * 0.86,
                                        color: p.border.withValues(alpha: 0.7),
                                      ),
                                      const SizedBox(width: 18),
                                      Expanded(child: details),
                                    ],
                                  );
                                }
                                return Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Center(child: preview),
                                    const SizedBox(height: 16),
                                    details,
                                  ],
                                );
                              },
                            ),
                          ],
                        ],
                      ),
                    ),

                    if (_busy) ...[
                      const SizedBox(height: 14),
                      _ProgressPanel(
                        currentStep: _progressStep,
                        uploadPercent: _uploadPercent,
                      ),
                    ],

                    if (_message.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: FarmerSpacing.md),
                        child: Container(
                          width: double.infinity,
                          padding: const EdgeInsets.symmetric(
                            horizontal: FarmerSpacing.md,
                            vertical: FarmerSpacing.sm + 2,
                          ),
                          decoration: BoxDecoration(
                            color: (_isError ? AppColors.red : AppColors.green)
                                .withValues(alpha: 0.10),
                            borderRadius: BorderRadius.circular(
                              FarmerRadius.inner,
                            ),
                            border: Border.all(
                              color:
                                  (_isError ? AppColors.red : AppColors.green)
                                      .withValues(alpha: 0.30),
                            ),
                          ),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Icon(
                                _isError
                                    ? Icons.error_outline
                                    : Icons.check_circle_outline,
                                size: 16,
                                color: _isError
                                    ? AppColors.red
                                    : AppColors.green,
                              ),
                              const SizedBox(width: FarmerSpacing.sm),
                              Expanded(
                                child: Text(
                                  _message,
                                  style: TextStyle(
                                    fontSize: 12,
                                    height: 1.4,
                                    color: _isError
                                        ? AppColors.red
                                        : AppColors.green,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),

                    const SizedBox(height: 16),
                    Wrap(
                      alignment: WrapAlignment.center,
                      spacing: 10,
                      runSpacing: 10,
                      children: [
                        FilledButton.icon(
                          onPressed: _busy ? null : _classify,
                          icon: const Icon(Icons.auto_awesome, size: 18),
                          label: Text(
                            _busy ? 'Classifying...' : 'Classify Image',
                          ),
                        ),
                        OutlinedButton.icon(
                          onPressed: _busy ? null : _resetForm,
                          icon: const Icon(Icons.clear_all_outlined, size: 18),
                          label: const Text('Clear Form'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            );

            final resultCard = SizedBox(
              width: double.infinity,
              child: SurfaceCard(child: _resultCard(p)),
            );

            if (workspaceBox.maxWidth < 1080) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [uploadCard, const SizedBox(height: 16), resultCard],
              );
            }

            final resultWidth = workspaceBox.maxWidth >= 1280 ? 430.0 : 390.0;
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: uploadCard),
                const SizedBox(width: 20),
                SizedBox(width: resultWidth, child: resultCard),
              ],
            );
          },
        ),

        const SizedBox(height: 16),
        const _PendingQueuePanel(),
      ],
    );
  }
}

class _ProgressPanel extends StatelessWidget {
  final String currentStep;
  final int? uploadPercent;

  const _ProgressPanel({
    required this.currentStep,
    required this.uploadPercent,
  });

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    final activeIndex = _kProgressSteps.indexOf(currentStep);
    final index = activeIndex < 0 ? 0 : activeIndex;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: p.soft,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: p.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (var i = 0; i < _kProgressSteps.length; i++) ...[
            Row(
              children: [
                SizedBox(
                  width: 18,
                  height: 18,
                  child: i < index || (i == 0 && uploadPercent == 100)
                      ? Icon(
                          Icons.check_circle,
                          size: 17,
                          color: AppColors.green,
                        )
                      : i == index || (index == 1 && i == 2)
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Icon(
                          Icons.radio_button_unchecked,
                          size: 17,
                          color: p.muted,
                        ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    _kProgressSteps[i],
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: i == index
                          ? FontWeight.w800
                          : FontWeight.w500,
                      color: i == index ? p.text : p.muted,
                    ),
                  ),
                ),
              ],
            ),
            if (i < _kProgressSteps.length - 1) const SizedBox(height: 9),
          ],
          if (index == 0 && uploadPercent != null)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: LinearProgressIndicator(value: uploadPercent! / 100),
            ),
        ],
      ),
    );
  }
}

/// Shows queued photos belonging to the signed-in farmer only.
class _PendingQueuePanel extends ConsumerWidget {
  const _PendingQueuePanel();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = Pal.of(context);
    final owner = ref.watch(pendingUploadOwnerProvider);
    final queue = ref
        .watch(pendingUploadsProvider)
        .where((item) => pendingUploadBelongsToOwner(item, owner))
        .toList();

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
                onPressed: retryNow,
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

class _HistoryDropdown extends StatelessWidget {
  final double height;
  final String value;
  final String label;
  final List<DropdownMenuItem<String>> items;
  final ValueChanged<String?> onChanged;

  const _HistoryDropdown({
    required this.height,
    required this.value,
    required this.label,
    required this.items,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(10),
      borderSide: BorderSide(color: p.border),
    );

    return SizedBox(
      width: double.infinity,
      height: height,
      child: DropdownButtonFormField<String>(
        initialValue: value,
        isExpanded: true,
        isDense: true,
        decoration: InputDecoration(
          labelText: label,
          floatingLabelBehavior: FloatingLabelBehavior.always,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 12,
            vertical: 6,
          ),
          filled: true,
          fillColor: p.soft.withValues(alpha: 0.55),
          border: border,
          enabledBorder: border,
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: BorderSide(color: p.accent, width: 1.5),
          ),
        ),
        items: items,
        onChanged: onChanged,
      ),
    );
  }
}

/// Small stored-photo thumbnail for one history row. Missing or unreachable
/// images fall back to an icon without affecting the rest of the page.
class _BatchThumbnail extends StatefulWidget {
  final Batch batch;
  final double size;

  const _BatchThumbnail({required this.batch, this.size = 44});

  @override
  State<_BatchThumbnail> createState() => _BatchThumbnailState();
}

class _BatchThumbnailState extends State<_BatchThumbnail> {
  late final Future<String?> _imagePath;

  @override
  void initState() {
    super.initState();
    _imagePath = _load();
  }

  Future<String?> _load() async {
    final id = int.tryParse(widget.batch.id.trim());
    if (id == null) return null;
    try {
      final detail = await CacaoApi.fetchBatchDetail(id);
      return await farmerBatchImageUrlFrom(detail);
    } catch (_) {
      return null;
    }
  }

  Widget _placeholder(IconData icon) {
    final p = Pal.of(context);
    return Container(
      width: widget.size,
      height: widget.size,
      decoration: BoxDecoration(
        color: p.soft,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: p.border),
      ),
      child: Icon(icon, size: widget.size * 0.43, color: p.accent),
    );
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<String?>(
      future: _imagePath,
      builder: (context, snapshot) {
        final path = snapshot.data?.trim() ?? '';
        if (snapshot.hasData && path.isNotEmpty) {
          final url = Uri.parse(CacaoApi.client.options.baseUrl)
              .resolve(path)
              .toString();
          return ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: Image.network(
              url,
              width: widget.size,
              height: widget.size,
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) =>
                  _placeholder(Icons.broken_image_outlined),
            ),
          );
        }
        return _placeholder(
          snapshot.connectionState == ConnectionState.waiting
              ? Icons.image_outlined
              : Icons.image_not_supported_outlined,
        );
      },
    );
  }
}

class _ResultBadge extends StatelessWidget {
  final String? stage;

  const _ResultBadge({required this.stage});

  @override
  Widget build(BuildContext context) {
    final key = _stageKey(stage ?? '');
    final color = switch (key) {
      'over_fermented' => AppColors.red,
      'well_fermented' => AppColors.green,
      'partially_fermented' => AppColors.amber,
      'unfermented' => AppColors.violet,
      _ => Pal.of(context).muted,
    };
    final label = key.isEmpty ? 'No result' : classificationResultLabel(key);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 10.5,
          fontWeight: FontWeight.w800,
          color: color,
        ),
      ),
    );
  }
}

class _HistoryEmptyState extends StatelessWidget {
  final VoidCallback onAction;

  const _HistoryEmptyState({required this.onAction});

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 36),
      child: Column(
        children: [
          Icon(Icons.inventory_2_outlined, size: 46, color: p.accent),
          const SizedBox(height: 12),
          Text(
            'No Batches Yet',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w800,
              color: p.text,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Your submitted cacao batches will appear here.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12, color: p.muted),
          ),
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: onAction,
            icon: const Icon(Icons.add_a_photo_outlined, size: 18),
            label: const Text('Classify Beans'),
          ),
        ],
      ),
    );
  }
}

class _HistoryNoResultsState extends StatelessWidget {
  final VoidCallback onClear;

  const _HistoryNoResultsState({required this.onClear});

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 32),
      child: Column(
        children: [
          Icon(Icons.filter_alt_off_outlined, size: 40, color: p.muted),
          const SizedBox(height: 10),
          Text(
            'No matching batches found.',
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w800,
              color: p.text,
            ),
          ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: onClear,
            icon: const Icon(Icons.clear_all_outlined, size: 17),
            label: const Text('Clear Filters'),
          ),
        ],
      ),
    );
  }
}

/// Shared column definition used by both the header and every data row, so a
/// badge or button can never shift one column out of line with its heading.
class _HistoryColumn {
  const _HistoryColumn({
    required this.label,
    required this.width,
    required this.alignment,
  });

  final String label;
  final double width;
  final Alignment alignment;
}

class _HistoryTable extends StatelessWidget {
  static const _columns = <_HistoryColumn>[
    _HistoryColumn(label: '#', width: 44, alignment: Alignment.center),
    _HistoryColumn(
      label: 'BATCH NAME',
      width: 200,
      alignment: Alignment.centerLeft,
    ),
    _HistoryColumn(label: 'PHOTO', width: 76, alignment: Alignment.center),
    _HistoryColumn(
      label: 'CLASSIFICATION RESULT',
      width: 152,
      alignment: Alignment.centerLeft,
    ),
    _HistoryColumn(label: 'CONFIDENCE', width: 96, alignment: Alignment.center),
    _HistoryColumn(
      label: 'DATE CLASSIFIED',
      width: 148,
      alignment: Alignment.centerLeft,
    ),
    _HistoryColumn(label: 'STATUS', width: 116, alignment: Alignment.center),
    _HistoryColumn(label: 'ACTION', width: 132, alignment: Alignment.center),
  ];

  static double get _minWidth =>
      _columns.fold<double>(0, (sum, column) => sum + column.width);

  final List<Batch> rows;
  final int startIndex;
  final Set<String> selectedIds;
  final bool allFilteredSelected;
  final bool someFilteredSelected;
  final bool selectionEnabled;
  final ValueChanged<String> onSelectionChanged;
  final ValueChanged<bool?> onToggleAll;
  final void Function(Batch) onView;

  const _HistoryTable({
    required this.rows,
    required this.startIndex,
    required this.selectedIds,
    required this.allFilteredSelected,
    required this.someFilteredSelected,
    required this.selectionEnabled,
    required this.onSelectionChanged,
    required this.onToggleAll,
    required this.onView,
  });

  Widget _cell(int index, {required double height, required Widget child}) {
    final column = _columns[index];
    return Expanded(
      flex: column.width.round(),
      child: Container(
        height: height,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        alignment: column.alignment,
        child: child,
      ),
    );
  }

  Widget _text(String text, TextStyle style) =>
      Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, style: style);

  Widget _compactCheckbox({
    required Key key,
    required bool? value,
    bool tristate = false,
    required ValueChanged<bool?> onChanged,
  }) {
    return SizedBox(
      width: 24,
      height: 24,
      child: FittedBox(
        fit: BoxFit.contain,
        child: Checkbox(
          key: key,
          value: value,
          tristate: tristate,
          materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
          visualDensity: VisualDensity.compact,
          onChanged: selectionEnabled ? onChanged : null,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    const rowHeight = 64.0;
    const headerHeight = 44.0;
    final headerStyle = TextStyle(
      fontSize: 10,
      letterSpacing: 0.6,
      fontWeight: FontWeight.w800,
      color: p.muted,
    );
    final bodyStyle = TextStyle(fontSize: 12, color: p.text);

    Widget fitted(Widget child) => FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.center,
      child: child,
    );

    Widget dataRow(Batch batch, int number) {
      final date = batch.classifiedAt ?? batch.createdAt;
      return Container(
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(color: p.border.withValues(alpha: 0.7)),
          ),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            _cell(
              0,
              height: rowHeight,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _compactCheckbox(
                      key: ValueKey<String>('history-select-${batch.id}'),
                      value: selectedIds.contains(batch.id),
                      onChanged: (_) => onSelectionChanged(batch.id),
                    ),
                    const SizedBox(width: 2),
                    _text('$number', bodyStyle),
                  ],
                ),
              ),
            ),
            _cell(1, height: rowHeight, child: _text(batch.name, bodyStyle)),
            _cell(
              2,
              height: rowHeight,
              child: _BatchThumbnail(batch: batch, size: 36),
            ),
            _cell(
              3,
              height: rowHeight,
              child: fitted(_ResultBadge(stage: batch.stage)),
            ),
            _cell(
              4,
              height: rowHeight,
              child: _text(batch.confidenceLabel, bodyStyle),
            ),
            _cell(5, height: rowHeight, child: _text(fmtDate(date), bodyStyle)),
            _cell(
              6,
              height: rowHeight,
              child: fitted(StatusBadge(batch.status)),
            ),
            _cell(
              7,
              height: rowHeight,
              child: fitted(
                TextButton.icon(
                  onPressed: () => onView(batch),
                  icon: const Icon(Icons.visibility_outlined, size: 16),
                  label: const Text('View Details'),
                ),
              ),
            ),
          ],
        ),
      );
    }

    return LayoutBuilder(
      builder: (context, box) {
        final tableWidth = box.maxWidth < _minWidth ? _minWidth : box.maxWidth;
        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: SizedBox(
            width: tableWidth,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  decoration: BoxDecoration(
                    color: p.soft,
                    borderRadius: const BorderRadius.vertical(
                      top: Radius.circular(12),
                    ),
                    border: Border.all(color: p.border),
                  ),
                  child: Row(
                    children: [
                      for (var i = 0; i < _columns.length; i++)
                        if (i == 0)
                          _cell(
                            i,
                            height: headerHeight,
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  _compactCheckbox(
                                    key: const Key(
                                      'history-select-all-checkbox',
                                    ),
                                    value: allFilteredSelected
                                        ? true
                                        : someFilteredSelected
                                        ? null
                                        : false,
                                    tristate: true,
                                    onChanged: onToggleAll,
                                  ),
                                  const SizedBox(width: 2),
                                  _text(_columns[i].label, headerStyle),
                                ],
                              ),
                            ),
                          )
                        else
                          _cell(
                            i,
                            height: headerHeight,
                            child: _text(_columns[i].label, headerStyle),
                          ),
                    ],
                  ),
                ),
                for (var i = 0; i < rows.length; i++)
                  dataRow(rows[i], startIndex + i + 1),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _History extends ConsumerStatefulWidget {
  final void Function(int) goTo;

  const _History({required this.goTo});

  @override
  ConsumerState<_History> createState() => _HistoryState();
}

class _HistoryState extends ConsumerState<_History> {
  final _search = TextEditingController();
  String _status = 'All';
  String _stageFilter = 'all';
  String _dateFilter = 'all';
  int _page = 0;
  final Set<String> _selectedIds = <String>{};
  bool _exporting = false;
  String _exportProgress = '';

  static const _pageSize = 5;
  static const _toolbarGap = 12.0;
  static const _toolbarControlHeight = 56.0;
  static const _statuses = ['All', 'Pending', 'Classified'];
  static const _stageFilterOrder = [
    'over_fermented',
    'well_fermented',
    'partially_fermented',
    'unfermented',
  ];
  static const _dateFilters = {
    'all': 'All Dates',
    'today': 'Today',
    '7': 'Last 7 Days',
    '30': 'Last 30 Days',
  };

  void _toggleSelection(String id) {
    if (_exporting) return;
    setState(() {
      if (_selectedIds.contains(id)) {
        _selectedIds.remove(id);
      } else {
        _selectedIds.add(id);
      }
    });
  }

  void _toggleAllFiltered(List<Batch> filtered, bool? selected) {
    if (_exporting) return;
    setState(() {
      for (final batch in filtered) {
        if (selected == true) {
          _selectedIds.add(batch.id);
        } else {
          _selectedIds.remove(batch.id);
        }
      }
    });
  }

  String _bulkFileName(String prefix) =>
      '${prefix}_${DateFormat('yyyy-MM-dd').format(DateTime.now())}.pdf';

  Future<void> _exportReports(
    List<Batch> targets, {
    required String fileName,
  }) async {
    if (_exporting || targets.isEmpty) return;
    setState(() {
      _exporting = true;
      _exportProgress = 'Loading 0 of ${targets.length} reports...';
    });

    final farmer = ref.read(authProvider);
    final reports = <FarmerBatchReportData>[];
    final imageBytesByUrl = <String, Uint8List?>{};
    final skipped = <String>[];

    try {
      for (var i = 0; i < targets.length; i++) {
        final batch = targets[i];
        final id = int.tryParse(batch.id.trim());
        if (id == null) {
          skipped.add(batch.name);
          continue;
        }
        Map<String, dynamic> detail;
        try {
          detail = await CacaoApi.fetchBatchDetail(id);
        } on Object {
          // Ownership is enforced server-side. Never include a batch whose
          // detail could not be loaded for the signed-in farmer.
          skipped.add(batch.name);
          continue;
        }
        if (!mounted) return;
        setState(() {
          _exportProgress = 'Loading ${i + 1} of ${targets.length} reports...';
        });

        final imageUrl = FarmerBatchReport.imageUrlFrom(detail);
        final imageBytes = imageUrl == null
            ? const <String, Uint8List?>{}
            : await FarmerBatchReport.preloadImageBytes([imageUrl]);
        reports.add(
          FarmerBatchReportData(
            batch: batch,
            detail: detail,
            farmer: farmer,
            imageUrl: imageUrl,
          ),
        );
        // downloadConsolidated reads these already-loaded bytes by URL.
        imageBytesByUrl.addAll(imageBytes);
      }

      if (reports.isEmpty) {
        if (!mounted) return;
        _showExportMessage('No reports could be loaded. Nothing was saved.');
        return;
      }

      if (!mounted) return;
      setState(() {
        _exportProgress = 'Building one consolidated PDF...';
      });

      await FarmerBatchReport.downloadConsolidated(
        reports,
        imageBytesByUrl: imageBytesByUrl,
        fileName: fileName,
      );

      if (!mounted) return;
      final skippedNote = skipped.isEmpty
          ? ''
          : ' ${skipped.length} ${skipped.length == 1 ? 'batch' : 'batches'} '
                'could not be loaded.';
      _showExportMessage(
        '${reports.length} ${reports.length == 1 ? 'report' : 'reports'} '
        'downloaded.$skippedNote',
      );
    } on Object catch (error) {
      if (!mounted) return;
      final message = error is ApiException ? error.message : '$error';
      _showExportMessage('Could not generate the reports: $message');
    } finally {
      if (mounted) {
        setState(() {
          _exporting = false;
          _exportProgress = '';
        });
      }
    }
  }

  void _showExportMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  List<Widget> _pageButtons(int pageCount) {
    final pages = <int>{
      0,
      pageCount - 1,
      _page - 1,
      _page,
      _page + 1,
    }.where((page) => page >= 0 && page < pageCount).toList()..sort();

    final controls = <Widget>[];
    for (var i = 0; i < pages.length; i++) {
      if (i > 0 && pages[i] - pages[i - 1] > 1) {
        controls.add(
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 2),
            child: Text(
              '...',
              style: TextStyle(fontSize: 12, color: Pal.of(context).muted),
            ),
          ),
        );
      }
      final page = pages[i];
      final current = page == _page;
      controls.add(
        SizedBox(
          width: 36,
          height: 34,
          child: current
              ? FilledButton(
                  style: FilledButton.styleFrom(
                    padding: EdgeInsets.zero,
                    textStyle: const TextStyle(fontSize: 12),
                  ),
                  onPressed: null,
                  child: Text('${page + 1}'),
                )
              : OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    padding: EdgeInsets.zero,
                    textStyle: const TextStyle(fontSize: 12),
                  ),
                  onPressed: _exporting
                      ? null
                      : () => setState(() => _page = page),
                  child: Text('${page + 1}'),
                ),
        ),
      );
    }
    return controls;
  }

  bool _matchesDateFilter(Batch batch) {
    if (_dateFilter == 'all') return true;
    final date = batch.classifiedAt ?? batch.createdAt;
    final now = DateTime.now();
    if (date.isAfter(now)) return false;

    switch (_dateFilter) {
      case 'today':
        return date.year == now.year &&
            date.month == now.month &&
            date.day == now.day;
      case '7':
        return now.difference(date).inDays < 7;
      case '30':
        return now.difference(date).inDays < 30;
      default:
        return true;
    }
  }

  void _clearFilters() {
    if (_exporting) return;
    setState(() {
      _search.clear();
      _status = 'All';
      _stageFilter = 'all';
      _dateFilter = 'all';
      _page = 0;
    });
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    final async = ref.watch(serverBatchesProvider);
    final batches = switch (async) {
      AsyncData(value: final value) => value,
      _ => const <Batch>[],
    };

    // Selection survives local filtering and pagination. IDs are pruned only
    // when the provider itself delivers a different (refreshed) owner list.
    ref.listen(serverBatchesProvider, (previous, next) {
      final fresh = switch (next) {
        AsyncData(value: final value) => value,
        _ => null,
      };
      if (fresh == null) return;
      final old = switch (previous) {
        AsyncData(value: final value) => value,
        _ => null,
      };
      if (old != null && identical(old, fresh)) return;
      final validIds = fresh.map((batch) => batch.id).toSet();
      if (_selectedIds.any((id) => !validIds.contains(id))) {
        setState(() => _selectedIds.retainWhere(validIds.contains));
      }
    });

    final query = _search.text.trim().toLowerCase();

    var filtered = batches.where((batch) {
      if (_status != 'All' && batch.status != _status) return false;
      if (_stageFilter != 'all' &&
          _stageKey(batch.stage ?? '') != _stageFilter) {
        return false;
      }
      if (!_matchesDateFilter(batch)) return false;
      if (query.isEmpty) return true;
      return batch.name.toLowerCase().contains(query) ||
          batch.id.toLowerCase().contains(query) ||
          (batch.stage ?? '').toLowerCase().contains(query);
    }).toList()..sort((a, b) => b.createdAt.compareTo(a.createdAt));

    final allFilteredSelected =
        filtered.isNotEmpty &&
        filtered.every((batch) => _selectedIds.contains(batch.id));
    final someFilteredSelected = filtered.any(
      (batch) => _selectedIds.contains(batch.id),
    );

    final pageCount = filtered.isEmpty
        ? 1
        : (filtered.length + _pageSize - 1) ~/ _pageSize;
    if (_page >= pageCount) _page = pageCount - 1;
    final pageItems = filtered.skip(_page * _pageSize).take(_pageSize).toList();
    final rangeStart = _page * _pageSize + (filtered.isEmpty ? 0 : 1);
    final rangeEnd = _page * _pageSize + pageItems.length;

    void refresh() {
      ref.invalidate(serverBatchesProvider);
      ref.invalidate(trendsProvider);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 16),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  'Only the batches you submitted.',
                  style: TextStyle(fontSize: 12, color: p.muted),
                ),
              ),
              const SizedBox(width: 12),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: p.accent,
                  side: BorderSide(color: p.accent.withValues(alpha: 0.4)),
                ),
                icon: const Icon(Icons.refresh, size: 18),
                label: const Text('Refresh Records'),
                onPressed: async.isLoading || _exporting ? null : refresh,
              ),
            ],
          ),
        ),

        SurfaceCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const FarmerFormSectionLabel(
                label: 'Filters',
                icon: Icons.filter_list_outlined,
              ),
              LayoutBuilder(
                builder: (context, box) {
                  final border = OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: BorderSide(color: p.border),
                  );
                  final columns = box.maxWidth >= 760
                      ? 4
                      : box.maxWidth >= 340
                      ? 2
                      : 1;

                  // One ordered control list, distributed with equal flex
                  // values. Every breakpoint therefore shares the same widths,
                  // heights, padding and gap strategy.
                  final controls = <Widget>[
                    SizedBox(
                      height: _toolbarControlHeight,
                      child: TextField(
                        controller: _search,
                        enabled: !async.isLoading && !_exporting,
                        onChanged: (_) {
                          if (_exporting) return;
                          setState(() => _page = 0);
                        },
                        decoration: InputDecoration(
                          labelText: 'Search Batch Records',
                          hintText: 'Search batch records...',
                          floatingLabelBehavior: FloatingLabelBehavior.always,
                          prefixIcon: const Icon(Icons.search, size: 18),
                          suffixIcon: _search.text.isEmpty
                              ? null
                              : IconButton(
                                  tooltip: 'Clear search',
                                  icon: const Icon(Icons.close, size: 18),
                                  onPressed: _exporting
                                      ? null
                                      : () => setState(() {
                                          _search.clear();
                                          _page = 0;
                                        }),
                                ),
                          isDense: true,
                          filled: true,
                          fillColor: p.soft.withValues(alpha: 0.55),
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 6,
                          ),
                          border: border,
                          enabledBorder: border,
                          focusedBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(10),
                            borderSide: BorderSide(color: p.accent, width: 1.5),
                          ),
                        ),
                      ),
                    ),
                    _HistoryDropdown(
                      height: _toolbarControlHeight,
                      value: _status,
                      label: 'Status',
                      items: [
                        for (final status in _statuses)
                          DropdownMenuItem(value: status, child: Text(status)),
                      ],
                      onChanged: (value) {
                        if (_exporting) return;
                        setState(() {
                          _status = value ?? 'All';
                          _page = 0;
                        });
                      },
                    ),
                    _HistoryDropdown(
                      height: _toolbarControlHeight,
                      value: _stageFilter,
                      label: 'Classification Result',
                      items: [
                        const DropdownMenuItem(
                          value: 'all',
                          child: Text('All Results'),
                        ),
                        for (final key in _stageFilterOrder)
                          DropdownMenuItem(
                            value: key,
                            child: Text(
                              classificationResultLabel(key),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                      ],
                      onChanged: (value) {
                        if (_exporting) return;
                        setState(() {
                          _stageFilter = value ?? 'all';
                          _page = 0;
                        });
                      },
                    ),
                    _HistoryDropdown(
                      height: _toolbarControlHeight,
                      value: _dateFilter,
                      label: 'Date Classified',
                      items: [
                        for (final entry in _dateFilters.entries)
                          DropdownMenuItem(
                            value: entry.key,
                            child: Text(entry.value),
                          ),
                      ],
                      onChanged: (value) {
                        if (_exporting) return;
                        setState(() {
                          _dateFilter = value ?? 'all';
                          _page = 0;
                        });
                      },
                    ),
                  ];

                  final rows = <Widget>[];
                  for (
                    var start = 0;
                    start < controls.length;
                    start += columns
                  ) {
                    final row = <Widget>[];
                    final slice = controls.skip(start).take(columns).toList();
                    for (var i = 0; i < slice.length; i++) {
                      if (i > 0) {
                        row.add(const SizedBox(width: _toolbarGap));
                      }
                      row.add(Expanded(child: slice[i]));
                    }
                    rows.add(
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: row,
                      ),
                    );
                    if (start + columns < controls.length) {
                      rows.add(const SizedBox(height: _toolbarGap));
                    }
                  }

                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: rows,
                  );
                },
              ),
              const SizedBox(height: 16),
              const FarmerFormSectionLabel(
                label: 'Selected actions',
                icon: Icons.file_download_outlined,
              ),
              Divider(height: 1, color: p.border.withValues(alpha: 0.7)),
              const SizedBox(height: 12),

              // Bulk export stays inside Batch History: no extra page or
              // duplicate report workflow.
              LayoutBuilder(
                builder: (context, _) {
                  final busy = _exporting || async.isLoading;
                  final count = Text(
                    '${_selectedIds.length} selected',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: p.muted,
                    ),
                  );
                  final selectAll = OutlinedButton.icon(
                    onPressed: busy || filtered.isEmpty
                        ? null
                        : () => _toggleAllFiltered(filtered, true),
                    icon: const Icon(Icons.select_all, size: 17),
                    label: const Text('Select All (Filtered)'),
                  );
                  final clear = TextButton.icon(
                    onPressed: busy || _selectedIds.isEmpty
                        ? null
                        : () => setState(() => _selectedIds.clear()),
                    icon: const Icon(Icons.clear_all_outlined, size: 17),
                    label: const Text('Clear Selection'),
                  );
                  final downloadSelected = FilledButton.icon(
                    onPressed: busy || _selectedIds.isEmpty
                        ? null
                        : () => _exportReports(
                            batches
                                .where(
                                  (batch) => _selectedIds.contains(batch.id),
                                )
                                .toList(),
                            fileName: _bulkFileName(
                              'CacaoGradeAI_Selected_Batch_Reports',
                            ),
                          ),
                    icon: const Icon(Icons.download_outlined, size: 17),
                    label: const Text('Download Selected Reports'),
                  );
                  final downloadAll = OutlinedButton.icon(
                    onPressed: busy || batches.isEmpty
                        ? null
                        : () => _exportReports(
                            batches,
                            fileName: _bulkFileName(
                              'CacaoGradeAI_All_Batch_Reports',
                            ),
                          ),
                    icon: const Icon(Icons.folder_open_outlined, size: 17),
                    label: const Text('Download All Reports'),
                  );
                  final progress = _exporting
                      ? const SizedBox(
                          key: Key('history-export-progress'),
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : null;

                  // A Wrap keeps every action reachable at every breakpoint
                  // without shrinking or clipping the report labels.
                  return Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      count,
                      selectAll,
                      clear,
                      downloadSelected,
                      downloadAll,
                      ?progress,
                    ],
                  );
                },
              ),
              if (_exporting)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    _exportProgress,
                    style: TextStyle(fontSize: 11, color: p.accent),
                  ),
                ),
              const SizedBox(height: 16),

              if (async.isLoading)
                const FarmerLoadingBlock(
                  message: 'Loading your batch history...',
                )
              else if (async.error != null)
                _recordsFailureCard(
                  context: context,
                  ref: ref,
                  error: async.error!,
                  onRetry: refresh,
                )
              else if (filtered.isEmpty)
                if (batches.isEmpty)
                  _HistoryEmptyState(onAction: () => widget.goTo(1))
                else
                  _HistoryNoResultsState(onClear: _clearFilters)
              else
                LayoutBuilder(
                  builder: (context, box) {
                    if (box.maxWidth >= 760) {
                      return _HistoryTable(
                        rows: pageItems,
                        startIndex: _page * _pageSize,
                        selectedIds: _selectedIds,
                        allFilteredSelected: allFilteredSelected,
                        someFilteredSelected: someFilteredSelected,
                        selectionEnabled: !async.isLoading && !_exporting,
                        onSelectionChanged: _toggleSelection,
                        onToggleAll: (selected) =>
                            _toggleAllFiltered(filtered, selected),
                        onView: _exporting
                            ? (_) {}
                            : (batch) =>
                                  showFarmerBatchDetail(context, ref, batch),
                      );
                    }
                    return Column(
                      children: [
                        for (final batch in pageItems)
                          _HistoryTile(
                            batch: batch,
                            selected: _selectedIds.contains(batch.id),
                            selectionEnabled: !async.isLoading && !_exporting,
                            onSelectionChanged: _toggleSelection,
                            onView: _exporting
                                ? () {}
                                : () => showFarmerBatchDetail(
                                    context,
                                    ref,
                                    batch,
                                  ),
                          ),
                      ],
                    );
                  },
                ),

              if (!async.isLoading &&
                  async.error == null &&
                  filtered.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: LayoutBuilder(
                    builder: (context, box) {
                      final rangeText = Text(
                        'Showing $rangeStart to $rangeEnd of '
                        '${filtered.length} batches',
                        style: TextStyle(fontSize: 11, color: p.muted),
                      );
                      final controls = Wrap(
                        spacing: 4,
                        runSpacing: 4,
                        alignment: box.maxWidth < 620
                            ? WrapAlignment.start
                            : WrapAlignment.end,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Tooltip(
                            message: 'Previous page',
                            child: TextButton.icon(
                              onPressed: _exporting || _page == 0
                                  ? null
                                  : () => setState(() => _page--),
                              icon: const Icon(Icons.chevron_left, size: 18),
                              label: const Text('Previous'),
                            ),
                          ),
                          ..._pageButtons(pageCount),
                          Tooltip(
                            message: 'Next page',
                            child: TextButton.icon(
                              onPressed: _exporting || _page + 1 >= pageCount
                                  ? null
                                  : () => setState(() => _page++),
                              icon: const Icon(Icons.chevron_right, size: 18),
                              label: const Text('Next'),
                            ),
                          ),
                        ],
                      );

                      if (box.maxWidth < 620) {
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            rangeText,
                            const SizedBox(height: 6),
                            controls,
                          ],
                        );
                      }
                      return Row(
                        children: [
                          Expanded(child: rangeText),
                          const SizedBox(width: 12),
                          controls,
                        ],
                      );
                    },
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _HistoryTile extends StatelessWidget {
  final Batch batch;
  final bool selected;
  final bool selectionEnabled;
  final ValueChanged<String> onSelectionChanged;
  final VoidCallback onView;

  const _HistoryTile({
    required this.batch,
    required this.selected,
    required this.selectionEnabled,
    required this.onSelectionChanged,
    required this.onView,
  });

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    final checkbox = SizedBox(
      width: 30,
      height: 30,
      child: FittedBox(
        fit: BoxFit.contain,
        child: Checkbox(
          key: ValueKey<String>('history-select-${batch.id}'),
          value: selected,
          materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
          visualDensity: VisualDensity.compact,
          onChanged: selectionEnabled
              ? (_) => onSelectionChanged(batch.id)
              : null,
        ),
      ),
    );

    return LayoutBuilder(
      builder: (context, box) {
        final compact = box.maxWidth < 520;
        final info = Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              batch.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w800,
                color: p.text,
              ),
            ),
            const SizedBox(height: 3),
            Text(
              'ID ${batch.id} · ${fmtDate(batch.classifiedAt ?? batch.createdAt)}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 11, color: p.muted),
            ),
            const SizedBox(height: 4),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                StatusBadge(batch.status),
                _ResultBadge(stage: batch.stage),
                Text(
                  'Confidence ${batch.confidenceLabel}',
                  style: TextStyle(fontSize: 11, color: p.muted),
                ),
              ],
            ),
          ],
        );

        final view = TextButton.icon(
          onPressed: onView,
          icon: const Icon(Icons.visibility_outlined, size: 17),
          label: const Text('View Details'),
        );

        if (compact) {
          return Container(
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: p.soft,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: p.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    checkbox,
                    const SizedBox(width: 8),
                    _BatchThumbnail(batch: batch),
                    const SizedBox(width: 10),
                    Expanded(child: info),
                  ],
                ),
                Align(alignment: Alignment.centerLeft, child: view),
              ],
            ),
          );
        }

        return Container(
          margin: const EdgeInsets.only(bottom: 10),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: p.soft,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: p.border),
          ),
          child: Row(
            children: [
              checkbox,
              const SizedBox(width: 8),
              _BatchThumbnail(batch: batch),
              const SizedBox(width: 12),
              Expanded(child: info),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 180),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      batch.fileName.isEmpty
                          ? 'Image unavailable'
                          : batch.fileName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 10.5, color: p.muted),
                    ),
                    const SizedBox(height: 2),
                    view,
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
