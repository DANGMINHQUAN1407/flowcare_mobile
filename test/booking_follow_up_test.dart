import 'dart:convert';

import 'package:flowcare_mobile/core/network/api_client.dart';
import 'package:flowcare_mobile/core/network/api_exceptions.dart';
import 'package:flowcare_mobile/models/follow_up_order_model.dart';
import 'package:flowcare_mobile/providers/booking_provider.dart';
import 'package:flowcare_mobile/screens/booking/booking_screen.dart';
import 'package:flowcare_mobile/services/appointment_service.dart';
import 'package:flowcare_mobile/services/encounter_service.dart';
import 'package:flowcare_mobile/services/follow_up_service.dart';
import 'package:flowcare_mobile/services/patient_service.dart';
import 'package:flowcare_mobile/services/patient_session_service.dart';
import 'package:flowcare_mobile/services/service_type_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';

const serviceId = '11111111-1111-1111-1111-111111111111';
const orderId = '22222222-2222-2222-2222-222222222222';
const patientId = '33333333-3333-3333-3333-333333333333';
const encounterId = '44444444-4444-4444-4444-444444444444';
const doctorId = '55555555-5555-5555-5555-555555555555';
const imagingId = '66666666-6666-6666-6666-666666666666';

void main() {
  final session = PatientSessionService();
  setUp(() {
    session.bindPatient(patientId: patientId, userName: '0901234567');
    ApiClient.setAuthToken('patient-token');
  });
  tearDown(() {
    session.clearSession();
    ApiClient.setAuthToken(null);
  });

  BookingProvider booking({
    required List<Map<String, Object>> orders,
    required String encounterStatus,
    required List<Map<String, dynamic>> booked,
  }) {
    final start = BookingProvider.defaultBookingDate.add(
      const Duration(hours: 9),
    );
    final client = ApiClient(
      baseUrl: 'http://test/api/v1',
      client: MockClient((request) async {
        final path = request.url.path;
        final Object data;
        switch (path) {
          case '/api/v1/patients/me':
            data = {
              'id': patientId,
              'fullName': 'Bệnh nhân mẫu',
              'phone': '0901234567',
            };
          case '/api/v1/follow-up-orders/patient/$patientId':
            data = orders;
          case '/api/v1/patients/me/encounters':
            data = [
              {'encounterId': encounterId, 'encounterStatus': encounterStatus},
            ];
          case '/api/v1/patients/me/encounters/$encounterId/visit-summary':
            data = {'encounterId': encounterId, 'plan': 'Lời dặn đã lưu'};
          case '/api/v1/services':
            data = [
              {
                'id': '00000000-0000-0000-0000-000000000000',
                'name': 'Không hợp lệ',
              },
              {
                'id': serviceId,
                'name': 'Khám thai',
                'serviceType': 'Consultation',
              },
              {
                'id': imagingId,
                'name': 'Siêu âm hình thái thai',
                'serviceType': 'Imaging',
              },
            ];
          case '/api/v1/appointments/slots':
            expect(request.url.queryParameters['serviceId'], serviceId);
            data = [
              {
                'timeRange': '09:00 - 10:00',
                'startTime': start.toIso8601String(),
                'endTime': start
                    .add(const Duration(hours: 1))
                    .toIso8601String(),
                'isAvailable': true,
              },
            ];
          case '/api/v1/appointments':
            booked.add(jsonDecode(request.body) as Map<String, dynamic>);
            data = {
              'id': 'appointment',
              'status': 'Confirmed',
              'scheduledTime': start.toIso8601String(),
            };
          default:
            throw StateError('Unexpected request: $path');
        }
        return http.Response(
          jsonEncode({'success': true, 'data': data}),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }),
    );
    final provider = BookingProvider(
      appointmentService: AppointmentService(apiClient: client),
      patientService: PatientService(apiClient: client),
      serviceTypeService: ServiceTypeService(apiClient: client),
      followUpService: FollowUpService(apiClient: client),
      encounterService: EncounterService(apiClient: client),
    );
    addTearDown(provider.dispose);
    return provider;
  }

  final order = <String, Object>{
    'id': orderId,
    'patientId': patientId,
    'encounterId': encounterId,
    'originalDoctorId': doctorId,
    'targetDate': BookingProvider.defaultBookingDate.toIso8601String(),
    'isBooked': false,
  };

  test('new patient can book normally and cannot enter follow-up', () async {
    final booked = <Map<String, dynamic>>[];
    final provider = booking(orders: [], encounterStatus: '', booked: booked);
    await provider.initBooking();

    expect(provider.errorMessage, isNull);
    expect(provider.slotsErrorMessage, isNull);
    expect(provider.pendingFollowUpOrders, isEmpty);
    expect(provider.setupFollowUpFromOrder(orderId), isFalse);
    expect(provider.isFollowUp, isFalse);
    provider.selectSlot(provider.availableSlots.single);
    expect(await provider.submitBooking(), isTrue);
    expect(booked.single['serviceId'], serviceId);
    expect(booked.single.containsKey('followUpOrderId'), isFalse);
  });

  test(
    'excludes orders from an active visit, another patient or a used order',
    () async {
      final active = booking(
        orders: [order],
        encounterStatus: 'InQueue',
        booked: [],
      );
      await active.initBooking();
      expect(active.pendingFollowUpOrders, isEmpty);
      expect(await active.openFollowUp(orderId), isFalse);

      final completed = booking(
        orders: [
          {...order, 'patientId': 'different patient'},
          {...order, 'isBooked': true},
        ],
        encounterStatus: 'Completed',
        booked: [],
      );
      await completed.initBooking();
      expect(completed.pendingFollowUpOrders, isEmpty);
    },
  );

  test('only the doctor order from a completed visit can be booked', () async {
    final booked = <Map<String, dynamic>>[];
    final provider = booking(
      orders: [order],
      encounterStatus: 'Finalized',
      booked: booked,
    );
    await provider.initBooking();
    expect(provider.errorMessage, isNull);
    expect(provider.followUpError, isNull);
    expect(provider.pendingFollowUpOrders.single.id, orderId);
    expect(provider.setupFollowUpFromOrder('unknown order'), isFalse);

    provider.selectSlot(provider.availableSlots.single);
    expect(provider.setupFollowUpFromOrder(orderId), isTrue);
    expect(await provider.loadFollowUpVisitAdvice(orderId), 'Lời dặn đã lưu');
    await expectLater(
      provider.loadFollowUpVisitAdvice('another-order'),
      throwsA(isA<SessionChangedException>()),
    );
    expect(provider.selectedSlot, isNull);
    await provider.retrySlots();
    provider.selectSlot(provider.availableSlots.single);
    expect(await provider.submitBooking(), isTrue);
    expect(booked.single['followUpOrderId'], orderId);
    expect(booked.single['doctorId'], doctorId);
    expect(provider.pendingFollowUpOrders, isEmpty);
  });

  testWidgets(
    'Follow-up shows appointment details and opens the saved care advice',
    (tester) async {
      final provider = booking(
        orders: [
          {
            ...order,
            'notes': 'Mang theo phiếu cận lâm sàng',
            'preExamServiceIds': [imagingId],
          },
        ],
        encounterStatus: 'Finalized',
        booked: [],
      );
      await provider.initBooking();
      expect(provider.setupFollowUpFromOrder(orderId), isTrue);
      await provider.retrySlots();
      await tester.pumpWidget(
        ChangeNotifierProvider<BookingProvider>.value(
          value: provider,
          child: const MaterialApp(home: BookingScreen()),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('Ngày bác sĩ hẹn'), findsOneWidget);
      expect(find.text('Mang theo phiếu cận lâm sàng'), findsOneWidget);
      expect(find.text('Siêu âm hình thái thai'), findsOneWidget);
      expect(find.textContaining('Chẩn đoán trước'), findsNothing);
      final advice = find.text('Lời dặn về chăm sóc và ăn uống');
      await tester.ensureVisible(advice);
      await tester.tap(advice);
      await tester.pumpAndSettle();
      expect(find.text('Lời dặn đã lưu'), findsOneWidget);
    },
  );

  test(
    'FollowUpOrderModel extracts [Giờ hẹn: HH:mm] and preserves clean notes',
    () {
      final parsed = FollowUpOrderModel.fromJson({
        ...order,
        'notes': '[Giờ hẹn: 8:30]\nNhịn ăn sáng trước siêu âm',
        'targetDate': '2026-11-19',
      });
      expect(parsed.targetTime, '08:30');
      expect(parsed.notes, 'Nhịn ăn sáng trước siêu âm');
      expect(
        parsed.scheduledHospitalUtcTime().toIso8601String(),
        '2026-11-19T01:30:00.000Z',
      );
    },
  );

  test(
    'FollowUpOrderModel parses BE TimeOnly targetTime (HH:mm:ss) and targetAt',
    () {
      final withTargetTime = FollowUpOrderModel.fromJson({
        ...order,
        'targetDate': '2026-12-02',
        'targetTime': '14:30:00',
        'targetAt': '2026-12-02T14:30:00+07:00',
        'notes': 'Uống nhiều nước trước khi siêu âm',
      });
      expect(withTargetTime.targetTime, '14:30');
      expect(withTargetTime.targetAt, isNotNull);
      expect(withTargetTime.notes, 'Uống nhiều nước trước khi siêu âm');
      expect(
        withTargetTime.scheduledHospitalUtcTime().toIso8601String(),
        '2026-12-02T07:30:00.000Z',
      );

      final fromTargetAtOnly = FollowUpOrderModel.fromJson({
        ...order,
        'targetDate': '2026-12-02',
        'targetTime': null,
        'targetAt': '2026-12-02T07:30:00Z',
      });
      expect(fromTargetAtOnly.targetTime, '14:30');
      expect(
        fromTargetAtOnly.scheduledHospitalUtcTime().toIso8601String(),
        '2026-12-02T07:30:00.000Z',
      );
    },
  );

  testWidgets(
    'Narrow 360dp phone shows no overflow on booking switcher and follow-up mode reviews without date/slot pickers',
    (tester) async {
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final booked = <Map<String, dynamic>>[];
      final target = BookingProvider.defaultBookingDate;
      final dateParam =
          '${target.year}-${target.month.toString().padLeft(2, '0')}-${target.day.toString().padLeft(2, '0')}';
      final provider = booking(
        orders: [
          {
            ...order,
            'targetDate': dateParam,
            'notes': '[Giờ hẹn: 09:30]\nMang theo phiếu cận lâm sàng',
            'preExamServiceIds': [imagingId],
          },
        ],
        encounterStatus: 'Finalized',
        booked: booked,
      );
      await provider.initBooking();

      await tester.pumpWidget(
        ChangeNotifierProvider<BookingProvider>.value(
          value: provider,
          child: const MaterialApp(home: BookingScreen()),
        ),
      );
      await tester.pumpAndSettle();

      // Mode switcher in new-booking mode must not overflow at 360dp width
      expect(tester.takeException(), isNull);
      expect(find.text('Đặt lịch khám trực tuyến'), findsOneWidget);
      expect(find.text('Khám thai'), findsWidgets);
      expect(find.text('Khám phụ khoa'), findsOneWidget);
      expect(find.text('Sản - Phụ khoa khác'), findsNothing);

      provider.setSelectedCategory('other');
      expect(provider.selectedCategory, 'prenatal');
      provider.setSelectedCategory('gynecology');
      expect(provider.selectedCategory, 'gynecology');
      provider.setSelectedCategory('prenatal');
      expect(provider.selectedCategory, 'prenatal');
      await tester.pumpAndSettle();

      // Tap "Tái khám theo hẹn" -> enters follow-up review screen (NOT time-slot wizard)
      await tester.tap(find.text('Tái khám theo hẹn'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      expect(find.text('Đặt lịch khám trực tuyến'), findsNothing);
      expect(find.text('Tái khám theo hẹn'), findsWidgets);
      expect(find.text('Chọn khung giờ khám'), findsNothing);
      expect(find.text('Thời gian'), findsNothing);
      expect(find.textContaining('Ngày bác sĩ hẹn: 09:30'), findsOneWidget);
      expect(find.text('Siêu âm hình thái thai'), findsOneWidget);
      expect(find.text('Mang theo phiếu cận lâm sàng'), findsOneWidget);
      expect(find.text('Xác nhận lịch tái khám'), findsOneWidget);

      // 1-tap follow-up confirmation works without picking any time slot
      expect(provider.selectedSlot, isNull);
      expect(provider.canSubmit, isTrue);
      expect(await provider.submitBooking(), isTrue);
      final expectedUtc = DateTime.utc(
        target.year,
        target.month,
        target.day,
        9,
        30,
      ).subtract(const Duration(hours: 7)).toIso8601String();
      expect(booked.single['scheduledTime'], expectedUtc);
      expect(booked.single['followUpOrderId'], orderId);

      await tester.pumpAndSettle();
      expect(find.text('Xác nhận lịch tái khám thành công!'), findsOneWidget);
    },
  );

  testWidgets(
    'Leaving Booking tab after completing booking and returning starts fresh at Step 1 with cleared notes and category',
    (tester) async {
      final booked = <Map<String, dynamic>>[];
      final provider = booking(
        orders: const [],
        encounterStatus: 'Completed',
        booked: booked,
      );
      await provider.initBooking();

      var visible = true;
      late StateSetter updateVisibility;

      await tester.pumpWidget(
        ChangeNotifierProvider<BookingProvider>.value(
          value: provider,
          child: MaterialApp(
            home: StatefulBuilder(
              builder: (context, setState) {
                updateVisibility = setState;
                return BookingScreen(isVisible: visible);
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Step 1: pick gynecology and advance to Step 2
      await tester.tap(find.text('Khám phụ khoa'));
      await tester.pumpAndSettle();
      expect(provider.selectedCategory, 'gynecology');

      final step1Next = find.text('Tiếp tục: Chọn thời gian khám');
      await tester.ensureVisible(step1Next);
      await tester.tap(step1Next);
      await tester.pumpAndSettle();

      // Step 2: pick slot and advance to Step 3
      final slotChip = find.text('09:00 - 10:00');
      await tester.ensureVisible(slotChip);
      await tester.tap(slotChip);
      await tester.pumpAndSettle();

      final step2Next = find.text('Tiếp tục: Xem xác nhận');
      await tester.ensureVisible(step2Next);
      await tester.tap(step2Next);
      await tester.pumpAndSettle();

      // Step 3: enter clinical notes and submit
      expect(find.text('Tóm tắt thông tin đặt hẹn'), findsOneWidget);
      final notesField = find.byType(TextFormField).first;
      await tester.ensureVisible(notesField);
      await tester.enterText(notesField, 'Thử nghiệm');
      await tester.pumpAndSettle();

      expect(await provider.submitBooking(), isTrue);
      await tester.pumpAndSettle();
      expect(find.text('Về trang chủ'), findsOneWidget);

      // Leave Booking tab (resets completed booking) and return to Booking tab
      provider.resetBooking();
      updateVisibility(() => visible = false);
      await tester.pumpAndSettle();

      await provider.initBooking();
      updateVisibility(() => visible = true);
      await tester.pumpAndSettle();

      // Must be back on Step 1 with default category and cleared notes
      expect(find.text('Chọn nhóm dịch vụ khám'), findsOneWidget);
      expect(find.text('Tóm tắt thông tin đặt hẹn'), findsNothing);
      expect(provider.selectedCategory, 'prenatal');
      expect(provider.clinicalNotes, isNull);

      // Navigate back to Step 3 to verify TextEditingController was also cleared
      final step1NextAgain = find.text('Tiếp tục: Chọn thời gian khám');
      await tester.ensureVisible(step1NextAgain);
      await tester.tap(step1NextAgain);
      await tester.pumpAndSettle();

      final slotChipAgain = find.text('09:00 - 10:00');
      await tester.ensureVisible(slotChipAgain);
      await tester.tap(slotChipAgain);
      await tester.pumpAndSettle();

      final step2NextAgain = find.text('Tiếp tục: Xem xác nhận');
      await tester.ensureVisible(step2NextAgain);
      await tester.tap(step2NextAgain);
      await tester.pumpAndSettle();

      expect(find.text('Thử nghiệm'), findsNothing);
    },
  );

  test(
    'filters booking services by examType, isActive, and OB/GYN department like Web',
    () async {
      final start = BookingProvider.defaultBookingDate.add(
        const Duration(hours: 9),
      );
      final client = ApiClient(
        baseUrl: 'http://test/api/v1',
        client: MockClient((request) async {
          final Object data;
          switch (request.url.path) {
            case '/api/v1/patients/me':
              data = {
                'id': patientId,
                'fullName': 'Bệnh nhân mẫu',
                'phone': '0901234567',
              };
            case '/api/v1/follow-up-orders/patient/$patientId':
              data = <Object>[];
            case '/api/v1/patients/me/encounters':
              data = <Object>[];
            case '/api/v1/services':
              data = [
                {
                  'id': 'p1',
                  'code': 'PRENATAL_PERIODIC',
                  'name': 'Khám thai định kỳ',
                  'serviceType': 'Consultation',
                  'examType': 'Prenatal',
                  'defaultDepartmentId': 'dept-ob',
                  'isActive': true,
                },
                {
                  'id': 'p2',
                  'code': 'PRENATAL_FIRST',
                  'name': 'Khám thai lần đầu',
                  'serviceType': 'Consultation',
                  'examType': 'Prenatal',
                  'defaultDepartmentId': 'dept-ob',
                  'isActive': true,
                },
                {
                  'id': 'p3',
                  'code': 'PRENATAL_HIGH_RISK',
                  'name': 'Khám thai nguy cơ cao',
                  'serviceType': 'Consultation',
                  'examType': 'Prenatal',
                  'defaultDepartmentId': 'dept-ob',
                  'isActive': true,
                },
                {
                  'id': 'gen1',
                  'code': 'POSTPARTUM',
                  'name': 'Khám hậu sản',
                  'serviceType': 'Consultation',
                  'examType': 'GeneralObGyn',
                  'defaultDepartmentId': 'dept-ob',
                  'isActive': true,
                },
                {
                  'id': 'gen2',
                  'code': 'PRECONCEPTION',
                  'name': 'Khám và tư vấn tiền thai',
                  'serviceType': 'Consultation',
                  'examType': 'GeneralObGyn',
                  'defaultDepartmentId': 'dept-ob',
                  'isActive': true,
                },
                {
                  'id': 'g1',
                  'code': 'GYN_INFERTILITY',
                  'name': 'Khám hiếm muộn - vô sinh',
                  'serviceType': 'Consultation',
                  'examType': 'Gynecology',
                  'defaultDepartmentId': 'dept-ob',
                  'isActive': true,
                },
                {
                  'id': 'g2',
                  'code': 'GYN_CHECKUP',
                  'name': 'Khám phụ khoa',
                  'serviceType': 'Consultation',
                  'examType': 'Gynecology',
                  'defaultDepartmentId': 'dept-ob',
                  'isActive': true,
                },
                {
                  'id': 'g3',
                  'code': 'GYN_BREAST',
                  'name': 'Khám tuyến vú',
                  'serviceType': 'Consultation',
                  'examType': 'Gynecology',
                  'defaultDepartmentId': 'dept-ob',
                  'isActive': true,
                },
                {
                  'id': 'g4',
                  'code': 'GYN_FAMILY_PLANNING',
                  'name': 'Khám và tư vấn kế hoạch hóa gia đình',
                  'serviceType': 'Consultation',
                  'examType': 'Gynecology',
                  'defaultDepartmentId': 'dept-ob',
                  'isActive': true,
                },
                {
                  'id': 'shared',
                  'code': 'OB_CHECKUP',
                  'name': 'Khám chuyên khoa Sản - Phụ khoa',
                  'serviceType': 'Consultation',
                  'examType': null,
                  'defaultDepartmentId': 'dept-ob',
                  'isActive': true,
                },
                {
                  'id': 'er',
                  'code': 'OB_EMERGENCY',
                  'name': 'Cấp cứu sản khoa',
                  'serviceType': 'Consultation',
                  'examType': 'ObstetricEmergency',
                  'defaultDepartmentId': 'dept-er',
                  'isActive': true,
                },
                {
                  'id': 'gen_dept',
                  'code': 'GEN_CHECKUP',
                  'name': 'Khám tổng quát',
                  'serviceType': 'Consultation',
                  'examType': null,
                  'defaultDepartmentId': 'dept-gen',
                  'isActive': true,
                },
                {
                  'id': 'inactive',
                  'code': 'PRENATAL_OLD',
                  'name': 'Khám thai cũ',
                  'serviceType': 'Consultation',
                  'examType': 'Prenatal',
                  'defaultDepartmentId': 'dept-ob',
                  'isActive': false,
                },
              ];
            case '/api/v1/appointments/slots':
              data = [
                {
                  'timeRange': '09:00 - 10:00',
                  'startTime': start.toIso8601String(),
                  'endTime': start
                      .add(const Duration(hours: 1))
                      .toIso8601String(),
                  'isAvailable': true,
                },
              ];
            default:
              throw StateError('Unexpected request: ${request.url.path}');
          }
          return http.Response(
            jsonEncode({'success': true, 'data': data}),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }),
      );
      final provider = BookingProvider(
        appointmentService: AppointmentService(apiClient: client),
        patientService: PatientService(apiClient: client),
        serviceTypeService: ServiceTypeService(apiClient: client),
        followUpService: FollowUpService(apiClient: client),
        encounterService: EncounterService(apiClient: client),
      );
      addTearDown(provider.dispose);

      await provider.initBooking();
      expect(provider.selectedCategory, 'prenatal');
      expect(provider.filteredServices.map((s) => s.id).toList(), [
        'p1',
        'p2',
        'p3',
        'shared',
      ]);

      provider.setSelectedCategory('gynecology');
      expect(provider.filteredServices.map((s) => s.id).toList(), [
        'g1',
        'g2',
        'g3',
        'g4',
        'shared',
      ]);
    },
  );

  test(
    'follow-up selects original Gynecology service from order metadata or visit-summary instead of default Prenatal service',
    () async {
      final start = BookingProvider.defaultBookingDate.add(
        const Duration(hours: 9),
      );
      final booked = <Map<String, dynamic>>[];

      Future<BookingProvider> makeProvider({
        required List<Map<String, Object>> orders,
        required Map<String, Object?> visitSummary,
      }) async {
        final client = ApiClient(
          baseUrl: 'http://test/api/v1',
          client: MockClient((request) async {
            final Object data;
            switch (request.url.path) {
              case '/api/v1/patients/me':
                data = {
                  'id': patientId,
                  'fullName': 'Nguyễn Trần Duy',
                  'phone': '0908167222',
                };
              case '/api/v1/follow-up-orders/patient/$patientId':
                data = orders;
              case '/api/v1/patients/me/encounters':
                data = [
                  {'encounterId': encounterId, 'encounterStatus': 'Finalized'},
                ];
              case '/api/v1/patients/me/encounters/$encounterId/visit-summary':
                data = visitSummary;
              case '/api/v1/services':
                data = [
                  {
                    'id': 'prenatal-first',
                    'code': 'PRENATAL_FIRST',
                    'name': 'Khám thai định kỳ',
                    'serviceType': 'Consultation',
                    'examType': 'Prenatal',
                    'defaultDepartmentId': 'dept-ob',
                    'isActive': true,
                  },
                  {
                    'id': 'gyn-checkup',
                    'code': 'GYN_CHECKUP',
                    'name': 'Khám phụ khoa',
                    'serviceType': 'Consultation',
                    'examType': 'Gynecology',
                    'defaultDepartmentId': 'dept-ob',
                    'isActive': true,
                  },
                ];
              case '/api/v1/appointments/slots':
                data = [
                  {
                    'timeRange': '09:00 - 10:00',
                    'startTime': start.toIso8601String(),
                    'endTime': start
                        .add(const Duration(hours: 1))
                        .toIso8601String(),
                    'isAvailable': true,
                  },
                ];
              case '/api/v1/appointments':
                booked.add(jsonDecode(request.body) as Map<String, dynamic>);
                data = {
                  'id': 'followup-appt',
                  'status': 'Confirmed',
                  'scheduledTime': start.toIso8601String(),
                };
              default:
                throw StateError('Unexpected request: ${request.url.path}');
            }
            return http.Response(
              jsonEncode({'success': true, 'data': data}),
              200,
              headers: {'content-type': 'application/json; charset=utf-8'},
            );
          }),
        );
        final provider = BookingProvider(
          appointmentService: AppointmentService(apiClient: client),
          patientService: PatientService(apiClient: client),
          serviceTypeService: ServiceTypeService(apiClient: client),
          followUpService: FollowUpService(apiClient: client),
          encounterService: EncounterService(apiClient: client),
        );
        addTearDown(provider.dispose);
        await provider.initBooking();
        return provider;
      }

      // Case 1: follow-up order includes examType / serviceId directly
      final directProvider = await makeProvider(
        orders: [
          {...order, 'examType': 'Gynecology'},
        ],
        visitSummary: {'encounterId': encounterId, 'plan': 'Tái khám'},
      );
      expect(directProvider.selectedService?.id, 'prenatal-first');
      expect(await directProvider.openFollowUp(orderId), isTrue);
      expect(directProvider.selectedCategory, 'gynecology');
      expect(directProvider.selectedService?.id, 'gyn-checkup');
      expect(await directProvider.submitBooking(), isTrue);
      expect(booked.last['serviceId'], 'gyn-checkup');

      // Case 2: follow-up order omits serviceId & examType -> fallback to visit-summary Consultation item
      final summaryProvider = await makeProvider(
        orders: [order],
        visitSummary: {
          'encounterId': encounterId,
          'plan': 'Tái khám phụ khoa',
          'payment': {
            'totalDue': 10000,
            'totalPaid': 10000,
            'totalOutstanding': 0,
            'items': [
              {
                'purpose': 'Consultation',
                'description': 'Khám phụ khoa',
                'amountDue': 10000,
                'amountPaid': 10000,
                'isSettled': true,
              },
            ],
          },
        },
      );
      expect(summaryProvider.selectedService?.id, 'prenatal-first');
      expect(await summaryProvider.openFollowUp(orderId), isTrue);
      expect(summaryProvider.selectedCategory, 'gynecology');
      expect(summaryProvider.selectedService?.id, 'gyn-checkup');
      expect(await summaryProvider.submitBooking(), isTrue);
      expect(booked.last['serviceId'], 'gyn-checkup');
    },
  );
}
