import 'dart:async' hide TimeoutException;
import 'dart:convert';

import '../core/network/api_exceptions.dart';
import '../core/network/api_client.dart';

import 'package:flutter/foundation.dart';

import '../models/appointment_model.dart';
import '../models/encounter_summary_model.dart';
import '../models/follow_up_order_model.dart';
import '../models/journey_queue_status_model.dart';
import '../models/notification_model.dart';
import '../models/paraclinical_plan_model.dart';
import '../models/patient_journey_model.dart';
import '../models/patient_model.dart';
import '../models/patient_visit_model.dart';
import '../models/queue_ticket_model.dart';
import '../models/visit_summary_model.dart';
import '../services/appointment_service.dart';
import '../services/encounter_service.dart';
import '../services/follow_up_service.dart';
import '../services/local_reminder_service.dart';
import '../services/notification_service.dart';
import '../services/patient_realtime_service.dart';
import '../services/patient_service.dart';
import '../services/patient_session_service.dart';
import '../services/queue_service.dart';

class JourneyNotice {
  final String key;
  final String message;
  final String? encounterId, proposedPlanId, serverId;
  final bool isRoomChangeOffer;
  final DateTime createdAt;
  bool isRead;
  JourneyNotice(
    this.key,
    this.message, {
    this.encounterId,
    this.proposedPlanId,
    this.serverId,
    this.isRoomChangeOffer = false,
    DateTime? createdAt,
    this.isRead = false,
  }) : createdAt = createdAt ?? DateTime.now();
}

class HomeProvider extends ChangeNotifier {
  final PatientService _patientService;
  final AppointmentService _appointmentService;
  final EncounterService _encounterService;
  final QueueService _queueService;
  final PatientSessionService _sessionService;
  final FollowUpService _followUpService;
  final PatientRealtimeService _realtimeService;
  final NotificationService _notificationService;
  final LocalReminderService _localReminderService;

  HomeProvider({
    PatientService? patientService,
    AppointmentService? appointmentService,
    EncounterService? encounterService,
    QueueService? queueService,
    PatientSessionService? sessionService,
    FollowUpService? followUpService,
    PatientRealtimeService? realtimeService,
    NotificationService? notificationService,
    LocalReminderService? localReminderService,
    bool loadOnCreate = true,
  }) : _patientService = patientService ?? PatientService(),
       _appointmentService = appointmentService ?? AppointmentService(),
       _encounterService = encounterService ?? EncounterService(),
       _queueService = queueService ?? QueueService(),
       _sessionService = sessionService ?? PatientSessionService(),
       _followUpService = followUpService ?? FollowUpService(),
       _realtimeService = realtimeService ?? PatientRealtimeService(),
       _notificationService = notificationService ?? NotificationService(),
       _localReminderService = localReminderService ?? LocalReminderService() {
    _boundSessionVersion = _sessionService.version;
    if (loadOnCreate) unawaited(loadHomeData());
  }

  bool _isLoading = false, _isRefreshing = false, _refreshingJourney = false;
  bool _pendingJourneyRefresh = false, _pendingIncludeFinalized = false;
  bool _disposed = false, _updatesEnabled = false, _liveConnecting = false;
  bool _isRealtimeConnected = false, _selectionPinned = false;
  bool _isJourneyStale = false, _isJourneyOffline = false;
  int _loadVersion = 0;
  int _offerSignalVersion = 0;
  late final int _boundSessionVersion;
  String? _errorMessage, _journeyError;
  DateTime? _lastUpdatedAt;
  PatientModel? _patient;
  AppointmentCheckModel? _appointmentCheck;
  EncounterSummaryModel? _encounterSummary;
  ParaclinicalPlanModel? _paraclinicalPlan;
  JourneyQueueStatus? _journeyQueueStatus;
  QueueTicketModel? _queueTicket;
  FollowUpOrderModel? _latestFollowUpOrder;
  List<PatientVisitModel> _visits = [];
  final List<JourneyNotice> _notices = [];
  Future<void>? _inboxLoad;
  String? _inboxError;
  final Set<String> _readingNotices = {};
  final Set<String> _loadingPaymentNotices = {};
  Timer? _pollTimer, _eventDebounce;

