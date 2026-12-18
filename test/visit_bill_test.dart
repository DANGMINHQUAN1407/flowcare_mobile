import 'package:flowcare_mobile/models/visit_summary_model.dart';
import 'package:flowcare_mobile/widgets/visit_summary_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Map<String, dynamic> fee(Object purpose, String name, int due, int paid) => {
    'purpose': purpose,
    'description': name,
    'amountDue': due,
    'amountPaid': paid,
  };

  testWidgets(
    'History excludes the 45000 prescription but keeps medication instructions',
    (tester) async {
      final visit = VisitSummaryModel.fromJson({
        'encounterId': 'visit',
        'prescriptions': [
          {'medicationName': 'Thuốc A'},
        ],
        'payment': {
          'totalDue': 95000,
          'totalPaid': 50000,
          'totalOutstanding': 45000,
          'items': [
            fee('Consultation', 'Khám thai', 10000, 10000),
            fee('PreExamOrder', 'Xét nghiệm', 10000, 10000),
            for (var i = 1; i <= 3; i++)
              fee('MedicalOrder', 'CLS $i', 10000, 10000),
            fee('Prescription', 'Tiền thuốc', 45000, 0),
          ],
        },
      });
      expect(visit.bill!.total, 50000);
      expect(visit.bill!.paid, 50000);
      expect(visit.bill!.outstanding, 0);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: VisitSummaryCard(
                encounterId: 'visit',
                refreshToken: null,
                load: (_) async => visit,
                download: (_, _) => throw UnimplementedError(),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('50.000'), findsNWidgets(2));
      await tester.tap(find.text('Chi tiết các khoản phí (5)'));
      await tester.pumpAndSettle();
      expect(find.text('Khám thai'), findsOneWidget);
      expect(find.text('Tiền thuốc'), findsNothing);
      expect(find.textContaining('45.000'), findsNothing);
      expect(find.text('Thuốc A'), findsOneWidget);
    },
  );
  test('Paid medication does not offset unpaid CLS', () {
    final bill = VisitBill.fromPayment({
      'items': [
        fee(0, 'Khám', 10000, 10000),
        fee(1, 'CLS', 10000, 0),
        fee(2, 'CLS khác', 10000, 10000),
        fee(3, 'Tiền thuốc', 45000, 45000),
      ],
    })!;
    expect(bill.total, 30000);
    expect(bill.paid, 20000);
    expect(bill.outstanding, 10000);
  });
}
