import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:flowcare_mobile/main.dart';
import 'package:flowcare_mobile/core/network/api_client.dart';
import 'package:flowcare_mobile/models/encounter_summary_model.dart';
import 'package:flowcare_mobile/providers/auth_provider.dart';
import 'package:flowcare_mobile/providers/home_provider.dart';
import 'package:flowcare_mobile/screens/auth/login_screen.dart';
import 'package:flowcare_mobile/screens/route/route_screen.dart';
import 'package:flowcare_mobile/services/patient_session_service.dart';

import 'fixtures/journey_fixtures.dart';
import 'home_journey_provider_test.dart'
    show fakeHome, FakeEncounters, FakeRealtime;
import 'patient_auth_test.dart' show FakePatientAuth;
import 'route_optimization_widget_test.dart' show FakeOptimization;

void main() {
  setUp(() {
    PatientSessionService().bindPatient(
      patientId: 'patient',
      userName: 'patient.test',
    );
    ApiClient.setAuthToken(null);
  });
  tearDown(() {
    PatientSessionService().clearSession();
    ApiClient.setAuthToken(null);
    ApiClient.onUnauthorized = null;
  });

  Future<({HomeProvider home, FakeEncounters encounters})> showRoute(
    WidgetTester tester, {
    bool called = false,
    double textScale = 1,
  }) async {
    final encounters = FakeEncounters()
      ..summary = summaryFixture(status: 'InQueue', queueStatus: 'Waiting')
      ..plan = null;
    final home = fakeHome(encounters: encounters);
    addTearDown(home.dispose);
    await home.loadHomeData();
    if (called) {
      encounters.summary = summaryFixture(
        status: 'InQueue',
        queueStatus: 'Called',
      );
      await home.refreshJourney();
      expect(home.unreadNoticeCount, greaterThan(0));
    }
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        // Match production: the Navigator is ABOVE this patient-scoped provider.
        home: ChangeNotifierProvider<HomeProvider>.value(
          value: home,
          child: const RouteScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return (home: home, encounters: encounters);
  }

  Future<void> openSheet(WidgetTester tester) async {
    await tester.tap(find.byTooltip('Thông báo lượt khám'));
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsOneWidget);
    expect(find.text('Thông báo lượt khám'), findsOneWidget);
    expect(tester.takeException(), isNull);
  }

  testWidgets(
    'notifications open from a provider below the navigator without ProviderNotFound',
    (tester) async {
      await showRoute(tester);
      await openSheet(tester);
      expect(find.textContaining('Chưa có thông báo mới'), findsOneWidget);
    },
  );

  testWidgets(
    'the sheet marks notices read and listens to the current patient instance',
    (tester) async {
      final fixture = await showRoute(tester, called: true);
      final calledMessage = fixture.home.notices.first.message;
      await openSheet(tester);
      expect(find.text(calledMessage), findsOneWidget);
      expect(fixture.home.unreadNoticeCount, 0);

      fixture.encounters.summary = summaryFixture(
        status: 'InQueue',
        queueStatus: 'InProgress',
      );
      await fixture.home.refreshJourney();
      await tester.pumpAndSettle();
      expect(find.text(fixture.home.notices.first.message), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'closing and reopening a sheet never disposes its shared HomeProvider',
    (tester) async {
      final fixture = await showRoute(tester, called: true);
      await openSheet(tester);
      Navigator.of(tester.element(find.byType(BottomSheet))).pop();
      await tester.pumpAndSettle();
      expect(find.byType(BottomSheet), findsNothing);
      var changes = 0;
      void listener() => changes++;
      fixture.home.addListener(listener);
      fixture.home.markNoticesRead();
      fixture.home.removeListener(listener);
      expect(changes, greaterThan(0));
      await openSheet(tester);
      expect(find.text(fixture.home.notices.first.message), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('notification content fits a narrow screen with large text', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await showRoute(tester, called: true, textScale: 1.5);
    await openSheet(tester);
    expect(find.byType(ListTile), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  for (final replaced in [false, true]) {
    testWidgets(
      replaced
          ? 'an old notification cannot open a replacement offer'
          : 'tapping the offer notice opens that offer for review',
      (tester) async {
        ApiClient.setAuthToken('token');
        final realtime = FakeRealtime();
        final optimization = FakeOptimization();
        addTearDown(optimization.close);
        const id = 'visit';
        final home = fakeHome(
          encounters: FakeEncounters()
            ..summary = summaryFixture(status: 'InProgress', encounterId: id),
          realtime: realtime,
        );
        addTearDown(home.dispose);
        await home.loadHomeData();
        final visit = home.encounterSummary!.encounterId;
        optimization
          ..encounterId = visit
          ..activePlanId = home.journey?.plan?.id;
        home.startUpdates();
        await tester.pumpWidget(
          MaterialApp(
            home: ChangeNotifierProvider<HomeProvider>.value(
              value: home,
              child: RouteScreen(optimizationService: optimization),
            ),
          ),
        );
        await tester.pumpAndSettle();
        realtime.callback!.call('RouteOfferAvailable', {
          'encounterId': visit,
          'id': 'proposal',
          'offer': {'savedMinutes': 12},
        });
        realtime.callback!.call('NotificationReceived', {
          'encounterId': visit,
          'type': 'RouteOfferAvailable',
          'payloadJson': '{"planId":"proposal","savedMinutes":12}',
        });
        expect(home.notices.length, 1);
        if (replaced) optimization.proposalId = 'replacement';
        await openSheet(tester);
        await tester.tap(find.text('Có lộ trình nhanh hơn khoảng 12 phút'));
        await tester.pumpAndSettle();
        expect(optimization.calls, 0);
        if (replaced) {
          expect(find.text('Chấp nhận đề xuất'), findsNothing);
          expect(
            find.textContaining('trong thông báo đã hết hiệu lực'),
            findsOneWidget,
          );
        } else {
          expect(find.text('Dự kiến tiết kiệm 12 phút.'), findsOneWidget);
          expect(find.text('Chấp nhận đề xuất'), findsOneWidget);
        }
        home.stopUpdates();
      },
    );
  }

  testWidgets(
    'PaymentSuccess server notification shows payment message and deduplicates local notice',
    (tester) async {
      ApiClient.setAuthToken('token');
      final realtime = FakeRealtime();
      final home = fakeHome(
        encounters: FakeEncounters()
          ..summary = summaryFixture(
            status: 'InProgress',
            encounterId: 'visit',
          ),
        realtime: realtime,
      );
      addTearDown(home.dispose);
      await home.loadHomeData();
      final visit = home.encounterSummary!.encounterId;
      home.startUpdates();

      realtime.callback!.call('NotificationReceived', {
        'id': 'notif-1',
        'encounterId': visit,
        'type': 'PaymentSuccess',
        'message': 'Đã chuyển tiền thành công 16.000 ₫ qua PayOS.',
        'payloadJson': '{"referenceId":"order-urine","orderCode":123}',
      });
      expect(home.notices, hasLength(1));
      expect(
        home.notices.single.message,
        'Đã chuyển tiền thành công 16.000 ₫ qua PayOS.',
      );

      home.addPaymentSuccessNotice(
        encounterId: visit,
        orderId: 'order-urine',
        message:
            'Đã chuyển tiền thành công 16.000 ₫ cho Tổng phân tích nước tiểu.',
      );
      expect(home.notices, hasLength(1));
      expect(
        home.notices.single.message,
        'Đã chuyển tiền thành công 16.000 ₫ cho Tổng phân tích nước tiểu.',
      );
      home.stopUpdates();
    },
  );

  testWidgets('Mobile loads payment confirmations missed while disconnected', (
    tester,
  ) async {
    ApiClient.setAuthToken('token');
    final encounters = FakeEncounters()
      ..summary = summaryFixture(status: 'InProgress', encounterId: 'visit');
    final home = fakeHome(encounters: encounters, realtime: FakeRealtime());
    addTearDown(home.dispose);
    await home.loadHomeData();
    final visit = home.encounterSummary!.encounterId;
    encounters.notifications = [
      {
        'id': 'payment-history',
        'encounterId': visit,
        'type': 'PaymentSuccess',
        'message': 'Đã chuyển tiền thành công qua PayOS.',
        'payloadJson': '{"referenceId":"order-urine"}',
      },
    ];
    home.startUpdates();
    await tester.pump();
    expect(home.notices.single.key, 'payment:$visit:order-urine');
    expect(home.unreadNoticeCount, 1);
    home.markNoticesRead();
    await home.refreshJourney();
    await tester.pump();
    expect(home.notices, hasLength(1));
    expect(home.unreadNoticeCount, 0);
    home.stopUpdates();
  });

  testWidgets(
    'logout removes the notification sheet with the old patient providers',
    (tester) async {
      PatientSessionService().clearSession();
      await tester.pumpWidget(FlowCareApp(authService: FakePatientAuth()));
      final auth = tester
          .element(find.byType(LoginScreen))
          .read<AuthProvider>();
      await auth.login('patient.test', 'test-only');
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Thông báo'));
      await tester.pumpAndSettle();
      expect(find.byType(BottomSheet), findsOneWidget);
      expect(tester.takeException(), isNull);
      auth.logout();
      await tester.pumpAndSettle();
      expect(find.byType(LoginScreen), findsOneWidget);
      expect(find.byType(BottomSheet), findsNothing);
      expect(find.text('Thông báo lượt khám'), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'emergency escalation shows only the emergency notice and prunes step notices',
    (tester) async {
      ApiClient.setAuthToken('token');
      const emergencyText =
          'Lượt khám của bạn đã được chuyển sang cấp cứu. Vui lòng làm theo hướng dẫn trực tiếp của nhân viên y tế.';

      final encounters = _EmergencyCapableEncounters()
        ..summary = EncounterSummaryModel(
          encounterId: 'patient',
          patientName: 'Bệnh nhân kiểm thử',
          encounterStatus: 'InProgress',
          isEmergency: false,
          queueStatus: 'InProgress',
          roomName: 'Phòng Khám Sản 05',
          doctorName: 'Võ Thị Kim Loan',
          queueNumber: 17,
          checkInTime: DateTime.parse('2026-12-09T00:46:00+07:00'),
          nursingIntake: NursingIntakeProgressModel(
            vitalSignsRecordedAt: DateTime.parse('2026-12-09T15:00:00+07:00'),
          ),
        )
        ..plan = null;
      final realtime = FakeRealtime();
      final home = fakeHome(encounters: encounters, realtime: realtime);
      addTearDown(home.dispose);
      await home.loadHomeData();
      home.startUpdates();

      // Simulate earlier journey-change notices before escalation.
      encounters.summary = EncounterSummaryModel(
        encounterId: 'patient',
        patientName: 'Bệnh nhân kiểm thử',
        encounterStatus: 'InProgress',
        isEmergency: false,
        queueStatus: 'Called',
        roomName: 'Phòng Khám Sản 05',
        doctorName: 'Võ Thị Kim Loan',
        queueNumber: 17,
        checkInTime: DateTime.parse('2026-12-09T00:46:00+07:00'),
        nursingIntake: NursingIntakeProgressModel(
          vitalSignsRecordedAt: DateTime.parse('2026-12-09T15:00:00+07:00'),
        ),
      );
      await home.refreshJourney();
      expect(home.notices, isNotEmpty);

      // Staff escalates to emergency: queue ticket becomes Skipped, isEmergency = true,
      // server sends EmergencyEscalated notification and inbox also contains it.
      encounters.summary = EncounterSummaryModel(
        encounterId: 'patient',
        patientName: 'Bệnh nhân kiểm thử',
        encounterStatus: 'InProgress',
        isEmergency: true,
        queueStatus: 'Skipped',
        roomName: 'Phòng Khám Sản 05',
        doctorName: 'Võ Thị Kim Loan',
        queueNumber: 17,
        checkInTime: DateTime.parse('2026-12-09T00:46:00+07:00'),
        nursingIntake: NursingIntakeProgressModel(
          vitalSignsRecordedAt: DateTime.parse('2026-12-09T15:00:00+07:00'),
        ),
      );
      realtime.callback?.call('NotificationReceived', {
        'id': 'notif-emergency',
        'encounterId': 'patient',
        'type': 'EmergencyEscalated',
        'title': 'Chuyển cấp cứu',
        'message': emergencyText,
        'isRead': false,
        'createdAt': '2026-12-09T15:02:33+07:00',
      });
      await tester.pump(const Duration(milliseconds: 250));

      expect(home.notices, hasLength(1));
      expect(home.notices.single.message, emergencyText);
      home.stopUpdates();
    },
  );
}

class _EmergencyCapableEncounters extends FakeEncounters {
  @override
  Future<EncounterSummaryModel?> getEncounterStatusSummary(
    String encounterId,
  ) async => summary;
}