  bool get isLoading => _isLoading;
  bool get isRefreshing => _isRefreshing || _refreshingJourney;
  String? get errorMessage => _errorMessage;
  String? get journeyError => _journeyError;
  DateTime? get lastUpdatedAt => _lastUpdatedAt;
  int get offerSignalVersion => _offerSignalVersion;

  Set<String> roomChangeOfferIdsFor(String encounterId) {
    final target = encounterId.toLowerCase();
    return {
      for (final notice in _notices)
        if (notice.isRoomChangeOffer &&
            (notice.encounterId == null ||
                notice.encounterId!.toLowerCase() == target) &&
            notice.proposedPlanId != null &&
            notice.proposedPlanId!.isNotEmpty)
          notice.proposedPlanId!,
    };
  }
  bool get isRealtimeConnected => _isRealtimeConnected;
  bool get isJourneyStale => _isJourneyStale;
  bool get isJourneyOffline => _isJourneyOffline;
  bool get updatesEnabled => _updatesEnabled;
  PatientModel? get patient => _patient;
  AppointmentCheckModel? get appointmentCheck => _appointmentCheck;
  EncounterSummaryModel? get encounterSummary => _encounterSummary;
  ParaclinicalPlanModel? get paraclinicalPlan => _paraclinicalPlan;
  QueueTicketModel? get queueTicket => _queueTicket;
  FollowUpOrderModel? get latestFollowUpOrder => _latestFollowUpOrder;
  List<PatientVisitModel> get visits => List.unmodifiable(_visits);
  List<JourneyNotice> get notices => List.unmodifiable(_notices);

  String? get currentRoomTransferMessage {
    final current = journey;
    final step = current == null ? null : _currentMovableService(current);
    if (_isJourneyStale || step == null) return null;
    final prefix = _roomTransferKey(current!, step);
    return _notices
        .where((notice) => notice.key.startsWith(prefix))
        .firstOrNull
        ?.message;
  }

  String? get inboxError => _inboxError;
  int get unreadNoticeCount => _notices.where((n) => !n.isRead).length;
  String? get patientId => _sessionService.patientId;
  String get currentPhone => _sessionService.currentPhone;
  bool get hasActiveAppointment => _appointmentCheck?.hasAppointment == true;
  AppointmentModel? get activeAppointment => _appointmentCheck?.appointment;
  bool get hasActiveEncounter =>
      _encounterSummary != null && journey?.isFinalized != true;
  PatientJourney? get journey => _encounterSummary == null
      ? null
      : PatientJourney.build(
          _encounterSummary!,
          _paraclinicalPlan,
          queueStatus: _journeyQueueStatus,
          hasVerifiedPlan: !(_isJourneyStale && _lastUpdatedAt == null),
        );

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  bool _isCurrent(int version) =>
      !_disposed &&
      version == _loadVersion &&
      _sessionService.version == _boundSessionVersion;

  Future<VisitSummaryModel> loadVisitSummary(String encounterId) async {
    if (!_canViewVisitSummary(encounterId)) throw SessionChangedException();
    final summary = await _encounterService.getVisitSummary(encounterId);
    if (!_canViewVisitSummary(encounterId)) throw SessionChangedException();
    return summary;
  }

  Future<DownloadedFile> downloadVisitAttachment(
    String encounterId,
    String attachmentId,
  ) async {
    if (!_canViewVisitSummary(encounterId)) throw SessionChangedException();
    final file = await _encounterService.downloadVisitAttachment(attachmentId);
    if (!_canViewVisitSummary(encounterId)) throw SessionChangedException();
    return file;
  }

  bool _canViewVisitSummary(String encounterId) =>
      !_disposed &&
      _sessionService.version == _boundSessionVersion &&
      !_sessionService.isDemo &&
      _sessionService.isAuthenticated &&
      (_encounterSummary?.encounterId == encounterId ||
          _visits.any((visit) => visit.encounterId == encounterId));

