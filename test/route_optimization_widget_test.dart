import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:flowcare_mobile/core/network/api_client.dart';
import 'package:flowcare_mobile/core/network/api_exceptions.dart';
import 'package:flowcare_mobile/models/paraclinical_plan_model.dart';
import 'package:flowcare_mobile/models/patient_journey_model.dart';
import 'package:flowcare_mobile/models/route_optimization_model.dart';
import 'package:flowcare_mobile/providers/home_provider.dart';
import 'package:flowcare_mobile/screens/route/route_screen.dart';
import 'package:flowcare_mobile/services/notification_service.dart';
import 'package:flowcare_mobile/services/patient_session_service.dart';
import 'package:flowcare_mobile/services/route_optimization_service.dart';
import 'package:flowcare_mobile/widgets/journey_next_stop.dart';
import 'package:flowcare_mobile/widgets/route_optimization_card.dart';

import 'fixtures/journey_fixtures.dart';
import 'home_journey_provider_test.dart' show fakeHome, FakeEncounters;

class FakeOptimization extends RouteOptimizationService {
  int calls = 0;
  int requests = 0;
  bool proposed = false;
  String? declinedReason;
  String proposalId = 'proposal';
  String encounterId = 'visit';
  String? activePlanId;
  DateTime? expiresAt;
  bool replaceOnAccept = false;
  final complete = Completer<ParaclinicalPlanModel>();
  @override
  Future<RouteOptimizationEligibility> decline(
    String id,
    String patient,
    String proposedPlanId,
    String reason,
  ) async {
    declinedReason = reason;
    proposed = true;
    return RouteOptimizationEligibility.fromJson({
      'canOptimize': false,
      'remainingOrders': 2,
    });
  }

  @override
  Future<RouteOptimizationEligibility> eligibility(
    String id,
    String patient,
  ) async => RouteOptimizationEligibility.fromJson({
    'canOptimize': !proposed,
    'remainingOrders': 2,
    'activePlanId': proposed ? 'proposal' : activePlanId,
    if (!proposed) 'proposedPlanId': proposalId,
    if (expiresAt != null) 'expiresAt': expiresAt!.toIso8601String(),
    if (!proposed) 'savedMinutes': 12,
    if (!proposed)
      'offer': {
        'id': proposalId,
        'encounterId': encounterId,
        'status': 'Proposed',
        'steps': [],
      },
  });

  @override
  Future<RouteOptimizationEligibility> requestOptimization(
    String id,
    String patient,
  ) {
    requests++;
    return eligibility(id, patient);
  }

  @override
  Future<ParaclinicalPlanModel> accept(
    String id,
    String patient,
    String proposedPlanId,
  ) async {
    calls++;
    if (replaceOnAccept) {
      proposalId = 'replacement';
      throw ApiException(
        'Lộ trình được đề nghị không còn nhanh hơn đáng kể.',
        statusCode: 409,
        data: {
          'errors': ['OFFER_NOT_WORTH'],
        },
      );
    }
    final result = await complete.future;
    proposed = true;
    return result;
  }
}

