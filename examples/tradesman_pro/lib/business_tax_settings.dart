import 'package:android_app_foundation/android_app_foundation.dart';
import 'package:flutter/material.dart';

/// General GST/HST reference only. Provincial construction rules, exemptions,
/// place-of-supply and tax registration still require the user's review.
class CanadianTaxGuide {
  static const sourceUrl =
      'https://www.canada.ca/en/revenue-agency/services/tax/businesses/topics/'
      'gst-hst-businesses/charge-collect-which-rate/calculator.html';
  static const verifiedAsOf = '2026-11-29';

  static const provinceNames = <String, String>{
    'AB': 'Alberta', 'BC': 'British Columbia', 'MB': 'Manitoba',
    'NB': 'New Brunswick', 'NL': 'Newfoundland and Labrador',
    'NS': 'Nova Scotia', 'NT': 'Northwest Territories',
    'NU': 'Nunavut', 'ON': 'Ontario', 'PE': 'Prince Edward Island',
    'QC': 'Quebec', 'SK': 'Saskatchewan', 'YT': 'Yukon',
  };

  // Basis points: 1300 represents 13.00 percent.
  static const federalRates = <String, int>{
    'AB': 500, 'BC': 500, 'MB': 500, 'NB': 1500, 'NL': 1500,
    'NS': 1400, 'NT': 500, 'NU': 500, 'ON': 1300, 'PE': 1500,
    'QC': 500, 'SK': 500, 'YT': 500,
  };

  static String name(String province) =>
      provinceNames[province] ?? 'Unknown province';

  static String label(String province) =>
      ['NB', 'NL', 'NS', 'ON', 'PE'].contains(province) ? 'HST' : 'GST';

  static int generalBasisPoints(String province) =>
      federalRates[province] ?? 0;

  static String formatPercent(int basisPoints) =>
      (basisPoints / 100).toStringAsFixed(2) + '%';

  static bool requiresSeparateProvincialReview(String province) =>
      ['BC', 'MB', 'QC', 'SK'].contains(province);

  static String warning(String province) {
    if (requiresSeparateProvincialReview(province)) {
      return 'The rate shown is GST only. Local PST, RST or QST may also '
          'apply. Construction labour and materials can be treated '
          'differently; confirm the rules before sending an invoice.';
    }
    return 'General GST/HST rate. Confirm your registration, job location, '
        'applicable exemptions and special construction rules.';
  }
}

class BusinessTaxProfile {
  const BusinessTaxProfile({
    required this.province,
    required this.registration,
    this.businessName = '',
  });

  final String province; // Two-letter province or territory code.
  final String registration; // yes / no / unsure
  final String businessName;
  static const settingsId = 'tradesman_business_tax_settings';

  bool get canSuggestTax => registration == 'yes';
  int get suggestedBasisPoints =>
      canSuggestTax ? CanadianTaxGuide.generalBasisPoints(province) : 0;

  static BusinessTaxProfile? fromRecords(List<WorkRecord> rows) {
    for (final record in rows) {
      if (record.id != settingsId) continue;
      final d = record.data;
      final province = d['province']?.toString() ?? '';
      final registration = d['registration']?.toString() ?? '';
      if (!CanadianTaxGuide.provinceNames.containsKey(province) ||
          !['yes', 'no', 'unsure'].contains(registration)) continue;
      return BusinessTaxProfile(
        province: province, registration: registration,
        businessName: d['businessName']?.toString() ?? '',
      );
    }
    return null;
  }

  WorkRecord toRecord() => WorkRecord(
    id: settingsId, kind: 'business_settings',
    updatedAt: DateTime.now().toUtc(),
    data: {
      'province': province,
      'registration': registration,
      'businessName': businessName,
      'taxSource': CanadianTaxGuide.sourceUrl,
      'sourceVerifiedAsOf': CanadianTaxGuide.verifiedAsOf,
    },
  );
}

class BusinessTaxSetupPage extends StatefulWidget {
  const BusinessTaxSetupPage({
    super.key,
    required this.store,
    required this.onSaved,
    this.initial,
    this.firstRun = false,
  });

  final OfflineRecordStore store;
  final BusinessTaxProfile? initial;
  final bool firstRun;
  final VoidCallback onSaved;