  Future<void> loadHomeData({bool isRefresh = false}) async {
    final version = ++_loadVersion;
    _isRefreshing = isRefresh;
    _isLoading = !isRefresh;
    _errorMessage = null;
    _notify();
    final patientId = _sessionService.patientId;
    final issues = <String>[];
    final failures = <String, Object>{};
    Future<T?> read<T>(Future<T?> Function() action, String label) async {
      try {
        return await action();
      } catch (error) {
        issues.add('$label: ${patientErrorMessage(error)}');
        failures[label] = error;
        return null;
      }
    }

    try {
      if (patientId == null || patientId.isEmpty) {
        _clearData();
        return;
      }
      unawaited(refreshInbox());
      final profile = await read(_patientService.getMyProfile, 'Hồ sơ');
      if (!_isCurrent(version)) return;
      if (!failures.containsKey('Hồ sơ')) _patient = profile;
      if (profile != null) _sessionService.setPhone(profile.phone);
      final lookup = await Future.wait<Object?>([
        read(
          () => _encounterService.getPatientHistory(patientId),
          'Lịch sử lượt khám',
        ),
        read(
          () => _encounterService.getActiveEncounterByPatient(patientId),
          'Lượt khám hiện tại',
        ),
        // Follow-up permission is independent from viewing the current journey.
        read(
          () => _followUpService.getFollowUpOrdersByPatient(patientId),
          'Lịch tái khám',
        ),
      ]);
      if (!_isCurrent(version)) return;
      final history = lookup[0] as List<PatientVisitModel>?;
      final active = lookup[1] as EncounterSummaryModel?;
      final followUps = lookup[2] as List<FollowUpOrderModel>? ?? [];
      final completedEncounters = (history ?? const <PatientVisitModel>[])
          .where((visit) => visit.isFinalized)
          .map((visit) => visit.encounterId)
          .toSet();
      _latestFollowUpOrder = followUps
          .where((order) => order.canBookFor(patientId, completedEncounters))
          .firstOrNull;
      if (!failures.containsKey('Lịch sử lượt khám')) {
        _visits = history ?? [];
      }
      if (active != null &&
          !_visits.any((v) => v.encounterId == active.encounterId)) {
        _visits.insert(0, PatientVisitModel.fromSummary(active));
      }
      _appointmentCheck = null;
      // The profile may be unavailable while authorized appointment/history APIs work.
      final appointments = await read(
        () => _appointmentService.getAppointmentsByPatient(patientId),
        'Lịch hẹn',
      );
      if (!_isCurrent(version)) return;
      final upcoming =
          (appointments ?? <AppointmentModel>[])
              .where(
                (a) =>
                    a.scheduledTime.isAfter(DateTime.now()) &&
                    const {
                      'pending',
                      'confirmed',
                      '0',
                      '1',
                    }.contains(a.status.toLowerCase()),
              )
              .toList()
            ..sort((a, b) => a.scheduledTime.compareTo(b.scheduledTime));
      if (upcoming.isNotEmpty) {
        _appointmentCheck = AppointmentCheckModel(
          hasAppointment: true,
          appointment: upcoming.first,
        );
      }
      _errorMessage = issues.isEmpty ? null : issues.join('\n');
      final previousId = _sessionService.activeEncounterId;
      final pinnedExists =
          _selectionPinned && _visits.any((v) => v.encounterId == previousId);
      String? selectedId = pinnedExists ? previousId : active?.encounterId;
      selectedId ??= _visits.isNotEmpty ? _visits.first.encounterId : null;
      final lookupFailure =
          failures['Lịch sử lượt khám'] ?? failures['Lượt khám hiện tại'];
      // A failed lookup is not evidence that an existing visit disappeared.
      if (lookupFailure != null) {
        selectedId ??= _encounterSummary?.encounterId;
      }
      EncounterSummaryModel? selectedSummary;
      if (selectedId == active?.encounterId) selectedSummary = active;
      if (selectedId == null) {
        if (lookupFailure != null) {
          _markJourneyFailure(lookupFailure);
        } else {
          _clearJourney();
        }
        return;
      }
      await _readJourney(selectedId, version, initialSummary: selectedSummary);
      unawaited(scheduleLocalDeviceReminders());
    } catch (error) {
      if (_isCurrent(version)) {
        _errorMessage = patientErrorMessage(error);
        _markJourneyFailure(error);
      }
    } finally {
      if (_isCurrent(version)) {
        _isLoading = false;
        _isRefreshing = false;
        _notify();
        _ensureRealtime();
      }
    }
  }

