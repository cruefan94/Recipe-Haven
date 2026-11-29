import 'package:android_app_foundation/android_app_foundation.dart';
import 'package:flutter/material.dart';
import 'billing_page.dart';
import 'business_tax_settings.dart';
import 'customer_directory.dart';
import 'estimate_report.dart';
import 'itemized_estimate.dart';
import 'itemized_estimate_page.dart';
import 'job_workflow.dart';

const navy = Color(0xFF172634);
const gold = Color(0xFFF5B62C);
const actionBlue = Color(0xFF1667BA);
const paper = Color(0xFFF3F6F9);

String money(int cents) => (cents < 0 ? '-CAD ' : 'CAD ') +
    ItemizedEstimate.money(cents.abs());

class TradesmanApp extends StatelessWidget {
  const TradesmanApp({super.key, required this.store});
  final OfflineRecordStore store;

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Tradesman Pro',
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      useMaterial3: true,
      colorScheme: ColorScheme.fromSeed(
        seedColor: actionBlue, primary: actionBlue,
        secondary: gold, surface: Colors.white),
      scaffoldBackgroundColor: paper,
      appBarTheme: const AppBarTheme(
        backgroundColor: navy, foregroundColor: Colors.white,
        centerTitle: false),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: actionBlue,
          foregroundColor: Colors.white,
          minimumSize: const Size.fromHeight(54),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12)))),
      inputDecorationTheme: InputDecorationTheme(
        filled: true, fillColor: Colors.white,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12))),
      cardTheme: CardThemeData(
        elevation: 0,
        color: Colors.white,
        shape: RoundedRectangleBorder(
          side: const BorderSide(color: Color(0xFFE1E8EF)),
          borderRadius: BorderRadius.circular(16))),
    ),
    home: BusinessSetupGate(store: store),
  );
}

class BusinessSetupGate extends StatefulWidget {
  const BusinessSetupGate({super.key, required this.store});
  final OfflineRecordStore store;
  @override State<BusinessSetupGate> createState() => _BusinessSetupGateState();
}
class _BusinessSetupGateState extends State<BusinessSetupGate> {
  late Future<BusinessTaxProfile?> profile;
  @override void initState() { super.initState(); refresh(); }
  void refresh() {
    profile = widget.store.list('business_settings')
      .then(BusinessTaxProfile.fromRecords);
  }
  void changed() { if (mounted) setState(refresh); }
  @override Widget build(BuildContext context) =>
    FutureBuilder<BusinessTaxProfile?>(future: profile,
      builder: (context, snapshot) {
        if (snapshot.hasError) return Scaffold(
          body: Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Text('Unable to load business settings.'),
            TextButton(onPressed: changed, child: const Text('Retry')),
          ])));
        if (!snapshot.hasData && snapshot.connectionState != ConnectionState.done) {
          return const Scaffold(body: Center(child: CircularProgressIndicator()));
        }
        final settings = snapshot.data;
        if (settings == null) {
          return BusinessTaxSetupPage(
            store: widget.store, firstRun: true, onSaved: changed);
        }
        return TradesmanDashboard(
          store: widget.store, profile: settings, onSettingsChanged: changed);
      });
}

class _HomeData {
  const _HomeData(this.jobs, this.estimates, this.invoices, this.payments);
  final List<WorkRecord> jobs, estimates, invoices, payments;
}

Future<_HomeData> loadHome(OfflineRecordStore store) async {
  final rows = await Future.wait([
    store.list('job'), store.list('estimate'),
    store.list('invoice'), store.list('payment'),
  ]);
  return _HomeData(rows[0], rows[1], rows[2], rows[3]);
}

class TradesmanDashboard extends StatefulWidget {
  const TradesmanDashboard({
    super.key, required this.store,
    required this.profile, required this.onSettingsChanged,
  });
  final OfflineRecordStore store;
  final BusinessTaxProfile profile;
  final VoidCallback onSettingsChanged;
  @override State<TradesmanDashboard> createState() => _TradesmanDashboardState();
}
class _TradesmanDashboardState extends State<TradesmanDashboard> {
  late Future<_HomeData> data;
  @override void initState() { super.initState(); reload(); }
  void reload() { data = loadHome(widget.store); }
  void refresh() { if (mounted) setState(reload); }

