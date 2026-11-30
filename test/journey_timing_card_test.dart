import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flowcare_mobile/models/journey_timing_model.dart';
import 'package:flowcare_mobile/widgets/journey_timing_card.dart';

void main() {
  const timing = JourneyStepTiming(
    travelMinutes: 7,
    waitBeforeServiceMinutes: 5,
    serviceMinutes: 1,
    resultWaitMinutes: 19,
    actualServiceMinutes: 2,
  );
  testWidgets('waiting service shows all four planned times', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: JourneyStepTimingCard(timing: timing)),
      ),
    );
    for (final label in [
      'Di chuyển theo kế hoạch',
      'Chờ trước dịch vụ theo kế hoạch',
      'Thực hiện theo kế hoạch',
      'Chờ kết quả theo kế hoạch',
    ]) {
      expect(find.text(label), findsOneWidget);
    }
  });
  testWidgets('published result hides planned times and keeps actual times', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: JourneyStepTimingCard(timing: timing, showPlanned: false),
        ),
      ),
    );
    expect(find.byType(JourneyTravelHighlight), findsNothing);
    expect(find.textContaining('theo kế hoạch'), findsNothing);
    await tester.tap(find.text('Thời gian thực tế đã ghi nhận'));
    await tester.pumpAndSettle();
    expect(find.text('Thực hiện thực tế'), findsOneWidget);
    expect(find.text('2 phút'), findsOneWidget);
  });
}