  Future<void> scheduleLocalDeviceReminders() async {
    try {
      if (_latestFollowUpOrder != null) {
        await _localReminderService.scheduleFollowUpReminders(
          _latestFollowUpOrder!,
        );
      }
      if (_appointmentCheck?.appointment != null) {
        await _localReminderService.scheduleAppointmentReminders(
          _appointmentCheck!.appointment!,
        );
      }
    } catch (e) {
      debugPrint('Error scheduling local reminders: $e');
    }
  }

  Future<bool> runBackendRemindersCheck() async {
    return await _notificationService.runRemindersCheck();
  }

  bool get _canReadInbox =>
      !_disposed &&
      _sessionService.version == _boundSessionVersion &&
      _sessionService.isAuthenticated &&
      !_sessionService.isDemo &&
      ApiClient.authToken?.isNotEmpty == true;

  Future<void> refreshInbox() {
    if (!_canReadInbox) return Future.value();
    return _inboxLoad ??= _loadInbox().whenComplete(() => _inboxLoad = null);
  }

  Future<void> _loadInbox() async {
    try {
      final notifications = await _notificationService.getMyNotifications();
      if (!_canReadInbox) return;
      _inboxError = null;
      for (final notification in notifications) {
        _mergeServerNotice(notification, notify: false);
      }
    } catch (error) {
      if (!_canReadInbox) return;
      _inboxError = patientErrorMessage(error);
    }
    _notify();
  }

  Future<bool> markServerNotificationAsRead(String notificationId) async {
    if (!_canReadInbox || !_readingNotices.add(notificationId)) return false;
    try {
      final success = await _notificationService.markAsRead(notificationId);
      if (!_canReadInbox) return false;
      if (success) {
        for (final notice in _notices.where(
          (n) => n.serverId == notificationId,
        )) {
          notice.isRead = true;
        }
        _notify();
      }
      return success;
    } finally {
      _readingNotices.remove(notificationId);
    }
  }

  Future<void> _readJourney(
    String encounterId,
    int version, {
    EncounterSummaryModel? initialSummary,
    bool announce = false,
  }) async {
    final summary =
        initialSummary ??
        await _encounterService.getEncounterStatusSummary(encounterId);
    if (!_isCurrent(version)) return;
    if (summary == null) {
      _clearJourney();
      return;
    }
    if (summary.encounterId != encounterId) {
      throw ApiException('Lượt khám trả về không khớp yêu cầu.');
    }
    final previous = journey;
    final sameVisit = _encounterSummary?.encounterId == summary.encounterId;
    try {
      final result = await Future.wait<Object?>([
        _encounterService.getParaclinicalPlan(encounterId),
        _queueService.getQueueTicketByEncounter(encounterId),
      ]);
      if (!_isCurrent(version)) return;
      final plan = result[0] as ParaclinicalPlanModel?;
      JourneyQueueStatus? queueStatus;
      if (!summary.isFinalized &&
          plan != null &&
          plan.status.toLowerCase() == 'active' &&
          plan.steps.any((step) => step.status.toLowerCase() == 'inqueue')) {
        try {
          queueStatus = await _encounterService
              .getJourneyQueueStatus(encounterId)
              .timeout(const Duration(seconds: 4), onTimeout: () => null);
        } on ApiException {
          // Route guidance still has the plan estimates when live wait is unavailable.
        }
      }
      if (!_isCurrent(version)) return;
      // Commit one coherent summary/plan snapshot. A partial refresh must not
      // make old room assignments look newly synchronized.
      _encounterSummary = summary;
      _sessionService.setActiveEncounterId(summary.encounterId);
      _paraclinicalPlan = plan;
      _journeyQueueStatus = queueStatus;
      _queueTicket = result[1] as QueueTicketModel?;
    } catch (error) {
      if (!_isCurrent(version)) return;
      if (!sameVisit) {
        _encounterSummary = summary;
        _sessionService.setActiveEncounterId(summary.encounterId);
        _paraclinicalPlan = null;
        _journeyQueueStatus = null;
        _queueTicket = null;
        _lastUpdatedAt = null;
      }
      _markJourneyFailure(error);
      return;
    }
    if (!_isCurrent(version)) return;
    _lastUpdatedAt = DateTime.now();
    _journeyError = null;
    _isJourneyStale = false;
    _isJourneyOffline = false;
    if (announce && sameVisit && previous != null) {
      _announceChanges(previous, journey!);
    }
    if (_updatesEnabled) unawaited(_loadPaymentNotices(summary.encounterId));
  }