  Future<void> newEstimate({WorkRecord? job}) async {
    final saved = await Navigator.of(context).push<WorkRecord>(
      MaterialPageRoute(builder: (_) => ItemizedEstimatePage(
        store: widget.store,
        jobId: job?.id,
        jobName: job?.data['name']?.toString(),
        customerName: job?.data['customer']?.toString(),
        jobProvince: job?.data['jobProvince']?.toString()
            ?? widget.profile.province,
      )));
    if (!mounted) return;
    if (saved != null) {
      await Navigator.of(context).push<void>(MaterialPageRoute(
        builder: (_) => EstimateNextStepPage(
          store: widget.store, estimate: saved)));
    }
    refresh();
  }

  Future<void> newJob() async {
    final job = await Navigator.of(context).push<WorkRecord>(
      MaterialPageRoute(builder: (_) => NewJobPage(
        store: widget.store, province: widget.profile.province)));
    if (!mounted) return;
    if (job != null) {
      await openJob(job);
    } else {
      refresh();
    }
  }

  Future<void> openJob(WorkRecord job) async {
    await Navigator.of(context).push<void>(MaterialPageRoute(
      builder: (_) => JobWorkspacePage(store: widget.store, jobId: job.id)));
    refresh();
  }

  Future<void> openEstimate(WorkRecord estimate) async {
    await Navigator.of(context).push<void>(MaterialPageRoute(
      builder: (_) => EstimateNextStepPage(
          store: widget.store, estimate: estimate)));
    refresh();
  }

  Future<void> openBilling() async {
    await Navigator.of(context).push<void>(MaterialPageRoute(
      builder: (_) => BillingPage(store: widget.store)));
    refresh();
  }

  Future<void> editSettings() async {
    await Navigator.of(context).push<void>(MaterialPageRoute(
      builder: (screenContext) => BusinessTaxSetupPage(
        store: widget.store, initial: widget.profile,
        onSaved: () => Navigator.of(screenContext).pop(),
      )));
    if (mounted) widget.onSettingsChanged();
  }

