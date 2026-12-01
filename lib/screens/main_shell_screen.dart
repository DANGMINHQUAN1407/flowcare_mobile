import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/theme/app_colors.dart';
import '../providers/booking_provider.dart';
import '../providers/history_provider.dart';
import '../providers/home_provider.dart';
import '../providers/profile_provider.dart';
import 'booking/booking_screen.dart';
import 'history/history_screen.dart';
import 'home/home_screen.dart';
import 'profile/profile_screen.dart';
import 'route/route_screen.dart';
import 'chat/patient_chat_screen.dart';

class MainShellScreen extends StatefulWidget {
  final int initialTabIndex;

  const MainShellScreen({super.key, this.initialTabIndex = 0});

  @override
  State<MainShellScreen> createState() => _MainShellScreenState();
}

class _MainShellScreenState extends State<MainShellScreen>
    with WidgetsBindingObserver {
  late int _currentIndex;
  HomeProvider? _homeProvider;

  @override
  void initState() {
    super.initState();
    _currentIndex = widget.initialTabIndex;
    _homeProvider = context.read<HomeProvider>();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _homeProvider?.startUpdates();
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final home = context.read<HomeProvider>();
    if (state == AppLifecycleState.resumed) {
      home.startUpdates();
      home.loadHomeData(isRefresh: true);
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      home.stopUpdates();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _homeProvider?.stopUpdates();
    super.dispose();
  }

  void _onTabSelected(int index) {
    if (_currentIndex != index) {
      final previousIndex = _currentIndex;
      setState(() {
        _currentIndex = index;
      });
      final homeProvider = Provider.of<HomeProvider>(context, listen: false);
      final bookingProvider = Provider.of<BookingProvider>(
        context,
        listen: false,
      );

      if (previousIndex == 1 && bookingProvider.bookingSuccessResult != null) {
        bookingProvider.resetBooking();
      }

      if (index == 1) {
        if (bookingProvider.bookingSuccessResult != null) {
          bookingProvider.resetBooking();
        }
        bookingProvider.initBooking(homeProvider.currentPhone);
      } else if (index == 3) {
        final historyProvider = Provider.of<HistoryProvider>(
          context,
          listen: false,
        );
        historyProvider.loadAppointments(
          homeProvider.patientId,
          phone: homeProvider.currentPhone,
          patientName: homeProvider.patient?.fullName,
        );
      } else if (index == 4) {
        final profileProvider = Provider.of<ProfileProvider>(
          context,
          listen: false,
        );
        profileProvider.loadProfile(homeProvider.currentPhone);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final List<Widget> screens = [
      HomeScreen(onNavigateToTab: _onTabSelected),
      BookingScreen(
        onNavigateToTab: _onTabSelected,
        isVisible: _currentIndex == 1,
      ),
      RouteScreen(isVisible: _currentIndex == 2),
      HistoryScreen(isVisible: _currentIndex == 3),
      const ProfileScreen(),
    ];

    return Scaffold(
      body: Column(
        children: [
          Expanded(
            child: IndexedStack(index: _currentIndex, children: screens),
          ),
          Align(
            alignment: Alignment.centerRight,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              child: TextButton.icon(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const PatientChatScreen(),
                  ),
                ),
                style: TextButton.styleFrom(
                  foregroundColor: AppColors.textPrimary,
                  backgroundColor: AppColors.primaryLight,
                ),
                icon: const Icon(Icons.chat_bubble_outline),
                label: const Text(
                  'Trợ lý',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
            ),
          ),
        ],
      ),
      bottomNavigationBar: Container(
        decoration: const BoxDecoration(
          color: AppColors.surface,
          border: Border(top: BorderSide(color: AppColors.border, width: 1)),
        ),
        child: NavigationBar(
          selectedIndex: _currentIndex,
          onDestinationSelected: _onTabSelected,
          backgroundColor: AppColors.surface,
          indicatorColor: AppColors.primaryLight,
          elevation: 0,
          height: 65,
          labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
          destinations: const [
            NavigationDestination(
              icon: Icon(Icons.home_outlined, color: AppColors.textSecondary),
              selectedIcon: Icon(Icons.home_rounded, color: AppColors.primary),
              label: 'Trang chủ',
            ),
            NavigationDestination(
              icon: Icon(
                Icons.calendar_month_outlined,
                color: AppColors.textSecondary,
              ),
              selectedIcon: Icon(
                Icons.calendar_month_rounded,
                color: AppColors.primary,
              ),
              label: 'Đặt lịch',
            ),
            NavigationDestination(
              icon: Icon(
                Icons.alt_route_outlined,
                color: AppColors.textSecondary,
              ),
              selectedIcon: Icon(
                Icons.alt_route_rounded,
                color: AppColors.primary,
              ),
              label: 'Lộ trình',
            ),
            NavigationDestination(
              icon: Icon(
                Icons.receipt_long_outlined,
                color: AppColors.textSecondary,
              ),
              selectedIcon: Icon(
                Icons.receipt_long_rounded,
                color: AppColors.primary,
              ),
              label: 'Lịch sử',
            ),
            NavigationDestination(
              icon: Icon(
                Icons.person_outline_rounded,
                color: AppColors.textSecondary,
              ),
              selectedIcon: Icon(
                Icons.person_rounded,
                color: AppColors.primary,
              ),
              label: 'Hồ sơ',
            ),
          ],
        ),
      ),
    );
  }
}