  void _markJourneyFailure(Object error) {
    _isJourneyStale = true;
    _isJourneyOffline = error is NetworkException || error is TimeoutException;
    _journeyError = _isJourneyOffline
        ? 'Không thể kết nối đến máy chủ để cập nhật lộ trình.'
        : 'Chưa tải được đầy đủ lộ trình. Hãy thử cập nhật lại.';
  }

  Future<void> refreshJourney({bool includeFinalized = false}) async {
    if (_disposed || _isLoading || _isRefreshing) return;
    if (_refreshingJourney) {
      _pendingJourneyRefresh = true;
      if (includeFinalized) _pendingIncludeFinalized = true;
      return;
    }
    if (_encounterSummary == null) {
      if (patientId != null) await loadHomeData(isRefresh: true);
      return;
    }
    if (_encounterSummary!.isFinalized &&
        !includeFinalized &&
        !_isJourneyStale) {
      return;
    }
    final version = _loadVersion;
    _refreshingJourney = true;
    _notify();
    try {
      await _readJourney(
        _encounterSummary!.encounterId,
        version,
        announce: true,
      );
    } catch (error) {
      if (_isCurrent(version)) _markJourneyFailure(error);
    } finally {
      _refreshingJourney = false;
      final shouldRetry = _pendingJourneyRefresh && !_disposed && _isCurrent(version);
      final retryIncludeFinalized = _pendingIncludeFinalized;
      _pendingJourneyRefresh = false;
      _pendingIncludeFinalized = false;
      if (_isCurrent(version)) {
        _notify();
        _ensureRealtime();
        if (shouldRetry) {
          unawaited(refreshJourney(includeFinalized: retryIncludeFinalized));
        }
      }
    }
  }

  Future<void> selectVisit(String encounterId) async {
    if (!_visits.any((v) => v.encounterId == encounterId)) return;
    final version = ++_loadVersion;
    _selectionPinned = true;
    _isLoading = true;
    _errorMessage = null;
    _clearJourney();
    _notify();
    try {
      await _readJourney(encounterId, version);
    } catch (error) {
      if (_isCurrent(version)) {
        _errorMessage = 'Không tải được lượt khám đã chọn.';
        _markJourneyFailure(error);
      }
    } finally {
      if (_isCurrent(version)) {
        _isLoading = false;
        _notify();
        _ensureRealtime();
      }
    }
  }

  void startUpdates() {
    if (_disposed || _updatesEnabled) return;
    _updatesEnabled = true;
    if (_encounterSummary case final summary?) {
      unawaited(_loadPaymentNotices(summary.encounterId));
    }
    _pollTimer = Timer.periodic(
      const Duration(seconds: 20),
      (_) => unawaited(refreshJourney()),
    );
    _ensureRealtime();
  }

  void stopUpdates() {
    _updatesEnabled = false;
    _pollTimer?.cancel();
    _eventDebounce?.cancel();
    _isRealtimeConnected = false;
    unawaited(_realtimeService.disconnect());
  }

