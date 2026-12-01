import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';

import 'package:cacao/models/models.dart';
import 'package:cacao/providers/state.dart';
import 'package:cacao/services/api_service.dart';
import 'package:cacao/services/pick_image.dart';
import 'package:cacao/theme.dart';
import 'package:cacao/widgets/dashboard_shell.dart';
import 'package:cacao/widgets/widgets.dart';

const _adminDangerAction = Color(0xFF963E36);
const _adminSuccessAction = Color(0xFF426A3B);
const _adminDangerOnDark = Color(0xFFFF9C92);

class AdminDashboard extends ConsumerStatefulWidget {
  final AppUser user;

  const AdminDashboard({super.key, required this.user});

  @override
  ConsumerState<AdminDashboard> createState() => _AdminDashboardState();
}

class _AdminDashboardState extends ConsumerState<AdminDashboard> {
  int _usersTab = 0;
  int _usersTabRequest = 0;
  bool _usersLoading = true;
  Object? _usersError;
  Future<void>? _usersFuture;
  bool _refreshing = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _loadUsers();
    });
  }

  Future<void> _loadUsers({bool force = false}) {
    final pending = _usersFuture;
    if (!force && pending != null) return pending;

    final future = refreshUsers(ref);
    _usersFuture = future;
    if (mounted) {
      setState(() {
        _usersLoading = true;
        _usersError = null;
      });
    }

    return future
        .then(
          (_) {
            if (!mounted) return;
            setState(() {
              _usersLoading = false;
              _usersError = null;
            });
          },
          onError: (Object error) {
            if (!mounted) return;
            setState(() {
              _usersLoading = false;
              _usersError = error;
            });
          },
        )
        .whenComplete(() {
          if (identical(_usersFuture, future)) _usersFuture = null;
        });
  }

  Future<void> _refreshOverview() async {
    if (_refreshing) return;
    setState(() => _refreshing = true);

    ref.invalidate(serverBatchesProvider);
    ref.invalidate(trendsProvider);
    ref.invalidate(adminActivitiesProvider);
    ref.invalidate(adminIssueReportsProvider);

    try {
      await Future.wait<void>([
        _loadUsers(force: true),
        ref.read(serverBatchesProvider.future).then((_) {}),
        ref.read(trendsProvider.future).then((_) {}),
        ref.read(adminActivitiesProvider.future).then((_) {}),
        ref.read(adminIssueReportsProvider.future).then((_) {}),
      ]);
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Some dashboard information could not be refreshed.'),
        ),
      );
    } finally {
      if (mounted) setState(() => _refreshing = false);
    }
  }

  void _onNavigate(int index, {int? tab}) {
    if (index != 1) return;
    setState(() {
      _usersTab = tab ?? 0;
      _usersTabRequest++;
    });
  }

  @override
  Widget build(BuildContext context) {
    // Server-backed: every batch plus the backend's trend aggregation.
    final batchesAsync = ref.watch(serverBatchesProvider);
    final batches = batchesAsync.value ?? const <Batch>[];
    final trendsAsync = ref.watch(trendsProvider);
    final users = ref.watch(usersProvider);
    final adminActivitiesAsync = ref.watch(adminActivitiesProvider);
    final themeMode = ref.watch(themeProvider);

    final dashboard = DashboardShell(
      brandSubtitle: 'ADMIN PORTAL',
      sectionLabel: 'ADMINISTRATION',
      breadcrumb: 'Workspace / Administration',
      footerText: 'CACAOGRADEAI · ADMINISTRATION',
      adminMode: true,
      userIcon: Icons.admin_panel_settings_outlined,
      userName: widget.user.name,
      userRole: widget.user.role,
      onNavigate: _onNavigate,
      items: const [
        NavItem(Icons.dashboard_outlined, 'Dashboard Overview'),
        NavItem(Icons.group_outlined, 'User Administration'),
        NavItem(Icons.inventory_2_outlined, 'Batch Records Management'),
        NavItem(Icons.biotech_outlined, 'Classification Records'),
        NavItem(Icons.report_problem_outlined, 'Issue Reports'),
        NavItem(Icons.admin_panel_settings_outlined, 'Account Settings'),
      ],
      titles: const [
        'Dashboard Overview',
        'User Administration',
        'Batch Records Management',
        'Classification Records',
        'Issue Reports',
        'Account Settings',
      ],
      pageDescriptions: const [
        'System-wide summary of accounts, batch records, and assessment activity.',
        'Administer user accounts and account status.',
        'Review and monitor cacao batch records submitted by producers.',
        'Monitor saved AI fermentation assessments and stage distribution.',
        'Review Farmer-submitted issue reports and update their status.',
        'Administrator account and security settings.',
      ],
      pageBuilder: (context, i, goTo) {
        void viewBatch(Batch b) {
          showBatchDetailsDialog(context, b);
        }

        void viewClassification(Batch result) {
          showClassificationDetailsDialog(
            context,
            result,
            onOpenBatch: () => viewBatch(result),
          );
        }

        switch (i) {
          case 0:
            return _Overview(
              batchesAsync: batchesAsync,
              trendsAsync: trendsAsync,
              activitiesAsync: adminActivitiesAsync,
              users: users,
              usersLoading: _usersLoading,
              usersError: _usersError,
              refreshing: _refreshing,
              onRefresh: _refreshOverview,
              goTo: goTo,
              onView: viewBatch,
            );

          case 1:
            return _Users(
              users: users,
              currentUserId: widget.user.id,
              loading: _usersLoading,
              error: _usersError,
              refresh: () => _loadUsers(force: true),
              initialTab: _usersTab,
              tabRequestRevision: _usersTabRequest,
            );

          case 2:
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (batchesAsync.isLoading)
                  const SurfaceCard(child: EmptyNote('Loading batch records…'))
                else if (batchesAsync.hasError)
                  SurfaceCard(
                    child: Column(
                      children: [
                        const EmptyNote('Unable to load batch records.'),
                        TextButton(
                          onPressed: () =>
                              ref.invalidate(serverBatchesProvider),
                          child: const Text('Try Again'),
                        ),
                      ],
                    ),
                  )
                else
                  BatchBrowser(
                    batches: batches,
                    onView: viewBatch,
                    adminTableLayout: true,
                  ),
              ],
            );

          case 3:
            return _Classifications(
              batches: batches,
              loading: batchesAsync.isLoading,
              error: batchesAsync.error,
              onRetry: () => ref.invalidate(serverBatchesProvider),
              onViewDetails: viewClassification,
              onOpenBatch: viewBatch,
            );

          case 4:
            return const _IssueReports();

          case 5:
            return _Profile(user: widget.user);

          default:
            return _Profile(user: widget.user);
        }
      },
    );

    return themeMode == ThemeMode.system
        ? Theme(data: AppTheme.cocoa, child: dashboard)
        : dashboard;
  }
}

class _AdminMetricCard extends StatelessWidget {
  final String label;
  final IconData icon;
  final String value;
  final String caption;
  final Color accent;

  const _AdminMetricCard({
    required this.label,
    required this.icon,
    required this.value,
    required this.caption,
    required this.accent,
  });

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    return SurfaceCard(
      padding: const EdgeInsets.all(16),
      child: SizedBox(
        height: 96,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: accent.withValues(alpha: .12),
                    borderRadius: BorderRadius.circular(9),
                  ),
                  child: Icon(icon, color: accent, size: 18),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    label.toUpperCase(),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: p.muted,
                      fontSize: 10.5,
                      height: 1.15,
                      letterSpacing: 0.45,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              value,
              style: TextStyle(
                color: p.text,
                fontSize: 27,
                height: 1,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.6,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              caption,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: p.muted, fontSize: 11, height: 1.2),
            ),
          ],
        ),
      ),
    );
  }
}

class _Overview extends StatelessWidget {
  final AsyncValue<List<Batch>> batchesAsync;
  final AsyncValue<Map<String, dynamic>> trendsAsync;
  final AsyncValue<List<Map<String, dynamic>>> activitiesAsync;
  final List<AppUser> users;
  final bool usersLoading;
  final Object? usersError;
  final bool refreshing;
  final VoidCallback onRefresh;
  final DashboardNavigate goTo;
  final void Function(Batch) onView;

  const _Overview({
    required this.batchesAsync,
    required this.trendsAsync,
    required this.activitiesAsync,
    required this.users,
    required this.usersLoading,
    required this.usersError,
    required this.refreshing,
    required this.onRefresh,
    required this.goTo,
    required this.onView,
  });

  static String _metric(bool loading, bool hasError, int count) {
    if (loading) return '…';
    if (hasError) return '—';
    return '$count';
  }

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    final batches = batchesAsync.value ?? const <Batch>[];
    final activities = activitiesAsync.value ?? const <Map<String, dynamic>>[];

    final activeUsers = users.where((u) => u.status == 'Active').length;
    final farmers = users.where((u) => u.roleKey == 'farmer').length;

    final totalBatches = batches.length;
    final denominator = totalBatches == 0 ? 1 : totalBatches;
    const statuses = ['Classified', 'Pending'];
    final statusCounts = <String, int>{
      for (final status in statuses)
        status: batches
            .where(
              (batch) =>
                  batch.status.trim().toLowerCase() == status.toLowerCase(),
            )
            .length,
    };
    final knownStatusCount = statusCounts.values.fold(
      0,
      (sum, count) => sum + count,
    );
    final classifiedPercent = totalBatches == 0
        ? 0
        : (statusCounts['Classified']! * 100 / totalBatches).round();
    final statusPercentages = <String, int>{
      'Classified': classifiedPercent,
      'Pending': totalBatches == 0
          ? 0
          : totalBatches == knownStatusCount
          ? 100 - classifiedPercent
          : (statusCounts['Pending']! * 100 / totalBatches).round(),
    };

    Widget statusBar(String label, int count, int percent, Color color) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                    color: color,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    label,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: p.text,
                    ),
                  ),
                ),
                Text(
                  '$count · $percent%',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                    color: p.text,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 7),
            ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: LinearProgressIndicator(
                value: (count / denominator).clamp(0.0, 1.0),
                minHeight: 6,
                color: color,
                backgroundColor: p.soft,
              ),
            ),
          ],
        ),
      );
    }

    Widget refreshControl() {
      final compact = MediaQuery.of(context).size.width < 600;
      if (compact) {
        return IconButton(
          tooltip: refreshing ? 'Refreshing…' : 'Refresh Overview',
          onPressed: refreshing ? null : onRefresh,
          icon: refreshing
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.refresh, size: 18),
        );
      }
      return OutlinedButton.icon(
        style: OutlinedButton.styleFrom(
          foregroundColor: p.text,
          side: BorderSide(color: p.border),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
        ),
        onPressed: refreshing ? null : onRefresh,
        icon: refreshing
            ? const SizedBox(
                width: 14,
                height: 14,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : const Icon(Icons.refresh, size: 16),
        label: Text(refreshing ? 'Refreshing…' : 'Refresh'),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 18),
          decoration: BoxDecoration(
            color: p.hero,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: AppColors.gold.withValues(alpha: .20)),
          ),
          child: LayoutBuilder(
            builder: (context, box) {
              final inlineAction = box.maxWidth >= 760;
              final action = FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.violet,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 18,
                    vertical: 13,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                  textStyle: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                onPressed: () => goTo(1),
                icon: const Icon(Icons.manage_accounts_outlined, size: 17),
                label: const Text('Manage Accounts'),
              );

              final copy = Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'SYSTEM ADMINISTRATION',
                    style: TextStyle(
                      fontSize: 10.5,
                      letterSpacing: 1.2,
                      fontWeight: FontWeight.w800,
                      color: p.accent,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'System administration at a glance.',
                    style: TextStyle(
                      fontSize: 21,
                      height: 1.2,
                      fontWeight: FontWeight.w800,
                      color: p.text,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Oversee user accounts, cacao batch records, and assessment activity from one workspace.',
                    style: TextStyle(
                      fontSize: 12.5,
                      height: 1.5,
                      color: p.muted,
                    ),
                  ),
                  if (!inlineAction) ...[const SizedBox(height: 16), action],
                ],
              );

              if (!inlineAction) return copy;
              return Row(
                children: [
                  Expanded(child: copy),
                  const SizedBox(width: 24),
                  action,
                ],
              );
            },
          ),
        ),
        const SizedBox(height: 18),
        SectionHeading(
          title: 'System Overview',
          subtitle: 'Counts derived from server-backed records.',
          trailing: refreshControl(),
        ),
        ResponsiveGrid(
          minWidth: 210,
          gap: 14,
          children: [
            _AdminMetricCard(
              label: 'Registered Users',
              icon: Icons.group_outlined,
              value: _metric(usersLoading, usersError != null, users.length),
              caption: 'Accounts in the directory',
              accent: p.dark ? AppColors.gold : AppColors.violet,
            ),
            _AdminMetricCard(
              label: 'Active Accounts',
              icon: Icons.verified_user_outlined,
              value: _metric(usersLoading, usersError != null, activeUsers),
              caption: 'Accounts currently active',
              accent: p.dark ? const Color(0xFF9BCB8D) : AppColors.green,
            ),
            _AdminMetricCard(
              label: 'Registered Farmers',
              icon: Icons.agriculture,
              value: _metric(usersLoading, usersError != null, farmers),
              caption: 'Producer accounts',
              accent: p.dark ? AppColors.gold : AppColors.amber,
            ),
            _AdminMetricCard(
              label: 'Total Batches',
              icon: Icons.inventory_2_outlined,
              value: _metric(
                batchesAsync.isLoading,
                batchesAsync.hasError,
                totalBatches,
              ),
              caption: 'Batch records on file',
              accent: p.dark ? AppColors.gold : AppColors.brown700,
            ),
          ],
        ),
        const SizedBox(height: 22),
        ResponsiveGrid(
          minWidth: 420,
          gap: 14,
          children: [
            SurfaceCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const SectionHeading(
                    compact: true,
                    title: 'Batch Status',
                    subtitle: 'Status of batch records on file.',
                  ),
                  if (batchesAsync.isLoading)
                    const EmptyNote('Loading batch status…')
                  else if (batchesAsync.hasError)
                    const EmptyNote('Batch status is unavailable right now.')
                  else if (totalBatches == 0)
                    const EmptyNote('No batch records are available yet.')
                  else
                    for (final status in statuses)
                      statusBar(
                        status,
                        statusCounts[status]!,
                        statusPercentages[status]!,
                        _statusColor(status, dark: p.dark),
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
                    title: 'System Activity',
                    subtitle:
                        'Latest recorded actions across accounts and batches.',
                    trailing: TextButton(
                      onPressed: () => goTo(1, tab: 1),
                      child: const Text('View All'),
                    ),
                  ),
                  if (activitiesAsync.isLoading)
                    const EmptyNote('Loading activity…')
                  else if (activitiesAsync.hasError)
                    const EmptyNote(
                      'Activity records are unavailable right now.',
                    )
                  else
                    _CentralActivityList(activities.take(4).toList()),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 22),
        SurfaceCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SectionHeading(
                compact: true,
                title: 'Recent Batch Records',
                subtitle: 'Recently submitted cacao batches.',
                trailing: TextButton(
                  onPressed: () => goTo(2),
                  child: const Text('View All'),
                ),
              ),
              if (batchesAsync.isLoading)
                const EmptyNote('Loading recent batches…')
              else if (batchesAsync.hasError)
                const EmptyNote('Recent batches are unavailable right now.')
              else if (batches.isEmpty)
                const EmptyNote('No batch records available.')
              else
                for (final b in batches.take(5))
                  _OverviewBatchTile(batch: b, onView: () => onView(b)),
            ],
          ),
        ),
        const SizedBox(height: 22),
        _FermentationStageChart(trendsAsync: trendsAsync),
      ],
    );
  }
}