  @override
  State<BusinessTaxSetupPage> createState() => _BusinessTaxSetupPageState();
}

class _BusinessTaxSetupPageState extends State<BusinessTaxSetupPage> {
  late String province;
  late String registration;
  late TextEditingController businessName;
  bool saving = false;

  @override
  void initState() {
    super.initState();
    province = widget.initial?.province ?? 'ON';
    registration = widget.initial?.registration ?? 'unsure';
    businessName =
        TextEditingController(text: widget.initial?.businessName ?? '');
  }

  @override
  void dispose() {
    businessName.dispose();
    super.dispose();
  }

  Future<void> save() async {
    if (saving) return;
    setState(() => saving = true);
    try {
      await widget.store.save(BusinessTaxProfile(
        province: province,
        registration: registration,
        businessName: businessName.text.trim(),
      ).toRecord());
      if (mounted) widget.onSaved();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Could not save tax settings. Please try again.'),
        ));
      }
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final suggested = CanadianTaxGuide.generalBasisPoints(province);
    return Scaffold(
      appBar: AppBar(title: Text(widget.firstRun
          ? 'Set up your business' : 'Business & Taxes')),
      body: SafeArea(child: ListView(
        padding: const EdgeInsets.all(18),
        children: [
          Text(widget.firstRun
              ? 'Set your defaults once'
              : 'Change tax settings at any time',
            style: Theme.of(context).textTheme.headlineSmall),
          const SizedBox(height: 6),
          const Text('We will remember your selections for future jobs. '
              'You can override the province for any individual job.'),
          const SizedBox(height: 20),
          TextField(
            controller: businessName,
            decoration: const InputDecoration(
              labelText: 'Business name (optional)'),
          ),
          const SizedBox(height: 16),
          DropdownButtonFormField<String>(
            initialValue: province,
            isExpanded: true,
            decoration: const InputDecoration(
              labelText: 'Business province or territory'),
            items: CanadianTaxGuide.provinceNames.entries.map((entry) =>
              DropdownMenuItem(value: entry.key, child: Text(entry.value)))
                .toList(),
            onChanged: (value) {
              if (value != null) setState(() => province = value);
            },
          ),
          const SizedBox(height: 16),
          Text('Are you registered to collect GST/HST?',
              style: Theme.of(context).textTheme.titleMedium),
          RadioGroup<String>(
            groupValue: registration,
            onChanged: (value) {
              if (value != null) setState(() => registration = value);
            },
            child: const Column(children: [
              RadioListTile<String>(title: Text('Yes'), value: 'yes'),
              RadioListTile<String>(title: Text('No'), value: 'no'),
              RadioListTile<String>(title: Text('Not sure yet'), value: 'unsure'),
            ]),
          ),
          const SizedBox(height: 16),
          Card(child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('GENERAL TAX REFERENCE',
                  style: Theme.of(context).textTheme.labelMedium),
                const SizedBox(height: 8),
                Text(CanadianTaxGuide.label(province) + ' ' +
                    CanadianTaxGuide.formatPercent(suggested),
                  style: Theme.of(context).textTheme.headlineSmall),
                const SizedBox(height: 8),
                Text(CanadianTaxGuide.warning(province)),
                if (registration != 'yes') ...[
                  const SizedBox(height: 8),
                  const Text('No tax will be suggested automatically '
                      'until GST/HST registration is confirmed.'),
                ],
                const SizedBox(height: 8),
                Text('CRA reference verified: ' +
                    CanadianTaxGuide.verifiedAsOf),
                const SelectableText(CanadianTaxGuide.sourceUrl,
                  style: TextStyle(fontSize: 12)),
              ],
            ),
          )),
          const SizedBox(height: 12),
          const Text('Tax defaults are guidance, not a substitute for '
              'checking the tax treatment of a particular service or '
              'construction contract. Review the rate before issuing an invoice.'),
          const SizedBox(height: 18),
          FilledButton.icon(
            onPressed: saving ? null : save,
            icon: const Icon(Icons.check),
            label: Text(saving ? 'Saving…' : 'Save tax settings'),
          ),
        ],
      )),
    );
  }
}