  void _ensureRealtime() {
    if (_disposed ||
        !_updatesEnabled ||
        _liveConnecting ||
        _sessionService.version != _boundSessionVersion) {
      return;
    }
    final summary = _encounterSummary;
    if (summary == null || summary.isFinalized) {
      _isRealtimeConnected = false;
      unawaited(_realtimeService.disconnect());
      return;
    }
    _liveConnecting = true;
    final phone = currentPhone;
    bool watchingThisVisit() =>
        !_disposed &&
        _updatesEnabled &&
        _sessionService.version == _boundSessionVersion &&
        currentPhone == phone &&
        _encounterSummary?.encounterId == summary.encounterId;
    unawaited(
      _realtimeService
          .connect(
            encounterId: summary.encounterId,
            onEvent: (event, [payload]) {
              if (!watchingThisVisit()) return;
              if (event == 'RouteOfferAvailable' ||
                  (event == 'NotificationReceived' &&
                      payload is Map &&
                      payload['type'] == 'RouteOfferAvailable')) {
                _announceRouteOffer(summary.encounterId, event, payload);
              } else if (event == 'NotificationReceived') {
                _announceServerNotification(summary.encounterId, payload);
              }
              _eventDebounce?.cancel();
              _eventDebounce = Timer(
                const Duration(milliseconds: 200),
                () => unawaited(refreshJourney()),
              );
            },
            onConnectionChanged: (connected) {
              if (watchingThisVisit()) {
                _isRealtimeConnected = connected;
                _notify();
              }
            },
          )
          .catchError((Object error) {
            if (watchingThisVisit()) {
              _isRealtimeConnected = false;
              _notify();
            }
          })
          .whenComplete(() {
            _liveConnecting = false;
            if (!_disposed &&
                _encounterSummary?.encounterId != summary.encounterId) {
              _ensureRealtime();
            }
          }),
    );
  }

  ParaclinicalStepModel? _currentMovableService(PatientJourney journey) {
    final plan = journey.plan;
    if (plan == null || plan.status.toLowerCase() != 'active') return null;
    final current = journey.currentStep;
    if (current?.isService != true) return null;
    return plan.steps
        .where(
          (step) =>
              step.id == current!.id &&
              const {'pending', 'inqueue'}.contains(step.status.toLowerCase()),
        )
        .firstOrNull;
  }

  String _roomTransferKey(PatientJourney journey, ParaclinicalStepModel step) =>
      'route-room:${journey.summary.encounterId}:${journey.plan!.id}:${step.id}:${step.assignedRoomId}:';

  void _announceChanges(PatientJourney before, PatientJourney after) {
    if (!before.isFinalized && after.isFinalized) {
      _addNotice(
        '${after.summary.encounterId}:finalized',
        'Bác sĩ đã hoàn tất lượt khám của bạn.',
      );
    }
    final current = _currentMovableService(after);
    final previous = _currentMovableService(before);
    String? movedStepId;
    if (current != null &&
        previous != null &&
        before.plan?.id == after.plan?.id &&
        previous.id == current.id &&
        previous.assignedRoomId != null &&
        current.assignedRoomId != null &&
        previous.assignedRoomId != current.assignedRoomId &&
        current.roomName.isNotEmpty) {
      movedStepId = current.id;
      final keptWait =
          previous.enqueuedAt != null &&
          previous.enqueuedAt == current.enqueuedAt;
      final number = current.queueNumber;
      _addNotice(
        '${_roomTransferKey(after, current)}${previous.assignedRoomId}',
        'Bạn được chuyển sang ${current.roomName}'
            '${number == null ? '' : ', số thứ tự mới #$number'}.'
            '${keptWait ? ' Giờ vào hàng của bạn được giữ nguyên.' : ''}',
        encounterId: after.summary.encounterId,
      );
    }
    for (final step in after.steps) {
      if (step.id == movedStepId) continue;
      final old = before.steps.where((s) => s.id == step.id).firstOrNull;
      if (old != null &&
          (old.state != step.state ||
              old.statusLabel != step.statusLabel ||
              old.location != step.location)) {
        _addNotice(
          [
            after.summary.encounterId,
            step.id,
            step.state.name,
            step.statusLabel,
            step.location,
          ].join(':'),
          '${step.title}: ${step.statusLabel}.${step.location.isEmpty ? '' : ' ${step.location}'}',
        );
      }
    }
  }