  @override Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('TRADESMAN PRO'), actions: [
      IconButton(onPressed: editSettings, tooltip: 'Business & Taxes settings',
        icon: const Icon(Icons.settings_outlined)),
    ]),
    body: SafeArea(child: FutureBuilder<_HomeData>(future: data,
      builder: (context, snapshot) {
        if (snapshot.hasError) return Center(child: TextButton(
          onPressed: refresh, child: const Text('Could not load jobs. Retry')));
        if (!snapshot.hasData) return const Center(
            child: CircularProgressIndicator());
        final rows = snapshot.data!;
        return RefreshIndicator(onRefresh: () async {
          refresh();
          await data;
        }, child: ListView(padding: const EdgeInsets.all(16), children: [
          Container(
            decoration: BoxDecoration(color: navy,
              borderRadius: BorderRadius.circular(16)),
            padding: const EdgeInsets.all(20),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('YOUR WORK AT A GLANCE',
                  style: TextStyle(color: gold, fontWeight: FontWeight.w700,
                    letterSpacing: 1.4)),
                const SizedBox(height: 10),
                Text(rows.jobs.length.toString() + ' jobs',
                  style: const TextStyle(color: Colors.white,
                    fontSize: 27, fontWeight: FontWeight.bold)),
                Text(rows.estimates.length.toString() + ' saved estimates · ' +
                    rows.invoices.length.toString() + ' invoices',
                  style: const TextStyle(color: Color(0xFFCFDAE4))),
              ])),
          const SizedBox(height: 18),
          FilledButton.icon(onPressed: newJob, icon: const Icon(Icons.add),
            label: const Text('New Job')),
          const SizedBox(height: 9),
          OutlinedButton.icon(onPressed: () => newEstimate(),
            icon: const Icon(Icons.receipt_long_outlined),
            label: const Text('Create Estimate for New Job')),
          const SizedBox(height: 18),
          Text('CONTINUE WORKING',
            style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 8),
          if (rows.estimates.isEmpty && rows.jobs.isEmpty)
            const Card(child: Padding(padding: EdgeInsets.all(18),
              child: Text('No jobs yet. Start with New Job, or create an '
                  'estimate and we will create a linked job for you.'))),
          for (final estimate in rows.estimates.take(5))
            Card(child: ListTile(
              leading: const CircleAvatar(
                backgroundColor: Color(0xFFFFF1C6),
                child: Icon(Icons.description_outlined, color: navy)),
              title: Text(estimate.data['job']?.toString() ?? 'Estimate'),
              subtitle: Text(
                (estimate.data['customer']?.toString() ?? '') +
                ' · ' + quoteStatus(estimate)),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => openEstimate(estimate),
            )),
          const SizedBox(height: 16),
          Row(children: [
            Expanded(child: Text('MY JOBS',
              style: Theme.of(context).textTheme.titleLarge)),
            TextButton.icon(onPressed: refresh,
              icon: const Icon(Icons.refresh), label: const Text('Refresh')),
          ]),
          for (final job in rows.jobs.take(20))
            Card(child: ListTile(
              leading: const Icon(Icons.handyman_outlined, color: actionBlue),
              title: Text(job.data['name']?.toString() ?? 'Job'),
              subtitle: Text((job.data['customer']?.toString() ?? '') +
                  ' · ' + (job.data['status']?.toString() ?? 'Quoted')),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => openJob(job),
            )),
          const SizedBox(height: 18),
          Text('TOOLS', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 6),
          Card(child: Column(children: [
            ListTile(leading: const Icon(Icons.people_outline),
              title: const Text('Customers'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () async {
                await Navigator.of(context).push<void>(MaterialPageRoute(
                  builder: (_) => CustomerDirectoryPage(store: widget.store)));
                refresh();
              }),
            const Divider(height: 1),
            ListTile(leading: const Icon(Icons.payments_outlined),
              title: const Text('Invoices & Payments Received'),
              trailing: const Icon(Icons.chevron_right), onTap: openBilling),
            const Divider(height: 1),
            ListTile(leading: const Icon(Icons.settings_outlined),
              title: const Text('Business & Taxes'),
              subtitle: Text(CanadianTaxGuide.name(widget.profile.province)),
              trailing: const Icon(Icons.chevron_right), onTap: editSettings),
          ])),
          const SizedBox(height: 10),
          const Text('Evaluation build: use fictional customer data until '
              'record storage and export security are reviewed.',
              style: TextStyle(fontSize: 12)),
        ]));
      })),
  );
}

String quoteStatus(WorkRecord record) =>
    record.data['quoteStatus']?.toString() ?? 'Draft';

class NewJobPage extends StatefulWidget {
  const NewJobPage({super.key, required this.store, required this.province});
  final OfflineRecordStore store;
  final String province;
  @override State<NewJobPage> createState() => _NewJobPageState();
}
class _NewJobPageState extends State<NewJobPage> {
  final name = TextEditingController();
  final customer = TextEditingController();
  final budget = TextEditingController();
  late String province;
  String budgetBasis = 'unknown';
  late Future<List<WorkRecord>> customers;
  bool saving = false;

