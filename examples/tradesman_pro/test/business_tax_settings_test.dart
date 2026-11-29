import 'package:flutter_test/flutter_test.dart';
import 'package:android_app_foundation/android_app_foundation.dart';
import 'package:tradesman_pro/business_tax_settings.dart';

void main() {
  test('all Canadian provinces and territories have a federal rate', () {
    expect(CanadianTaxGuide.provinceNames.length, 13);
    expect(CanadianTaxGuide.federalRates.length, 13);
    expect(CanadianTaxGuide.generalBasisPoints('ON'), 1300);
    expect(CanadianTaxGuide.generalBasisPoints('NS'), 1400);
    expect(CanadianTaxGuide.generalBasisPoints('NB'), 1500);
    expect(CanadianTaxGuide.generalBasisPoints('AB'), 500);
    expect(CanadianTaxGuide.generalBasisPoints('QC'), 500);
  });

  test('separate provincial contractor taxes require user review', () {
    for (final province in ['BC', 'MB', 'SK', 'QC']) {
      expect(CanadianTaxGuide.requiresSeparateProvincialReview(province), isTrue);
    }
    expect(CanadianTaxGuide.requiresSeparateProvincialReview('ON'), isFalse);
  });

  test('one-time profile is recoverable and registration affects suggestion', () {
    const profile = BusinessTaxProfile(
      province: 'ON', registration: 'yes', businessName: 'Test Contractor');
    final stored = WorkRecord.fromJson(profile.toRecord().toJson());
    final restored = BusinessTaxProfile.fromRecords([stored]);
    expect(restored, isNotNull);
    expect(restored!.province, 'ON');
    expect(restored.businessName, 'Test Contractor');
    expect(restored.suggestedBasisPoints, 1300);

    const unsure = BusinessTaxProfile(
      province: 'ON', registration: 'unsure');
    expect(unsure.suggestedBasisPoints, 0);
  });
}
