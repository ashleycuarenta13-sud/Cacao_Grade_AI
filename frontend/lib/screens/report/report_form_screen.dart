import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:cacao/models/models.dart';
import 'package:cacao/providers/state.dart';
import 'package:cacao/services/api_service.dart';
import 'package:cacao/theme.dart';
import 'package:cacao/widgets/widgets.dart';

/// Farmer-facing Report an Issue page.
///
/// Submissions still go through [CacaoApi.submitIssueReport]; the read side is
/// the same [myIssueReportsProvider] used by the Farmer dashboard, so a new
/// report appears in both places after a successful submit.
class ReportFormScreen extends ConsumerStatefulWidget {
  const ReportFormScreen({super.key});

  @override
  ConsumerState<ReportFormScreen> createState() => _ReportFormScreenState();
}

class _ReportFormScreenState extends ConsumerState<ReportFormScreen>
    with SingleTickerProviderStateMixin {
  final _formKey = GlobalKey<FormState>();
  final _titleCtrl = TextEditingController();
  final _descCtrl = TextEditingController();
  final _locationCtrl = TextEditingController();

  static const _categories = [
    'Wrong Grade Result',
    'Image Upload Problem',
    'Batch Record Issue',
    'Other',
  ];

  late final TabController _tabs;

  String? _category;
  String? _errorMessage;
  String? _successMessage;
  bool _submitting = false;
  int _tabIndex = 0;

  /// Reused on retry: if the server committed but the reply was lost, the
  /// backend returns that same row instead of inserting a duplicate.
  String _requestId = _newRequestId();

  static String _newRequestId() {
    final stamp = DateTime.now().microsecondsSinceEpoch;
    final suffix = Random().nextInt(1 << 30);
    return 'rpt-$stamp-$suffix';
  }

  @override
  void initState() {
    super.initState();
    _tabs = TabController(length: 2, vsync: this);
    _tabs.addListener(_syncTab);
  }

  @override
  void dispose() {
    _tabs.removeListener(_syncTab);
    _tabs.dispose();
    _titleCtrl.dispose();
    _descCtrl.dispose();
    _locationCtrl.dispose();
    super.dispose();
  }

  void _syncTab() {
    if (!mounted || _tabs.index == _tabIndex) return;
    setState(() => _tabIndex = _tabs.index);
  }

  void _showTab(int index) {
    if (index == _tabs.index) return;
    _tabs.index = index;
    _syncTab();
  }

  Future<void> _submit() async {
    if (_submitting) return; // hard guard against double taps
    if (!_formKey.currentState!.validate()) return;

    final title = _titleCtrl.text.trim();
    final category = _category!;
    final location = _locationCtrl.text.trim();
    final description = _descCtrl.text.trim();

    setState(() {
      _submitting = true;
      _errorMessage = null;
      _successMessage = null;
    });

    try {
      final response = await CacaoApi.submitIssueReport(
        title: title,
        category: category,
        location: location,
        description: description,
        clientRequestId: _requestId,
      );

      final payload = response['data'];
      final report = IssueReport.fromJson(
        payload is Map
            ? Map<String, dynamic>.from(payload)
            : Map<String, dynamic>.from(response),
      );

      if (!mounted) return;

      // The recent card and dashboard both read this provider.
      ref.invalidate(myIssueReportsProvider);

      _titleCtrl.clear();
      _descCtrl.clear();
      _locationCtrl.clear();
      setState(() {
        _category = null;
        _requestId = _newRequestId();
        _submitting = false;
        _successMessage = 'Report submitted!';
      });

      // Keep the parsed id available for details/debugging without storing a
      // second report list next to the provider.
      assert(report.id > 0);
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _errorMessage = error.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _errorMessage = 'The report could not be saved. Please try again.';
      });
    }
  }

  /// Retry keeps the answers and the request id, making it safe after an
  /// ambiguous network failure.
  void _retry() {
    _errorMessage = null;
    _submit();
  }

  void _clearForm() {
    _titleCtrl.clear();
    _descCtrl.clear();
    _locationCtrl.clear();
    setState(() {
      _category = null;
      _requestId = _newRequestId();
      _errorMessage = null;
      _successMessage = null;
    });
  }

  void _showDetails(IssueReport report) {
    showDetailsDialog(context, report.title, [
      DetailRow('Category', report.category),
      DetailRow('Location / Batch', report.location),
      DetailRow('Status', report.status),
      DetailRow('Submitted', fmtDate(report.createdAt)),
      DetailRow('Description', report.description),
    ], sectionTitle: 'Report Details');
  }

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    final reportsAsync = ref.watch(myIssueReportsProvider);

    return LayoutBuilder(
      builder: (context, box) {
        // The portal shell already scrolls; this keeps the same page usable
        // when it is shown on its own (or on a short phone viewport).
        return SingleChildScrollView(
          child: Material(
            color: Colors.transparent,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SurfaceCard(
                  key: const ValueKey('issue-report-main-card'),
                  padding: EdgeInsets.all(box.maxWidth < 600 ? 16 : 22),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        decoration: BoxDecoration(
                          border: Border(
                            bottom: BorderSide(
                              color: p.border.withValues(alpha: .8),
                            ),
                          ),
                        ),
                        child: TabBar(
                          key: const ValueKey('issue-report-tabs'),
                          controller: _tabs,
                          labelColor: p.accent,
                          unselectedLabelColor: p.muted,
                          indicatorColor: p.accent,
                          indicatorWeight: 2.5,
                          labelStyle: const TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w800,
                          ),
                          unselectedLabelStyle: const TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                          ),
                          tabs: const [
                            Tab(text: 'Submit a Report'),
                            Tab(text: 'My Reports'),
                          ],
                        ),
                      ),
                      const SizedBox(height: 20),
                      if (_tabIndex == 0)
                        _submitTab(p, box.maxWidth, reportsAsync)
                      else
                        _historyCard(p, reportsAsync),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _submitTab(
    Pal p,
    double width,
    AsyncValue<List<IssueReport>> reportsAsync,
  ) {
    final form = _formCard(p);
    final recent = _recentCard(p, reportsAsync);

    if (width >= 1000) {
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(width: 540, child: form),
          const SizedBox(width: 24),
          Expanded(child: recent),
        ],
      );
    }

    if (width >= 720) {
      final formWidth = (width * 0.52).clamp(320.0, 540.0).toDouble();
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(width: formWidth, child: form),
          const SizedBox(width: 16),
          Expanded(child: recent),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [form, const SizedBox(height: 18), recent],
    );
  }

  Widget _formCard(Pal p) {
    final loading = _submitting;

    return SurfaceCard(
      key: const ValueKey('issue-report-form-card'),
      padding: const EdgeInsets.all(20),
      child: Form(
        key: _formKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SectionHeading(
              compact: true,
              title: 'Submit a New Report',
              subtitle: 'Provide the details of the issue you encountered.',
            ),
            if (_successMessage != null) _successBanner(p),
            if (_errorMessage != null) _errorBanner(p),
            TextFormField(
              controller: _titleCtrl,
              enabled: !loading,
              maxLength: 120,
              decoration: const InputDecoration(
                labelText: 'Issue Title',
                hintText: 'e.g., Cannot upload classification image',
                border: OutlineInputBorder(),
              ),
              validator: (v) {
                final t = v?.trim() ?? '';
                if (t.isEmpty) return 'Please enter a title.';
                if (t.length < 5) return 'Title must be at least 5 characters.';
                return null;
              },
            ),
            const SizedBox(height: 14),
            DropdownButtonFormField<String>(
              initialValue: _category,
              isExpanded: true,
              hint: const Text(
                'Select a category',
                overflow: TextOverflow.ellipsis,
              ),
              decoration: const InputDecoration(
                labelText: 'Category',
                border: OutlineInputBorder(),
              ),
              items: _categories
                  .map(
                    (c) => DropdownMenuItem(
                      value: c,
                      child: Text(c, overflow: TextOverflow.ellipsis),
                    ),
                  )
                  .toList(),
              onChanged: loading ? null : (v) => setState(() => _category = v),
              validator: (v) => v == null ? 'Please choose a category.' : null,
            ),
            const SizedBox(height: 14),
            TextFormField(
              controller: _locationCtrl,
              enabled: !loading,
              maxLength: 200,
              decoration: const InputDecoration(
                labelText: 'Location',
                hintText: 'e.g., Farm, Web, Mobile App',
                border: OutlineInputBorder(),
              ),
              validator: (v) => (v == null || v.trim().isEmpty)
                  ? 'Please enter the location or batch name.'
                  : null,
            ),
            const SizedBox(height: 14),
            TextFormField(
              controller: _descCtrl,
              enabled: !loading,
              maxLines: 5,
              maxLength: 3000,
              decoration: const InputDecoration(
                labelText: 'Description',
                hintText: 'Describe what happened and how we can reproduce it.',
                alignLabelWithHint: true,
                border: OutlineInputBorder(),
              ),
              validator: (v) {
                final t = v?.trim() ?? '';
                if (t.isEmpty) return 'Please describe the problem.';
                if (t.length < 15) {
                  return 'Add a bit more detail (15+ characters).';
                }
                return null;
              },
            ),
            const SizedBox(height: 12),
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              runSpacing: 8,
              children: [
                OutlinedButton.icon(
                  onPressed: loading ? null : _clearForm,
                  icon: const Icon(Icons.clear, size: 16),
                  label: const Text('Clear'),
                ),
                // Disabled while loading -> no duplicate submit.
                PrimaryButton(
                  label: loading ? 'Submitting...' : 'Submit Report',
                  icon: loading ? null : Icons.send,
                  onPressed: loading ? null : _submit,
                ),
              ],
            ),
            if (loading) ...[
              const SizedBox(height: 16),
              Row(
                children: [
                  const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2.5),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Submitting your report, please wait...',
                      style: TextStyle(fontSize: 12, color: p.muted),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _recentCard(Pal p, AsyncValue<List<IssueReport>> reportsAsync) {
    final newest = _newestFirst(reportsAsync.value);

    return SurfaceCard(
      key: const ValueKey('issue-report-recent-card'),
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionHeading(
            compact: true,
            title: 'My Reports (Recent)',
            subtitle: 'Your recently submitted issue reports.',
            trailing: TextButton(
              onPressed: () => _showTab(1),
              child: const Text('View All Reports'),
            ),
          ),
          if (reportsAsync.isLoading)
            _loadingReports(p)
          else if (reportsAsync.hasError)
            _reportsError(p, () => ref.invalidate(myIssueReportsProvider))
          else if (newest.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 6),
              child: EmptyNote('No reports submitted yet.'),
            )
          else
            for (final report in newest.take(3))
              _IssueReportTile(
                report: report,
                onView: () => _showDetails(report),
              ),
        ],
      ),
    );
  }

  Widget _historyCard(Pal p, AsyncValue<List<IssueReport>> reportsAsync) {
    final newest = _newestFirst(reportsAsync.value);

    return SurfaceCard(
      key: const ValueKey('issue-report-history-card'),
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SectionHeading(
            compact: true,
            title: 'Report History',
            subtitle: 'Every report saved for your account, newest first.',
          ),
          if (reportsAsync.isLoading)
            _loadingReports(p)
          else if (reportsAsync.hasError)
            _reportsError(p, () => ref.invalidate(myIssueReportsProvider))
          else if (newest.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 8),
              child: EmptyNote('No reports submitted yet.'),
            )
          else
            for (final report in newest)
              _IssueReportTile(
                report: report,
                onView: () => _showDetails(report),
              ),
        ],
      ),
    );
  }

  List<IssueReport> _newestFirst(List<IssueReport>? reports) {
    final sorted = List<IssueReport>.from(reports ?? const <IssueReport>[]);
    sorted.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return sorted;
  }

  Widget _loadingReports(Pal p) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 20),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(
              width: 22,
              height: 22,
              child: CircularProgressIndicator(strokeWidth: 2.5),
            ),
            const SizedBox(height: 10),
            Text(
              'Loading your reports…',
              style: TextStyle(fontSize: 12, color: p.muted),
            ),
          ],
        ),
      ),
    );
  }

  Widget _reportsError(Pal p, VoidCallback retry) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          EmptyNote('Your reports could not be loaded.'),
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton.icon(
              onPressed: retry,
              icon: const Icon(Icons.refresh, size: 15),
              label: const Text('Try Again'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _successBanner(Pal p) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.green.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.green.withValues(alpha: 0.4)),
      ),
      child: Row(
        children: [
          const Icon(Icons.check_circle, size: 18, color: AppColors.green),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _successMessage!,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                    color: p.text,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  'Your report was saved and added to My Reports.',
                  style: TextStyle(fontSize: 11.5, color: p.muted),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _errorBanner(Pal p) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: AppColors.red.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.red.withValues(alpha: 0.5)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.error_outline, size: 18, color: AppColors.red),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'We could not submit your report.',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                    color: p.text,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            _errorMessage ??
                'The request failed. Your answers are still here, so you can '
                    'retry or correct them.',
            style: TextStyle(fontSize: 11.5, color: p.muted, height: 1.5),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            children: [
              FilledButton.icon(
                onPressed: _retry,
                icon: const Icon(Icons.refresh, size: 15),
                label: const Text('Retry'),
              ),
              TextButton(
                onPressed: () => setState(() => _errorMessage = null),
                child: const Text('Edit details'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _IssueReportTile extends StatelessWidget {
  final IssueReport report;
  final VoidCallback onView;

  const _IssueReportTile({required this.report, required this.onView});

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.fromLTRB(12, 11, 8, 6),
      width: double.infinity,
      decoration: BoxDecoration(
        color: p.soft,
        borderRadius: BorderRadius.circular(13),
        border: Border.all(color: p.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  report.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                    color: p.text,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              IssueReportStatusBadge(report.status),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            '${report.category} · ${fmtDate(report.createdAt)}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 11, color: p.muted),
          ),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              onPressed: onView,
              style: TextButton.styleFrom(
                foregroundColor: p.accent,
                padding: const EdgeInsets.symmetric(horizontal: 6),
                minimumSize: const Size(0, 32),
              ),
              child: const Text('View Details'),
            ),
          ),
        ],
      ),
    );
  }
}