  @override void initState() {
    super.initState();
    province = widget.province;
    customers = widget.store.list('customer');
  }
  @override void dispose() {
    name.dispose(); customer.dispose(); budget.dispose(); super.dispose();
  }
  Future<void> save() async {
    if (saving) return;
    try {
      final title = JobWorkflow.validateTitle(name.text);
      if (customer.text.trim().isEmpty) {
        throw const FormatException('Enter or choose a customer.');
      }
      int? budgetCents;
      if (budget.text.trim().isNotEmpty) {
        budgetCents = ItemizedEstimate.parseHundredths(budget.text);
      }
      setState(() => saving = true);
      final now = DateTime.now().toUtc();
      final job = WorkRecord(
        id: 'job_' + now.microsecondsSinceEpoch.toString(),
        kind: 'job', updatedAt: now,
        data: {
          'name': title, 'customer': customer.text.trim(),
          'status': 'Quoted', 'jobProvince': province,
          'budgetBasis': budgetBasis,
          if (budgetCents != null) 'budgetCents': budgetCents,
        },
      );
      await widget.store.save(job);
      if (mounted) Navigator.pop(context, job);
    } on FormatException catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(error.message)));
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Unable to save job.')));
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  @override Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('New Job')),
    body: SafeArea(child: ListView(padding: const EdgeInsets.all(16), children: [
      const Text('Start with a job. Estimates and payments will stay together.'),
      const SizedBox(height: 16),
      TextField(controller: name,
        decoration: const InputDecoration(labelText: 'Job name',
          hintText: 'Bathroom renovation')),
      const SizedBox(height: 12),
      FutureBuilder<List<WorkRecord>>(future: customers, builder: (context, snapshot) {
        if (!snapshot.hasData || snapshot.data!.isEmpty) return const SizedBox.shrink();
        return Padding(padding: const EdgeInsets.only(bottom: 12),
          child: DropdownButtonFormField<String>(
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Choose saved customer'),
            items: snapshot.data!.map((row) => DropdownMenuItem<String>(
              value: row.id,
              child: Text(row.data['name']?.toString() ?? '', overflow: TextOverflow.ellipsis)))
                .toList(),
            onChanged: (id) {
              final selected = snapshot.data!.where((r) => r.id == id).toList();
              if (selected.isNotEmpty) {
                customer.text = selected.first.data['name']?.toString() ?? '';
              }
            },
          ));
      }),
      TextField(controller: customer,
        decoration: const InputDecoration(labelText: 'Customer name')),
      const SizedBox(height: 12),
      TextField(controller: budget,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: const InputDecoration(
          labelText: 'Customer budget in CAD (optional)',
          helperText: 'A budget is not automatically an approved price.')),
      const SizedBox(height: 10),
      DropdownButtonFormField<String>(
        initialValue: budgetBasis,
        isExpanded: true,
        decoration: const InputDecoration(labelText: 'Budget tax basis'),
        items: const [
          DropdownMenuItem(value: 'unknown', child: Text('Not sure / not specified')),
          DropdownMenuItem(value: 'before_tax', child: Text('Budget excludes tax')),
          DropdownMenuItem(value: 'including_tax', child: Text('Budget includes tax')),
        ],
        onChanged: (v) {
          if (v != null) setState(() => budgetBasis = v);
        },
      ),
      const SizedBox(height: 12),
      DropdownButtonFormField<String>(
        initialValue: province, isExpanded: true,
        decoration: const InputDecoration(labelText: 'Job location province'),
        items: CanadianTaxGuide.provinceNames.entries.map(
          (entry) => DropdownMenuItem(value: entry.key, child: Text(entry.value)))
            .toList(),
        onChanged: (value) {
          if (value != null) setState(() => province = value);
        },
      ),
      const SizedBox(height: 20),
      FilledButton.icon(onPressed: saving ? null : save,
        icon: const Icon(Icons.check),
        label: Text(saving ? 'Saving…' : 'Save Job & Continue')),
    ])),
  );
}

class JobWorkspacePage extends StatefulWidget {
  const JobWorkspacePage({super.key, required this.store, required this.jobId});
  final OfflineRecordStore store;
  final String jobId;
  @override State<JobWorkspacePage> createState() => _JobWorkspacePageState();
}

class _JobWorkspaceState {
  const _JobWorkspaceState(this.job, this.quotes, this.invoices,
    this.payments, this.voids);
  final WorkRecord? job;
  final List<WorkRecord> quotes, invoices, payments, voids;
}

class _BudgetEdit {
  const _BudgetEdit(this.cents, this.basis);
  final int? cents;
  final String basis;
}

class _JobWorkspacePageState extends State<JobWorkspacePage> {
  late Future<_JobWorkspaceState> contents;
  @override void initState() { super.initState(); refreshData(); }
  void refreshData() { contents = readData(); }
  void refresh() { if (mounted) setState(refreshData); }
  Future<_JobWorkspaceState> readData() async {
    final res = await Future.wait([
      widget.store.list('job'), widget.store.list('estimate'),
      widget.store.list('invoice'), widget.store.list('payment'),
      widget.store.list('payment_void'),
    ]);
    final jobs = res[0].where((r) => r.id == widget.jobId).toList();
    final quotes = res[1].where((r) => r.data['jobId'] == widget.jobId).toList();
    final ids = quotes.map((q) => q.id).toSet();
    final invoices = res[2].where((r) => ids.contains(r.data['quoteId'])).toList();
    final payments = res[3].where((r) => ids.contains(r.data['quoteId'])).toList();
    return _JobWorkspaceState(
      jobs.isEmpty ? null : jobs.first, quotes, invoices, payments, res[4]);
  }