  bool _looksLikeRoomChangeOffer({String? trigger, String? message}) {
    final normalizedTrigger = trigger?.trim().toLowerCase();
    if (normalizedTrigger == 'bottleneckreroute' ||
        normalizedTrigger == 'staffsuggested') {
      return true;
    }
    final normalizedMessage = message?.toLowerCase() ?? '';
    return normalizedMessage.contains('đổi phòng') ||
        normalizedMessage.contains('chuyển sang') ||
        normalizedMessage.contains('quá tải');
  }

  void _announceRouteOffer(String encounterId, String event, Object? payload) {
    if (payload is! Map || payload['encounterId'] != encounterId) return;
    final direct = event == 'RouteOfferAvailable';
    Object? details = direct ? payload['offer'] : payload['payloadJson'];
    if (!direct && details is String) {
      try {
        details = jsonDecode(details);
      } on FormatException {
        return;
      }
    }
    if (details is! Map) return;
    final id = direct ? payload['id'] : details['planId'];
    if (id is! String || id.isEmpty) return;
    final minutes = details['savedMinutes'];
    final serverMessage = payload['message']?.toString().trim();
    final resolvedMessage = serverMessage != null && serverMessage.isNotEmpty
        ? serverMessage
        : minutes is int && minutes > 0
        ? 'Có lộ trình nhanh hơn khoảng $minutes phút'
        : 'Có đề xuất tối ưu lộ trình';
    final isRoomChange = _looksLikeRoomChangeOffer(
      trigger: details['trigger']?.toString(),
      message: resolvedMessage,
    );
    _offerSignalVersion++;
    _addNotice(
      'route-offer:$encounterId:$id',
      resolvedMessage,
      encounterId: encounterId,
      proposedPlanId: id,
      isRoomChangeOffer: isRoomChange,
    );
  }

  void _announceServerNotification(String encounterId, Object? payload) {
    if (payload is! Map) {
      _addNotice(
        'notification:${DateTime.now().millisecondsSinceEpoch}',
        'Có thông báo mới từ bệnh viện.',
        encounterId: encounterId,
      );
      return;
    }
    if (payload['encounterId'] != encounterId &&
        (payload['encounterId'] != null || payload['patientId'] != patientId)) {
      return;
    }
    _mergeServerNotice(
      NotificationModel.fromJson(Map<String, dynamic>.from(payload)),
    );
  }

  void _mergeServerNotice(
    NotificationModel notification, {
    bool notify = true,
  }) {
    if (notification.patientId != null && notification.patientId != patientId) {
      return;
    }
    final encounterId = notification.encounterId;
    final details = notification.parsedPayload;
    final isPayment = notification.type == 'PaymentSuccess';
    final ref = (details?['referenceId'] ?? details?['orderCode'])?.toString();
    final offerId = notification.type == 'RouteOfferAvailable'
        ? (details?['planId']?.toString())
        : null;
    final message = notification.message?.trim() ?? '';
    final title = notification.title?.trim() ?? '';
    final serverId = notification.id.isEmpty ? null : notification.id;
    final key = switch ((encounterId, offerId, ref)) {
      (final id?, final plan?, _) when plan.isNotEmpty =>
        'route-offer:$id:$plan',
      (final id?, _, final reference?) when isPayment && reference.isNotEmpty =>
        'payment:$id:$reference',
      _ =>
        'notification:${serverId ?? notification.createdAt.microsecondsSinceEpoch}',
    };
    final resolvedMessage = message.isNotEmpty
        ? message
        : title.isNotEmpty
        ? title
        : isPayment
        ? 'Đã chuyển tiền thành công qua PayOS.'
        : 'Có thông báo mới từ bệnh viện.';
    final isRoomChange =
        notification.type == 'RouteOfferAvailable' &&
        _looksLikeRoomChangeOffer(
          trigger: details?['trigger']?.toString(),
          message: '$title $resolvedMessage',
        );
    final existingNotice = _notices.where((n) => n.key == key).firstOrNull;
    if (offerId != null &&
        offerId.isNotEmpty &&
        (existingNotice == null ||
            (isRoomChange && !existingNotice.isRoomChangeOffer))) {
      _offerSignalVersion++;
    }
    _addNotice(
      key,
      resolvedMessage,
      encounterId: encounterId,
      proposedPlanId: offerId,
      serverId: serverId,
      isRoomChangeOffer: isRoomChange,
      createdAt: notification.createdAt,
      isRead: notification.isRead,
      notify: notify,
    );
  }