void main() {
  setUp(() {
    PatientSessionService().bindPatient(
      patientId: 'patient',
      userName: 'patient.test',
    );
    ApiClient.setAuthToken('token');
  });
  tearDown(() {
    PatientSessionService().clearSession();
    ApiClient.setAuthToken(null);
  });
  testWidgets('offer actions appear before the expanded current route', (
    tester,
  ) async {
    final fake = FakeOptimization()..activePlanId = 'original';
    addTearDown(fake.close);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: RouteOptimizationCard(
              encounterId: 'visit',
              patientId: 'patient',
              service: fake,
              currentPlan: const ParaclinicalPlanModel(
                id: 'original',
                encounterId: 'visit',
                status: 'Active',
                source: 'MedicalOrders',
                nextAfterPlan: '',
                steps: [
                  ParaclinicalStepModel(
                    id: 'step',
                    serviceTypeName: 'Xét nghiệm',
                    roomName: 'Phòng 1',
                    stepOrder: 1,
                    status: 'Pending',
                  ),
                ],
              ),
              onRouteReviewed: (_) {},
              onChanged: () async {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Lộ trình hiện tại'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Tối ưu lộ trình'));
    await tester.pumpAndSettle();
    expect(fake.requests, 1);
    expect(fake.calls, 0);
    expect(
      tester.getTopLeft(find.text('Chấp nhận đề xuất')).dy,
      lessThan(tester.getTopLeft(find.text('Lộ trình hiện tại')).dy),
    );
  });
  for (final expired in [true, false]) {
    testWidgets(
      expired
          ? 'expired offer cannot be accepted'
          : 'replacement needs another confirmation',
      (tester) async {
        final fake = FakeOptimization()
          ..replaceOnAccept = !expired
          ..expiresAt = expired
              ? DateTime.now().subtract(const Duration(minutes: 1))
              : null;
        addTearDown(fake.close);
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: RouteOptimizationCard(
                encounterId: 'visit',
                patientId: 'patient',
                service: fake,
                onChanged: () async {},
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final accept = find.text('Chấp nhận đề xuất');
        if (expired) {
          expect(accept, findsNothing);
          expect(find.text('Đề xuất tối ưu đã hết hạn.'), findsOneWidget);
          expect(fake.calls, 0);
        } else {
          expect(accept, findsNothing);
          await tester.tap(find.text('Nhờ tối ưu lộ trình'));
          await tester.pumpAndSettle();
          await tester.tap(accept);
          await tester.pumpAndSettle();
          await tester.tap(find.text('Xác nhận chấp nhận'));
          await tester.pumpAndSettle();
          expect(fake.calls, 1);
          expect(accept, findsNothing);
          expect(find.text('Nhờ tối ưu lộ trình'), findsOneWidget);
          expect(
            find.textContaining('không còn nhanh hơn đáng kể'),
            findsOneWidget,
          );
          expect(
            find.textContaining('tiếp tục theo lộ trình hiện tại'),
            findsOneWidget,
          );
        }
      },
    );
  }
  testWidgets('patient can decline with a reason without accepting', (
    tester,
  ) async {
    final fake = FakeOptimization();
    addTearDown(fake.close);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: RouteOptimizationCard(
            encounterId: 'visit',
            patientId: 'patient',
            service: fake,
            onChanged: () async {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Từ chối đề xuất'), findsNothing);
    await tester.tap(find.text('Nhờ tối ưu lộ trình'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Từ chối đề xuất'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Muốn giữ thứ tự hiện tại');
    await tester.tap(find.text('Xác nhận từ chối'));
    await tester.pumpAndSettle();
    expect(fake.declinedReason, 'Muốn giữ thứ tự hiện tại');
    expect(fake.calls, 0);
    expect(find.text('Đã từ chối đề xuất.'), findsOneWidget);
  });
  testWidgets(
    'a patient can choose an optimized draft and then waits for the doctor to lock it',
    (tester) async {
      final fake = FakeOptimization()..activePlanId = 'original';
      addTearDown(fake.close);
      var updates = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: RouteOptimizationCard(
              encounterId: 'visit',
              patientId: 'patient',
              service: fake,
              currentPlan: const ParaclinicalPlanModel(
                id: 'original',
                encounterId: 'visit',
                status: 'Proposed',
                source: 'MedicalOrders',
                isLocked: true,
                nextAfterPlan: '',
                steps: [],
              ),
              onChanged: () async {
                updates++;
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Lộ trình chờ duyệt'), findsOneWidget);
      await tester.tap(find.text('Tối ưu lộ trình'));
      await tester.pumpAndSettle();
      expect(fake.requests, 1);
      expect(find.text('Lộ trình đề xuất'), findsOneWidget);
      await tester.tap(find.text('Chấp nhận đề xuất'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Xác nhận chấp nhận'));
      await tester.pump();
      expect(fake.calls, 1);
      fake.complete.complete(
        const ParaclinicalPlanModel(
          id: 'proposal',
          encounterId: 'visit',
          status: 'Proposed',
          source: 'MedicalOrders',
          acceptedOfferSavedMinutes: 12,
          nextAfterPlan: '',
          steps: [],
        ),
      );
      await tester.pumpAndSettle();
      expect(updates, 1);
      expect(find.text('Phương án đã chọn'), findsOneWidget);
      expect(
        find.textContaining('Chờ bác sĩ duyệt và khóa lộ trình.'),
        findsWidgets,
      );
      expect(find.text('Lộ trình đã áp dụng'), findsNothing);
      expect(find.text('Tối ưu lộ trình'), findsNothing);
    },
  );
  testWidgets(
    'patient confirms the optimized route and cannot optimize it again',
    (tester) async {
      final fake = FakeOptimization();
      addTearDown(fake.close);
      int changed = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: RouteOptimizationCard(
                encounterId: 'visit',
                patientId: 'patient',
                service: fake,
                onChanged: () async {
                  changed++;
                },
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('accept-route-offer')), findsNothing);
      expect(fake.requests, 0);
      await tester.tap(find.text('Nhờ tối ưu lộ trình'));
      await tester.pumpAndSettle();
      expect(fake.requests, 1);
      expect(find.text('Dự kiến tiết kiệm 12 phút.'), findsOneWidget);
      final button = find.byKey(const ValueKey('accept-route-offer'));
      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(
        find.text('Bạn có chấp nhận lộ trình đề xuất không?'),
        findsOneWidget,
      );
      expect(fake.calls, 0);
      await tester.tap(find.text('Quay lại'));
      await tester.pumpAndSettle();
      expect(fake.calls, 0);
      await tester.tap(button);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Xác nhận chấp nhận'));
      await tester.pump();
      expect(fake.calls, 1);
      fake.complete.complete(
        const ParaclinicalPlanModel(
          id: 'proposal',
          encounterId: 'visit',
          status: 'Active',
          source: 'MedicalOrders',
          mode: 'Optimized',
          acceptedOfferSavedMinutes: 12,
          nextAfterPlan: '',
          steps: [],
          estimatedTotalMinutes: 42,
        ),
      );
      await tester.pumpAndSettle();
      expect(changed, 1);
      expect(
        find.textContaining('Đã áp dụng lộ trình tối ưu.'),
        findsOneWidget,
      );
      expect(find.textContaining('Chờ bác sĩ duyệt'), findsNothing);
      expect(find.text('Lộ trình đã áp dụng'), findsOneWidget);
      expect(find.text('Nhờ tối ưu lộ trình'), findsNothing);
      expect(button, findsNothing);
      expect(find.textContaining('Chờ tiếp nhận'), findsNothing);
      expect(tester.takeException(), isNull);

      // Reopen the card while the old backend still reports another offer.
      fake
        ..proposed = false
        ..activePlanId = 'proposal'
        ..proposalId = 'new-proposal';
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: RouteOptimizationCard(
              encounterId: 'visit',
              patientId: 'patient',
              service: fake,
              currentPlan: await fake.complete.future,
              onChanged: () async {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Nhờ tối ưu lộ trình'), findsNothing);
      expect(find.text('Chấp nhận đề xuất'), findsNothing);
    },
  );

  testWidgets(
    'JourneyNextStop guides optimization before doctor approval and confirms after selection',
    (tester) async {
      final proposed = PatientJourney.build(
        summaryFixture(status: 'InQueue', queueStatus: 'InProgress'),
        ParaclinicalPlanModel.fromJson({
          'id': 'plan-proposed',
          'encounterId': 'visit-1',
          'status': 'Proposed',
          'source': 'MedicalOrders',
          'nextAfterPlan': 'Quay lại bác sĩ',
          'steps': [
            {
              'id': 's1',
              'medicalOrderId': 'mo-1',
              'serviceTypeName': 'Siêu âm',
              'assignedRoomName': 'Phòng Siêu âm 01',
              'stepOrder': 1,
              'status': 'Pending',
            },
            {
              'id': 's2',
              'medicalOrderId': 'mo-2',
              'serviceTypeName': 'Xét nghiệm máu',
              'assignedRoomName': 'Phòng Lấy máu 01',
              'stepOrder': 2,
              'status': 'Pending',
            },
          ],
        }),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: JourneyNextStop(journey: proposed, isStale: false),
          ),
        ),
      );
      expect(
        find.textContaining('Bạn có thể bấm Tối ưu lộ trình bên dưới trước khi bác sĩ duyệt.'),
        findsOneWidget,
      );

      final acceptedProposed = PatientJourney.build(
        summaryFixture(status: 'InQueue', queueStatus: 'InProgress'),
        ParaclinicalPlanModel.fromJson({
          'id': 'plan-accepted-proposal',
          'encounterId': 'visit-1',
          'status': 'Proposed',
          'source': 'MedicalOrders',
          'nextAfterPlan': 'Quay lại bác sĩ',
          'offer': {'status': 'Accepted', 'savedMinutes': 12.0},
          'steps': [
            {
              'id': 's1',
              'medicalOrderId': 'mo-1',
              'serviceTypeName': 'Siêu âm',
              'assignedRoomName': 'Phòng Siêu âm 01',
              'stepOrder': 1,
              'status': 'Pending',
            },
            {
              'id': 's2',
              'medicalOrderId': 'mo-2',
              'serviceTypeName': 'Xét nghiệm máu',
              'assignedRoomName': 'Phòng Lấy máu 01',
              'stepOrder': 2,
              'status': 'Pending',
            },
          ],
        }),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: JourneyNextStop(journey: acceptedProposed, isStale: false),
          ),
        ),
      );
      expect(
        find.textContaining('Bạn đã chọn lộ trình tối ưu và gửi cho bác sĩ duyệt.'),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'admin bottleneck room-change offer shows accept directly when already accepted, locked, or single step and replaces active route',
    (tester) async {
      final replacementPlan = ParaclinicalPlanModel.fromJson({
        'id': 'offer-reroute',
        'encounterId': 'visit',
        'status': 'Active',
        'source': 'MedicalOrders',
        'nextAfterPlan': '',
        'offer': {
          'status': 'Accepted',
          'trigger': 'BottleneckReroute',
          'savedMinutes': 13,
        },
        'steps': [
          {
            'id': 's-new',
            'medicalOrderId': 'mo-1',
            'serviceTypeName': 'Đo NST (monitor tim thai)',
            'assignedRoomName': 'Phòng Monitor Tim Thai 04',
            'stepOrder': 1,
            'status': 'InQueue',
          },
        ],
      });
      final fake = _RoomChangeFakeOptimization(replacementPlan)
        ..activePlanId = 'original'
        ..proposalId = 'offer-reroute';
      addTearDown(fake.close);
      var refreshed = 0;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: RouteOptimizationCard(
                encounterId: 'visit',
                patientId: 'patient',
                allowOptimization: false,
                service: fake,
                currentPlan: ParaclinicalPlanModel.fromJson({
                  'id': 'original',
                  'encounterId': 'visit',
                  'status': 'Active',
                  'source': 'MedicalOrders',
                  'isLocked': true,
                  'nextAfterPlan': '',
                  'offer': {'status': 'Accepted', 'savedMinutes': 46},
                  'steps': [
                    {
                      'id': 's-old',
                      'medicalOrderId': 'mo-1',
                      'serviceTypeName': 'Đo NST (monitor tim thai)',
                      'assignedRoomName': 'Phòng Monitor Tim Thai 01',
                      'stepOrder': 1,
                      'status': 'Pending',
                    },
                  ],
                }),
                onChanged: () async {
                  refreshed++;
                },
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // A room change is shown ready to answer: no extra "Tối ưu lộ trình" tap.
      expect(find.text('Tối ưu lộ trình'), findsNothing);
      expect(find.text('Dự kiến tiết kiệm 13 phút.'), findsOneWidget);
      // The earlier accepted optimization (46 min) is not shown over the new offer.
      expect(find.textContaining('46 phút'), findsNothing);
      expect(find.textContaining('Bạn đã chấp nhận lộ trình'), findsNothing);

      // Room-change review uses eligibility instead of requestOptimization so it never hits ROUTE_ALREADY_ACCEPTED.
      expect(fake.requests, 0);
      expect(find.text('Lộ trình đề xuất'), findsOneWidget);
      expect(find.text('Chấp nhận đề xuất'), findsOneWidget);
      expect(find.text('Từ chối đề xuất'), findsOneWidget);

      await tester.tap(find.text('Chấp nhận đề xuất'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Xác nhận chấp nhận'));
      await tester.pumpAndSettle();

      expect(fake.calls, 1);
      expect(refreshed, 1);
      expect(find.text('Đã áp dụng lộ trình tối ưu.'), findsOneWidget);
    },
  );

  testWidgets(
    'room-change offer shows its own frame with the notice text and old/new room',
    (tester) async {
      final fake = _RoomChangeFakeOptimization(
        ParaclinicalPlanModel.fromJson({
          'id': 'offer-reroute',
          'encounterId': 'visit',
          'status': 'Active',
          'source': 'MedicalOrders',
          'nextAfterPlan': '',
          'steps': [],
        }),
      )
        ..activePlanId = 'original'
        ..proposalId = 'offer-reroute';
      addTearDown(fake.close);
      final reported = <bool>[];
      const notice =
          'Phòng hiện tại đang quá tải; đề nghị chuyển sang Phòng Monitor Tim Thai 04. Bạn có thể đồng ý chuyển phòng hoặc giữ nguyên lộ trình.';

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: RouteOptimizationCard(
                encounterId: 'visit',
                patientId: 'patient',
                service: fake,
                offerMessageFor: (id) => id == 'offer-reroute' ? notice : null,
                onRoomChangeOfferChanged: reported.add,
                currentPlan: ParaclinicalPlanModel.fromJson({
                  'id': 'original',
                  'encounterId': 'visit',
                  'status': 'Active',
                  'source': 'MedicalOrders',
                  'nextAfterPlan': '',
                  'steps': [
                    {
                      'id': 's-old',
                      'medicalOrderId': 'mo-1',
                      'serviceTypeName': 'Đo NST (monitor tim thai)',
                      'assignedRoomName': 'Phòng Monitor Tim Thai 01',
                      'stepOrder': 1,
                      'status': 'Pending',
                    },
                  ],
                }),
                onChanged: () async {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('room-change-offer')), findsOneWidget);
      expect(find.text('Bệnh viện đề xuất đổi phòng'), findsOneWidget);
      expect(find.text(notice), findsOneWidget);
      expect(find.text('Phòng cũ: Phòng Monitor Tim Thai 01'), findsOneWidget);
      expect(find.text('Phòng mới: Phòng Monitor Tim Thai 04'), findsOneWidget);
      expect(find.text('Chấp nhận đề xuất'), findsOneWidget);
      expect(find.text('Từ chối đề xuất'), findsOneWidget);
      expect(reported, [true]);

      await tester.tap(find.text('Chấp nhận đề xuất'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Xác nhận chấp nhận'));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('room-change-offer')), findsNothing);
      expect(reported, [true, false]);
    },
  );

  group('room-change offer opened from a notification', () {
    ParaclinicalPlanModel acceptedEarlier() => ParaclinicalPlanModel.fromJson({
      'id': 'original',
      'encounterId': 'visit',
      'status': 'Active',
      'source': 'MedicalOrders',
      'nextAfterPlan': '',
      'offer': {'status': 'Accepted', 'savedMinutes': 46},
      'steps': [
        {
          'id': 's-old',
          'medicalOrderId': 'mo-1',
          'serviceTypeName': 'Đo NST (monitor tim thai)',
          'assignedRoomName': 'Phòng Monitor Tim Thai 01',
          'stepOrder': 1,
          'status': 'Pending',
        },
      ],
    });

    Widget card(FakeOptimization fake, String requestedOfferId) => MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: RouteOptimizationCard(
            encounterId: 'visit',
            patientId: 'patient',
            requestedOfferId: requestedOfferId,
            service: fake,
            currentPlan: acceptedEarlier(),
            onChanged: () async {},
          ),
        ),
      ),
    );

    testWidgets('an older notification shows the newest open offer with accept', (
      tester,
    ) async {
      final fake = _RoomChangeFakeOptimization(acceptedEarlier())
        ..activePlanId = 'original'
        ..proposalId = 'offer-newest';
      addTearDown(fake.close);

      await tester.pumpWidget(card(fake, 'offer-older'));
      await tester.pumpAndSettle();

      expect(find.textContaining('Thông báo này đã cũ'), findsOneWidget);
      expect(find.text('Chấp nhận đề xuất'), findsOneWidget);
      expect(find.textContaining('Bạn đã chấp nhận lộ trình'), findsNothing);

      await tester.tap(find.text('Chấp nhận đề xuất'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Xác nhận chấp nhận'));
      await tester.pumpAndSettle();
      expect(fake.calls, 1);
    });

    testWidgets('a notification with no open offer says so, not "accepted"', (
      tester,
    ) async {
      final fake = _RoomChangeFakeOptimization(acceptedEarlier())
        ..activePlanId = 'original'
        ..proposed = true; // nothing open any more
      addTearDown(fake.close);

      await tester.pumpWidget(card(fake, 'offer-older'));
      await tester.pumpAndSettle();

      expect(find.text('Chấp nhận đề xuất'), findsNothing);
      expect(find.textContaining('Bạn đã chấp nhận lộ trình'), findsNothing);
      expect(find.textContaining('46 phút'), findsNothing);
      expect(
        find.textContaining('Đề xuất trong thông báo đã hết hiệu lực'),
        findsOneWidget,
      );
    });
  });

  testWidgets(
    'queues follow-up eligibility reload when refreshVersion changes during in-flight check',
    (tester) async {
      final fake = _QueuedReloadOptimization();
      addTearDown(fake.close);
      final currentPlan = ParaclinicalPlanModel.fromJson({
        'id': 'original',
        'encounterId': 'visit',
        'status': 'Active',
        'source': 'MedicalOrders',
        'nextAfterPlan': '',
        'offer': {'status': 'Accepted', 'savedMinutes': 46},
        'steps': [
          {
            'id': 's-old',
            'medicalOrderId': 'mo-1',
            'serviceTypeName': 'Đo NST (monitor tim thai)',
            'assignedRoomName': 'Phòng Monitor Tim Thai 01',
            'stepOrder': 1,
            'status': 'InQueue',
          },
        ],
      });

      Widget buildCard(int version) => MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: RouteOptimizationCard(
              encounterId: 'visit',
              patientId: 'patient',
              allowOptimization: false,
              refreshVersion: version,
              service: fake,
              currentPlan: currentPlan,
              onChanged: () async {},
            ),
          ),
        ),
      );

      await tester.pumpWidget(buildCard(0));
      await tester.pump();
      expect(fake.eligibilityCalls, 1);
      expect(find.text('Tối ưu lộ trình'), findsNothing);

      // Signal arrives while initial eligibility check is still running.
      await tester.pumpWidget(buildCard(1));
      await tester.pump();

      fake.firstLoad.complete(
        RouteOptimizationEligibility.fromJson({
          'canOptimize': false,
          'reason': 'ROUTE_ALREADY_ACCEPTED',
          'remainingOrders': 1,
          'activePlanId': 'original',
        }),
      );
      await tester.pumpAndSettle();

      expect(fake.eligibilityCalls, 2);
      expect(find.text('Chấp nhận đề xuất'), findsOneWidget);
      expect(find.text('Dự kiến tiết kiệm 13 phút.'), findsOneWidget);
    },
  );

  testWidgets(
    'HomeProvider increments offerSignalVersion on RouteOfferAvailable notice and reloads RouteScreen optimization card',
    (tester) async {
      tester.view.physicalSize = const Size(800, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      var inboxHasRoomOffer = false;
      final apiClient = ApiClient(
        baseUrl: 'https://example.test/api/v1',
        client: MockClient((request) async {
          if (request.method == 'GET' &&
              request.url.path == '/api/v1/patients/me/notifications') {
            final items = inboxHasRoomOffer
                ? [
                    {
                      'id': 'notif-room-1',
                      'patientId': 'patient',
                      'encounterId': 'patient',
                      'type': 'RouteOfferAvailable',
                      'title': 'Đề nghị đổi phòng cận lâm sàng',
                      'message':
                          'Phòng hiện tại đang quá tải; đề nghị chuyển sang Phòng Monitor Tim Thai 04. Bạn có thể đồng ý chuyển phòng hoặc giữ nguyên lộ trình.',
                      'payloadJson': jsonEncode({
                        'planId': 'offer-reroute',
                        'trigger': 'BottleneckReroute',
                        'savedMinutes': 13,
                      }),
                      'createdAt': '2026-12-03T15:58:35+07:00',
                    },
                  ]
                : const <Map<String, dynamic>>[];
            return http.Response(
              jsonEncode({'success': true, 'data': items}),
              200,
              headers: {'content-type': 'application/json; charset=utf-8'},
            );
          }
          return http.Response(
            '{"success":true,"data":{}}',
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }),
      );
      addTearDown(apiClient.close);

      final fakeOpt = _DynamicInboxRoomOfferOptimization();
      addTearDown(fakeOpt.close);

      final home = fakeHome(
        encounters: FakeEncounters()
          ..summary = summaryFixture(status: 'InProgress', queueStatus: 'Done')
          ..plan = ParaclinicalPlanModel.fromJson({
            'id': 'original',
            'encounterId': 'patient',
            'status': 'Active',
            'source': 'MedicalOrders',
            'isLocked': false,
            'nextAfterPlan': 'Quay lại bác sĩ',
            'offer': {'status': 'Accepted', 'savedMinutes': 46},
            'steps': [
              {
                'id': 's-old',
                'medicalOrderId': 'mo-1',
                'serviceTypeName': 'Đo NST (monitor tim thai)',
                'assignedRoomName': 'Phòng Monitor Tim Thai 01',
                'stepOrder': 1,
                'status': 'InQueue',
              },
            ],
          }),
        notificationService: NotificationService(apiClient: apiClient),
      );
      addTearDown(home.dispose);
      await home.loadHomeData();
      expect(home.offerSignalVersion, 0);

      await tester.pumpWidget(
        ChangeNotifierProvider<HomeProvider>.value(
          value: home,
          child: MaterialApp(home: RouteScreen(optimizationService: fakeOpt)),
        ),
      );
      await tester.pumpAndSettle();

      expect(fakeOpt.eligibilityCalls, 1);
      expect(find.text('Tối ưu lộ trình'), findsNothing);

      // Admin sends room-change proposal; patient's inbox receives RouteOfferAvailable.
      inboxHasRoomOffer = true;
      fakeOpt.offerAvailable = true;
      await home.refreshInbox();
      await tester.pumpAndSettle();

      expect(home.offerSignalVersion, 1);
      expect(fakeOpt.eligibilityCalls, 2);
      expect(find.text('Chấp nhận đề xuất'), findsOneWidget);
      expect(find.text('Dự kiến tiết kiệm 13 phút.'), findsOneWidget);
    },
  );

  testWidgets(
    'the replaced and the applied route show the offer\'s own totals, so they still differ by the saving',
    (tester) async {
      // The offer was measured as 119 → 75, a saving of 44. Each plan's own
      // estimatedTotalMinutes was fixed the day that plan was created (130 for
      // the old one), so 130 − 75 would read as 55.
      final replacementPlan = ParaclinicalPlanModel.fromJson({
        'id': 'offer-reroute',
        'encounterId': 'visit',
        'status': 'Active',
        'source': 'MedicalOrders',
        'nextAfterPlan': '',
        'estimatedTotalMinutes': 75,
        'offer': {
          'status': 'Accepted',
          'trigger': 'BottleneckReroute',
          'savedMinutes': 44,
          'currentTotalMinutes': 119,
          'offeredTotalMinutes': 75,
          'basePlanId': 'original',
        },
        'steps': [],
      });
      final fake = _RoomChangeFakeOptimization(replacementPlan)
        ..activePlanId = 'original'
        ..proposalId = 'offer-reroute';
      addTearDown(fake.close);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: RouteOptimizationCard(
                encounterId: 'visit',
                patientId: 'patient',
                service: fake,
                currentPlan: ParaclinicalPlanModel.fromJson({
                  'id': 'original',
                  'encounterId': 'visit',
                  'status': 'Active',
                  'source': 'MedicalOrders',
                  'nextAfterPlan': '',
                  'estimatedTotalMinutes': 130,
                  'steps': [],
                }),
                onChanged: () async {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Chấp nhận đề xuất'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Xác nhận chấp nhận'));
      await tester.pumpAndSettle();

      expect(find.text('Lộ trình trước khi thay thế'), findsOneWidget);
      expect(find.text('119 phút'), findsOneWidget);
      expect(find.text('75 phút'), findsOneWidget);
      expect(find.text('130 phút'), findsNothing);
      expect(find.text('Lộ trình đã áp dụng · Dự kiến tiết kiệm 44 phút.'),
          findsOneWidget);
    },
  );
}

class _QueuedReloadOptimization extends RouteOptimizationService {
  int eligibilityCalls = 0;
  final firstLoad = Completer<RouteOptimizationEligibility>();

  @override
  Future<RouteOptimizationEligibility> eligibility(
    String id,
    String patient,
  ) {
    eligibilityCalls++;
    if (eligibilityCalls == 1) return firstLoad.future;
    return Future.value(
      RouteOptimizationEligibility.fromJson({
        'canOptimize': true,
        'remainingOrders': 1,
        'activePlanId': 'ORIGINAL',
        'proposedPlanId': 'OFFER-REROUTE',
        'savedMinutes': 13,
        'currentTotalMinutes': 88,
        'offeredTotalMinutes': 75,
        'offer': {
          'id': 'offer-reroute',
          'encounterId': 'VISIT',
          'status': 'Proposed',
          'source': 'MedicalOrders',
          'nextAfterPlan': '',
          'offer': {
            'status': 'Offered',
            'trigger': 'BottleneckReroute',
            'savedMinutes': 13,
          },
          'steps': [],
        },
      }),
    );
  }
}

class _DynamicInboxRoomOfferOptimization extends RouteOptimizationService {
  int eligibilityCalls = 0;
  bool offerAvailable = false;

  @override
  Future<RouteOptimizationEligibility> eligibility(
    String id,
    String patient,
  ) async {
    eligibilityCalls++;
    if (!offerAvailable) {
      return RouteOptimizationEligibility.fromJson({
        'canOptimize': false,
        'reason': 'ROUTE_ALREADY_ACCEPTED',
        'remainingOrders': 1,
        'activePlanId': 'original',
      });
    }
    return RouteOptimizationEligibility.fromJson({
      'canOptimize': true,
      'remainingOrders': 1,
      'activePlanId': 'original',
      'proposedPlanId': 'offer-reroute',
      'savedMinutes': 13,
      'currentTotalMinutes': 88,
      'offeredTotalMinutes': 75,
      'offer': {
        'id': 'offer-reroute',
        'encounterId': id,
        'status': 'Proposed',
        'source': 'MedicalOrders',
        'nextAfterPlan': '',
        'offer': {
          'status': 'Offered',
          'trigger': 'BottleneckReroute',
          'savedMinutes': 13,
        },
        'steps': [
          {
            'id': 's-offer',
            'medicalOrderId': 'mo-1',
            'serviceTypeName': 'Đo NST (monitor tim thai)',
            'assignedRoomName': 'Phòng Monitor Tim Thai 04',
            'stepOrder': 1,
            'status': 'Pending',
          },
        ],
      },
    });
  }
}

class _RoomChangeFakeOptimization extends FakeOptimization {
  final ParaclinicalPlanModel replacementPlan;
  _RoomChangeFakeOptimization(this.replacementPlan);

  @override
  Future<RouteOptimizationEligibility> eligibility(
    String id,
    String patient,
  ) async => RouteOptimizationEligibility.fromJson({
    'canOptimize': !proposed,
    'remainingOrders': 1,
    'activePlanId': proposed ? replacementPlan.id : activePlanId,
    if (!proposed) 'proposedPlanId': proposalId,
    if (!proposed) 'savedMinutes': 13,
    if (!proposed) 'currentTotalMinutes': 88,
    if (!proposed) 'offeredTotalMinutes': 75,
    if (!proposed)
      'offer': {
        'id': proposalId,
        'encounterId': encounterId,
        'status': 'Proposed',
        'source': 'MedicalOrders',
        'nextAfterPlan': '',
        'offer': {
          'status': 'Offered',
          'trigger': 'BottleneckReroute',
          'savedMinutes': 13,
        },
        'steps': [
          {
            'id': 's-offer',
            'medicalOrderId': 'mo-1',
            'serviceTypeName': 'Đo NST (monitor tim thai)',
            'assignedRoomName': 'Phòng Monitor Tim Thai 04',
            'stepOrder': 1,
            'status': 'Pending',
          },
        ],
      },
  });

  @override
  Future<ParaclinicalPlanModel> accept(
    String id,
    String patient,
    String proposedPlanId,
  ) async {
    calls++;
    proposed = true;
    return replacementPlan;
  }
}