  Future<void> createEstimate(WorkRecord job) async {
    final settings = BusinessTaxProfile.fromRecords(
        await widget.store.list('business_settings'));
    if (!mounted) return;
    final jobProvince = job.data['jobProvince']?.toString() ??
        settings?.province ?? 'ON';
    final saved = await Navigator.of(context).push<WorkRecord>(
      MaterialPageRoute(builder: (_) => ItemizedEstimatePage(
        store: widget.store, jobId: job.id,
        jobName: job.data['name']?.toString(),
        customerName: job.data['customer']?.toString(),
        jobProvince: jobProvince)));
    if (!mounted) return;
    if (saved != null) {
      await Navigator.of(context).push<void>(MaterialPageRoute(
        builder: (_) => EstimateNextStepPage(
          store: widget.store, estimate: saved)));
    }
    refresh();
  }

  Future<void> openEstimate(WorkRecord estimate) async {
    await Navigator.of(context).push<void>(MaterialPageRoute(
      builder: (_) => EstimateNextStepPage(
        store: widget.store, estimate: estimate)));
    refresh();
  }

  Future<void> openBilling(String quoteId) async {
    await Navigator.of(context).push<void>(MaterialPageRoute(
      builder: (_) => BillingPage(
        store: widget.store, initialQuoteId: quoteId)));
    refresh();
  }

