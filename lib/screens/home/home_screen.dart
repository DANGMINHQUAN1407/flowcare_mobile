import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/theme/app_colors.dart';
import '../../core/utils/hospital_time.dart';
import '../../models/appointment_model.dart';
import '../../models/encounter_summary_model.dart';
import '../../models/patient_model.dart';
import '../../providers/booking_provider.dart';
import '../../providers/home_provider.dart';
import '../../widgets/error_state_widget.dart';
import '../../widgets/flowcare_brand_logo.dart';
import '../../widgets/journey_timing_card.dart' show journeyMinutes;
import '../../widgets/loading_state_widget.dart';
import '../../widgets/patient_notifications_sheet.dart';
import '../../widgets/return_to_consultation_banner.dart';

/// Home: one card that answers "what do I do now" (step, room, queue, wait),
/// then the pregnancy line, upcoming appointments and two shortcuts that the
/// bottom navigation does not already cover.
class HomeScreen extends StatelessWidget {
  final void Function(int tabIndex)? onNavigateToTab;

  const HomeScreen({super.key, this.onNavigateToTab});

  static const _weekdays = [
    'Thứ Hai',
    'Thứ Ba',
    'Thứ Tư',
    'Thứ Năm',
    'Thứ Sáu',
    'Thứ Bảy',
    'Chủ Nhật',
  ];

  void _openNewBookingTab(BuildContext context) {
    try {
      context.read<BookingProvider>().clearFollowUp();
    } catch (_) {}
    onNavigateToTab?.call(1);
  }

  String _formatDateOnly(DateTime date) =>
      '${date.day.toString().padLeft(2, '0')}/${date.month.toString().padLeft(2, '0')}/${date.year}';