  Future<void> _loadPaymentNotices(String encounterId) async {
    if (!_sessionService.isAuthenticated ||
        _sessionService.isDemo ||
        !_loadingPaymentNotices.add(encounterId)) {
      return;
    }
    final version = _loadVersion;
    try {
      final notifications = await _encounterService.getNotifications(
        encounterId,
      );
      if (!_isCurrent(version) ||
          _encounterSummary?.encounterId != encounterId) {
        return;
      }
      for (final notification in notifications.reversed) {
        if (notification['type'] == 'PaymentSuccess') {
          _announceServerNotification(encounterId, notification);
        }
      }
    } on ApiException {
      // Retry on the next journey refresh.
    } finally {
      _loadingPaymentNotices.remove(encounterId);
    }
  }

  void addPaymentSuccessNotice({
    required String encounterId,
    required String orderId,
    required String message,
  }) {
    final key = 'payment:$encounterId:$orderId';
    final existing = _notices.indexWhere((n) => n.key == key);
    if (existing >= 0) {
      final previous = _notices[existing];
      _notices[existing] = JourneyNotice(
        key,
        message,
        encounterId: encounterId,
        serverId: previous.serverId,
        createdAt: previous.createdAt,
        isRead: previous.isRead,
      );
      _notify();
      return;
    }
    _addNotice(key, message, encounterId: encounterId);
  }

  void _addNotice(
    String key,
    String message, {
    String? encounterId,
    String? proposedPlanId,
    String? serverId,
    bool isRoomChangeOffer = false,
    DateTime? createdAt,
    bool isRead = false,
    bool notify = true,
  }) {
    final existing = _notices.indexWhere((n) => n.key == key);
    if (existing >= 0 && serverId == null) return;
    final previous = existing < 0 ? null : _notices.removeAt(existing);
    final notice = JourneyNotice(
      key,
      key.startsWith('payment:') ? previous?.message ?? message : message,
      encounterId: encounterId,
      proposedPlanId: proposedPlanId,
      serverId: serverId,
      isRoomChangeOffer:
          isRoomChangeOffer || (previous?.isRoomChangeOffer == true),
      createdAt: createdAt,
      isRead:
          isRead ||
          (previous?.serverId == serverId && previous?.isRead == true),
    );
    final index = _notices.indexWhere(
      (item) => !item.createdAt.isAfter(notice.createdAt),
    );
    _notices.insert(index < 0 ? _notices.length : index, notice);
    if (_notices.length > 50) _notices.removeLast();
    if (notify) _notify();
  }

  void markNoticesRead() {
    for (final notice in _notices) {
      if (notice.serverId == null || notice.encounterId != null) {
        notice.isRead = true;
      }
    }
    _notify();
  }

  void _clearJourney() {
    _encounterSummary = null;
    _paraclinicalPlan = null;
    _journeyQueueStatus = null;
    _queueTicket = null;
    _journeyError = null;
    _lastUpdatedAt = null;
    _isJourneyStale = false;
    _isJourneyOffline = false;
    _isRealtimeConnected = false;
    unawaited(_realtimeService.disconnect());
  }

  void _clearData() {
    _patient = null;
    _appointmentCheck = null;
    _latestFollowUpOrder = null;
    _visits = [];
    _notices.clear();
    _inboxError = null;
    _clearJourney();
  }

  void logout() {
    _loadVersion++;
    stopUpdates();
    _selectionPinned = false;
    _clearData();
    _isLoading = false;
    _isRefreshing = false;
    _errorMessage = null;
    _notify();
  }

  void retry() => unawaited(loadHomeData());

  @override
  void dispose() {
    _disposed = true;
    _loadVersion++;
    stopUpdates();
    super.dispose();
  }
}