class _OverviewBatchTile extends StatelessWidget {
  final Batch batch;
  final VoidCallback onView;

  const _OverviewBatchTile({required this.batch, required this.onView});

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    return InkWell(
      onTap: onView,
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
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                color: p.card,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(
                Icons.inventory_2_outlined,
                size: 18,
                color: p.accent,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    batch.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w800,
                      color: p.text,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    'ID ${batch.id}${batch.farmer.isEmpty ? '' : ' · ${batch.farmer}'}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 10.5, color: p.muted),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    '${batch.stageLabel} · ${fmtDateTime(batch.createdAt)}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 10.5, color: p.muted),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Column(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                StatusBadge(batch.status, adminContrast: true),
                const SizedBox(height: 6),
                Text(
                  'View Record',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w800,
                    color: p.dark ? AppColors.gold : AppColors.violetDark,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _FermentationStageChart extends StatelessWidget {
  final AsyncValue<Map<String, dynamic>> trendsAsync;

  const _FermentationStageChart({required this.trendsAsync});

  static const _stageKeys = [
    'unfermented',
    'partially_fermented',
    'well_fermented',
    'over_fermented',
  ];

  static const _colors = [
    AppColors.amber,
    AppColors.brown700,
    AppColors.green,
    AppColors.red,
  ];

  static String _stageKey(dynamic raw) => '$raw'
      .trim()
      .toLowerCase()
      .replaceAll('-', '_')
      .replaceAll(RegExp(r'\s+'), '_');

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);

    final rawStages = (trendsAsync.value?['stages'] as List? ?? const [])
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .toList();
    final counts = <String, int>{};
    for (final stage in rawStages) {
      final key = _stageKey(stage['stage']);
      if (_stageKeys.contains(key)) {
        counts[key] = (stage['count'] as num?)?.toInt() ?? 0;
      }
    }
    final stages = _stageKeys
        .map((key) => {'stage': key, 'count': counts[key] ?? 0})
        .toList();
    final chartColors = p.dark
        ? const [
            AppColors.gold,
            Color(0xFFC28A6D),
            Color(0xFF90BB82),
            Color(0xFFE78479),
          ]
        : _colors;
    final values = stages
        .map((stage) => (stage['count'] as int).toDouble())
        .toList();
    final total = values.fold<int>(0, (sum, value) => sum + value.toInt());
    final highest = values.isEmpty
        ? 0.0
        : values.reduce((a, b) => a > b ? a : b);
    final maxY = highest <= 0 ? 4.0 : (highest * 1.25).ceil().toDouble();
    final interval = (maxY / 4).ceil().toDouble();

    return SurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SectionHeading(
            compact: true,
            title: 'Fermentation Stage Analytics',
            subtitle: 'Distribution of assessed batches by fermentation stage.',
          ),
          if (trendsAsync.isLoading)
            const EmptyNote('Loading stage analytics…')
          else if (trendsAsync.hasError)
            const EmptyNote('Stage analytics are unavailable right now.')
          else if (total == 0)
            const EmptyNote('No assessment results are available to chart yet.')
          else ...[
            const SizedBox(height: 8),
            LayoutBuilder(
              builder: (context, box) {
                final compact = box.maxWidth < 420;
                final rodWidth = compact ? 18.0 : 26.0;

                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 900),
                        child: SizedBox(
                          height: compact ? 210 : 250,
                          child: BarChart(
                            BarChartData(
                              maxY: maxY,
                              minY: 0,
                              alignment: BarChartAlignment.spaceAround,
                              gridData: FlGridData(
                                show: true,
                                drawVerticalLine: false,
                                horizontalInterval: interval,
                                getDrawingHorizontalLine: (value) => FlLine(
                                  color: p.border.withValues(alpha: .7),
                                  strokeWidth: 1,
                                  dashArray: [4, 4],
                                ),
                              ),
                              borderData: FlBorderData(show: false),
                              titlesData: FlTitlesData(
                                topTitles: const AxisTitles(
                                  sideTitles: SideTitles(showTitles: false),
                                ),
                                rightTitles: const AxisTitles(
                                  sideTitles: SideTitles(showTitles: false),
                                ),
                                leftTitles: AxisTitles(
                                  sideTitles: SideTitles(
                                    showTitles: true,
                                    reservedSize: 30,
                                    interval: interval,
                                    getTitlesWidget: (value, meta) => Text(
                                      value.toInt().toString(),
                                      style: TextStyle(
                                        fontSize: 10,
                                        color: p.muted,
                                      ),
                                    ),
                                  ),
                                ),
                                bottomTitles: AxisTitles(
                                  sideTitles: SideTitles(
                                    showTitles: true,
                                    reservedSize: 44,
                                    getTitlesWidget: (value, meta) {
                                      final index = value.toInt();
                                      if (index < 0 || index >= stages.length) {
                                        return const SizedBox.shrink();
                                      }
                                      return Padding(
                                        padding: const EdgeInsets.only(top: 9),
                                        child: SizedBox(
                                          width: compact ? 68 : 82,
                                          child: Text(
                                            stageName(
                                              '${stages[index]['stage']}',
                                            ),
                                            maxLines: 2,
                                            textAlign: TextAlign.center,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontSize: 9.5,
                                              color: p.muted,
                                            ),
                                          ),
                                        ),
                                      );
                                    },
                                  ),
                                ),
                              ),
                              barTouchData: BarTouchData(
                                enabled: true,
                                touchTooltipData: BarTouchTooltipData(
                                  tooltipBorderRadius: BorderRadius.circular(
                                    10,
                                  ),
                                  tooltipPadding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 8,
                                  ),
                                  tooltipMargin: 10,
                                  fitInsideHorizontally: true,
                                  fitInsideVertically: true,
                                  getTooltipColor: (_) => p.dark
                                      ? const Color(0xFF3A2A22)
                                      : AppColors.brown800,
                                  getTooltipItem:
                                      (group, groupIndex, rod, rodIndex) {
                                        return BarTooltipItem(
                                          '${stageName('${stages[group.x]['stage']}')}\n${rod.toY.toInt()} batch records',
                                          const TextStyle(
                                            color: Colors.white,
                                            fontWeight: FontWeight.w700,
                                            fontSize: 11,
                                          ),
                                        );
                                      },
                                ),
                              ),
                              barGroups: [
                                for (var i = 0; i < stages.length; i++)
                                  BarChartGroupData(
                                    x: i,
                                    barRods: [
                                      BarChartRodData(
                                        toY: values[i],
                                        width: rodWidth,
                                        color:
                                            chartColors[i % chartColors.length],
                                        borderRadius:
                                            const BorderRadius.vertical(
                                              top: Radius.circular(6),
                                            ),
                                      ),
                                    ],
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ],
        ],
      ),
    );
  }
}

Color _statusColor(String status, {required bool dark}) {
  switch (status.toLowerCase()) {
    case 'classified':
    case 'verified':
    case 'active':
      return dark ? const Color(0xFF90BB82) : AppColors.green;
    case 'flagged':
    case 'inactive':
      return dark ? const Color(0xFFE78479) : AppColors.red;
    default:
      return dark ? AppColors.gold : AppColors.amber;
  }
}

class _Users extends StatefulWidget {
  final List<AppUser> users;
  final String currentUserId;
  final bool loading;
  final Object? error;
  final Future<void> Function() refresh;
  final int initialTab;
  final int tabRequestRevision;

  const _Users({
    required this.users,
    required this.currentUserId,
    required this.loading,
    required this.error,
    required this.refresh,
    required this.initialTab,
    required this.tabRequestRevision,
  });

  @override
  State<_Users> createState() => _UsersState();
}

class _UsersState extends State<_Users> {
  String _q = '';
  String _role = 'all';
  String _status = 'all';
  int _tabIndex = 0;
  int? _busyId;
  int _page = 0;

  static const _pageSize = 8;

  @override
  void initState() {
    super.initState();
    _tabIndex = widget.initialTab;
  }

  @override
  void didUpdateWidget(covariant _Users oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.tabRequestRevision != oldWidget.tabRequestRevision) {
      setState(() => _tabIndex = widget.initialTab);
    }
  }

  Future<Map<String, dynamic>?> _farmerDialog({
    AppUser? user,
    Map<String, dynamic>? profile,
    required bool creating,
  }) async {
    final formKey = GlobalKey<FormState>();
    final name = TextEditingController(text: user?.name ?? '');
    final email = TextEditingController(text: user?.email ?? '');
    final password = TextEditingController();
    final contact = TextEditingController(
      text: profile?['contact']?.toString() ?? '',
    );
    final address = TextEditingController(
      text: profile?['address']?.toString() ?? '',
    );
    final farmName = TextEditingController(
      text: profile?['farm_name']?.toString() ?? '',
    );
    final farmLocation = TextEditingController(
      text: profile?['farm_location']?.toString() ?? '',
    );
    final years = TextEditingController(
      text: profile?['years_experience']?.toString() ?? '',
    );

    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        titlePadding: const EdgeInsets.fromLTRB(24, 20, 24, 0),
        contentPadding: const EdgeInsets.fromLTRB(24, 12, 24, 8),
        actionsPadding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
        title: Text(
          creating ? 'Create User Account' : 'Edit User Account',
          style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
        ),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: SingleChildScrollView(
            child: Form(
              key: formKey,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextFormField(
                    controller: name,
                    decoration: const InputDecoration(labelText: 'Full Name'),
                    validator: (v) => v == null || v.trim().isEmpty
                        ? 'Account name is required'
                        : null,
                  ),
                  TextFormField(
                    controller: email,
                    keyboardType: TextInputType.emailAddress,
                    decoration: const InputDecoration(
                      labelText: 'Email Address',
                    ),
                    validator: (v) {
                      if (v == null || !v.contains('@')) {
                        return 'Enter a valid email address';
                      }
                      return null;
                    },
                  ),
                  if (creating)
                    TextFormField(
                      controller: password,
                      obscureText: true,
                      decoration: const InputDecoration(
                        labelText: 'Temporary password (minimum 8 characters)',
                      ),
                      validator: (v) => v == null || v.length < 8
                          ? 'Password must contain at least 8 characters'
                          : null,
                    ),
                  TextField(
                    controller: contact,
                    decoration: const InputDecoration(
                      labelText: 'Contact Number',
                    ),
                  ),
                  TextField(
                    controller: address,
                    decoration: const InputDecoration(labelText: 'Address'),
                  ),
                  TextField(
                    controller: farmName,
                    decoration: const InputDecoration(labelText: 'Farm Name'),
                  ),
                  TextField(
                    controller: farmLocation,
                    decoration: const InputDecoration(
                      labelText: 'Farm Location',
                    ),
                  ),
                  TextFormField(
                    controller: years,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Years of Farming Experience',
                    ),
                    validator: (value) {
                      final text = value?.trim() ?? '';
                      if (text.isEmpty) return null;
                      final parsed = int.tryParse(text);
                      if (parsed == null || parsed < 0) {
                        return 'Enter a whole number 0 or greater';
                      }
                      return null;
                    },
                  ),
                ],
              ),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.violet,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            onPressed: () {
              if (!formKey.currentState!.validate()) return;
              Navigator.pop(dialogContext, {
                'full_name': name.text.trim(),
                'email': email.text.trim(),
                'password': password.text,
                'contact': contact.text.trim(),
                'address': address.text.trim(),
                'farm_name': farmName.text.trim(),
                'farm_location': farmLocation.text.trim(),
                'years_experience': years.text.trim().isEmpty
                    ? null
                    : int.tryParse(years.text.trim()),
              });
            },
            child: Text(creating ? 'Create Account' : 'Save Changes'),
          ),
        ],
      ),
    );

    name.dispose();
    email.dispose();
    password.dispose();
    contact.dispose();
    address.dispose();
    farmName.dispose();
    farmLocation.dispose();
    years.dispose();
    return result;
  }

  Future<void> _createFarmer() async {
    final data = await _farmerDialog(creating: true);
    if (data == null || !mounted) return;

    setState(() => _busyId = -1);
    try {
      await CacaoApi.createFarmer(
        fullName: data['full_name'] as String,
        email: data['email'] as String,
        password: data['password'] as String,
        contact: data['contact'] as String,
        address: data['address'] as String,
        farmName: data['farm_name'] as String,
        farmLocation: data['farm_location'] as String,
        yearsExperience: data['years_experience'] as int?,
      );
      await widget.refresh();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('User account created successfully.')),
      );
    } on ApiException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.message)));
      }
    } finally {
      if (mounted) setState(() => _busyId = null);
    }
  }

  Future<void> _editFarmer(AppUser user) async {
    final id = int.tryParse(user.id);
    if (id == null || user.roleKey != 'farmer') return;

    setState(() => _busyId = id);
    try {
      final profile = await CacaoApi.fetchAdminUserProfile(id);
      if (!mounted) return;
      final data = await _farmerDialog(
        user: user,
        profile: profile,
        creating: false,
      );
      if (data == null || !mounted) return;
      data.remove('password');
      await CacaoApi.updateFarmer(id, data);
      await widget.refresh();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('User account updated successfully.')),
      );
    } on ApiException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.message)));
      }
    } finally {
      if (mounted) setState(() => _busyId = null);
    }
  }

  Future<void> _toggleFarmerStatus(AppUser user) async {
    final p = Pal.of(context);
    final id = int.tryParse(user.id);
    if (id == null || user.roleKey != 'farmer') return;

    final activating = user.status != 'Active';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        titlePadding: const EdgeInsets.fromLTRB(24, 20, 24, 0),
        contentPadding: const EdgeInsets.fromLTRB(24, 12, 24, 8),
        actionsPadding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
        title: Text(
          activating ? 'Activate Account?' : 'Deactivate Account?',
          style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
        ),
        content: SizedBox(
          width: 380,
          child: Text(
            activating
                ? 'Allow ${user.name} to access the system again?'
                : 'Prevent ${user.name} from accessing the system? Existing records will be preserved.',
            style: TextStyle(fontSize: 13, color: p.muted, height: 1.5),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: activating
                  ? _adminSuccessAction
                  : _adminDangerAction,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(activating ? 'Activate Account' : 'Deactivate Account'),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;

    setState(() => _busyId = id);
    try {
      await CacaoApi.setFarmerActive(id, activating);
      await widget.refresh();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            activating
                ? 'User account activated.'
                : 'User account deactivated.',
          ),
        ),
      );
    } on ApiException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.message)));
      }
    } finally {
      if (mounted) setState(() => _busyId = null);
    }
  }

  Widget _summaryCard(
    String title,
    int count,
    IconData icon,
    Color color,
    Pal p,
  ) {
    return SurfaceCard(
      padding: const EdgeInsets.all(14),
      child: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, size: 18, color: color),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11, color: p.muted),
                ),
                const SizedBox(height: 2),
                Text(
                  '$count',
                  style: TextStyle(
                    fontSize: 20,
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

  Widget _sectionTab(String label, IconData icon, int index, Pal p) {
    final selected = _tabIndex == index;
    return ChoiceChip(
      avatar: Icon(icon, size: 16),
      label: Text(label),
      selected: selected,
      showCheckmark: false,
      onSelected: (_) => setState(() => _tabIndex = index),
      backgroundColor: p.soft,
      selectedColor: AppColors.violet.withValues(alpha: p.dark ? .30 : .14),
      side: BorderSide(color: p.border),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      labelStyle: TextStyle(
        fontSize: 12.5,
        fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
        color: selected
            ? (p.dark ? AppColors.gold : AppColors.violetDark)
            : p.muted,
      ),
    );
  }

  Future<void> _viewUserDetails(AppUser user) async {
    final id = int.tryParse(user.id);
    if (id == null) return;

    setState(() => _busyId = id);
    try {
      final account = await CacaoApi.fetchAdminUserProfile(id);
      if (!mounted) return;

      final p = Pal.of(context);
      final name = '${account['full_name'] ?? user.name}';
      final role = '${account['role'] ?? user.role}';
      final picturePath = '${account['profile_picture'] ?? ''}'.trim();
      final pictureUrl = picturePath.isEmpty
          ? null
          : picturePath.startsWith('http://') ||
                picturePath.startsWith('https://')
          ? picturePath
          : Uri.parse(CacaoApi.client.options.baseUrl)
                .resolve(picturePath)
                .toString();

      void addDetail(List<DetailRow> rows, String label, Object? value) {
        final text = value?.toString().trim() ?? '';
        if (text.isNotEmpty) rows.add(DetailRow(label, text));
      }

      final details = <DetailRow>[
        DetailRow('Full Name', name),
        DetailRow('Email Address', '${account['email'] ?? user.email}'),
        DetailRow('Account Role', roleLabel(role)),
        DetailRow('Account Status', user.status),
        DetailRow('Account ID', user.id),
      ];
      final createdAt = account['created_at'];
      if (createdAt != null) {
        details.add(DetailRow('Registration Date', fmtDateTime(createdAt)));
      }
      addDetail(details, 'Contact Number', account['contact']);
      addDetail(details, 'Address', account['address']);
      addDetail(details, 'Date of Birth', account['date_of_birth']);
      addDetail(details, 'Gender', account['gender']);
      addDetail(details, 'Barangay', account['barangay']);
      addDetail(details, 'Municipality', account['municipality']);
      addDetail(details, 'Province', account['province']);
      addDetail(details, 'Farm Name', account['farm_name']);
      addDetail(details, 'Farm Location', account['farm_location']);
      addDetail(details, 'Farm Size', account['farm_size']);
      addDetail(details, 'Cacao Variety', account['cacao_variety']);
      addDetail(details, 'Tree Count', account['tree_count']);
      addDetail(details, 'Years of Experience', account['years_experience']);
      addDetail(details, 'Farming Method', account['farming_method']);

      await showDetailsDialog(
        context,
        'Account Information',
        details,
        header: Row(
          children: [
            CircleAvatar(
              radius: 25,
              backgroundColor: AppColors.brown800,
              backgroundImage: pictureUrl == null
                  ? null
                  : NetworkImage(pictureUrl),
              child: pictureUrl == null
                  ? Text(
                      name.trim().isEmpty ? '?' : name.trim()[0].toUpperCase(),
                      style: const TextStyle(
                        color: AppColors.gold,
                        fontWeight: FontWeight.w800,
                      ),
                    )
                  : null,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    name,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w800,
                      color: p.text,
                    ),
                  ),
                  Text(
                    roleLabel(role),
                    style: TextStyle(fontSize: 11.5, color: p.muted),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    } on ApiException catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(error.message)));
      }
    } finally {
      if (mounted) setState(() => _busyId = null);
    }
  }

  Future<void> _deleteUser(AppUser user) async {
    final id = int.tryParse(user.id);
    if (id == null || id == int.tryParse(widget.currentUserId)) return;

    final p = Pal.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: p.card,
        title: Text(
          'Delete User Account?',
          style: TextStyle(color: p.text, fontWeight: FontWeight.w800),
        ),
        content: Text(
          'Permanently delete ${user.name} (${user.email})? Their saved batch and classification records will be kept, but detached from this account.',
          style: TextStyle(color: p.muted, height: 1.5),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: _adminDangerAction,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Delete Account'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _busyId = id);
    try {
      await CacaoApi.deleteAdminUser(id);
      await widget.refresh();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('User account deleted; batch history was retained.'),
        ),
      );
    } on ApiException catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(error.message)));
      }
    } finally {
      if (mounted) setState(() => _busyId = null);
    }
  }

  PopupMenuItem<String> _deleteMenuItem(Pal p) {
    return PopupMenuItem<String>(
      value: 'delete',
      child: Row(
        children: [
          Icon(
            Icons.delete_outline,
            size: 17,
            color: p.dark ? _adminDangerOnDark : _adminDangerAction,
          ),
          const SizedBox(width: 8),
          Text(
            'Delete Account',
            style: TextStyle(
              fontSize: 12.5,
              color: p.dark ? _adminDangerOnDark : AppColors.brown700,
            ),
          ),
        ],
      ),
    );
  }

  Widget _actionCell(AppUser u, Pal p) {
    if (_busyId == int.tryParse(u.id)) {
      return const SizedBox(
        width: 18,
        height: 18,
        child: CircularProgressIndicator(strokeWidth: 2),
      );
    }

    final view = TextButton(
      style: TextButton.styleFrom(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        minimumSize: const Size(0, 32),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
      onPressed: () => _viewUserDetails(u),
      child: Text(
        'View Details',
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w700,
          color: p.dark ? AppColors.gold : AppColors.violetDark,
        ),
      ),
    );

    final canDelete = int.tryParse(u.id) != int.tryParse(widget.currentUserId);
    if (u.roleKey != 'farmer') {
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          view,
          if (canDelete)
            PopupMenuButton<String>(
              tooltip: 'Account Actions',
              padding: EdgeInsets.zero,
              iconSize: 18,
              constraints: const BoxConstraints(),
              icon: Icon(Icons.more_horiz, size: 18, color: p.muted),
              onSelected: (value) {
                if (value == 'delete') _deleteUser(u);
              },
              itemBuilder: (_) => [_deleteMenuItem(p)],
            )
          else
            Text(
              'Your account',
              style: TextStyle(fontSize: 11, color: p.muted),
            ),
        ],
      );
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        view,
        PopupMenuButton<String>(
          tooltip: 'Account Actions',
          padding: EdgeInsets.zero,
          iconSize: 18,
          constraints: const BoxConstraints(),
          icon: Icon(Icons.more_horiz, size: 18, color: p.muted),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          onSelected: (value) {
            if (value == 'edit') _editFarmer(u);
            if (value == 'toggle') _toggleFarmerStatus(u);
            if (value == 'delete') _deleteUser(u);
          },
          itemBuilder: (_) => [
            PopupMenuItem<String>(
              value: 'edit',
              child: Row(
                children: [
                  Icon(Icons.edit_outlined, size: 17, color: p.muted),
                  const SizedBox(width: 8),
                  const Text('Edit Account', style: TextStyle(fontSize: 12.5)),
                ],
              ),
            ),
            PopupMenuItem<String>(
              value: 'toggle',
              child: Row(
                children: [
                  Icon(
                    u.status == 'Active'
                        ? Icons.person_off_outlined
                        : Icons.person_add_alt_1_outlined,
                    size: 17,
                    color: p.muted,
                  ),
                  const SizedBox(width: 8),
                  Text(
                    u.status == 'Active' ? 'Deactivate' : 'Activate',
                    style: const TextStyle(fontSize: 12.5),
                  ),
                ],
              ),
            ),
            if (canDelete) _deleteMenuItem(p),
          ],
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    final list = widget.users.where((u) {
      final q = _q.toLowerCase();
      final matchesQuery =
          q.isEmpty ||
          u.name.toLowerCase().contains(q) ||
          u.email.toLowerCase().contains(q) ||
          u.id.toLowerCase().contains(q);
      return matchesQuery &&
          (_role == 'all' || u.roleKey == _role) &&
          (_status == 'all' || u.status == _status);
    }).toList();

    final hasFilters =
        _q.trim().isNotEmpty || _role != 'all' || _status != 'all';

    final pageCount = (list.length / _pageSize).ceil().clamp(1, 1 << 30);
    final effectivePage = _page.clamp(0, pageCount - 1);
    final start = effectivePage * _pageSize;
    final pageRows = list.skip(start).take(_pageSize).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ResponsiveGrid(
          minWidth: 170,
          gap: 12,
          children: [
            _summaryCard(
              'Registered Users',
              widget.users.length,
              Icons.people_alt_outlined,
              AppColors.violet,
              p,
            ),
            _summaryCard(
              'Active Accounts',
              widget.users.where((u) => u.status == 'Active').length,
              Icons.verified_user_outlined,
              AppColors.green,
              p,
            ),
            _summaryCard(
              'Registered Farmers',
              widget.users.where((u) => u.roleKey == 'farmer').length,
              Icons.agriculture_outlined,
              AppColors.amber,
              p,
            ),
            _summaryCard(
              'Administrators',
              widget.users.where((u) => u.roleKey == 'admin').length,
              Icons.admin_panel_settings_outlined,
              AppColors.brown700,
              p,
            ),
          ],
        ),
        const SizedBox(height: 18),
        Wrap(
          spacing: 10,
          children: [
            _sectionTab('User Accounts', Icons.people_alt_outlined, 0, p),
            _sectionTab('Activity Log', Icons.history, 1, p),
          ],
        ),
        const SizedBox(height: 12),
        if (_tabIndex == 0)
          SurfaceCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                LayoutBuilder(
                  builder: (context, box) {
                    final narrow = box.maxWidth < 900;
                    return Wrap(
                      spacing: 10,
                      runSpacing: 12,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        SizedBox(
                          width: narrow ? box.maxWidth : 320,
                          height: 46,
                          child: TextField(
                            onChanged: (v) => setState(() {
                              _q = v;
                              _page = 0;
                            }),
                            decoration: InputDecoration(
                              prefixIcon: const Icon(Icons.search, size: 19),
                              hintText: 'Search account name, email, or ID',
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
                          width: narrow ? box.maxWidth : 190,
                          height: 46,
                          child: DropdownButtonFormField<String>(
                            initialValue: _role,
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
                            items: const [
                              DropdownMenuItem(
                                value: 'all',
                                child: Text('All Roles'),
                              ),
                              DropdownMenuItem(
                                value: 'farmer',
                                child: Text('Producer'),
                              ),
                              DropdownMenuItem(
                                value: 'admin',
                                child: Text('Administrator'),
                              ),
                            ],
                            onChanged: (v) => setState(() {
                              _role = v ?? 'all';
                              _page = 0;
                            }),
                          ),
                        ),
                        SizedBox(
                          width: narrow ? box.maxWidth : 150,
                          height: 46,
                          child: DropdownButtonFormField<String>(
                            initialValue: _status,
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
                            items: const [
                              DropdownMenuItem(
                                value: 'all',
                                child: Text('All Statuses'),
                              ),
                              DropdownMenuItem(
                                value: 'Active',
                                child: Text('Active'),
                              ),
                              DropdownMenuItem(
                                value: 'Inactive',
                                child: Text('Inactive'),
                              ),
                            ],
                            onChanged: (v) => setState(() {
                              _status = v ?? 'all';
                              _page = 0;
                            }),
                          ),
                        ),
                        if (hasFilters)
                          SizedBox(
                            height: 46,
                            child: TextButton.icon(
                              style: TextButton.styleFrom(
                                foregroundColor: p.muted,
                              ),
                              onPressed: () => setState(() {
                                _q = '';
                                _role = 'all';
                                _status = 'all';
                                _page = 0;
                              }),
                              icon: const Icon(Icons.close, size: 15),
                              label: const Text('Clear Filters'),
                            ),
                          ),
                        SizedBox(
                          width: 46,
                          height: 46,
                          child: IconButton(
                            tooltip: 'Refresh Accounts',
                            onPressed: widget.loading
                                ? null
                                : () => widget.refresh(),
                            icon: const Icon(Icons.refresh, size: 18),
                          ),
                        ),
                        FilledButton.icon(
                          style: FilledButton.styleFrom(
                            backgroundColor: AppColors.violet,
                            foregroundColor: Colors.white,
                            minimumSize: const Size(0, 46),
                            padding: const EdgeInsets.symmetric(horizontal: 16),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                            textStyle: const TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          onPressed: _busyId == null ? _createFarmer : null,
                          icon: _busyId == -1
                              ? const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.white,
                                  ),
                                )
                              : const Icon(Icons.person_add_alt_1, size: 17),
                          label: const Text('Add User'),
                        ),
                      ],
                    );
                  },
                ),
                const SizedBox(height: 16),
                if (widget.loading)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 40),
                    child: Center(
                      child: Column(
                        children: [
                          SizedBox(
                            width: 22,
                            height: 22,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          ),
                          SizedBox(height: 10),
                          Text(
                            'Loading accounts…',
                            style: TextStyle(fontSize: 12),
                          ),
                        ],
                      ),
                    ),
                  )
                else if (widget.error != null)
                  Column(
                    children: [
                      EmptyNote('Unable to load accounts: ${widget.error}'),
                      TextButton(
                        onPressed: () => widget.refresh(),
                        child: const Text('Try Again'),
                      ),
                    ],
                  )
                else if (list.isEmpty)
                  EmptyNote(
                    hasFilters
                        ? 'No accounts match the current filters.'
                        : 'No user records found.',
                  )
                else ...[
                  LayoutBuilder(
                    builder: (context, box) {
                      const minTableWidth = 760.0;
                      return SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: SizedBox(
                          width: box.maxWidth < minTableWidth
                              ? minTableWidth
                              : box.maxWidth,
                          child: DataTable(
                            headingRowColor: WidgetStateProperty.all(p.soft),
                            headingRowHeight: 44,
                            dataRowMinHeight: 76,
                            dataRowMaxHeight: 88,
                            horizontalMargin: 18,
                            columnSpacing: 16,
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
                            dataTextStyle: TextStyle(
                              fontSize: 12,
                              color: p.text,
                            ),
                            columns: [
                              DataColumn(
                                columnWidth: FlexColumnWidth(2.6),
                                label: const Text('USER ACCOUNT'),
                              ),
                              DataColumn(
                                columnWidth: FlexColumnWidth(3.0),
                                label: const Text('EMAIL ADDRESS'),
                              ),
                              DataColumn(
                                columnWidth: FlexColumnWidth(1.5),
                                label: const Text('ROLE'),
                              ),
                              DataColumn(
                                columnWidth: FlexColumnWidth(1.3),
                                label: const Text(
                                  'STATUS',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              DataColumn(
                                columnWidth: FlexColumnWidth(2.0),
                                headingRowAlignment: MainAxisAlignment.center,
                                label: const Text(
                                  'ACTIONS',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ],
                            rows: [
                              for (final u in pageRows)
                                DataRow(
                                  cells: [
                                    DataCell(
                                      SizedBox(
                                        height: 40,
                                        child: Row(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.center,
                                          children: [
                                            CircleAvatar(
                                              radius: 15,
                                              backgroundColor: AppColors.violet
                                                  .withValues(alpha: .12),
                                              child: Text(
                                                u.name.trim().isEmpty
                                                    ? '?'
                                                    : u.name
                                                          .trim()[0]
                                                          .toUpperCase(),
                                                style: TextStyle(
                                                  fontSize: 11,
                                                  fontWeight: FontWeight.w800,
                                                  color: p.dark
                                                      ? AppColors.gold
                                                      : AppColors.violetDark,
                                                ),
                                              ),
                                            ),
                                            const SizedBox(width: 10),
                                            Expanded(
                                              child: Column(
                                                mainAxisAlignment:
                                                    MainAxisAlignment.center,
                                                crossAxisAlignment:
                                                    CrossAxisAlignment.start,
                                                children: [
                                                  Text(
                                                    u.name,
                                                    maxLines: 1,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style: TextStyle(
                                                      fontWeight:
                                                          FontWeight.w800,
                                                      fontSize: 12.5,
                                                      color: p.text,
                                                    ),
                                                  ),
                                                  const SizedBox(height: 2),
                                                  Text(
                                                    'ID ${u.id}',
                                                    maxLines: 1,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style: TextStyle(
                                                      fontSize: 10.5,
                                                      color: p.muted,
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                    DataCell(
                                      Text(
                                        u.email,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 12,
                                          color: p.text,
                                        ),
                                      ),
                                    ),
                                    DataCell(
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 10,
                                          vertical: 5,
                                        ),
                                        decoration: BoxDecoration(
                                          color: AppColors.violet.withValues(
                                            alpha: p.dark ? .20 : .10,
                                          ),
                                          borderRadius: BorderRadius.circular(
                                            8,
                                          ),
                                        ),
                                        child: Text(
                                          roleLabel(u.role),
                                          style: TextStyle(
                                            fontSize: 11,
                                            fontWeight: FontWeight.w700,
                                            color: p.dark
                                                ? AppColors.gold
                                                : AppColors.violetDark,
                                          ),
                                        ),
                                      ),
                                    ),
                                    DataCell(
                                      StatusBadge(
                                        u.status,
                                        adminContrast: true,
                                      ),
                                    ),
                                    DataCell(Center(child: _actionCell(u, p))),
                                  ],
                                ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                  if (list.length > _pageSize)
                    Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: LayoutBuilder(
                        builder: (context, pagerBox) {
                          final summary = Text(
                            'Showing ${start + 1}–${start + pageRows.length} of ${list.length}',
                            style: TextStyle(fontSize: 11.5, color: p.muted),
                          );
                          final controls = Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconButton(
                                tooltip: 'Previous Page',
                                icon: const Icon(Icons.chevron_left, size: 20),
                                onPressed: effectivePage > 0
                                    ? () => setState(
                                        () => _page = effectivePage - 1,
                                      )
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
                                    ? () => setState(
                                        () => _page = effectivePage + 1,
                                      )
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

                          return Row(
                            children: [summary, const Spacer(), controls],
                          );
                        },
                      ),
                    ),
                ],
              ],
            ),
          )
        else
          const _Activity(),
      ],
    );
  }
}

class _Classifications extends StatefulWidget {
  final List<Batch> batches;
  final bool loading;
  final Object? error;
  final VoidCallback onRetry;
  final void Function(Batch) onViewDetails;
  final void Function(Batch) onOpenBatch;

  const _Classifications({
    required this.batches,
    required this.loading,
    required this.error,
    required this.onRetry,
    required this.onViewDetails,
    required this.onOpenBatch,
  });

  @override
  State<_Classifications> createState() => _ClassificationsState();
}

class _ClassificationsState extends State<_Classifications> {
  String _q = '';
  String _stage = 'all';
  String _status = 'all';
  String _confidence = 'all';
  DateTime? _date;
  int _page = 0;
  final ScrollController _tableScrollController = ScrollController();

  static const _pageSize = 10;
  static const _statusOptions = ['Classified', 'Pending'];
  static const _stageKeys = [
    'unfermented',
    'partially_fermented',
    'well_fermented',
    'over_fermented',
  ];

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

  static bool _isCompleted(Batch b) {
    final status = b.status.trim().toLowerCase();
    return b.recordCount > 0 &&
        status == 'classified' &&
        (b.stage ?? '').trim().isNotEmpty;
  }

  static bool _sameDay(DateTime? a, DateTime b) =>
      a != null && a.year == b.year && a.month == b.month && a.day == b.day;

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _date ?? DateTime.now(),
      firstDate: DateTime(2020),
      lastDate: DateTime.now().add(const Duration(days: 365)),
    );
    if (picked == null || !mounted) return;
    setState(() {
      _date = picked;
      _page = 0;
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);

    final completed = widget.batches.where(_isCompleted).toList();
    final counts = <String, int>{
      for (final key in _stageKeys)
        key: completed.where((b) => _stageKey(b.stage!) == key).length,
    };
    final hasFilters =
        _q.trim().isNotEmpty ||
        _stage != 'all' ||
        _status != 'all' ||
        _confidence != 'all' ||
        _date != null;

    final list = widget.batches.where((b) {
      final q = _q.toLowerCase();
      final matchesQuery =
          q.isEmpty ||
          b.name.toLowerCase().contains(q) ||
          b.id.toLowerCase().contains(q) ||
          b.farmer.toLowerCase().contains(q);
      final confidence = b.confidence;
      final matchesConfidence = switch (_confidence) {
        'high' => confidence != null && confidence >= .80,
        'medium' => confidence != null && confidence >= .60 && confidence < .80,
        'low' => confidence != null && confidence < .60,
        _ => true,
      };
      final matchesStage =
          _stage == 'all' ||
          (_isCompleted(b) && _stageKey(b.stage ?? '') == _stage);
      final matchesSelectedConfidence =
          _confidence == 'all' || (_isCompleted(b) && matchesConfidence);
      final recordDate = b.classifiedAt ?? b.createdAt;
      return matchesQuery &&
          matchesStage &&
          (_status == 'all' ||
              b.status.trim().toLowerCase() == _status.toLowerCase()) &&
          matchesSelectedConfidence &&
          (_date == null || _sameDay(recordDate, _date!));
    }).toList();

    final pageCount = (list.length / _pageSize).ceil().clamp(1, 1 << 30);
    final effectivePage = _page.clamp(0, pageCount - 1);
    final start = effectivePage * _pageSize;
    final rows = list.skip(start).take(_pageSize).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ResponsiveGrid(
          minWidth: 200,
          gap: 12,
          children: [
            _summaryCardTotal('Completed Classifications', completed.length, p),
          ],
        ),
        const SizedBox(height: 14),
        _ClassificationDistribution(counts: counts, total: completed.length),
        const SizedBox(height: 18),
        SurfaceCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              LayoutBuilder(
                builder: (context, box) {
                  final narrow = box.maxWidth < 860;
                  return Wrap(
                    spacing: 10,
                    runSpacing: 12,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      SizedBox(
                        width: narrow ? box.maxWidth : 250,
                        height: 46,
                        child: TextField(
                          onChanged: (v) => setState(() {
                            _q = v;
                            _page = 0;
                          }),
                          decoration: InputDecoration(
                            prefixIcon: const Icon(Icons.search, size: 19),
                            hintText: 'Search batch name, ID, or producer',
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
                              borderSide: const BorderSide(
                                color: AppColors.violet,
                                width: 1.5,
                              ),
                            ),
                          ),
                        ),
                      ),
                      SizedBox(
                        width: narrow ? box.maxWidth : 175,
                        height: 46,
                        child: DropdownButtonFormField<String>(
                          initialValue: _stage,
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
                              child: Text('All Stages'),
                            ),
                            for (final key in _stageKeys)
                              DropdownMenuItem(
                                value: key,
                                child: Text(stageName(key)),
                              ),
                          ],
                          onChanged: (v) => setState(() {
                            _stage = v ?? 'all';
                            _page = 0;
                          }),
                        ),
                      ),
                      SizedBox(
                        width: narrow ? box.maxWidth : 150,
                        height: 46,
                        child: DropdownButtonFormField<String>(
                          initialValue: _confidence,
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
                          items: const [
                            DropdownMenuItem(
                              value: 'all',
                              child: Text('Any Confidence'),
                            ),
                            DropdownMenuItem(
                              value: 'high',
                              child: Text('High (80%+)'),
                            ),
                            DropdownMenuItem(
                              value: 'medium',
                              child: Text('60–79%'),
                            ),
                            DropdownMenuItem(
                              value: 'low',
                              child: Text('Low (<60%)'),
                            ),
                          ],
                          onChanged: (v) => setState(() {
                            _confidence = v ?? 'all';
                            _page = 0;
                          }),
                        ),
                      ),
                      SizedBox(
                        width: narrow ? box.maxWidth : 145,
                        height: 46,
                        child: DropdownButtonFormField<String>(
                          key: const ValueKey('classification-status-filter'),
                          initialValue: _statusOptions.contains(_status)
                              ? _status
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
                              child: Text('All Statuses'),
                            ),
                            for (final status in _statusOptions)
                              DropdownMenuItem(
                                value: status,
                                child: Text(status),
                              ),
                          ],
                          onChanged: (v) => setState(() {
                            _status = v ?? 'all';
                            _page = 0;
                          }),
                        ),
                      ),
                      SizedBox(
                        height: 46,
                        child: OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            foregroundColor: p.text,
                            side: BorderSide(color: p.border),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                          onPressed: _pickDate,
                          icon: const Icon(Icons.date_range, size: 16),
                          label: Text(
                            _date == null ? 'Any Date' : fmtDate(_date!),
                          ),
                        ),
                      ),
                      if (hasFilters)
                        SizedBox(
                          height: 46,
                          child: TextButton.icon(
                            style: TextButton.styleFrom(
                              foregroundColor: p.muted,
                            ),
                            onPressed: () => setState(() {
                              _q = '';
                              _stage = 'all';
                              _status = 'all';
                              _confidence = 'all';
                              _date = null;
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
              const SizedBox(height: 12),
              if (widget.loading)
                const EmptyNote('Loading assessment results…')
              else if (widget.error != null)
                Column(
                  children: [
                    EmptyNote('Unable to load results: ${widget.error}'),
                    TextButton(
                      onPressed: widget.onRetry,
                      child: const Text('Try Again'),
                    ),
                  ],
                )
              else if (widget.batches.isEmpty)
                const EmptyNote('No batch records are available yet.')
              else if (rows.isEmpty)
                const EmptyNote('No batch records match the current filters.')
              else ...[
                LayoutBuilder(
                  builder: (context, box) {
                    const minTableWidth = 1600.0;
                    return Scrollbar(
                      controller: _tableScrollController,
                      thumbVisibility: true,
                      child: SingleChildScrollView(
                        controller: _tableScrollController,
                        scrollDirection: Axis.horizontal,
                        child: SizedBox(
                          width: box.maxWidth < minTableWidth
                              ? minTableWidth
                              : box.maxWidth,
                          child: DataTable(
                            headingRowColor: WidgetStateProperty.all(p.soft),
                            headingRowHeight: 44,
                            dataRowMinHeight: 70,
                            dataRowMaxHeight: 80,
                            horizontalMargin: 14,
                            columnSpacing: 12,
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
                            dataTextStyle: TextStyle(
                              fontSize: 12,
                              color: p.text,
                            ),
                            columns: const [
                              DataColumn(
                                columnWidth: FlexColumnWidth(.8),
                                headingRowAlignment: MainAxisAlignment.center,
                                label: Text('IMAGE'),
                              ),
                              DataColumn(
                                columnWidth: FlexColumnWidth(2.1),
                                label: Text('BATCH RECORD'),
                              ),
                              DataColumn(
                                columnWidth: FlexColumnWidth(1.1),
                                label: Text('BATCH ID'),
                              ),
                              DataColumn(
                                columnWidth: FlexColumnWidth(1.4),
                                label: Text('PRODUCER'),
                              ),
                              DataColumn(
                                columnWidth: FlexColumnWidth(2.0),
                                label: Text('PREDICTED STAGE'),
                              ),
                              DataColumn(
                                columnWidth: FlexColumnWidth(1.6),
                                headingRowAlignment: MainAxisAlignment.center,
                                label: Text('CONFIDENCE'),
                              ),
                              DataColumn(
                                columnWidth: FlexColumnWidth(2.0),
                                label: Text('DATE'),
                              ),
                              DataColumn(
                                columnWidth: FlexColumnWidth(1.0),
                                headingRowAlignment: MainAxisAlignment.center,
                                label: Text('STATUS'),
                              ),
                              DataColumn(
                                columnWidth: FlexColumnWidth(1.1),
                                headingRowAlignment: MainAxisAlignment.center,
                                label: Text('ACTIONS'),
                              ),
                            ],
                            rows: rows.map((r) {
                              return DataRow(
                                cells: [
                                  DataCell(
                                    Center(
                                      child: _ClassificationThumbnail(
                                        batch: r,
                                        palette: p,
                                      ),
                                    ),
                                  ),
                                  DataCell(
                                    Tooltip(
                                      message: r.name,
                                      child: Text(
                                        r.name,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontWeight: FontWeight.w800,
                                          fontSize: 12.5,
                                          color: p.text,
                                        ),
                                      ),
                                    ),
                                  ),
                                  DataCell(
                                    Tooltip(
                                      message: r.id.isEmpty ? '—' : r.id,
                                      child: Text(
                                        r.id.isEmpty ? '—' : r.id,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 11,
                                          color: p.muted,
                                        ),
                                      ),
                                    ),
                                  ),
                                  DataCell(
                                    Tooltip(
                                      message: r.farmer.isEmpty
                                          ? 'Unassigned'
                                          : r.farmer,
                                      child: Text(
                                        r.farmer.isEmpty
                                            ? 'Unassigned'
                                            : r.farmer,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(fontSize: 11.5),
                                      ),
                                    ),
                                  ),
                                  DataCell(
                                    Tooltip(
                                      message: _isCompleted(r)
                                          ? stageName(r.stage!)
                                          : 'Awaiting classification',
                                      child: Text(
                                        _isCompleted(r)
                                            ? stageName(r.stage!)
                                            : 'Awaiting classification',
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.w700,
                                          color: p.dark
                                              ? AppColors.gold
                                              : AppColors.violetDark,
                                        ),
                                      ),
                                    ),
                                  ),
                                  DataCell(
                                    Center(
                                      child: Text(
                                        _isCompleted(r)
                                            ? r.confidenceLabel
                                            : '—',
                                        style: TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w800,
                                          color: p.text,
                                        ),
                                      ),
                                    ),
                                  ),
                                  DataCell(
                                    Tooltip(
                                      message: fmtDateTime(
                                        r.classifiedAt ?? r.createdAt,
                                      ),
                                      child: Text(
                                        fmtDateTime(
                                          r.classifiedAt ?? r.createdAt,
                                        ),
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(fontSize: 11),
                                      ),
                                    ),
                                  ),
                                  DataCell(
                                    Center(
                                      child: StatusBadge(
                                        r.status,
                                        adminContrast: true,
                                      ),
                                    ),
                                  ),
                                  DataCell(
                                    Center(
                                      child: TextButton(
                                        style: TextButton.styleFrom(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 4,
                                          ),
                                          minimumSize: const Size(0, 32),
                                          tapTargetSize:
                                              MaterialTapTargetSize.shrinkWrap,
                                        ),
                                        onPressed: () =>
                                            widget.onViewDetails(r),
                                        child: Text(
                                          'View Record',
                                          style: TextStyle(
                                            fontSize: 11,
                                            fontWeight: FontWeight.w800,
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
                      ),
                    );
                  },
                ),
                if (list.length > _pageSize)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: LayoutBuilder(
                      builder: (context, pagerBox) {
                        final summary = Text(
                          'Showing ${start + 1}–${start + rows.length} of ${list.length}',
                          style: TextStyle(fontSize: 11.5, color: p.muted),
                        );
                        final controls = Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              tooltip: 'Previous Page',
                              icon: const Icon(Icons.chevron_left, size: 20),
                              onPressed: effectivePage > 0
                                  ? () => setState(
                                      () => _page = effectivePage - 1,
                                    )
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
                                  ? () => setState(
                                      () => _page = effectivePage + 1,
                                    )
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
                        return Row(
                          children: [summary, const Spacer(), controls],
                        );
                      },
                    ),
                  ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _summaryCardTotal(String label, int count, Pal p) {
    return SurfaceCard(
      padding: const EdgeInsets.all(14),
      child: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: AppColors.violet.withValues(alpha: p.dark ? .20 : .10),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(
              Icons.biotech_outlined,
              size: 18,
              color: p.dark ? AppColors.gold : AppColors.violet,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11, color: p.muted),
                ),
                const SizedBox(height: 2),
                Text(
                  '$count',
                  style: TextStyle(
                    fontSize: 20,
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
}

class _ClassificationThumbnail extends StatelessWidget {
  final Batch batch;
  final Pal palette;

  const _ClassificationThumbnail({required this.batch, required this.palette});

  @override
  Widget build(BuildContext context) {
    final path = batch.imageUrl?.trim() ?? '';
    final frame = BoxDecoration(
      color: palette.soft,
      borderRadius: BorderRadius.circular(8),
      border: Border.all(color: palette.border),
    );

    if (path.isEmpty) {
      return Container(
        width: 56,
        height: 56,
        decoration: frame,
        alignment: Alignment.center,
        child: Icon(
          Icons.image_not_supported_outlined,
          size: 19,
          color: palette.muted,
        ),
      );
    }

    final url = path.startsWith('http://') || path.startsWith('https://')
        ? path
        : Uri.parse(CacaoApi.client.options.baseUrl).resolve(path).toString();

    return Tooltip(
      message: batch.fileName.isEmpty
          ? 'View classification image'
          : batch.fileName,
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: () => showBatchImagePreview(context, url),
        child: Container(
          width: 56,
          height: 56,
          decoration: frame,
          clipBehavior: Clip.antiAlias,
          child: Image.network(
            url,
            fit: BoxFit.contain,
            errorBuilder: (_, _, _) => Icon(
              Icons.broken_image_outlined,
              size: 19,
              color: palette.muted,
            ),
            loadingBuilder: (context, child, progress) {
              if (progress == null) return child;
              return Center(
                child: SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: palette.accent,
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

class _ClassificationDistribution extends StatelessWidget {
  final Map<String, int> counts;
  final int total;

  const _ClassificationDistribution({
    required this.counts,
    required this.total,
  });

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    const keys = [
      'unfermented',
      'partially_fermented',
      'well_fermented',
      'over_fermented',
    ];
    const colors = [
      AppColors.amber,
      AppColors.brown700,
      AppColors.green,
      AppColors.red,
    ];

    return SurfaceCard(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SectionHeading(
            compact: true,
            title: 'Fermentation Stage Distribution',
            subtitle: 'Share of completed assessments by predicted stage.',
          ),
          if (total == 0)
            const EmptyNote('No assessment results to chart yet.')
          else ...[
            const SizedBox(height: 8),
            for (var i = 0; i < keys.length; i++) ...[
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  children: [
                    SizedBox(
                      width: 150,
                      child: Text(
                        stageName(keys[i]),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 11.5, color: p.text),
                      ),
                    ),
                    Expanded(
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(6),
                        child: LinearProgressIndicator(
                          value: total == 0
                              ? 0
                              : (counts[keys[i]] ?? 0) / total,
                          minHeight: 9,
                          backgroundColor: p.soft,
                          valueColor: AlwaysStoppedAnimation<Color>(colors[i]),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    SizedBox(
                      width: 86,
                      child: Text(
                        '${counts[keys[i]] ?? 0} · ${total == 0 ? '0' : (((counts[keys[i]] ?? 0) / total) * 100).round()}%',
                        textAlign: TextAlign.end,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: p.muted,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ],
      ),
    );
  }
}

/// Loads one batch's saved detail payload. The raw id is taken from the row
/// the administrator opened, so no other batch or farmer can leak into the
/// classification dialog.
Future<Map<String, dynamic>> _fetchAdminBatchDetail(String batchId) async {
  final id = batchId.trim();
  final parsed = int.tryParse(id);
  if (parsed == null) return <String, dynamic>{};

  final detail = await CacaoApi.fetchBatchDetail(parsed);
  final returnedId = '${detail['id'] ?? ''}'.trim();
  if (returnedId.isNotEmpty && returnedId != id) {
    return <String, dynamic>{};
  }
  return detail;
}

Map<String, dynamic>? _newestDetailRecord(Map<String, dynamic> detail) {
  final records = detail['records'];
  if (records is! List) return null;
  final candidates = records.whereType<Map>().toList();
  if (candidates.isEmpty) return null;
  candidates.sort((left, right) {
    final leftDate =
        DateTime.tryParse('${left['created_at'] ?? ''}') ??
        DateTime.fromMillisecondsSinceEpoch(0);
    final rightDate =
        DateTime.tryParse('${right['created_at'] ?? ''}') ??
        DateTime.fromMillisecondsSinceEpoch(0);
    return rightDate.compareTo(leftDate);
  });
  return Map<String, dynamic>.from(candidates.first);
}

String? _detailImageUrl(Map<String, dynamic> detail) {
  final path = '${_newestDetailRecord(detail)?['image_url'] ?? ''}'.trim();
  return path.isEmpty ? null : path;
}

String _detailValidationStatus(Map<String, dynamic> detail) {
  final validation = _newestDetailRecord(detail)?['validation'];
  if (validation is Map) {
    if (validation['valid'] == true) return 'Valid cut-test image';
    final reason =
        '${validation['detail'] ?? validation['message'] ?? validation['reason'] ?? ''}'
            .trim();
    return reason.isEmpty ? 'Image rejected' : 'Image rejected: $reason';
  }
  if (validation is String && validation.trim().isNotEmpty) {
    return validation.trim();
  }
  return 'Not available';
}

Future<void> showClassificationDetailsDialog(
  BuildContext context,
  Batch result, {
  required VoidCallback onOpenBatch,
  Future<String?> Function(Batch)? imageUrlLoader,
  Future<Map<String, dynamic>> Function(String batchId)? detailLoader,
}) {
  final p = Pal.of(context);
  final detailFuture = (detailLoader ?? _fetchAdminBatchDetail)(
    result.id.trim(),
  );

  return showDialog(
    context: context,
    builder: (dialogContext) => Dialog(
      backgroundColor: p.card,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 700, maxHeight: 760),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(22, 18, 14, 10),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'Classification Details',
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
            ),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(22, 0, 22, 22),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const SectionHeading(
                      compact: true,
                      title: 'Fermentation Classification',
                      subtitle: 'Stored AI output for this batch record.',
                    ),
                    DetailRow(
                      'Fermentation Classification Result',
                      result.stageLabel,
                    ),
                    DetailRow(
                      'Classification Confidence',
                      result.confidenceLabel,
                    ),
                    DetailRow(
                      'Classification Date',
                      fmtDateTime(result.classifiedAt),
                    ),
                    DetailRow('Classification Status', result.status),
                    const SizedBox(height: 16),
                    const SectionHeading(
                      compact: true,
                      title: 'Batch Information',
                      subtitle:
                          'Saved information for the selected batch record.',
                    ),
                    const SizedBox(height: 8),
                    BatchImagePreview(
                      batch: result,
                      imageUrlLoader:
                          imageUrlLoader ??
                          (_) async => _detailImageUrl(await detailFuture),
                    ),
                    const SizedBox(height: 12),
                    DetailRow('Batch Name', result.name),
                    DetailRow('Batch ID', result.id),
                    DetailRow(
                      'Farmer',
                      result.farmer.isEmpty ? 'Unassigned' : result.farmer,
                    ),
                    DetailRow('Image Filename', result.fileName),
                    DetailRow('Date Submitted', fmtDateTime(result.createdAt)),
                    DetailRow('Assessment Records', '${result.recordCount}'),
                    FutureBuilder<Map<String, dynamic>>(
                      future: detailFuture,
                      builder: (context, snapshot) {
                        final detail =
                            snapshot.data ?? const <String, dynamic>{};
                        final savedNotes =
                            '${detail['batch_notes'] ?? detail['notes'] ?? ''}';
                        final notes =
                            (result.batchNotes ?? '').trim().isNotEmpty
                            ? result.batchNotes
                            : savedNotes.trim().isEmpty
                            ? null
                            : savedNotes;
                        if (snapshot.connectionState ==
                            ConnectionState.waiting) {
                          return const Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              DetailRow('Batch Notes', 'Loading…'),
                              DetailRow('Image Validation Result', 'Loading…'),
                            ],
                          );
                        }
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            DetailRow('Batch Notes', notes),
                            DetailRow(
                              'Image Validation Result',
                              snapshot.hasError
                                  ? 'Not available'
                                  : _detailValidationStatus(detail),
                            ),
                          ],
                        );
                      },
                    ),
                    const SizedBox(height: 16),
                    const SectionHeading(
                      compact: true,
                      title: 'AI Quality Notes and Recommendations',
                      subtitle: 'Saved AI output for this assessment.',
                    ),
                    _classificationNotePreview(
                      p,
                      'AI Quality Notes',
                      result.qualityNotes,
                      'AI-generated notes are unavailable for this result.',
                    ),
                    _classificationNotePreview(
                      p,
                      'AI Recommendation',
                      result.recommendation,
                      'AI-generated recommendation is unavailable.',
                    ),
                    const SizedBox(height: 16),
                    Align(
                      alignment: Alignment.centerRight,
                      child: FilledButton.icon(
                        onPressed: () {
                          Navigator.of(dialogContext).pop();
                          onOpenBatch();
                        },
                        icon: const Icon(Icons.inventory_2_outlined, size: 17),
                        label: const Text('View Full Batch Record'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

Widget _classificationNotePreview(
  Pal p,
  String label,
  String? value,
  String emptyText,
) {
  final text = (value ?? '').trim();
  return Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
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
        SelectableText(
          text.isEmpty ? emptyText : text,
          style: TextStyle(fontSize: 12.5, color: p.text, height: 1.45),
        ),
      ],
    ),
  );
}

class _CentralActivityList extends StatelessWidget {
  final List<Map<String, dynamic>> items;
  const _CentralActivityList(this.items);

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    if (items.isEmpty) return const EmptyNote('No activity recorded yet.');

    return Column(
      children: [
        for (var i = 0; i < items.length; i++) ...[
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 9),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 30,
                  height: 30,
                  decoration: BoxDecoration(
                    color: p.soft,
                    borderRadius: BorderRadius.circular(9),
                  ),
                  child: Icon(Icons.history, size: 15, color: p.accent),
                ),
                const SizedBox(width: 11),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: Text(
                              '${items[i]['action'] ?? 'Unknown action'}',
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontWeight: FontWeight.w800,
                                fontSize: 12.5,
                                color: p.text,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            _activityRole(items[i]['user_role']),
                            style: TextStyle(
                              fontSize: 10.5,
                              color: p.accent,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Actor: ${items[i]['user_name'] ?? 'Unknown user'}',
                        style: TextStyle(fontSize: 11.5, color: p.text),
                      ),
                      Text(
                        'Role: ${_activityRole(items[i]['user_role'])}',
                        style: TextStyle(fontSize: 11, color: p.muted),
                      ),
                      if ('${items[i]['details'] ?? ''}'.isNotEmpty) ...[
                        const SizedBox(height: 3),
                        Text(
                          '${items[i]['details']}',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 11, color: p.muted),
                        ),
                      ],
                      const SizedBox(height: 5),
                      Text(
                        _activityDate(items[i]['created_at']),
                        style: TextStyle(fontSize: 10.5, color: p.muted),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          if (i < items.length - 1)
            Divider(height: 1, color: p.border.withValues(alpha: .8)),
        ],
      ],
    );
  }
}

String _activityDate(dynamic value) => fmtDateTime(value);

/// Historical activity rows may carry retired actor labels. Keep them readable
/// without treating those labels as supported roles.
String _activityRole(dynamic value) {
  final raw = '${value ?? ''}'.trim();
  if (raw.isEmpty) return 'Unknown role';
  final normalized = raw.toLowerCase().replaceAll(RegExp('[^a-z0-9]+'), '_');
  if (const {
    'farmer',
    'admin',
    'staff',
    'buyer',
    'extension_worker',
  }.contains(normalized)) {
    return roleLabel(raw);
  }
  return raw
      .replaceAll('_', ' ')
      .split(' ')
      .map(
        (word) => word.isEmpty
            ? word
            : '${word[0].toUpperCase()}${word.substring(1)}',
      )
      .join(' ');
}

/// Formats backend timestamps with both date and time, in local time.
String fmtDateTime(dynamic value) {
  final parsed = value is DateTime ? value : DateTime.tryParse('$value');
  if (parsed == null) return 'Unknown date';
  return DateFormat('MMM d, y · h:mm a').format(parsed.toLocal());
}

class _Activity extends ConsumerStatefulWidget {
  const _Activity();

  @override
  ConsumerState<_Activity> createState() => _ActivityState();
}

class _ActivityState extends ConsumerState<_Activity> {
  String _q = '';
  String _role = 'all';
  DateTime? _date;
  int _page = 0;
  bool _refreshing = false;

  static const _pageSize = 8;

  Future<void> _refresh() async {
    if (_refreshing) return;
    setState(() => _refreshing = true);
    ref.invalidate(adminActivitiesProvider);
    try {
      await ref.read(adminActivitiesProvider.future).then((_) {});
    } catch (_) {
      // The provider exposes the error state below; no duplicate snackbar.
    } finally {
      if (mounted) setState(() => _refreshing = false);
    }
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _date ?? DateTime.now(),
      firstDate: DateTime(2020),
      lastDate: DateTime.now().add(const Duration(days: 365)),
    );
    if (picked != null && mounted) {
      setState(() {
        _date = picked;
        _page = 0;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    final activitiesAsync = ref.watch(adminActivitiesProvider);
    final activities = activitiesAsync.value ?? const <Map<String, dynamic>>[];

    final roleOptions =
        <String>{
            for (final row in activities) '${row['user_role'] ?? ''}'.trim(),
          }.where((value) => value.isNotEmpty).toList()
          ..sort((a, b) => roleLabel(a).compareTo(roleLabel(b)));

    final hasFilters = _q.trim().isNotEmpty || _role != 'all' || _date != null;

    final list = activities.where((row) {
      final q = _q.toLowerCase();
      final matchesQuery =
          q.isEmpty ||
          '${row['action'] ?? ''}'.toLowerCase().contains(q) ||
          '${row['user_name'] ?? ''}'.toLowerCase().contains(q) ||
          '${row['details'] ?? ''}'.toLowerCase().contains(q);
      final rawRole = '${row['user_role'] ?? ''}'.trim();
      final matchesRole =
          _role == 'all' ||
          rawRole == _role ||
          roleSlug(rawRole) == roleSlug(_role);
      final rawDate = DateTime.tryParse('${row['created_at'] ?? ''}');
      final matchesDate =
          _date == null ||
          (rawDate != null &&
              rawDate.year == _date!.year &&
              rawDate.month == _date!.month &&
              rawDate.day == _date!.day);
      return matchesQuery && matchesRole && matchesDate;
    }).toList();

    final pageCount = (list.length / _pageSize).ceil().clamp(1, 1 << 30);
    final effectivePage = _page.clamp(0, pageCount - 1);
    final start = effectivePage * _pageSize;
    final pageRows = list.skip(start).take(_pageSize).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionHeading(
          title: 'System Activity',
          subtitle: 'Recorded account, batch, and classification actions.',
          trailing: OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              foregroundColor: p.text,
              side: BorderSide(color: p.border),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            onPressed: _refreshing ? null : _refresh,
            icon: _refreshing
                ? const SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.refresh, size: 16),
            label: Text(_refreshing ? 'Refreshing…' : 'Refresh'),
          ),
        ),
        SurfaceCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              LayoutBuilder(
                builder: (context, box) {
                  final narrow = box.maxWidth < 760;
                  return Wrap(
                    spacing: 10,
                    runSpacing: 12,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      SizedBox(
                        width: narrow ? box.maxWidth : 260,
                        child: TextField(
                          onChanged: (v) => setState(() {
                            _q = v;
                            _page = 0;
                          }),
                          decoration: InputDecoration(
                            prefixIcon: const Icon(Icons.search, size: 19),
                            hintText:
                                'Search actor, action, or affected record',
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
                              borderSide: const BorderSide(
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
                          key: const ValueKey('activity-role-filter'),
                          initialValue: roleOptions.contains(_role)
                              ? _role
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
                              child: Text('All Roles'),
                            ),
                            for (final role in roleOptions)
                              DropdownMenuItem(
                                value: role,
                                child: Text(roleLabel(role)),
                              ),
                          ],
                          onChanged: (v) => setState(() {
                            _role = v ?? 'all';
                            _page = 0;
                          }),
                        ),
                      ),
                      SizedBox(
                        height: 46,
                        child: OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            foregroundColor: p.text,
                            side: BorderSide(color: p.border),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                          onPressed: _pickDate,
                          icon: const Icon(Icons.date_range, size: 16),
                          label: Text(
                            _date == null ? 'Any Date' : fmtDate(_date!),
                          ),
                        ),
                      ),
                      if (hasFilters)
                        TextButton.icon(
                          style: TextButton.styleFrom(foregroundColor: p.muted),
                          onPressed: () => setState(() {
                            _q = '';
                            _role = 'all';
                            _date = null;
                            _page = 0;
                          }),
                          icon: const Icon(Icons.close, size: 15),
                          label: const Text('Clear Filters'),
                        ),
                    ],
                  );
                },
              ),
              const SizedBox(height: 14),
              if (activitiesAsync.isLoading)
                const EmptyNote('Loading activity…')
              else if (activitiesAsync.hasError)
                Column(
                  children: [
                    EmptyNote(
                      'Unable to load system activity: ${activitiesAsync.error}',
                    ),
                    TextButton(
                      onPressed: _refreshing ? null : _refresh,
                      child: const Text('Try Again'),
                    ),
                  ],
                )
              else if (activities.isEmpty)
                const EmptyNote('No activity has been recorded yet.')
              else if (list.isEmpty)
                const EmptyNote('No activity matches the current filters.')
              else ...[
                _CentralActivityList(pageRows),
                if (list.length > _pageSize)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: LayoutBuilder(
                      builder: (context, pagerBox) {
                        final summary = Text(
                          'Showing ${start + 1}–${start + pageRows.length} of ${list.length}',
                          style: TextStyle(fontSize: 11.5, color: p.muted),
                        );
                        final controls = Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              tooltip: 'Previous Page',
                              icon: const Icon(Icons.chevron_left, size: 20),
                              onPressed: effectivePage > 0
                                  ? () => setState(
                                      () => _page = effectivePage - 1,
                                    )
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
                                  ? () => setState(
                                      () => _page = effectivePage + 1,
                                    )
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
                        return Row(
                          children: [summary, const Spacer(), controls],
                        );
                      },
                    ),
                  ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _IssueReports extends ConsumerStatefulWidget {
  const _IssueReports();

  @override
  ConsumerState<_IssueReports> createState() => _IssueReportsState();
}

class _IssueReportsState extends ConsumerState<_IssueReports> {
  static const _statuses = ['Open', 'In Progress', 'Resolved'];
  static const _pageSize = 8;

  String _q = '';
  String _status = 'All';
  int _page = 0;
  bool _refreshing = false;
  int? _updatingId;

  Future<void> _refresh() async {
    if (_refreshing) return;
    setState(() => _refreshing = true);
    ref.invalidate(adminIssueReportsProvider);
    try {
      await ref.read(adminIssueReportsProvider.future).then((_) {});
    } catch (_) {
      // The provider exposes the error state below; no duplicate snackbar.
    } finally {
      if (mounted) setState(() => _refreshing = false);
    }
  }

  Future<void> _changeStatus(IssueReport report, String status) async {
    if (status == report.status || _updatingId != null) return;
    setState(() => _updatingId = report.id);

    try {
      await CacaoApi.updateIssueReportStatus(report.id, status);
      if (!mounted) return;
      ref.invalidate(adminIssueReportsProvider);
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Report marked as $status.')));
    } on ApiException catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(error.message)));
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not update the report.')),
      );
    } finally {
      if (mounted) setState(() => _updatingId = null);
    }
  }

  void _showDetails(IssueReport report) {
    showDetailsDialog(context, report.title, [
      DetailRow('Farmer', report.farmerName),
      DetailRow('Email', report.farmerEmail),
      DetailRow('Category', report.category),
      DetailRow('Location / Batch', report.location),
      DetailRow('Status', report.status),
      DetailRow('Submitted', fmtDateTime(report.createdAt)),
      DetailRow('Last Updated', fmtDateTime(report.updatedAt)),
      DetailRow('Description', report.description),
    ], sectionTitle: 'Report Details');
  }

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    final reportsAsync = ref.watch(adminIssueReportsProvider);
    final reports = reportsAsync.value ?? const <IssueReport>[];
    final q = _q.trim().toLowerCase();

    final list = reports.where((report) {
      final matchesQuery =
          q.isEmpty ||
          report.title.toLowerCase().contains(q) ||
          report.category.toLowerCase().contains(q) ||
          report.location.toLowerCase().contains(q) ||
          report.description.toLowerCase().contains(q) ||
          (report.farmerName ?? '').toLowerCase().contains(q);
      final matchesStatus = _status == 'All' || report.status == _status;
      return matchesQuery && matchesStatus;
    }).toList();

    final pageCount = (list.length / _pageSize).ceil().clamp(1, 1 << 30);
    final effectivePage = _page.clamp(0, pageCount - 1);
    final start = effectivePage * _pageSize;
    final pageRows = list.skip(start).take(_pageSize).toList();
    final hasFilters = q.isNotEmpty || _status != 'All';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // The portal shell already renders the single "Issue Reports" heading
        // and its description; keep only this quiet subheading and refresh
        // control here so the page does not repeat the title.
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(
              child: Text(
                'Reports submitted by Farmers, with review status.',
                style: TextStyle(fontSize: 12, color: p.muted),
              ),
            ),
            const SizedBox(width: 12),
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                foregroundColor: p.text,
                side: BorderSide(color: p.border),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              onPressed: _refreshing ? null : _refresh,
              icon: _refreshing
                  ? const SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.refresh, size: 16),
              label: Text(_refreshing ? 'Refreshing…' : 'Refresh'),
            ),
          ],
        ),
        const SizedBox(height: 14),
        SurfaceCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              LayoutBuilder(
                builder: (context, box) {
                  final narrow = box.maxWidth < 760;
                  return Wrap(
                    spacing: 10,
                    runSpacing: 12,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      SizedBox(
                        width: narrow ? box.maxWidth : 260,
                        child: TextField(
                          onChanged: (v) => setState(() {
                            _q = v;
                            _page = 0;
                          }),
                          decoration: InputDecoration(
                            prefixIcon: const Icon(Icons.search, size: 19),
                            hintText: 'Search reports or farmers',
                            isDense: true,
                            filled: true,
                            fillColor: p.soft.withValues(alpha: .55),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(10),
                              borderSide: BorderSide(color: p.border),
                            ),
                            enabledBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(10),
                              borderSide: BorderSide(color: p.border),
                            ),
                            focusedBorder: const OutlineInputBorder(
                              borderRadius: BorderRadius.all(
                                Radius.circular(10),
                              ),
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
                          key: const ValueKey('issue-report-status-filter'),
                          initialValue: _status,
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
                          ),
                          items: const [
                            DropdownMenuItem(
                              value: 'All',
                              child: Text('All Statuses'),
                            ),
                            DropdownMenuItem(
                              value: 'Open',
                              child: Text('Open'),
                            ),
                            DropdownMenuItem(
                              value: 'In Progress',
                              child: Text('In Progress'),
                            ),
                            DropdownMenuItem(
                              value: 'Resolved',
                              child: Text('Resolved'),
                            ),
                          ],
                          onChanged: (v) => setState(() {
                            _status = v ?? 'All';
                            _page = 0;
                          }),
                        ),
                      ),
                      if (hasFilters)
                        TextButton.icon(
                          style: TextButton.styleFrom(foregroundColor: p.muted),
                          onPressed: () => setState(() {
                            _q = '';
                            _status = 'All';
                            _page = 0;
                          }),
                          icon: const Icon(Icons.close, size: 15),
                          label: const Text('Clear Filters'),
                        ),
                    ],
                  );
                },
              ),
              const SizedBox(height: 14),
              if (reportsAsync.isLoading)
                const EmptyNote('Loading issue reports…')
              else if (reportsAsync.hasError)
                Column(
                  children: [
                    EmptyNote(
                      'Unable to load issue reports: ${reportsAsync.error}',
                    ),
                    TextButton(
                      onPressed: _refreshing ? null : _refresh,
                      child: const Text('Try Again'),
                    ),
                  ],
                )
              else if (reports.isEmpty)
                const EmptyNote('No issue reports have been submitted yet.')
              else if (list.isEmpty)
                const EmptyNote('No reports match the current filters.')
              else ...[
                for (final report in pageRows)
                  Container(
                    margin: const EdgeInsets.only(bottom: 10),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: p.soft,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: p.border),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    report.title,
                                    style: TextStyle(
                                      fontWeight: FontWeight.w800,
                                      fontSize: 13,
                                      color: p.text,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    '${report.category} · ${report.location} · '
                                    '${fmtDateTime(report.createdAt)}',
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: p.muted,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 10),
                            StatusBadge(report.status, adminContrast: true),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 10,
                          runSpacing: 8,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            OutlinedButton.icon(
                              style: OutlinedButton.styleFrom(
                                foregroundColor: p.text,
                                side: BorderSide(color: p.border),
                              ),
                              onPressed: () => _showDetails(report),
                              icon: const Icon(
                                Icons.visibility_outlined,
                                size: 16,
                              ),
                              label: const Text('View Details'),
                            ),
                            SizedBox(
                              width: 170,
                              height: 42,
                              child: DropdownButtonFormField<String>(
                                key: ValueKey('issue-status-${report.id}'),
                                initialValue: report.status,
                                isDense: true,
                                isExpanded: true,
                                decoration: InputDecoration(
                                  labelText: 'Status',
                                  border: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(10),
                                    borderSide: BorderSide(color: p.border),
                                  ),
                                ),
                                items: [
                                  for (final status in _statuses)
                                    DropdownMenuItem(
                                      value: status,
                                      child: Text(status),
                                    ),
                                ],
                                onChanged: _updatingId == null
                                    ? (value) {
                                        if (value != null) {
                                          _changeStatus(report, value);
                                        }
                                      }
                                    : null,
                              ),
                            ),
                            if (_updatingId == report.id)
                              const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                if (list.length > _pageSize)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Row(
                      children: [
                        Text(
                          'Showing ${start + 1}–${start + pageRows.length} of ${list.length}',
                          style: TextStyle(fontSize: 11.5, color: p.muted),
                        ),
                        const Spacer(),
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
                    ),
                  ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _Profile extends ConsumerStatefulWidget {
  final AppUser user;

  const _Profile({required this.user});

  @override
  ConsumerState<_Profile> createState() => _ProfileState();
}

class _ProfileState extends ConsumerState<_Profile> {
  final _name = TextEditingController();
  final _contact = TextEditingController();
  final _address = TextEditingController();

  bool _loading = true;
  bool _saving = false;
  bool _uploading = false;
  Object? _error;
  Map<String, dynamic>? _profile;
  String? _picturePath;

  @override
  void initState() {
    super.initState();
    _loadProfile();
  }

  @override
  void dispose() {
    _name.dispose();
    _contact.dispose();
    _address.dispose();
    super.dispose();
  }

  String _display(String? value) {
    final text = (value ?? '').trim();
    return text.isEmpty ? 'Not provided' : text;
  }

  String? _imageUrl(String? path) {
    if (path == null || path.trim().isEmpty) return null;
    if (path.startsWith('http://') || path.startsWith('https://')) {
      return path;
    }
    return Uri.parse(CacaoApi.client.options.baseUrl).resolve(path).toString();
  }

  Future<void> _loadProfile() async {
    if (!mounted) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final data = await CacaoApi.fetchProfile();
      if (!mounted) return;
      setState(() {
        _profile = data;
        _picturePath = data['profile_picture']?.toString();
        _name.text = '${data['full_name'] ?? ''}';
        _contact.text = '${data['contact'] ?? ''}';
        _address.text = '${data['address'] ?? ''}';
        _loading = false;
      });
      ref.read(authProvider.notifier).signIn(CacaoApi.userFromApi(data));
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error;
        _loading = false;
      });
    }
  }

  Future<void> _saveProfile() async {
    final updates = await showDialog<Map<String, String>>(
      context: context,
      builder: (_) => _ProfileEditDialog(
        fullName: _name.text,
        contact: _contact.text,
        address: _address.text,
      ),
    );
    if (updates == null || !mounted) return;

    setState(() => _saving = true);
    try {
      final updated = await CacaoApi.updateProfile(updates);
      if (!mounted) return;
      setState(() {
        _profile = updated;
        _name.text = '${updated['full_name'] ?? ''}';
        _contact.text = '${updated['contact'] ?? ''}';
        _address.text = '${updated['address'] ?? ''}';
      });
      ref.read(authProvider.notifier).signIn(CacaoApi.userFromApi(updated));
      await refreshUsers(ref);
      _showMessage('Account updated successfully.');
    } catch (_) {
      if (mounted) {
        _showMessage('Could not update account information.', isError: true);
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _changePicture() async {
    if (_uploading) return;
    try {
      final image = await pickCacaoImage(ImageSource.gallery);
      if (image == null || !mounted) return;
      if (image.size > 5 * 1024 * 1024) {
        throw const ApiException('Profile picture must not exceed 5 MB.');
      }
      setState(() => _uploading = true);
      final result = await CacaoApi.uploadProfilePicture(
        bytes: image.bytes,
        fileName: image.fileName,
      );
      if (!mounted) return;
      final path = result['profile_picture']?.toString();
      setState(() => _picturePath = path);
      final current = ref.read(authProvider);
      if (current != null && path != null) {
        ref
            .read(authProvider.notifier)
            .signIn(
              AppUser(
                id: current.id,
                name: current.name,
                email: current.email,
                role: current.role,
                status: current.status,
                profilePicture: path,
              ),
            );
      }
      await refreshUsers(ref);
      _showMessage('Profile photo updated.');
    } catch (_) {
      if (mounted) {
        _showMessage('Could not update profile photo.', isError: true);
      }
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  Future<void> _changePassword() async {
    final credentials = await showDialog<Map<String, String>>(
      context: context,
      builder: (_) => const _PasswordChangeDialog(),
    );
    if (credentials == null || !mounted) return;

    try {
      await CacaoApi.changePassword(
        currentPassword: credentials['current'] ?? '',
        newPassword: credentials['new'] ?? '',
        confirmPassword: credentials['confirm'] ?? '',
      );
      if (mounted) _showMessage('Password updated successfully.');
    } catch (_) {
      if (mounted) {
        _showMessage('Could not update password.', isError: true);
      }
    }
  }

  void _showMessage(String message, {bool isError = false}) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: isError ? _adminDangerAction : _adminSuccessAction,
      ),
    );
  }

  // Mirrors the Farmer My Profile screen so both portals share the same
  // cocoa/cream card language and spacing.
  static const Color _cocoa = Color(0xFF4A2418);
  static const Color _cocoaDark = Color(0xFF35180F);
  static const Color _cream = Color(0xFFFFF9F0);
  static const Color _page = Color(0xFFF4E7D6);
  static const Color _violet = Color(0xFF57245F);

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

  Widget _profileSummary({
    required String name,
    required String email,
    required String role,
    required String memberSince,
    required String? imageUrl,
  }) {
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
                            Icons.admin_panel_settings_outlined,
                            color: Color(0xFF806B68),
                            size: 44,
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
                        onTap: _uploading ? null : _changePicture,
                        child: Padding(
                          padding: const EdgeInsets.all(7),
                          child: _uploading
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
                      name,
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
                            const Icon(
                              Icons.admin_panel_settings_outlined,
                              size: 15,
                              color: Colors.white,
                            ),
                            const SizedBox(width: 6),
                            Text(
                              '${roleLabel(role)} Account',
                              style: const TextStyle(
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
                          Icons.email_outlined,
                          size: 17,
                          color: _cocoa,
                        ),
                        const SizedBox(width: 7),
                        Flexible(
                          child: Text(
                            email,
                            style: const TextStyle(color: _cocoa, fontSize: 13),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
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
                            memberSince,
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
            onPressed: _saving ? null : _saveProfile,
            icon: _saving
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                : const Icon(Icons.edit_outlined, size: 18),
            label: Text(_saving ? 'Saving...' : 'Edit Account'),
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

  @override
  Widget build(BuildContext context) {
    final account = _profile ?? widget.user.toJson();
    final name = _display('${account['full_name'] ?? widget.user.name}');
    final email = _display('${account['email'] ?? widget.user.email}');
    final role = _display('${account['role'] ?? widget.user.role}');
    final status = _display('${account['status'] ?? widget.user.status}');
    final createdAt = account['created_at'];
    final memberSinceDate = createdAt == null
        ? 'Not available'
        : fmtDateTime(createdAt).replaceAll(' · ', ', ');
    final imageUrl = _imageUrl(_picturePath ?? widget.user.profilePicture);

    return Container(
      color: _page,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final wide = constraints.maxWidth >= 980;
          final accountCard = _infoCard(
            title: 'Account Information',
            icon: Icons.admin_panel_settings_outlined,
            children: [
              _infoRow(Icons.shield_outlined, 'Account Role', roleLabel(role)),
              _infoRow(Icons.verified_user_outlined, 'Account Status', status),
              _infoRow(
                Icons.calendar_month_outlined,
                'Member Since',
                memberSinceDate,
              ),
              _infoRow(
                Icons.fingerprint,
                'Account ID',
                widget.user.id,
                last: true,
              ),
            ],
          );
          final contactCard = _infoCard(
            title: 'Contact & Address',
            icon: Icons.contact_mail_outlined,
            children: [
              _infoRow(Icons.email_outlined, 'Email Address', email),
              _infoRow(
                Icons.phone_outlined,
                'Contact Number',
                _display(_contact.text),
              ),
              _infoRow(
                Icons.location_on_outlined,
                'Address',
                _display(_address.text),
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
                                'Manage your administrator account and access',
                                style: TextStyle(
                                  fontSize: 14,
                                  color: Color(0xFF796B60),
                                ),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          tooltip: 'Refresh Account',
                          onPressed: _loading ? null : _loadProfile,
                          icon: _loading
                              ? const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Icon(Icons.refresh, color: _cocoa),
                        ),
                      ],
                    ),
                    const SizedBox(height: 24),
                    if (_loading)
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 80),
                        child: Center(
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                      )
                    else ...[
                      if (_error != null)
                        Container(
                          margin: const EdgeInsets.only(bottom: 16),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 10,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFFFFF3D9),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: const Color(0xFFE7C97A)),
                          ),
                          child: const Text(
                            'Showing cached account information.',
                            style: TextStyle(color: _cocoa, fontSize: 12),
                          ),
                        ),
                      _profileSummary(
                        name: name,
                        email: email,
                        role: role,
                        memberSince: 'Member since $memberSinceDate',
                        imageUrl: imageUrl,
                      ),
                      const SizedBox(height: 22),
                      if (wide)
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(child: accountCard),
                            const SizedBox(width: 20),
                            Expanded(child: contactCard),
                          ],
                        )
                      else ...[
                        accountCard,
                        const SizedBox(height: 18),
                        contactCard,
                      ],
                      const SizedBox(height: 22),
                      _infoCard(
                        title: 'Security Settings',
                        icon: Icons.lock_outline,
                        children: [
                          _settingsTile(
                            icon: Icons.lock_outline,
                            title: 'Update Password',
                            subtitle: 'Change the password used to access the admin portal',
                            onTap: _changePassword,
                            last: true,
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// Owns its controllers so they are disposed with the dialog route, after the
/// dismiss animation finishes. Disposing them in the caller pops the route
/// while its fields are still live and triggers "controller used after
/// disposal" during rebuild.
class _ProfileEditDialog extends StatefulWidget {
  final String fullName;
  final String contact;
  final String address;

  const _ProfileEditDialog({
    required this.fullName,
    required this.contact,
    required this.address,
  });

  @override
  State<_ProfileEditDialog> createState() => _ProfileEditDialogState();
}

class _ProfileEditDialogState extends State<_ProfileEditDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _name;
  late final TextEditingController _contact;
  late final TextEditingController _address;

  @override
  void initState() {
    super.initState();
    _name = TextEditingController(text: widget.fullName);
    _contact = TextEditingController(text: widget.contact);
    _address = TextEditingController(text: widget.address);
  }

  @override
  void dispose() {
    _name.dispose();
    _contact.dispose();
    _address.dispose();
    super.dispose();
  }

  void _save() {
    if (!_formKey.currentState!.validate()) return;
    Navigator.of(context).pop(<String, String>{
      'full_name': _name.text.trim(),
      'contact': _contact.text.trim(),
      'address': _address.text.trim(),
    });
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      titlePadding: const EdgeInsets.fromLTRB(24, 20, 24, 0),
      contentPadding: const EdgeInsets.fromLTRB(24, 12, 24, 8),
      actionsPadding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
      title: const Text(
        'Edit Account',
        style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
      ),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: SingleChildScrollView(
          child: Form(
            key: _formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextFormField(
                  controller: _name,
                  decoration: const InputDecoration(labelText: 'Full Name'),
                  validator: (v) => v == null || v.trim().isEmpty
                      ? 'Account name is required'
                      : null,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _contact,
                  decoration: const InputDecoration(
                    labelText: 'Contact Number',
                  ),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _address,
                  maxLines: 2,
                  decoration: const InputDecoration(labelText: 'Address'),
                ),
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: AppColors.violet,
            foregroundColor: Colors.white,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
            ),
          ),
          onPressed: _save,
          child: const Text('Save Changes'),
        ),
      ],
    );
  }
}

class _PasswordChangeDialog extends StatefulWidget {
  const _PasswordChangeDialog();

  @override
  State<_PasswordChangeDialog> createState() => _PasswordChangeDialogState();
}

class _PasswordChangeDialogState extends State<_PasswordChangeDialog> {
  final _formKey = GlobalKey<FormState>();
  final _current = TextEditingController();
  final _next = TextEditingController();
  final _confirm = TextEditingController();

  @override
  void dispose() {
    _current.dispose();
    _next.dispose();
    _confirm.dispose();
    super.dispose();
  }

  void _save() {
    if (!_formKey.currentState!.validate()) return;
    Navigator.of(context).pop(<String, String>{
      'current': _current.text,
      'new': _next.text,
      'confirm': _confirm.text,
    });
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      titlePadding: const EdgeInsets.fromLTRB(24, 20, 24, 0),
      contentPadding: const EdgeInsets.fromLTRB(24, 12, 24, 8),
      actionsPadding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
      title: const Text(
        'Update Password',
        style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
      ),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 400),
        child: SingleChildScrollView(
          child: Form(
            key: _formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextFormField(
                  controller: _current,
                  obscureText: true,
                  decoration: const InputDecoration(
                    labelText: 'Current Password',
                  ),
                  validator: (v) => v == null || v.isEmpty
                      ? 'Enter your current password'
                      : null,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _next,
                  obscureText: true,
                  decoration: const InputDecoration(labelText: 'New Password'),
                  validator: (v) => v == null || v.length < 8
                      ? 'Use at least 8 characters'
                      : null,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _confirm,
                  obscureText: true,
                  decoration: const InputDecoration(
                    labelText: 'Confirm New Password',
                  ),
                  validator: (v) =>
                      v != _next.text ? 'Passwords do not match' : null,
                ),
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: AppColors.violet,
            foregroundColor: Colors.white,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
            ),
          ),
          onPressed: _save,
          child: const Text('Save Password'),
        ),
      ],
    );
  }
}
