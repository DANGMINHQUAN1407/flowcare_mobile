import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:flowcare_mobile/providers/booking_provider.dart';
import 'package:flowcare_mobile/services/patient_session_service.dart';

import 'home_journey_provider_test.dart' show FakePatients;

import 'package:flowcare_mobile/providers/history_provider.dart';
import 'package:flowcare_mobile/providers/home_provider.dart';
import 'package:flowcare_mobile/providers/profile_provider.dart';
import 'package:flowcare_mobile/screens/main_shell_screen.dart';
import 'package:flowcare_mobile/widgets/flowcare_brand_logo.dart';

void main() {
  Widget buildTestApp({int initialIndex = 0}) {
    PatientSessionService().bindPatient(
      patientId: 'patient',
      userName: 'patient.test',
    );
    final homeProvider = HomeProvider(loadOnCreate: false);
    final bookingProvider = BookingProvider();
    final historyProvider = HistoryProvider();
    final profileProvider = ProfileProvider(patientService: FakePatients());
    addTearDown(homeProvider.dispose);

    return MultiProvider(
      providers: [
        ChangeNotifierProvider<HomeProvider>.value(value: homeProvider),
        ChangeNotifierProvider<BookingProvider>.value(value: bookingProvider),
        ChangeNotifierProvider<HistoryProvider>.value(value: historyProvider),
        ChangeNotifierProvider<ProfileProvider>.value(value: profileProvider),
      ],
      child: MaterialApp(home: MainShellScreen(initialTabIndex: initialIndex)),
    );
  }

  testWidgets('App Shell loads with 5 navigation destinations', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(buildTestApp());
    await tester.pump();

    expect(find.text('Trang chủ'), findsWidgets);
    expect(find.text('Đặt lịch'), findsWidgets);
    expect(find.text('Lộ trình'), findsWidgets);
    expect(find.text('Lịch sử'), findsWidgets);
    expect(find.text('Hồ sơ'), findsWidgets);
  });

  testWidgets('Bottom navigation tab transitions test', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(buildTestApp());
    await tester.pump();

    // 1. Booking tab
    await tester.tap(find.widgetWithText(NavigationDestination, 'Đặt lịch'));
    await tester.pumpAndSettle();
    expect(find.text('Đặt lịch khám trực tuyến'), findsOneWidget);

    // 2. Route tab
    await tester.tap(find.widgetWithText(NavigationDestination, 'Lộ trình'));
    await tester.pumpAndSettle();
    expect(find.text('Lộ trình khám Sản - Phụ khoa'), findsOneWidget);

    // 3. History tab
    await tester.tap(find.widgetWithText(NavigationDestination, 'Lịch sử'));
    await tester.pumpAndSettle();
    expect(find.text('Lịch sử lịch hẹn & Khám'), findsOneWidget);

    // 4. Profile tab
    await tester.tap(find.widgetWithText(NavigationDestination, 'Hồ sơ'));
    await tester.pumpAndSettle();
    expect(find.text('Hồ sơ sức khỏe Sản - Phụ khoa'), findsOneWidget);

    // 5. Return to Home
    await tester.tap(find.widgetWithText(NavigationDestination, 'Trang chủ'));
    await tester.pumpAndSettle();
    expect(find.text('Bệnh viện Phụ Sản Thông Minh'), findsOneWidget);
  });

  testWidgets('HomeScreen displays maternity greeting and quick actions', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(buildTestApp());
    await tester.pump();

    expect(find.textContaining('Xin chào'), findsOneWidget);
    expect(find.text('Bệnh viện Phụ Sản Thông Minh'), findsOneWidget);
    expect(find.text('Đặt lịch khám'), findsWidgets);
    expect(find.text('Hồ sơ thai kỳ'), findsNothing);
    expect(find.text('Hồ sơ khám'), findsOneWidget);
    expect(find.byType(FlowCareBrandLogo), findsOneWidget);
    expect(find.byIcon(Icons.local_hospital_rounded), findsNothing);

    final greetingCard = find
        .ancestor(
          of: find.textContaining('Xin chào'),
          matching: find.byType(Container),
        )
        .first;
    expect(
      find.descendant(of: greetingCard, matching: find.text('Đặt lịch')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: greetingCard, matching: find.text('Làm mới')),
      findsNothing,
    );

    Rect actionCardRect(String title) {
      return tester.getRect(
        find.ancestor(of: find.text(title), matching: find.byType(InkWell)).first,
      );
    }

    final bookingRect = actionCardRect('Đặt lịch khám');
    final routeRect = actionCardRect('Lộ trình khám');
    final emrRect = actionCardRect('Sổ sức khỏe EMR');
    final historyRect = actionCardRect('Lịch sử khám & Đơn');

    expect(bookingRect.top, routeRect.top);
    expect(bookingRect.width, closeTo(routeRect.width, 0.01));
    expect(emrRect.top, historyRect.top);
    expect(emrRect.top, greaterThan(bookingRect.bottom));
    expect(emrRect.width, closeTo(historyRect.width, 0.01));
    expect(emrRect.width, closeTo(bookingRect.width, 0.01));
  });

  testWidgets('BookingScreen renders OB/GYN categories and step wizard', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(buildTestApp(initialIndex: 1));
    await tester.pump();

    expect(find.text('Đặt lịch khám trực tuyến'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'HistoryScreen renders empty state when patient has no appointments',
    (WidgetTester tester) async {
      await tester.pumpWidget(buildTestApp(initialIndex: 3));
      await tester.pumpAndSettle();

      expect(find.text('Lịch sử lịch hẹn & Khám'), findsOneWidget);
    },
  );

  testWidgets('ProfileScreen renders OB/GYN health sections', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(buildTestApp(initialIndex: 4));
    await tester.pumpAndSettle();

    expect(find.text('Hồ sơ sức khỏe Sản - Phụ khoa'), findsOneWidget);
    await tester.tap(
      find.widgetWithIcon(IconButton, Icons.refresh_rounded).last,
    );
    await tester.pumpAndSettle();
    expect(find.text('1. Thông tin định danh cá nhân'), findsOneWidget);
    expect(find.text('Nữ (Mẹ & Bé)'), findsNothing);
    expect(find.text('2. Thông tin y tế & Nhóm máu'), findsOneWidget);
    expect(find.text('3. Hồ sơ thai sản & Tiền sử sản khoa'), findsOneWidget);
    expect(find.text('4. Hồ sơ sức khỏe phụ khoa'), findsOneWidget);

    final logout = find.text('Đăng xuất tài khoản');
    final version = find.text('Phiên bản ứng dụng');
    expect(logout, findsOneWidget);
    expect(version, findsOneWidget);
    expect(find.text('Hỗ trợ & Bảo mật y tế'), findsNothing);
    expect(find.text('Tổng đài cấp cứu & Chăm sóc sản khoa'), findsNothing);
    expect(find.text('Địa chỉ Bệnh viện Phụ Sản FlowCare'), findsNothing);
    expect(find.text('Bảo mật hồ sơ bệnh án điện tử (EMR)'), findsNothing);

    await tester.ensureVisible(logout);
    await tester.tap(logout);
    await tester.pumpAndSettle();
    expect(find.widgetWithText(AlertDialog, 'Đăng xuất hồ sơ'), findsOneWidget);
    await tester.tap(find.text('Hủy'));
    await tester.pumpAndSettle();
  });
}
