import 'package:flutter/material.dart';
import 'package:android_app_foundation/android_app_foundation.dart';
import 'itemized_estimate.dart';

class BillingMath {
  /// A saved estimate must not silently generate multiple final invoices.
  static bool alreadyInvoiced(Iterable<WorkRecord> invoices, String estimateId) =>
    invoices.any((invoice) =>
      invoice.kind == 'invoice' && invoice.data['quoteId'] == estimateId);

  static int taxBasisPoints(String percent) {
    final rate = ItemizedEstimate.parseHundredths(percent, allowZero: true);
    if (rate > 10000) throw const FormatException('Tax rate must be 0 to 100%');
    return rate;
  }
  static int taxAmount(int amount, int basisPoints) {
    if (amount < 0 || basisPoints < 0 || basisPoints > 10000) {
      throw const FormatException('Invalid tax calculation');
    }
    return (amount * basisPoints + 5000) ~/ 10000;
  }

  /// All payment transactions refer to the immutable saved estimate ID.
  /// Voids are separate entries so an incorrect payment is not silently erased.
  static int receivedCents(
      Iterable<WorkRecord> payments, Iterable<WorkRecord> voids, String quoteId) {
    final voidedIds = voids
        .where((row) => row.kind == 'payment_void')
        .map((row) => row.data['paymentId'])
        .whereType<String>()
        .toSet();
    var total = 0;
    for (final row in payments) {
      final amount = row.data['amountCents'];
      if (row.kind == 'payment' && row.data['quoteId'] == quoteId &&
          !voidedIds.contains(row.id) && amount is int && amount > 0) {
        total += amount;
      }
    }
    return total;
  }

  static int remainingCents(int invoiceTotalCents, int receivedCents) =>
      invoiceTotalCents - receivedCents > 0 ?
          invoiceTotalCents - receivedCents : 0;

  static String paymentStatus(int total, int received,
      {String? legacyStatus}) {
    if (received > total) return 'Overpaid - review';
    if (total > 0 && received >= total) return 'Paid';
    if (received > 0) return 'Partially paid';
    if (legacyStatus == 'Paid') return 'Previously marked paid - verify';
    return 'Unpaid';
  }
}

class _PaymentEntry {
  const _PaymentEntry(this.cents, this.type, this.method, this.date,
      this.reference, this.notes);
  final int cents;
  final String type;
  final String method;
  final String date;
  final String reference;
  final String notes;
}

class BillingPage extends StatefulWidget {
  const BillingPage({super.key, required this.store});
  final OfflineRecordStore store;
  @override State<BillingPage> createState() => _BillingPageState();
}

class _BillingPageState extends State<BillingPage> {
  late Future<List<WorkRecord>> quotes;
  late Future<List<WorkRecord>> invoices;
  late Future<List<WorkRecord>> payments;
  late Future<List<WorkRecord>> voids;
  final taxRate = TextEditingController(text: '0.00');
  String? selectedId;
  bool saving = false;