  Future<void> editBudget(WorkRecord job) async {
    final current = job.data['budgetCents'];
    final controller = TextEditingController(
      text: current is int ? ItemizedEstimate.money(current) : '');
    var basis = job.data['budgetBasis']?.toString() ?? 'unknown';
    String? error;
    try {
      final change = await showDialog<_BudgetEdit>(context: context,
        builder: (dialogContext) => StatefulBuilder(
          builder: (context, updateDialog) => AlertDialog(
            title: const Text('Edit customer budget'),
            content: SingleChildScrollView(child: Column(
              mainAxisSize: MainAxisSize.min, children: [
                const Text('A customer budget is not an approved contract price.'),
                const SizedBox(height: 10),
                TextField(controller: controller,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(
                    labelText: 'Budget (CAD)',
                    helperText: 'Leave empty to remove the budget.')),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: basis, isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Budget tax basis'),
                  items: const [
                    DropdownMenuItem(value: 'unknown',
                      child: Text('Not sure / not specified')),
                    DropdownMenuItem(value: 'before_tax',
                      child: Text('Budget excludes tax')),
                    DropdownMenuItem(value: 'including_tax',
                      child: Text('Budget includes tax')),
                  ],
                  onChanged: (value) {
                    if (value != null) updateDialog(() => basis = value);
                  },
                ),
                if (error != null) Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Text(error!, style: TextStyle(
                    color: Theme.of(context).colorScheme.error))),
              ])),
            actions: [
              TextButton(onPressed: () => Navigator.pop(dialogContext),
                child: const Text('Cancel')),
              FilledButton(
                onPressed: () {
                  try {
                    final value = controller.text.trim().isEmpty ? null :
                      ItemizedEstimate.parseHundredths(controller.text);
                    Navigator.pop(dialogContext, _BudgetEdit(value, basis));
                  } on FormatException catch (e) {
                    updateDialog(() => error = e.message);
                  }
                },
                child: const Text('Save Budget')),
            ],
          ),
        ),
      );
      if (change == null || !mounted) return;
      final data = {...job.data};
      data.remove('budgetCents');
      if (change.cents != null) data['budgetCents'] = change.cents;
      data['budgetBasis'] = change.basis;
      await widget.store.save(WorkRecord(
        id: job.id, kind: job.kind, updatedAt: DateTime.now().toUtc(),
        data: data,
      ));
      refresh();
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not save the customer budget.')));
    } finally {
      controller.dispose();
    }
  }

  Future<void> changeStatus(WorkRecord job, String status) async {
    await widget.store.save(WorkRecord(
      id: job.id, kind: job.kind, updatedAt: DateTime.now().toUtc(),
      data: {...job.data, 'status': JobWorkflow.validated(status)}));
    refresh();
  }

  @override Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Job Details')),
    body: SafeArea(child: FutureBuilder<_JobWorkspaceState>(
      future: contents, builder: (context, snapshot) {
        if (snapshot.hasError) return Center(child: TextButton(
          onPressed: refresh, child: const Text('Could not load job. Retry')));
        if (!snapshot.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        final content = snapshot.data!;
        final job = content.job;
        if (job == null) {
          return const Center(child: Text('This job no longer exists.'));
        }
        final budgetCents = job.data['budgetCents'];
        final quote = content.quotes.isEmpty ? null : content.quotes.first;
        final invoice = content.invoices.isEmpty ? null : content.invoices.first;
        final received = content.quotes.fold<int>(0, (sum, q) =>
          sum + BillingMath.receivedCents(content.payments, content.voids, q.id));
        final quoted = quote?.data['totalCents'] is int ?
          quote!.data['totalCents'] as int : null;
        final approved = quote != null && quoteStatus(quote) == 'Approved';
        final nextText = quote == null ? 'Create an estimate' :
          quoteStatus(quote) == 'Draft' ? 'Review & share quote' :
          quoteStatus(quote) == 'Sent' ? 'Record customer response' :
          quoteStatus(quote) == 'Declined' ? 'Review declined quote' :
          invoice == null ? 'Create an invoice when ready' :
          'Review invoice & payments';
        return ListView(padding: const EdgeInsets.all(16), children: [
          Card(child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(job.data['name']?.toString() ?? 'Job',
                style: Theme.of(context).textTheme.headlineSmall),
              const SizedBox(height: 4),
              Text(job.data['customer']?.toString() ?? ''),
              const SizedBox(height: 8),
              Text('Job location: ' + (job.data['jobProvince'] is String
                ? CanadianTaxGuide.name(job.data['jobProvince'] as String)
                : 'Not recorded (older job)')),
              const SizedBox(height: 10),
              DropdownButtonFormField<String>(
                key: ValueKey(job.data['status']),
                initialValue: JobWorkflow.statuses.contains(job.data['status'])
                  ? job.data['status'] as String : 'Quoted',
                decoration: const InputDecoration(labelText: 'Job status'),
                items: JobWorkflow.statuses.map((s) =>
                  DropdownMenuItem(value: s, child: Text(s))).toList(),
                onChanged: (v) {
                  if (v != null) changeStatus(job, v);
                },
              ),
            ]),
          )),
          const SizedBox(height: 10),
          Text('YOUR NEXT STEP', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 7),
          Card(child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(nextText,
                style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 12),
              FilledButton.icon(
                onPressed: quote == null ? () => createEstimate(job) :
                  (approved && invoice == null) ?
                    () => openBilling(quote.id) :
                  (invoice != null) ?
                    () => openBilling(quote.id) :
                    () => openEstimate(quote),
                icon: const Icon(Icons.arrow_forward),
                label: Text(quote == null ? 'Create Estimate' :
                  (approved || invoice != null) ? 'Invoices & Payments' :
                  'Continue Quote'),
              ),
            ]),
          )),
          const SizedBox(height: 14),
          Text('JOB FINANCES', style: Theme.of(context).textTheme.titleMedium),
          Card(child: Padding(padding: const EdgeInsets.all(16), child: Column(
            crossAxisAlignment: CrossAxisAlignment.start, children: [
              _financeRow('Customer budget', budgetCents is int
                ? money(budgetCents) : 'Not set'),
              if (budgetCents is int)
                _financeRow('Budget basis',
                  job.data['budgetBasis'] == 'before_tax'
                    ? 'Before tax' :
                  job.data['budgetBasis'] == 'including_tax'
                    ? 'Includes tax' : 'Not specified'),
              _financeRow(approved ? 'Approved price (before tax)' :
                'Estimated price (before tax)',
                quoted == null ? 'No estimate' : money(quoted)),
              _financeRow('Payments Received', money(received)),
              if (invoice != null && invoice.data['totalCents'] is int)
                _financeRow('Latest invoice remaining',
                  money(BillingMath.remainingCents(
                    invoice.data['totalCents'] as int,
                    BillingMath.receivedCents(content.payments,
                      content.voids, invoice.data['quoteId']?.toString() ?? '')))),
              if (approved && budgetCents is int && quoted != null &&
                  job.data['budgetBasis'] == 'before_tax')
                _financeRow('Budget headroom (before tax)',
                  money(budgetCents - quoted)),
              const SizedBox(height: 8),
              const Text('Budget is not the agreed price. Deposits and '
                  'progress payments are actual receipts, not extra charges.',
                style: TextStyle(fontSize: 12)),
            ]),
          )),
          OutlinedButton.icon(
            onPressed: () => editBudget(job),
            icon: const Icon(Icons.edit_outlined),
            label: const Text('Edit Customer Budget'),
          ),
          if (quote != null) OutlinedButton.icon(
            onPressed: () => openBilling(quote.id),
            icon: const Icon(Icons.payments_outlined),
            label: const Text('Payments Received / Invoices'),
          ),
          const SizedBox(height: 14),
          Text('DOCUMENTS', style: Theme.of(context).textTheme.titleMedium),
          if (content.quotes.isEmpty)
            const Card(child: Padding(padding: EdgeInsets.all(14),
              child: Text('No estimates yet. Create one to get started.'))),
          for (final estimate in content.quotes)
            Card(child: ListTile(
              leading: const Icon(Icons.description_outlined),
              title: Text('Estimate · ' + quoteStatus(estimate)),
              subtitle: Text(money(estimate.data['totalCents'] is int
                ? estimate.data['totalCents'] as int : 0)),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => openEstimate(estimate),
            )),
          for (final inv in content.invoices)
            Card(child: ListTile(
              leading: const Icon(Icons.receipt_long_outlined),
              title: Text(inv.data['invoiceNo']?.toString() ?? 'Invoice'),
              subtitle: Text(money(inv.data['totalCents'] is int
                ? inv.data['totalCents'] as int : 0)),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => openBilling(inv.data['quoteId']?.toString() ?? ''),
            )),
          const SizedBox(height: 10),
          OutlinedButton.icon(onPressed: () => createEstimate(job),
            icon: const Icon(Icons.add), label: const Text('New Estimate')),
          const SizedBox(height: 18),
          const Text('Older estimates created before job linking may appear '
            'in the home estimate list instead of this job.',
            style: TextStyle(fontSize: 12)),
        ]);
      })),
  );

  Widget _financeRow(String title, String amount) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: Row(children: [
      Expanded(child: Text(title)),
      Flexible(child: Text(amount, textAlign: TextAlign.end,
        style: const TextStyle(fontWeight: FontWeight.w700))),
    ]),
  );
}