  @override
  Widget build(BuildContext context) {
    return Consumer<HomeProvider>(
      builder: (context, homeProvider, child) {
        return Scaffold(
          backgroundColor: AppColors.background,
          appBar: _buildAppBar(context, homeProvider),
          body: SafeArea(
            child: RefreshIndicator(
              onRefresh: () => homeProvider.loadHomeData(isRefresh: true),
              color: AppColors.primary,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
                children: [
                  _buildGreeting(context, homeProvider.patient),
                  const SizedBox(height: 16),
                  _buildStatusSection(context, homeProvider),
                  ..._buildUpcoming(context, homeProvider),
                  const SizedBox(height: 20),
                  _sectionLabel('Tiện ích'),
                  const SizedBox(height: 8),
                  _buildShortcuts(context),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  AppBar _buildAppBar(BuildContext context, HomeProvider homeProvider) {
    return AppBar(
      title: const Row(
        children: [
          FlowCareBrandLogo(size: 32, borderRadius: 8),
          SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'FlowCare',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    color: AppColors.textPrimary,
                    letterSpacing: -0.3,
                  ),
                ),
                Text(
                  'Bệnh viện Phụ Sản Thông Minh',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w500,
                    color: AppColors.textSecondary,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
        ],
      ),
      actions: [
        IconButton(
          icon: Badge(
            isLabelVisible: homeProvider.unreadNoticeCount > 0,
            label: Text(homeProvider.unreadNoticeCount.toString()),
            child: const Icon(Icons.notifications_none_rounded),
          ),
          color: AppColors.textPrimary,
          tooltip: 'Thông báo',
          onPressed: () => showPatientNotifications(context),
        ),
        const SizedBox(width: 6),
      ],
    );
  }

  Widget _buildGreeting(BuildContext context, PatientModel? patient) {
    final now = DateTime.now();
    final name = patient?.fullName ?? 'Quý khách';
    final pregnancy = patient != null && patient.hasPregnancyInfo
        ? _pregnancyText(patient)
        : null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '${_weekdays[now.weekday - 1]}, ${_formatDateOnly(now)}',
          style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
        ),
        const SizedBox(height: 2),
        Text(
          'Xin chào, $name',
          style: const TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.w800,
            color: AppColors.textPrimary,
            letterSpacing: -0.3,
          ),
        ),
        if (pregnancy != null) ...[
          const SizedBox(height: 10),
          Material(
            color: AppColors.maternityPinkLight,
            borderRadius: BorderRadius.circular(10),
            child: InkWell(
              key: const ValueKey('home-pregnancy'),
              borderRadius: BorderRadius.circular(10),
              onTap: () => onNavigateToTab?.call(4),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 7,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.pregnant_woman_rounded,
                      size: 16,
                      color: AppColors.maternityPink,
                    ),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        pregnancy,
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: AppColors.maternityPink,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }

  String _pregnancyText(PatientModel patient) {
    final weeks = patient.gestationalWeeks;
    final days = patient.gestationalDays;
    final age = weeks == null
        ? 'Chưa ghi nhận tuổi thai'
        : days == null || days == 0
        ? 'Thai $weeks tuần'
        : 'Thai $weeks tuần $days ngày';
    final edd = patient.edd;
    if (edd == null || edd.isEmpty) return age;
    final parsed = DateTime.tryParse(edd);
    return '$age · Dự sinh ${parsed == null ? edd : _formatDateOnly(parsed)}';
  }

  Widget _buildStatusSection(BuildContext context, HomeProvider homeProvider) {
    // Hold the spinner until the visit is known, so "no visit today" never
    // flashes before the encounter arrives.
    if (homeProvider.isLoading &&
        homeProvider.encounterSummary == null &&
        !homeProvider.hasActiveAppointment) {
      return const LoadingStateWidget(message: 'Đang tải lượt khám...');
    }

    if (homeProvider.errorMessage != null &&
        homeProvider.encounterSummary == null) {
      return ErrorStateWidget(
        message: homeProvider.errorMessage!,
        onRetry: () => homeProvider.retry(),
      );
    }

    if (homeProvider.journey?.isFinalized == true ||
        homeProvider.encounterSummary?.isFinalized == true) {
      return _buildFinishedCard(homeProvider.encounterSummary!);
    }

    if (homeProvider.hasActiveEncounter) {
      return _buildVisitCard(context, homeProvider);
    }

    if (homeProvider.hasActiveAppointment &&
        homeProvider.activeAppointment != null) {
      return _buildAppointmentCard(homeProvider.activeAppointment!);
    }

    return _buildEmptyCard(context, homeProvider);
  }

  Widget _card({required Widget child, Color? border, Color? color}) =>
      Container(
        width: double.infinity,
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: color ?? AppColors.surface,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: border ?? AppColors.border),
        ),
        child: child,
      );

  Widget _sectionLabel(String text) => Text(
    text.toUpperCase(),
    style: const TextStyle(
      fontSize: 11,
      fontWeight: FontWeight.w800,
      letterSpacing: 0.6,
      color: AppColors.textSecondary,
    ),
  );

  Widget _chip(String text, Color color) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
    decoration: BoxDecoration(
      color: color.withValues(alpha: 0.1),
      borderRadius: BorderRadius.circular(3),
    ),
    child: Text(
      text,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: color),
    ),
  );

  Widget _buildVisitCard(BuildContext context, HomeProvider homeProvider) {
    final encounter = homeProvider.encounterSummary!;
    final journey = homeProvider.journey;
    final stale = homeProvider.isJourneyStale;
    final step = journey?.currentStep;
    final emergency = encounter.isEmergency;
    final proposed = journey?.plan?.isProposed == true;

    final status = emergency
        ? 'Cấp cứu'
        : proposed
        ? 'Chờ bác sĩ duyệt lộ trình'
        : step?.statusLabel ?? 'Đang tiếp đón';
    final accent = emergency ? AppColors.emergency : AppColors.primary;

    final title =
        step?.title ??
        homeProvider.activeAppointment?.serviceTypeName ??
        'Khám Sản - Phụ khoa';
    final location = step?.location.trim().isNotEmpty == true
        ? step!.location.trim()
        : encounter.roomName?.trim().isNotEmpty == true
        ? encounter.roomName!.trim()
        : 'Đang chờ phân phòng';
    final roomLabel = step?.isInProgress == true
        ? 'Phòng đang thực hiện'
        : step?.isWaitingForResult == true
        ? 'Đang chờ kết quả'
        : 'Phòng cần đến';

    final ticket =
        step?.queueNumber?.toString() ??
        encounter.queueNumber?.toString() ??
        encounter.ticketCode
            ?.replaceFirst(RegExp(r'^\s*STT\s*#?\s*', caseSensitive: false), '')
            .replaceAll('#', '')
            .trim();
    final live = stale ? null : journey?.currentQueueStatus;
    final ahead = live?.queuePosition;
    final wait =
        live?.estimatedWaitMinutesToCall?.toDouble() ??
        step?.timing?.waitBeforeServiceMinutes ??
        (step == null || step.id == 'consultation'
            ? encounter.estimatedWaitMinutes?.toDouble()
            : null);

    final total = journey?.steps.length ?? 0;
    final done = journey?.resolvedCount ?? 0;

    return _card(
      border: accent.withValues(alpha: 0.5),
      child: Column(
        key: const ValueKey('home-visit-card'),
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: _sectionLabel('Lượt khám hôm nay')),
              const SizedBox(width: 8),
              Flexible(child: _chip(status, accent)),
            ],
          ),
          const SizedBox(height: 12),
          if (emergency)
            const Text(
              'Vui lòng làm theo hướng dẫn trực tiếp của nhân viên y tế.',
              style: TextStyle(fontSize: 14, height: 1.5),
            )
          else ...[
            Text(
              roomLabel,
              style: const TextStyle(
                fontSize: 12,
                color: AppColors.textSecondary,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              location,
              style: const TextStyle(
                fontSize: 19,
                fontWeight: FontWeight.w800,
                color: AppColors.primary,
                height: 1.3,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              title,
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: AppColors.textPrimary,
              ),
            ),
          ],
          if (!emergency) ...[
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: _stat(
                    'Số thứ tự',
                    ticket == null || ticket.isEmpty ? '—' : '#$ticket',
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _stat('Trước bạn', ahead == null ? '—' : '$ahead lượt'),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _stat(
                    'Chờ khoảng',
                    wait == null ? '—' : journeyMinutes(wait),
                  ),
                ),
              ],
            ),
            if (total > 0) ...[
              const SizedBox(height: 14),
              Row(
                children: [
                  Text(
                    'Tiến độ: $done/$total bước',
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textSecondary,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(3),
                      child: LinearProgressIndicator(
                        value: done / total,
                        minHeight: 6,
                        backgroundColor: AppColors.border,
                        color: accent,
                      ),
                    ),
                  ),
                ],
              ),
            ],
            if (stale) ...[
              const SizedBox(height: 10),
              const Text(
                'Dữ liệu chưa cập nhật được. Kéo xuống để tải lại.',
                style: TextStyle(fontSize: 12, color: AppColors.warning),
              ),
            ],
            if (!stale && journey?.shouldReturnToConsultation == true) ...[
              const SizedBox(height: 12),
              ReturnToConsultationBanner(summary: encounter),
            ] else if (encounter.preExamOrders.isNotEmpty && step == null) ...[
              const SizedBox(height: 10),
              Text(
                'Có ${encounter.preExamOrders.length} chỉ định cận lâm sàng trước khám',
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: AppColors.secondary,
                ),
              ),
            ],
            const SizedBox(height: 14),
            SizedBox(
              width: double.infinity,
              height: 42,
              child: FilledButton(
                onPressed: () => onNavigateToTab?.call(2),
                style: FilledButton.styleFrom(
                  backgroundColor: accent,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(5),
                  ),
                ),
                child: const Text(
                  'Xem lộ trình chi tiết',
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                ),
              ),
            ),
          ],
          if (encounter.doctorName?.trim().isNotEmpty == true ||
              encounter.departmentName?.trim().isNotEmpty == true) ...[
            const SizedBox(height: 10),
            Text(
              [
                    encounter.departmentName,
                    encounter.doctorName,
                    if (encounter.priorityDisplayLabel.isNotEmpty)
                      'Ưu tiên: ${encounter.priorityDisplayLabel}',
                  ]
                  .whereType<String>()
                  .where((s) => s.trim().isNotEmpty)
                  .join(' · '),
              style: const TextStyle(
                fontSize: 11,
                color: AppColors.textSecondary,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _stat(String label, String value) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
    decoration: BoxDecoration(
      color: AppColors.surfaceVariant,
      borderRadius: BorderRadius.circular(5),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 11, color: AppColors.textSecondary),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w800,
            color: AppColors.textPrimary,
          ),
        ),
      ],
    ),
  );

  Widget _buildFinishedCard(EncounterSummaryModel summary) => _card(
    color: AppColors.successLight.withValues(alpha: 0.5),
    border: AppColors.success.withValues(alpha: 0.35),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Row(
          children: [
            Icon(Icons.check_circle_rounded, color: AppColors.success),
            SizedBox(width: 8),
            Expanded(
              child: Text(
                'Đã hoàn tất lượt khám',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                  color: AppColors.success,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          [
            if (summary.checkInTime != null)
              'Ngày khám: ${hospitalTime(summary.checkInTime!, pattern: 'dd/MM/yyyy')}',
            if (summary.doctorName?.isNotEmpty == true) summary.doctorName!,
          ].join(' · '),
          style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
        ),
        const SizedBox(height: 12),
        SizedBox(
          width: double.infinity,
          child: FilledButton.icon(
            onPressed: () => onNavigateToTab?.call(3),
            icon: const Icon(Icons.receipt_long_rounded, size: 18),
            label: const Text('Xem kết quả & đơn thuốc'),
          ),
        ),
      ],
    ),
  );

  Widget _buildAppointmentCard(AppointmentModel appointment) => _card(
    border: AppColors.primary.withValues(alpha: 0.3),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(child: _sectionLabel('Lịch hẹn sắp tới')),
            _chip(
              '#${appointment.id.length >= 8 ? appointment.id.substring(0, 8).toUpperCase() : appointment.id}',
              AppColors.secondary,
            ),
          ],
        ),
        const SizedBox(height: 10),
        Text(
          appointment.serviceTypeName,
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 4),
        Text(
          hospitalTime(
            appointment.scheduledTime,
            pattern: 'HH:mm · dd/MM/yyyy',
          ),
          style: const TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w700,
            color: AppColors.primary,
          ),
        ),
        const SizedBox(height: 6),
        const Text(
          'Đến quầy tiếp đón trước giờ hẹn 15 phút để làm thủ tục.',
          style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
        ),
      ],
    ),
  );

  Widget _buildEmptyCard(BuildContext context, HomeProvider homeProvider) =>
      _card(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _sectionLabel('Lượt khám hôm nay'),
            const SizedBox(height: 8),
            const Text(
              'Bạn chưa có lượt khám hôm nay',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 4),
            const Text(
              'Đặt lịch trước để được tiếp đón nhanh hơn. Số thứ tự và phòng khám sẽ hiện ở đây sau khi tiếp nhận.',
              style: TextStyle(
                fontSize: 12,
                color: AppColors.textSecondary,
                height: 1.4,
              ),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    onPressed: () => _openNewBookingTab(context),
                    icon: const Icon(Icons.calendar_month_rounded, size: 16),
                    label: const Text('Đặt lịch khám'),
                  ),
                ),
                const SizedBox(width: 10),
                OutlinedButton.icon(
                  onPressed: () => homeProvider.loadHomeData(isRefresh: true),
                  icon: const Icon(Icons.refresh_rounded, size: 16),
                  label: const Text('Làm mới'),
                ),
              ],
            ),
          ],
        ),
      );

  List<Widget> _buildUpcoming(BuildContext context, HomeProvider homeProvider) {
    final rows = <Widget>[];
    final appointment = homeProvider.activeAppointment;
    // The appointment card already fills the main slot when there is no visit.
    if (homeProvider.hasActiveEncounter &&
        appointment != null &&
        appointment.scheduledTime.isAfter(DateTime.now())) {
      rows.add(
        _row(
          icon: Icons.event_rounded,
          color: AppColors.primary,
          title: appointment.serviceTypeName,
          subtitle: hospitalTime(
            appointment.scheduledTime,
            pattern: 'HH:mm · dd/MM/yyyy',
          ),
          onTap: () => onNavigateToTab?.call(3),
        ),
      );
    }
    final followUp = homeProvider.latestFollowUpOrder;
    if (followUp != null) {
      rows.add(
        _row(
          icon: Icons.sync_rounded,
          color: AppColors.secondary,
          title: 'Tái khám theo hẹn',
          subtitle:
              '${followUp.targetTime != null ? '${followUp.targetTime} · ' : ''}${_formatDateOnly(followUp.targetDate)} · Bấm để đặt lịch',
          onTap: () async {
            final accepted = await context.read<BookingProvider>().openFollowUp(
              followUp.id,
            );
            if (!context.mounted) return;
            if (accepted) {
              onNavigateToTab?.call(1);
            } else {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text(
                    'Chưa xác nhận được phiếu tái khám còn khả dụng.',
                  ),
                ),
              );
              homeProvider.loadHomeData(isRefresh: true);
            }
          },
        ),
      );
    }
    if (rows.isEmpty) return const [];
    return [
      const SizedBox(height: 20),
      _sectionLabel('Sắp tới'),
      const SizedBox(height: 8),
      _group(rows),
    ];
  }

  Widget _buildShortcuts(BuildContext context) => _group([
    _row(
      icon: Icons.calendar_month_rounded,
      color: AppColors.primary,
      title: 'Đặt lịch khám',
      subtitle: 'Khám thai, phụ khoa, siêu âm',
      onTap: () => _openNewBookingTab(context),
    ),
    _row(
      icon: Icons.receipt_long_rounded,
      color: AppColors.success,
      title: 'Kết quả & đơn thuốc',
      subtitle: 'Lượt khám đã hoàn tất',
      onTap: () => onNavigateToTab?.call(3),
    ),
    _row(
      icon: Icons.badge_outlined,
      color: AppColors.warning,
      title: 'Hồ sơ khám',
      subtitle: 'Thông tin cá nhân, thai kỳ, tiền sử',
      onTap: () => onNavigateToTab?.call(4),
    ),
  ]);

  Widget _group(List<Widget> rows) => Container(
    decoration: BoxDecoration(
      color: AppColors.surface,
      borderRadius: BorderRadius.circular(7),
      border: Border.all(color: AppColors.border),
    ),
    clipBehavior: Clip.antiAlias,
    child: Column(
      children: [
        for (var i = 0; i < rows.length; i++) ...[
          if (i > 0) const Divider(height: 1, indent: 56),
          rows[i],
        ],
      ],
    ),
  );

  Widget _row({
    required IconData icon,
    required Color color,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
  }) => Material(
    color: Colors.transparent,
    child: InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(
          children: [
            Container(
              width: 30,
              height: 30,
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(4),
              ),
              child: Icon(icon, color: color, size: 18),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 12,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
            const Icon(
              Icons.chevron_right_rounded,
              color: AppColors.textTertiary,
            ),
          ],
        ),
      ),
    ),
  );
}