  @override void initState() { super.initState(); reload(); }
  @override void dispose() { taxRate.dispose(); super.dispose(); }
  void reload() {
    quotes = widget.store.list('estimate');
    invoices = widget.store.list('invoice');
    payments = widget.store.list('payment');
    voids = widget.store.list('payment_void');
  }
  void notify(String message) => ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(content: Text(message)));

  Future<void> create(List<WorkRecord> available) async {
    if (saving) return;
    final matches = available.where((row) => row.id == selectedId).toList();
    if (matches.isEmpty) { notify('Choose a saved estimate first.'); return; }
    late final int rate;
    try { rate = BillingMath.taxBasisPoints(taxRate.text); }
    on FormatException catch (e) { notify(e.message); return; }
    final quote = matches.first;
    final base = quote.data['totalCents'];
    if (base is! int || base < 0) { notify('Saved estimate has invalid totals.'); return; }
    final tax = BillingMath.taxAmount(base, rate);
    setState(() => saving = true);
    try {
      final confirmed = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Confirm final invoice'),
          content: Text(
            'Customer: ' + (quote.data['customer']?.toString() ?? '') + '\n' +
            'Job: ' + (quote.data['job']?.toString() ?? '') + '\n' +
            'Subtotal: CAD ' + ItemizedEstimate.money(base) + '\n' +
            'Tax (' + (rate / 100).toStringAsFixed(2) + '%): CAD ' +
              ItemizedEstimate.money(tax) + '\n' +
            'Total: CAD ' + ItemizedEstimate.money(base + tax) + '\n\n' +
            'Review the amounts and applicable tax rate before creating the ' +
              'final invoice. Each estimate can create only one final invoice.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('Create invoice'),
            ),
          ],
        ),
      );
      if (!mounted || confirmed != true) return;
      final now = DateTime.now();
      final previousInvoices = await widget.store.list('invoice');
      if (BillingMath.alreadyInvoiced(previousInvoices, quote.id)) {
        if (mounted) notify('This estimate already has an invoice. Review it below.');
        return;
      }
      await widget.store.save(WorkRecord(
        id: 'invoice_' + now.microsecondsSinceEpoch.toString(),
        kind: 'invoice', updatedAt: now.toUtc(),
        data: {
          'invoiceNo': 'INV-' + now.microsecondsSinceEpoch.toString(),
          'customer': quote.data['customer']?.toString() ?? '',
          'job': quote.data['job']?.toString() ?? '',
          'quoteId': quote.id,
          'subtotalCents': base,
          'taxBasisPoints': rate,
          'taxCents': tax,
          'totalCents': base + tax,
          'status': 'Unpaid',
          'createdAt': now.toUtc().toIso8601String(),
        },
      ));
      if (mounted) { notify('Invoice saved.'); setState(reload); }
    } catch (_) { if (mounted) notify('Could not create invoice.'); }
    finally { if (mounted) setState(() => saving = false); }
  }


  Future<void> recordPayment(
      {required String quoteId, required String job,
       required String customer}) async {
    if (saving) return;
    final amount = TextEditingController();
    final reference = TextEditingController();
    final notes = TextEditingController();
    final date = TextEditingController(
        text: DateTime.now().toLocal().toIso8601String().substring(0, 10));
    var type = 'Deposit';
    var method = 'Interac e-Transfer';
    String? error;
    _PaymentEntry? entry;
    try {
      entry = await showDialog<_PaymentEntry>(
        context: context,
        builder: (dialogContext) => StatefulBuilder(
          builder: (context, updateDialog) => AlertDialog(
            title: const Text('Record payment received'),
            content: SingleChildScrollView(child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(job + ' · ' + customer),
                const SizedBox(height: 8),
                const Text('Only record money actually received. '
                  'This app does not collect payments.'),
                const SizedBox(height: 12),
                TextField(controller: amount,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(labelText: 'Amount received (CAD)')),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  initialValue: type,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Payment type'),
                  items: ['Deposit', 'Progress payment', 'Partial payment',
                    'Final payment'].map((x) => DropdownMenuItem(
                      value: x, child: Text(x))).toList(),
                  onChanged: (v) { if (v != null) updateDialog(() => type = v); },
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  initialValue: method,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Received by'),
                  items: ['Interac e-Transfer', 'Cash', 'Cheque', 'Card',
                    'Bank transfer', 'Other'].map((x) => DropdownMenuItem(
                      value: x, child: Text(x))).toList(),
                  onChanged: (v) { if (v != null) updateDialog(() => method = v); },
                ),
                const SizedBox(height: 10),
                TextField(controller: date,
                  decoration: const InputDecoration(labelText: 'Received date (YYYY-MM-DD)')),
                const SizedBox(height: 10),
                TextField(controller: reference,
                  decoration: const InputDecoration(labelText: 'Reference (optional)')),
                const SizedBox(height: 10),
                TextField(controller: notes,
                  maxLines: 2, decoration: const InputDecoration(labelText: 'Notes (optional)')),
                if (error != null) Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Text(error!, style: TextStyle(
                    color: Theme.of(context).colorScheme.error)),
                ),
              ],
            )),
            actions: [
              TextButton(onPressed: () => Navigator.pop(dialogContext),
                child: const Text('Cancel')),
              FilledButton(
                onPressed: () {
                  try {
                    final cents = ItemizedEstimate.parseHundredths(amount.text);
                    if (cents <= 0) throw const FormatException('Enter an amount greater than zero.');
                    final enteredDate = date.text.trim();
                    final parsed = DateTime.tryParse(enteredDate);
                    if (!RegExp(r'^\d{4}-\d{2}-\d{2}.hasMatch(enteredDate) ||
                        parsed == null ||
                        parsed.toIso8601String().substring(0, 10) != enteredDate) {
                      throw const FormatException('Enter a valid date: YYYY-MM-DD.');
                    }
                    Navigator.pop(dialogContext, _PaymentEntry(
                      cents, type, method, enteredDate,
                      reference.text.trim(), notes.text.trim()));
                  } on FormatException catch (e) {
                    updateDialog(() => error = e.message);
                  }
                },
                child: const Text('Save received payment'),
              ),
            ],
          ),
        ),
      );
    } finally {
      amount.dispose();
      reference.dispose();
      notes.dispose();
      date.dispose();
    }
    if (entry == null || !mounted) return;
    setState(() => saving = true);
    try {
      final now = DateTime.now().toUtc();
      await widget.store.save(WorkRecord(
        id: 'payment_' + now.microsecondsSinceEpoch.toString(),
        kind: 'payment', updatedAt: now,
        data: {
          'quoteId': quoteId,
          'job': job,
          'customer': customer,
          'amountCents': entry.cents,
          'paymentType': entry.type,
          'method': entry.method,
          'receivedDate': entry.date,
          'reference': entry.reference,
          'notes': entry.notes,
          'recordedAt': now.toIso8601String(),
        },
      ));
      if (mounted) {
        notify('Payment recorded. This is not an online transaction.');
        setState(reload);
      }
    } catch (_) {
      if (mounted) notify('Payment was not saved. Please try again.');
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  Future<void> voidPayment(WorkRecord payment) async {
    if (saving) return;
    final confirmed = await showDialog<bool>(context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Void payment entry?'),
        content: const Text('Only void incorrect entries. This keeps the '
          'original entry in history and excludes it from balances. '
          'It does not issue a refund.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Void entry')),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => saving = true);
    try {
      final existing = await widget.store.list('payment_void');
      if (existing.any((v) => v.data['paymentId'] == payment.id)) {
        if (mounted) notify('Payment entry was already voided.');
        return;
      }
      final now = DateTime.now().toUtc();
      await widget.store.save(WorkRecord(
        id: 'payment_void_' + now.microsecondsSinceEpoch.toString(),
        kind: 'payment_void', updatedAt: now,
        data: {'paymentId': payment.id,
          'quoteId': payment.data['quoteId'],
          'voidedAt': now.toIso8601String()},
      ));
      if (mounted) { notify('Entry voided; history retained.'); setState(reload); }
    } catch (_) {
      if (mounted) notify('Could not void payment entry.');
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  Future<void> share(WorkRecord invoice) async {
    final d = invoice.data;
    try {
      final paymentRows = await widget.store.list('payment');
      final voidRows = await widget.store.list('payment_void');
      final received = BillingMath.receivedCents(paymentRows, voidRows,
          d['quoteId']?.toString() ?? '');
      final total = d['totalCents'] as int;
      final balance = BillingMath.remainingCents(total, received);
      final status = BillingMath.paymentStatus(
          total, received, legacyStatus: d['status']?.toString());
      await BusinessPdf.share(
        filename: 'Tradesman-Invoice-' + invoice.id + '.pdf',
        title: 'INVOICE',
        subtitle: d['invoiceNo']?.toString() ?? '',
        sections: [
          ReportSection('Customer', [
            d['customer']?.toString() ?? '',
            'Job: ' + (d['job']?.toString() ?? ''),
            'Issued: ' + (d['createdAt']?.toString() ?? ''),
            'Payment status: ' + status,
          ]),
          ReportSection('Amounts (CAD)', [
            'Estimate subtotal: ' + ItemizedEstimate.money(d['subtotalCents'] as int),
            'Tax rate: ' + ((d['taxBasisPoints'] as int) / 100).toStringAsFixed(2) + '%',
            'Tax: ' + ItemizedEstimate.money(d['taxCents'] as int),
            'Invoice total: ' + ItemizedEstimate.money(total),
            'Payments received: ' + ItemizedEstimate.money(received),
            'Balance on invoice: ' + ItemizedEstimate.money(balance),
            if (d['status'] == 'Paid' && received == 0)
              'Previously marked paid; confirm payment history manually.',
          ]),
        ],
      );
    } catch (_) { if (mounted) notify('Could not share the invoice PDF.'); }
  }

  @override Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Invoices')),
    body: SafeArea(child: ListView(padding: const EdgeInsets.all(16), children: [
      Text('Create from an estimate',
        style: Theme.of(context).textTheme.titleMedium),
      const SizedBox(height: 12),
      FutureBuilder<List<WorkRecord>>(future: quotes, builder: (context, snap) {
        if (snap.hasError) return const Text('Estimates unavailable.');
        if (!snap.hasData) return const LinearProgressIndicator();
        final rows = snap.data!;
        if (rows.isEmpty) return const Text('Save an estimate to create an invoice.');
        return DropdownButtonFormField<String>(
          initialValue: rows.any((r) => r.id == selectedId) ? selectedId : null,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Saved estimate'),
          items: rows.map((row) => DropdownMenuItem(
            value: row.id,
            child: Text((row.data['job']?.toString() ?? 'Job') +
              ' - ' + (row.data['customer']?.toString() ?? ''),
              overflow: TextOverflow.ellipsis),
          )).toList(),
          onChanged: (value) => setState(() => selectedId = value),
        );
      }),
      const SizedBox(height: 12),
      TextField(controller: taxRate,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: const InputDecoration(labelText: 'Sales tax rate (%)')),
      const Padding(
        padding: EdgeInsets.symmetric(vertical: 10),
        child: Text('Confirm the tax rate before issuing an invoice. '
          'Each saved estimate currently creates one final invoice; '
          'progress invoicing is not yet available. Payments are recorded '
          'manually and no money is collected through this app.'),
      ),
      FutureBuilder<List<WorkRecord>>(future: quotes, builder: (context, snap) =>
        OutlinedButton.icon(
          onPressed: saving || !snap.hasData ||
              !snap.data!.any((r) => r.id == selectedId) ? null : () {
            final quote = snap.data!.firstWhere((r) => r.id == selectedId);
            recordPayment(
              quoteId: quote.id,
              job: quote.data['job']?.toString() ?? '',
              customer: quote.data['customer']?.toString() ?? '');
          },
          icon: const Icon(Icons.payments_outlined),
          label: const Text('Record deposit / payment received'),
        ),
      ),
      FutureBuilder<List<WorkRecord>>(future: quotes, builder: (context, snap) =>
        FilledButton.icon(
          onPressed: saving || !snap.hasData || snap.data!.isEmpty ?
            null : () => create(snap.data!),
          icon: const Icon(Icons.add),
          label: const Text('Create invoice'),
        ),
      ),
      const SizedBox(height: 20),
      Text('Saved invoices', style: Theme.of(context).textTheme.titleLarge),
      FutureBuilder<List<WorkRecord>>(future: invoices, builder: (context, snap) =>
        FutureBuilder<List<WorkRecord>>(future: payments, builder: (context, paySnap) =>
          FutureBuilder<List<WorkRecord>>(future: voids, builder: (context, voidSnap) {
            if (snap.hasError || paySnap.hasError || voidSnap.hasError) {
              return const Text('Payment records unavailable.');
            }
            if (!snap.hasData || !paySnap.hasData || !voidSnap.hasData) {
              return const LinearProgressIndicator();
            }
            if (snap.data!.isEmpty) return const Text('No invoices yet.');
            return Column(children: [
              for (final row in snap.data!)
                Card(child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(row.data['invoiceNo']?.toString() ?? 'Invoice',
                      style: Theme.of(context).textTheme.titleMedium),
                    Text((row.data['job']?.toString() ?? '') + ' · ' +
                      (row.data['customer']?.toString() ?? '')),
                    const SizedBox(height: 6),
                    Builder(builder: (context) {
                      final total = row.data['totalCents'] as int;
                      final received = BillingMath.receivedCents(paySnap.data!,
                        voidSnap.data!, row.data['quoteId']?.toString() ?? '');
                      final status = BillingMath.paymentStatus(total, received,
                        legacyStatus: row.data['status']?.toString());
                      return Column(crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Invoice: CAD ' + ItemizedEstimate.money(total)),
                          Text('Payments Received: CAD ' +
                            ItemizedEstimate.money(received)),
                          Text('Remaining invoice balance: CAD ' +
                            ItemizedEstimate.money(BillingMath.remainingCents(total, received))),
                          Text('Status: ' + status),
                        ]);
                    }),
                    const SizedBox(height: 6),
                    Wrap(spacing: 8, children: [
                      OutlinedButton.icon(
                        onPressed: () => share(row),
                        icon: const Icon(Icons.picture_as_pdf_outlined),
                        label: const Text('Share invoice PDF')),
                      FilledButton.tonalIcon(
                        onPressed: saving ? null : () => recordPayment(
                          quoteId: row.data['quoteId']?.toString() ?? '',
                          job: row.data['job']?.toString() ?? '',
                          customer: row.data['customer']?.toString() ?? ''),
                        icon: const Icon(Icons.add),
                        label: const Text('Record Payment')),
                    ]),
                  ]),
                )),
            ]);
          }),
        ),
      ),
      const SizedBox(height: 22),
      Text('Payments Received', style: Theme.of(context).textTheme.titleLarge),
      const Text('Manual records only. Voiding an entry does not refund money.'),
      FutureBuilder<List<WorkRecord>>(future: payments, builder: (context, paySnap) =>
        FutureBuilder<List<WorkRecord>>(future: voids, builder: (context, voidSnap) {
          if (paySnap.hasError || voidSnap.hasError) {
            return const Text('Payment history unavailable.');
          }
          if (!paySnap.hasData || !voidSnap.hasData) {
            return const LinearProgressIndicator();
          }
          if (paySnap.data!.isEmpty) return const Text('No payments recorded yet.');
          final voided = voidSnap.data!
              .map((row) => row.data['paymentId'])
              .whereType<String>().toSet();
          return Column(children: [
            for (final row in paySnap.data!)
              Card(child: ListTile(
                title: Text('CAD ' + ItemizedEstimate.money(
                  row.data['amountCents'] as int) + ' · ' +
                  (row.data['paymentType']?.toString() ?? 'Payment')),
                subtitle: Text(
                  (row.data['job']?.toString() ?? '') + '\n' +
                  (row.data['receivedDate']?.toString() ?? '') + ' · ' +
                  (row.data['method']?.toString() ?? '') +
                  (voided.contains(row.id) ? '\nVOIDED - excluded from totals' : '')),
                isThreeLine: true,
                trailing: voided.contains(row.id) ? const Icon(Icons.block) :
                  IconButton(
                    tooltip: 'Void incorrect payment entry',
                    icon: const Icon(Icons.undo),
                    onPressed: saving ? null : () => voidPayment(row),
                  ),
              )),
          ]);
        }),
      ),
      const SizedBox(height: 12),
      const Text('TEST BUILD: Do not use real customer information until '
        'data protection and exports have been reviewed.'),
    ])),
  );
}
).hasMatch(enteredDate) ||
                        parsed == null ||
                        parsed.toIso8601String().substring(0, 10) != enteredDate) {
                      throw const FormatException('Enter a valid date: YYYY-MM-DD.');
                    }
                    Navigator.pop(dialogContext, _PaymentEntry(
                      cents, type, method, enteredDate,
                      reference.text.trim(), notes.text.trim()));
                  } on FormatException catch (e) {
                    updateDialog(() => error = e.message);
                  }
                },
                child: const Text('Save received payment'),
              ),
            ],
          ),
        ),
      );
    } finally {
      amount.dispose();
      reference.dispose();
      notes.dispose();
      date.dispose();
    }
    if (entry == null || !mounted) return;
    setState(() => saving = true);
    try {
      final now = DateTime.now().toUtc();
      await widget.store.save(WorkRecord(
        id: 'payment_' + now.microsecondsSinceEpoch.toString(),
        kind: 'payment', updatedAt: now,
        data: {
          'quoteId': quoteId,
          'job': job,
          'customer': customer,
          'amountCents': entry.cents,
          'paymentType': entry.type,
          'method': entry.method,
          'receivedDate': entry.date,
          'reference': entry.reference,
          'notes': entry.notes,
          'recordedAt': now.toIso8601String(),
        },
      ));
      if (mounted) {
        notify('Payment recorded. This is not an online transaction.');
        setState(reload);
      }
    } catch (_) {
      if (mounted) notify('Payment was not saved. Please try again.');
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  Future<void> voidPayment(WorkRecord payment) async {
    if (saving) return;
    final confirmed = await showDialog<bool>(context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Void payment entry?'),
        content: const Text('Only void incorrect entries. This keeps the '
          'original entry in history and excludes it from balances. '
          'It does not issue a refund.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Void entry')),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => saving = true);
    try {
      final existing = await widget.store.list('payment_void');
      if (existing.any((v) => v.data['paymentId'] == payment.id)) {
        if (mounted) notify('Payment entry was already voided.');
        return;
      }
      final now = DateTime.now().toUtc();
      await widget.store.save(WorkRecord(
        id: 'payment_void_' + now.microsecondsSinceEpoch.toString(),
        kind: 'payment_void', updatedAt: now,
        data: {'paymentId': payment.id,
          'quoteId': payment.data['quoteId'],
          'voidedAt': now.toIso8601String()},
      ));
      if (mounted) { notify('Entry voided; history retained.'); setState(reload); }
    } catch (_) {
      if (mounted) notify('Could not void payment entry.');
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  Future<void> share(WorkRecord invoice) async {
    final d = invoice.data;
    try {
      final paymentRows = await widget.store.list('payment');
      final voidRows = await widget.store.list('payment_void');
      final received = BillingMath.receivedCents(paymentRows, voidRows,
          d['quoteId']?.toString() ?? '');
      final total = d['totalCents'] as int;
      final balance = BillingMath.remainingCents(total, received);
      final status = BillingMath.paymentStatus(
          total, received, legacyStatus: d['status']?.toString());
      await BusinessPdf.share(
        filename: 'Tradesman-Invoice-' + invoice.id + '.pdf',
        title: 'INVOICE',
        subtitle: d['invoiceNo']?.toString() ?? '',
        sections: [
          ReportSection('Customer', [
            d['customer']?.toString() ?? '',
            'Job: ' + (d['job']?.toString() ?? ''),
            'Issued: ' + (d['createdAt']?.toString() ?? ''),
            'Payment status: ' + status,
          ]),
          ReportSection('Amounts (CAD)', [
            'Estimate subtotal: ' + ItemizedEstimate.money(d['subtotalCents'] as int),
            'Tax rate: ' + ((d['taxBasisPoints'] as int) / 100).toStringAsFixed(2) + '%',
            'Tax: ' + ItemizedEstimate.money(d['taxCents'] as int),
            'Invoice total: ' + ItemizedEstimate.money(total),
            'Payments received: ' + ItemizedEstimate.money(received),
            'Balance on invoice: ' + ItemizedEstimate.money(balance),
            if (d['status'] == 'Paid' && received == 0)
              'Previously marked paid; confirm payment history manually.',
          ]),
        ],
      );
    } catch (_) { if (mounted) notify('Could not share the invoice PDF.'); }
  }

  @override Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Invoices')),
    body: SafeArea(child: ListView(padding: const EdgeInsets.all(16), children: [
      Text('Create from an estimate',
        style: Theme.of(context).textTheme.titleMedium),
      const SizedBox(height: 12),
      FutureBuilder<List<WorkRecord>>(future: quotes, builder: (context, snap) {
        if (snap.hasError) return const Text('Estimates unavailable.');
        if (!snap.hasData) return const LinearProgressIndicator();
        final rows = snap.data!;
        if (rows.isEmpty) return const Text('Save an estimate to create an invoice.');
        return DropdownButtonFormField<String>(
          initialValue: rows.any((r) => r.id == selectedId) ? selectedId : null,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Saved estimate'),
          items: rows.map((row) => DropdownMenuItem(
            value: row.id,
            child: Text((row.data['job']?.toString() ?? 'Job') +
              ' - ' + (row.data['customer']?.toString() ?? ''),
              overflow: TextOverflow.ellipsis),
          )).toList(),
          onChanged: (value) => setState(() => selectedId = value),
        );
      }),
      const SizedBox(height: 12),
      TextField(controller: taxRate,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: const InputDecoration(labelText: 'Sales tax rate (%)')),
      const Padding(
        padding: EdgeInsets.symmetric(vertical: 10),
        child: Text('Confirm the tax rate before issuing an invoice. '
          'Each saved estimate currently creates one final invoice; '
          'progress invoicing is not yet available. Payments are recorded '
          'manually and no money is collected through this app.'),
      ),
      FutureBuilder<List<WorkRecord>>(future: quotes, builder: (context, snap) =>
        OutlinedButton.icon(
          onPressed: saving || !snap.hasData ||
              !snap.data!.any((r) => r.id == selectedId) ? null : () {
            final quote = snap.data!.firstWhere((r) => r.id == selectedId);
            recordPayment(
              quoteId: quote.id,
              job: quote.data['job']?.toString() ?? '',
              customer: quote.data['customer']?.toString() ?? '');
          },
          icon: const Icon(Icons.payments_outlined),
          label: const Text('Record deposit / payment received'),
        ),
      ),
      FutureBuilder<List<WorkRecord>>(future: quotes, builder: (context, snap) =>
        FilledButton.icon(
          onPressed: saving || !snap.hasData || snap.data!.isEmpty ?
            null : () => create(snap.data!),
          icon: const Icon(Icons.add),
          label: const Text('Create invoice'),
        ),
      ),
      const SizedBox(height: 20),
      Text('Saved invoices', style: Theme.of(context).textTheme.titleLarge),
      FutureBuilder<List<WorkRecord>>(future: invoices, builder: (context, snap) =>
        FutureBuilder<List<WorkRecord>>(future: payments, builder: (context, paySnap) =>
          FutureBuilder<List<WorkRecord>>(future: voids, builder: (context, voidSnap) {
            if (snap.hasError || paySnap.hasError || voidSnap.hasError) {
              return const Text('Payment records unavailable.');
            }
            if (!snap.hasData || !paySnap.hasData || !voidSnap.hasData) {
              return const LinearProgressIndicator();
            }
            if (snap.data!.isEmpty) return const Text('No invoices yet.');
            return Column(children: [
              for (final row in snap.data!)
                Card(child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(row.data['invoiceNo']?.toString() ?? 'Invoice',
                      style: Theme.of(context).textTheme.titleMedium),
                    Text((row.data['job']?.toString() ?? '') + ' · ' +
                      (row.data['customer']?.toString() ?? '')),
                    const SizedBox(height: 6),
                    Builder(builder: (context) {
                      final total = row.data['totalCents'] as int;
                      final received = BillingMath.receivedCents(paySnap.data!,
                        voidSnap.data!, row.data['quoteId']?.toString() ?? '');
                      final status = BillingMath.paymentStatus(total, received,
                        legacyStatus: row.data['status']?.toString());
                      return Column(crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Invoice: CAD ' + ItemizedEstimate.money(total)),
                          Text('Payments Received: CAD ' +
                            ItemizedEstimate.money(received)),
                          Text('Remaining invoice balance: CAD ' +
                            ItemizedEstimate.money(BillingMath.remainingCents(total, received))),
                          Text('Status: ' + status),
                        ]);
                    }),
                    const SizedBox(height: 6),
                    Wrap(spacing: 8, children: [
                      OutlinedButton.icon(
                        onPressed: () => share(row),
                        icon: const Icon(Icons.picture_as_pdf_outlined),
                        label: const Text('Share invoice PDF')),
                      FilledButton.tonalIcon(
                        onPressed: saving ? null : () => recordPayment(
                          quoteId: row.data['quoteId']?.toString() ?? '',
                          job: row.data['job']?.toString() ?? '',
                          customer: row.data['customer']?.toString() ?? ''),
                        icon: const Icon(Icons.add),
                        label: const Text('Record Payment')),
                    ]),
                  ]),
                )),
            ]);
          }),
        ),
      ),
      const SizedBox(height: 22),
      Text('Payments Received', style: Theme.of(context).textTheme.titleLarge),
      const Text('Manual records only. Voiding an entry does not refund money.'),
      FutureBuilder<List<WorkRecord>>(future: payments, builder: (context, paySnap) =>
        FutureBuilder<List<WorkRecord>>(future: voids, builder: (context, voidSnap) {
          if (paySnap.hasError || voidSnap.hasError) {
            return const Text('Payment history unavailable.');
          }
          if (!paySnap.hasData || !voidSnap.hasData) {
            return const LinearProgressIndicator();
          }
          if (paySnap.data!.isEmpty) return const Text('No payments recorded yet.');
          final voided = voidSnap.data!
              .map((row) => row.data['paymentId'])
              .whereType<String>().toSet();
          return Column(children: [
            for (final row in paySnap.data!)
              Card(child: ListTile(
                title: Text('CAD ' + ItemizedEstimate.money(
                  row.data['amountCents'] as int) + ' · ' +
                  (row.data['paymentType']?.toString() ?? 'Payment')),
                subtitle: Text(
                  (row.data['job']?.toString() ?? '') + '\\n' +
                  (row.data['receivedDate']?.toString() ?? '') + ' · ' +
                  (row.data['method']?.toString() ?? '') +
                  (voided.contains(row.id) ? '\\nVOIDED - excluded from totals' : '')),
                isThreeLine: true,
                trailing: voided.contains(row.id) ? const Icon(Icons.block) :
                  IconButton(
                    tooltip: 'Void incorrect payment entry',
                    icon: const Icon(Icons.undo),
                    onPressed: saving ? null : () => voidPayment(row),
                  ),
              )),
          ]);
        }),
      ),
      const SizedBox(height: 12),
      const Text('TEST BUILD: Do not use real customer information until '
        'data protection and exports have been reviewed.'),
    ])),
  );
}
