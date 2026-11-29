import 'package:flutter_test/flutter_test.dart';
import 'package:android_app_foundation/android_app_foundation.dart';
import 'package:tradesman_pro/billing_page.dart';

void main() {
  WorkRecord record(String id, String kind, Map<String, dynamic> data) =>
      WorkRecord(
        id: id, kind: kind, data: data,
        updatedAt: DateTime.utc(2026, 11, 29));

  test('separate deposits and progress receipts reconcile once', () {
    final received = [
      record('p1', 'payment', {
        'quoteId': 'quote_a', 'amountCents': 200000, 'paymentType': 'Deposit'}),
      record('p2', 'payment', {
        'quoteId': 'quote_a', 'amountCents': 250000,
        'paymentType': 'Progress payment'}),
      record('p3', 'payment', {
        'quoteId': 'quote_b', 'amountCents': 900000}),
    ];
    expect(BillingMath.receivedCents(received, [], 'quote_a'), 450000);
    expect(BillingMath.remainingCents(800000, 450000), 350000);
    expect(BillingMath.paymentStatus(800000, 450000), 'Partially paid');
  });

  test('voids exclude exactly the selected entry without erasing history', () {
    final rows = [
      record('a', 'payment', {'quoteId': 'q', 'amountCents': 20000}),
      record('b', 'payment', {'quoteId': 'q', 'amountCents': 50000}),
    ];
    final voids = [
      record('void_a', 'payment_void', {'quoteId': 'q', 'paymentId': 'a'}),
    ];
    expect(BillingMath.receivedCents(rows, voids, 'q'), 50000);
    expect(BillingMath.receivedCents(rows, [], 'q'), 70000);
  });

  test('derived status never silently certifies legacy paid flag', () {
    expect(BillingMath.paymentStatus(10000, 0), 'Unpaid');
    expect(BillingMath.paymentStatus(10000, 10000), 'Paid');
    expect(BillingMath.paymentStatus(10000, 12000), 'Overpaid - review');
    expect(BillingMath.paymentStatus(10000, 0, legacyStatus: 'Paid'),
        'Previously marked paid - verify');
  });
}