class EstimateNextStepPage extends StatefulWidget {
  const EstimateNextStepPage({
    super.key, required this.store, required this.estimate,
  });
  final OfflineRecordStore store;
  final WorkRecord estimate;
  @override State<EstimateNextStepPage> createState() => _EstimateNextStepPageState();
}

class _EstimateNextStepPageState extends State<EstimateNextStepPage> {
  late WorkRecord estimate;
  bool busy = false;
  @override void initState() {
    super.initState(); estimate = widget.estimate;
  }
  Future<void> updateStatus(String next) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      final updated = WorkRecord(
        id: estimate.id, kind: estimate.kind, updatedAt: DateTime.now().toUtc(),
        data: {...estimate.data, 'quoteStatus': next});
      await widget.store.save(updated);
      if (mounted) setState(() => estimate = updated);
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Unable to update the quote status.')));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> share() async {
    try {
      await EstimateReport.share(estimate);
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Sharing opened. Record sent status '
          'only after you confirm the quote was delivered.')));
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not create/share quote PDF.')));
    }
  }

  Future<void> edit() async {
    if (quoteStatus(estimate) != 'Draft') return;
    final revised = await Navigator.of(context).push<WorkRecord>(
      MaterialPageRoute(builder: (_) =>
        ItemizedEstimatePage(store: widget.store, existing: estimate)));
    if (revised != null && mounted) setState(() => estimate = revised);
  }

  Future<void> approval() async {
    final choice = await showDialog<String>(context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Customer response'),
        content: const Text('Only record the decision the customer '
          'actually communicated. Sharing a PDF is not proof of approval.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(dialogContext, 'Declined'),
            child: const Text('Declined')),
          FilledButton(onPressed: () => Navigator.pop(dialogContext, 'Approved'),
            child: const Text('Approved')),
        ],
      ));
    if (choice != null) await updateStatus(choice);
  }

  Future<void> openBilling() async {
    await Navigator.of(context).push<void>(MaterialPageRoute(
      builder: (_) => BillingPage(
        store: widget.store, initialQuoteId: estimate.id)));
  }

  @override Widget build(BuildContext context) {
    final total = estimate.data['totalCents'] is int ?
        estimate.data['totalCents'] as int : 0;
    final state = quoteStatus(estimate);
    final next = state == 'Draft' ? 'Review and share this quote' :
      state == 'Sent' ? 'Record the customer response' :
      state == 'Approved' ? 'Track work, payments, and invoice' :
      'Revisit the declined quote';
    return Scaffold(
      appBar: AppBar(title: const Text('Estimate Saved')),
      body: SafeArea(child: ListView(
        padding: const EdgeInsets.all(16), children: [
          Card(child: Padding(padding: const EdgeInsets.all(18),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Row(children: [
                Icon(Icons.check_circle, color: Color(0xFF14814B)),
                SizedBox(width: 8),
                Text('ESTIMATE SAVED',
                  style: TextStyle(fontWeight: FontWeight.bold)),
              ]),
              const SizedBox(height: 14),
              Text(estimate.data['job']?.toString() ?? 'Job',
                style: Theme.of(context).textTheme.headlineSmall),
              Text(estimate.data['customer']?.toString() ?? ''),
              const SizedBox(height: 12),
              Text(money(total),
                style: Theme.of(context).textTheme.headlineMedium),
              const Text('Estimate amount before tax.'),
              const SizedBox(height: 8),
              Chip(label: Text('Quote status: ' + state)),
              Text('Saved ' + estimate.updatedAt.toLocal().toString().split('.').first,
                style: Theme.of(context).textTheme.bodySmall),
            ]),
          )),
          const SizedBox(height: 14),
          Text('YOUR NEXT STEP',
            style: Theme.of(context).textTheme.titleMedium),
          Card(child: Padding(padding: const EdgeInsets.all(16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(next, style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 12),
              if (state == 'Draft') FilledButton.icon(
                onPressed: busy ? null : share, icon: const Icon(Icons.share_outlined),
                label: const Text('Review & Share Quote PDF')),
              if (state == 'Draft') TextButton(
                onPressed: busy ? null : () => updateStatus('Sent'),
                child: const Text('I have sent this quote')),
              if (state == 'Sent') FilledButton.icon(
                onPressed: busy ? null : approval,
                icon: const Icon(Icons.fact_check_outlined),
                label: const Text('Record Customer Response')),
              if (state == 'Approved') FilledButton.icon(
                onPressed: busy ? null : openBilling,
                icon: const Icon(Icons.receipt_long),
                label: const Text('Continue to Invoices & Payments')),
              if (state == 'Declined') OutlinedButton(
                onPressed: busy ? null : () => updateStatus('Draft'),
                child: const Text('Reopen as Draft')),
            ]),
          )),
          const SizedBox(height: 14),
          Text('WHAT COMES NEXT',
            style: Theme.of(context).textTheme.titleMedium),
          const Card(child: Padding(
            padding: EdgeInsets.all(16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('1. Share your quote with the customer'),
              SizedBox(height: 8),
              Text('2. Record the customer decision'),
              SizedBox(height: 8),
              Text('3. Start and track the job'),
              SizedBox(height: 8),
              Text('4. Create an invoice'),
              SizedBox(height: 8),
              Text('5. Record payments and complete the job'),
            ]),
          )),
          if (state == 'Draft') OutlinedButton.icon(
            onPressed: busy ? null : edit, icon: const Icon(Icons.edit),
            label: const Text('Edit Estimate')),
          if (state != 'Draft') OutlinedButton.icon(
            onPressed: share, icon: const Icon(Icons.picture_as_pdf_outlined),
            label: const Text('View / Share Quote PDF')),
          const SizedBox(height: 8),
          TextButton(onPressed: () => Navigator.pop(context),
            child: const Text('Back to Jobs')),
        ],
      )),
    );
  }
}
