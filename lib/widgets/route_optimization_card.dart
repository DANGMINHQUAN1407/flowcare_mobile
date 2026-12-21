import 'dart:async';

import 'package:flutter/material.dart';

import '../core/network/api_client.dart';
import '../core/network/api_exceptions.dart';
import '../core/theme/app_colors.dart';
import '../models/paraclinical_plan_model.dart';
import '../models/route_optimization_model.dart';

import '../services/patient_session_service.dart';
import '../services/route_optimization_service.dart';
import 'journey_timing_card.dart';

class RouteOptimizationCard extends StatefulWidget {
  final String encounterId, patientId;
  final bool isStale;
  final bool allowOptimization;
  final DateTime? refreshToken;
  final int refreshVersion;
  final Future<void> Function() onChanged;
  final RouteOptimizationService? service;
  final ParaclinicalPlanModel? currentPlan;
  final String? requestedOfferId;
  final ValueChanged<String>? onRouteReviewed;

  /// Text of the hospital notification that announced [offerId], if known,
  /// so a room-change offer shows the same wording the patient was sent.
  final String? Function(String offerId)? offerMessageFor;

  /// Called after a frame whenever an open room-change offer from the
  /// hospital appears (true) or goes away (false).
  final ValueChanged<bool>? onRoomChangeOfferChanged;
  const RouteOptimizationCard({
    super.key,
    required this.encounterId,
    required this.patientId,
    required this.onChanged,
    this.isStale = false,
    this.allowOptimization = true,
    this.refreshToken,
    this.refreshVersion = 0,
    this.service,
    this.currentPlan,
    this.requestedOfferId,
    this.onRouteReviewed,
    this.offerMessageFor,
    this.onRoomChangeOfferChanged,
  });
  @override
  State<RouteOptimizationCard> createState() => _RouteOptimizationCardState();
}

class _RouteOptimizationCardState extends State<RouteOptimizationCard> {
  late final RouteOptimizationService _service;
  late final int _session, _apiVersion;
  RouteOptimizationEligibility? _eligibility;
  ParaclinicalPlanModel? _appliedPlan;
  ParaclinicalPlanModel? _previousPlan;
  Timer? _expiryTimer;
  String? _error, _notice;
  String? _reviewedOfferId;
  String? _checkedWithoutOfferPlanId;
  bool _loading = false, _sending = false, _pendingReload = false;
  bool _reportedRoomChangeOffer = false;
  bool get _allowed =>
      !PatientSessionService().isDemo && ApiClient.authToken != null;
  bool get _current =>
      mounted &&
      _session == PatientSessionService().version &&
      _apiVersion == ApiClient.sessionVersion &&
      PatientSessionService().patientId == widget.patientId;
  bool get _canLoad =>
      _current && _allowed && !_loading && !_sending && !widget.isStale;
  bool _sameId(String? a, String? b) =>
      a != null && b != null && a.toLowerCase() == b.toLowerCase();
  bool get _routeLocked =>
      widget.currentPlan?.isProposed != true &&
      (widget.currentPlan?.isLocked == true ||
          _eligibility?.reason == 'ROUTE_LOCKED');
  bool get _routeAccepted =>
      _appliedPlan?.acceptedOfferSavedMinutes != null ||
      widget.currentPlan?.acceptedOfferSavedMinutes != null ||
      (_eligibility?.reason == 'ROUTE_ALREADY_ACCEPTED' &&
          (widget.currentPlan == null ||
              _sameId(_eligibility?.activePlanId, widget.currentPlan?.id)));
  bool get _hasRoomChangeOffer => _isOpenRoomChangeOffer(_eligibility);
  bool get _canRespond =>
      _canLoad &&
      (_hasRoomChangeOffer ||
          (widget.allowOptimization && !_routeLocked && !_routeAccepted));

  // A room change the hospital offered is shown with its own accept/decline
  // buttons wherever the card is (route tab or a notification), even when the
  // notification tapped was for an older offer that this one replaced.
  bool _isOpenRoomChangeOffer(RouteOptimizationEligibility? data) =>
      data != null &&
      data.canOptimize &&
      data.proposedPlanId != null &&
      _sameId(data.offer?.id, data.proposedPlanId) &&
      _sameId(data.offer?.encounterId, widget.encounterId) &&
      data.offer?.isRoomChangeOffer == true &&
      (widget.currentPlan == null ||
          _sameId(data.activePlanId, widget.currentPlan?.id)) &&
      !_expired(data);

  /// Opened from a notification whose offer is no longer the open one.
  bool get _notificationOutdated =>
      widget.requestedOfferId != null &&
      !_sameId(widget.requestedOfferId, _eligibility?.proposedPlanId);

  @override
  void initState() {
    super.initState();
    _service = widget.service ?? RouteOptimizationService();
    _session = PatientSessionService().version;
    _apiVersion = ApiClient.sessionVersion;
    unawaited(_load());
  }

  @override
  void didUpdateWidget(covariant RouteOptimizationCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    final previous = oldWidget.currentPlan;
    final current = widget.currentPlan;
    if (current?.isLocked == true && previous?.isLocked != true) {
      _reviewedOfferId = null;
    }
    if (previous != null && current != null && previous.id != current.id) {
      _previousPlan = previous;
      if (_appliedPlan?.id != current.id) {
        _appliedPlan = current;
        _notice =
            current.isProposed && current.acceptedOfferSavedMinutes != null
            ? 'Phương án bạn chọn đang chờ bác sĩ duyệt và khóa.'
            : 'Lộ trình đã thay đổi. Hãy xem lại dịch vụ và phòng được phân công.';
      }
    }
    if (oldWidget.refreshToken != widget.refreshToken ||
        oldWidget.refreshVersion != widget.refreshVersion ||
        previous?.id != current?.id ||
        previous?.isLocked != current?.isLocked ||
        (oldWidget.isStale && !widget.isStale)) {
      _scheduleReload();
    }
  }

  void _scheduleReload() {
    if (_canLoad) {
      unawaited(_load());
    } else if (_current && _allowed && !widget.isStale && (_loading || _sending)) {
      _pendingReload = true;
    }
  }

  @override
  void dispose() {
    _expiryTimer?.cancel();
    if (widget.service == null) _service.close();
    super.dispose();
  }

  bool _expired(RouteOptimizationEligibility data) =>
      data.expiresAt?.isAfter(DateTime.now()) == false;

  bool _matchesRequest(RouteOptimizationEligibility? data) =>
      widget.requestedOfferId == null ||
      _sameId(widget.requestedOfferId, data?.proposedPlanId);

  void _showEligibility(RouteOptimizationEligibility data) {
    _expiryTimer?.cancel();
    if (_reviewedOfferId != data.proposedPlanId) _reviewedOfferId = null;
    _eligibility = data;
    _error = null;
    final expires = data.expiresAt;
    if (data.offer != null && expires != null && !_expired(data)) {
      _expiryTimer = Timer(expires.difference(DateTime.now()), () {
        if (_current) setState(() {});
      });
    }
  }

  Future<void> _load({bool review = false}) async {
    if (!_canLoad || (review && !_canRespond)) return;
    setState(() => _loading = true);
    try {
      final fetch =
          review && widget.requestedOfferId == null && !_hasRoomChangeOffer
          ? _service.requestOptimization
          : _service.eligibility;
      final data = await fetch(widget.encounterId, widget.patientId);
      if (!_current) return;
      setState(() {
        final previous = _eligibility;
        if (previous?.proposedPlanId != null &&
            previous!.proposedPlanId != data.proposedPlanId) {
          if (previous.proposedPlanId == data.activePlanId) {
            _notice = widget.currentPlan?.isProposed == true
                ? 'Phương án bạn chọn đang chờ bác sĩ duyệt và khóa.'
                : 'Lộ trình tối ưu đã được áp dụng.';
          } else if (_expired(previous)) {
            _notice = 'Đề xuất tối ưu đã hết hạn.';
          } else {
            _notice =
                'Đề xuất đã thay đổi. Hãy xem lại lộ trình trước khi xác nhận.';
          }
        }
        if (_appliedPlan?.id != data.activePlanId) _appliedPlan = null;
        _showEligibility(data);
        if (data.reason != 'NO_BETTER_ROUTE') {
          _checkedWithoutOfferPlanId = null;
        } else if (review) {
          _checkedWithoutOfferPlanId = data.activePlanId;
        }
        if (((review || widget.requestedOfferId != null) &&
                _matchesRequest(data) &&
                data.canOptimize &&
                !_expired(data)) ||
            _isOpenRoomChangeOffer(data)) {
          _reviewedOfferId = data.proposedPlanId;
        }
      });
      final activePlanId = data.activePlanId;
      if (activePlanId != null &&
          !data.canOptimize &&
          (data.reason == 'ROUTE_LOCKED' ||
              data.reason == 'TOO_FEW_STEPS' ||
              (review && data.reason == 'NO_BETTER_ROUTE'))) {
        widget.onRouteReviewed?.call(activePlanId);
      }
    } catch (error) {
      if (_current) setState(() => _error = patientErrorMessage(error));
    } finally {
      if (_current) {
        setState(() => _loading = false);
        if (_pendingReload && _canLoad) {
          _pendingReload = false;
          unawaited(_load());
        }
      }
    }
  }

  Future<void> _confirmAccept(RouteOptimizationEligibility offer) async {
    if (!_canRespond) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Bạn có chấp nhận lộ trình đề xuất không?'),
        content: Text(
          offer.offer?.isRoomChangeOffer == true
              ? 'Sau khi xác nhận, hệ thống sẽ chuyển dịch vụ sang phòng mới theo đề xuất và cập nhật thay cho lộ trình hiện tại.'
              : widget.currentPlan?.isProposed == true
              ? 'Phương án bạn chọn sẽ được gửi cho bác sĩ để duyệt và khóa lộ trình.'
              : 'Sau khi xác nhận, app sẽ áp dụng thứ tự mới và dừng tối ưu cho lộ trình này. Bác sĩ có thể khóa lộ trình trên màn hình của mình.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Quay lại'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Xác nhận chấp nhận'),
          ),
        ],
      ),
    );
    if (confirmed != true || !_current) return;
    final latest = _eligibility;
    if (_expired(offer) ||
        latest == null ||
        latest.proposedPlanId != offer.proposedPlanId) {
      setState(() {
        _notice = _expired(offer)
            ? 'Đề xuất tối ưu đã hết hạn.'
            : 'Đề xuất đã thay đổi. Hãy xem lại trước khi xác nhận.';
      });
      return;
    }
    await _respond(latest);
  }

  Future<void> _decline(RouteOptimizationEligibility offer) async {
    final reason = await showDialog<String>(
      context: context,
      builder: (_) => const _DeclineRouteDialog(),
    );
    if (reason == null || !_current) return;
    if (!identical(_eligibility, offer) || _expired(offer)) {
      setState(() {
        _notice = _expired(offer)
            ? 'Đề xuất tối ưu đã hết hạn.'
            : 'Đề xuất đã thay đổi. Hãy xem lại trước khi từ chối.';
      });
      return;
    }
    await _respond(offer, reason: reason);
  }

  Future<void> _respond(
    RouteOptimizationEligibility offer, {
    String? reason,
  }) async {
    final id = offer.proposedPlanId;
    if (!_canRespond ||
        id == null ||
        id != _reviewedOfferId ||
        _expired(offer) ||
        !identical(_eligibility, offer)) {
      return;
    }
    setState(() {
      _sending = true;
      _notice = null;
      _error = null;
    });
    var refresh = true;
    try {
      if (reason == null) {
        final previousPlan = widget.currentPlan;
        final plan = await _service.accept(
          widget.encounterId,
          widget.patientId,
          id,
        );
        if (!_current) return;
        setState(() {
          _eligibility = null;
          _appliedPlan = plan;
          _previousPlan = previousPlan;
          _notice = plan.isProposed
              ? 'Đã gửi phương án bạn chọn. Chờ bác sĩ duyệt và khóa lộ trình.'
              : 'Đã áp dụng lộ trình tối ưu.';
        });
        refresh = false;
        widget.onRouteReviewed?.call(plan.id);
        unawaited(widget.onChanged());
      } else {
        final data = await _service.decline(
          widget.encounterId,
          widget.patientId,
          id,
          reason,
        );
        if (!_current) return;
        setState(() {
          _showEligibility(data);
          _notice = 'Đã từ chối đề xuất.';
        });
        final activePlanId = data.activePlanId;
        if (activePlanId != null) widget.onRouteReviewed?.call(activePlanId);
        refresh = false;
      }
    } catch (error) {
      if (!_current) return;
      setState(() {
        _eligibility = null;
        _notice = _responseError(error);
      });
      unawaited(widget.onChanged());
    } finally {
      if (_current) {
        final shouldReload = refresh || _pendingReload;
        _pendingReload = false;
        setState(() {
          _sending = false;
          _reviewedOfferId = null;
        });
        if (shouldReload) await _load();
      }
    }
  }

  String _responseError(Object error) {
    if (error is ApiException) {
      final codes = error.codes;
      if (codes.contains('OFFER_EXPIRED')) return 'Đề xuất tối ưu đã hết hạn.';
      if (codes.contains('ROUTE_ALREADY_ACCEPTED')) return error.message;
      if (codes.contains('ROUTE_LOCKED') ||
          codes.contains('OFFER_NOT_FEASIBLE') ||
          codes.contains('OFFER_NOT_WORTH') ||
          codes.contains('NO_OPEN_OFFER')) {
        return '${error.message} Bạn tiếp tục theo lộ trình hiện tại.';
      }
      if (codes.contains('OFFER_STALE') || error.statusCode == 409) {
        return '${error.message} Bạn tiếp tục theo lộ trình hiện tại. Hãy xem và xác nhận lại nếu có đề xuất mới.';
      }
    }
    return 'Chưa xác minh được phản hồi. ${patientErrorMessage(error)}';
  }

  void _reportRoomChangeOffer(bool open) {
    if (open == _reportedRoomChangeOffer) return;
    _reportedRoomChangeOffer = open;
    final callback = widget.onRoomChangeOfferChanged;
    if (callback == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _reportedRoomChangeOffer == open) callback(open);
    });
  }

  /// The offer whose two totals are in play: the one still open, else the one
  /// the patient has just taken.
  ParaclinicalPlanModel? get _offerPlan {
    final live = _eligibility;
    if (live != null && _sameId(live.offer?.id, live.proposedPlanId)) {
      return live.offer;
    }
    return _appliedPlan;
  }

  /// That offer's two totals as `replaced → offered`, measured together against
  /// the same queues when the offer was made.
  (int, int)? _offerTotals() {
    final live = _eligibility;
    if (live != null && _sameId(live.offer?.id, live.proposedPlanId)) {
      final current = live.currentTotalMinutes;
      final offered = live.offeredTotalMinutes;
      if (current != null && offered != null) return (current, offered);
    }
    final current = _appliedPlan?.offerCurrentTotalMinutes;
    final offered = _appliedPlan?.offerOfferedTotalMinutes;
    return current != null && offered != null ? (current, offered) : null;
  }

  /// The minutes to show on [plan]. The route the offer replaces and the route
  /// it offers carry the offer's own totals, so they differ by exactly the
  /// saving shown; a plan's `estimatedTotalMinutes` was fixed the day that plan
  /// was created and must not stand in for them.
  double? _routeMinutes(ParaclinicalPlanModel plan) {
    final totals = _offerTotals();
    final offer = _offerPlan;
    if (totals == null || offer == null) return plan.estimatedTotalMinutes;
    if (_sameId(plan.id, offer.id)) return totals.$2.toDouble();
    final baseId = _eligibility != null
        ? _eligibility!.activePlanId
        : offer.offerBasePlanId;
    if (baseId == null || _sameId(plan.id, baseId)) return totals.$1.toDouble();
    return plan.estimatedTotalMinutes;
  }

  /// Services the offer moves to another room, compared with the route the
  /// patient is following now.
  List<_RoomChange> _roomChanges(ParaclinicalPlanModel offer) {
    final current = widget.currentPlan;
    if (current == null) return const [];
    String keyOf(ParaclinicalStepModel step) =>
        (step.medicalOrderId ?? step.preExamOrderId ?? step.serviceTypeName)
            .toLowerCase();
    final before = {for (final step in current.steps) keyOf(step): step};
    return [
      for (final step in offer.steps)
        if (before[keyOf(step)] case final old?
            when !step.isResolved &&
                (old.assignedRoomId != null && step.assignedRoomId != null
                    ? !_sameId(old.assignedRoomId, step.assignedRoomId)
                    : old.roomName != step.roomName))
          _RoomChange(step.serviceTypeName, old.location, step.location),
    ];
  }

  Widget _roomChangeOfferCard(
    RouteOptimizationEligibility data, {
    required bool reviewing,
    required bool enabled,
  }) {
    final offer = data.offer!;
    final changes = _roomChanges(offer);
    final serverMessage = widget.offerMessageFor?.call(offer.id)?.trim();
    final message = serverMessage != null && serverMessage.isNotEmpty
        ? serverMessage
        : changes.length == 1
        ? 'Phòng hiện tại đang đông. Bệnh viện đề xuất chuyển ${changes.first.service} sang ${changes.first.to} để làm sớm hơn. Bạn có thể đồng ý chuyển phòng hoặc giữ nguyên lộ trình.'
        : 'Bệnh viện đề xuất chuyển bạn sang phòng khác để làm sớm hơn. Bạn có thể đồng ý chuyển phòng hoặc giữ nguyên lộ trình.';
    final pending = offer.steps.where((step) => !step.isResolved).toList();
    const label = TextStyle(
      fontSize: 12,
      fontWeight: FontWeight.w700,
      color: AppColors.textSecondary,
    );
    return Container(
      key: const ValueKey('route-optimization-card'),
      decoration: BoxDecoration(
        color: AppColors.warningLight,
        border: Border.all(color: AppColors.warning, width: 1.5),
        borderRadius: BorderRadius.circular(8),
      ),
      padding: const EdgeInsets.all(16),
      child: Column(
        key: const ValueKey('room-change-offer'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(Icons.swap_horiz_rounded, color: AppColors.warning),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  'Bệnh viện đề xuất đổi phòng',
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
                ),
              ),
              IconButton(
                tooltip: 'Cập nhật đề xuất',
                onPressed: _canLoad ? _load : null,
                icon: const Icon(Icons.refresh),
              ),
            ],
          ),
          if (_loading || _sending) ...[
            const LinearProgressIndicator(),
            const Text('Đang kiểm tra lộ trình, vui lòng chờ.'),
          ],
          if (_notice != null) Text(_notice!),
          if (widget.isStale)
            const Text('Cập nhật lượt khám để xem đề xuất mới nhất.'),
          if (_notificationOutdated)
            const Text(
              'Thông báo này đã cũ. Dưới đây là đề xuất đổi phòng mới nhất của bệnh viện.',
            ),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(6),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Nội dung thông báo', style: label),
                const SizedBox(height: 4),
                Text(message, style: const TextStyle(height: 1.4)),
              ],
            ),
          ),
          const SizedBox(height: 12),
          if (changes.isNotEmpty) ...[
            const Text('Thay đổi phòng', style: label),
            for (final change in changes)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      change.service,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    Text(
                      'Phòng cũ: ${change.from.isEmpty ? 'Chưa rõ' : change.from}',
                      style: const TextStyle(
                        color: AppColors.textSecondary,
                        decoration: TextDecoration.lineThrough,
                      ),
                    ),
                    Text(
                      'Phòng mới: ${change.to.isEmpty ? 'Chưa rõ' : change.to}',
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        color: AppColors.primary,
                      ),
                    ),
                  ],
                ),
              ),
            const SizedBox(height: 12),
          ] else if (pending.isNotEmpty) ...[
            const Text('Phòng đề xuất', style: label),
            for (final step in pending)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  '${step.serviceTypeName}: ${step.location.isEmpty ? 'Chưa rõ' : step.location}',
                ),
              ),
            const SizedBox(height: 12),
          ],
          if (data.savedMinutes case final minutes? when minutes > 0)
            Text(
              'Dự kiến tiết kiệm $minutes phút.',
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
          if (data.expiresAt case final expires?)
            Text(
              'Có hiệu lực đến ${TimeOfDay.fromDateTime(expires.toLocal()).format(context)}',
            ),
          if (_error != null)
            Text(_error!, style: const TextStyle(color: AppColors.warning)),
          const SizedBox(height: 8),
          if (reviewing) ...[
            _RouteStepsSection(
              key: ValueKey('proposed-route-${offer.id}'),
              title: 'Lộ trình đề xuất',
              plan: offer,
              totalMinutes: data.offeredTotalMinutes?.toDouble(),
            ),
            const SizedBox(height: 8),
            FilledButton(
              key: const ValueKey('accept-route-offer'),
              onPressed: enabled ? () => _confirmAccept(data) : null,
              child: const Text('Chấp nhận đề xuất'),
            ),
            OutlinedButton(
              onPressed: enabled ? () => _decline(data) : null,
              child: const Text('Từ chối đề xuất'),
            ),
          ] else
            FilledButton(
              onPressed: _canRespond ? () => _load(review: true) : null,
              child: const Text('Xem đề xuất'),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!_allowed) return const SizedBox.shrink();
    final data = _eligibility;
    final offer = data?.offer;
    final expired = data != null && _expired(data);
    final roomChangeOffer = _isOpenRoomChangeOffer(data);
    final validOffer =
        roomChangeOffer ||
        (widget.allowOptimization &&
            !_routeLocked &&
            !_routeAccepted &&
            _matchesRequest(data) &&
            (widget.currentPlan == null ||
                _sameId(data?.activePlanId, widget.currentPlan?.id)) &&
            data?.canOptimize == true &&
            data?.proposedPlanId != null &&
            _sameId(offer?.id, data?.proposedPlanId) &&
            _sameId(offer?.encounterId, widget.encounterId));
    final reviewing =
        validOffer && _sameId(_reviewedOfferId, data?.proposedPlanId);
    final enabled = _canRespond && _error == null && reviewing && !expired;
    final reviewedOffer = reviewing && !expired ? data : null;
    _reportRoomChangeOffer(roomChangeOffer);
    if (roomChangeOffer) {
      return _roomChangeOfferCard(data!, reviewing: reviewing, enabled: enabled);
    }
    final beforeApproval = widget.currentPlan?.isProposed == true;
    final currentPlan = beforeApproval || widget.onRouteReviewed != null
        ? widget.currentPlan
        : null;
    final appliedPlan = _appliedPlan ?? widget.currentPlan;
    final canRequest =
        widget.requestedOfferId == null &&
        (beforeApproval ||
            (widget.onRouteReviewed != null &&
                widget.currentPlan?.status.toLowerCase() == 'active')) &&
        widget.allowOptimization &&
        !_routeLocked &&
        !_routeAccepted &&
        !(data?.activePlanId == widget.currentPlan?.id &&
            data?.reason == 'TOO_FEW_STEPS');
    final showOptimize =
        (!reviewing || expired) &&
        (roomChangeOffer || canRequest || (validOffer && !expired));
    final checkedWithoutOffer =
        data?.reason == 'NO_BETTER_ROUTE' &&
        _checkedWithoutOfferPlanId != null &&
        _checkedWithoutOfferPlanId == data?.activePlanId &&
        _checkedWithoutOfferPlanId == widget.currentPlan?.id;
    final reason = switch (data?.reason) {
      _
          when widget.requestedOfferId == data?.activePlanId &&
              widget.requestedOfferId != null =>
        'Đề xuất trong thông báo đã được áp dụng.',
      _ when widget.requestedOfferId != null => 'Đề xuất trong thông báo đã hết hiệu lực. Mở tab Lộ trình để xem cập nhật mới nhất.',
      _ when checkedWithoutOffer && beforeApproval => 'Chưa có phương án tiết kiệm thời gian hơn. Phương án hiện tại vẫn đang chờ bác sĩ duyệt.',
      _ when checkedWithoutOffer => 'Đã tính lại theo hàng đợi hiện tại. Chưa có phương án đáp ứng ràng buộc của bác sĩ và mức tiết kiệm yêu cầu. Bạn tiếp tục theo lộ trình hiện tại.',
      'TOO_FEW_STEPS' => 'Cần ít nhất hai y lệnh còn chờ để tính lại lộ trình.',
      'NO_ACTIVE_PLAN' when beforeApproval =>
        'Máy chủ chưa hỗ trợ tối ưu khi lộ trình đang chờ bác sĩ duyệt.',
      'NO_ACTIVE_PLAN' => 'Chưa có lộ trình đang thực hiện.',
      'ROUTE_OFFER_LIMIT' => 'Đã hết số lần đề xuất tối ưu cho lượt khám này.',
      _ when canRequest =>
        'Bấm Tối ưu lộ trình để kiểm tra phương án theo hàng đợi hiện tại.',
      _ => 'Hiện chưa có đề xuất tối ưu.',
    };
    return Card(
      key: const ValueKey('route-optimization-card'),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const Expanded(
                  child: Text(
                    'Đề xuất tối ưu lộ trình',
                    style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
                  ),
                ),
                IconButton(
                  tooltip: 'Cập nhật tối ưu',
                  onPressed: _canLoad ? _load : null,
                  icon: const Icon(Icons.refresh),
                ),
              ],
            ),
            if (_loading || _sending) ...[
              const LinearProgressIndicator(),
              const Text('Đang kiểm tra lộ trình, vui lòng chờ.'),
            ],
            if (_notice != null) Text(_notice!),
            if (widget.isStale)
              const Text('Cập nhật lượt khám để xem đề xuất mới nhất.'),
            if (roomChangeOffer && _notificationOutdated)
              const Text(
                'Thông báo này đã cũ. Dưới đây là đề xuất đổi phòng mới nhất của bệnh viện.',
              ),
            if (_routeLocked && !roomChangeOffer)
              const Text('Lộ trình đã được bác sĩ khóa.')
            else if (_routeAccepted &&
                !roomChangeOffer &&
                widget.requestedOfferId == null)
              Text(
                appliedPlan?.isProposed == true
                    ? 'Bạn đã chấp nhận phương án này. Chờ bác sĩ duyệt và khóa lộ trình.'
                    : 'Bạn đã chấp nhận lộ trình. Bác sĩ có thể khóa lộ trình này.',
              )
            else if (expired)
              const Text('Đề xuất tối ưu đã hết hạn.'),
            if (reviewedOffer != null) ...[
              if (reviewedOffer.savedMinutes case final minutes?)
                Text(
                  'Dự kiến tiết kiệm $minutes phút.',
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
              if (currentPlan == null &&
                  reviewedOffer.currentTotalMinutes != null)
                Text(
                  'Lộ trình hiện tại · ${reviewedOffer.currentTotalMinutes} phút',
                ),
              if (reviewedOffer.expiresAt case final expires?)
                Text(
                  'Có hiệu lực đến ${TimeOfDay.fromDateTime(expires.toLocal()).format(context)}',
                ),
            ],
            if (showOptimize)
              FilledButton(
                onPressed: _canRespond ? () => _load(review: true) : null,
                child: Text(
                  roomChangeOffer ||
                          beforeApproval ||
                          widget.onRouteReviewed != null
                      ? 'Tối ưu lộ trình'
                      : 'Nhờ tối ưu lộ trình',
                ),
              ),
            if (_error != null)
              Text(_error!, style: const TextStyle(color: AppColors.warning))
            else if (!validOffer &&
                !_routeLocked &&
                (!_routeAccepted || widget.requestedOfferId != null) &&
                !expired &&
                !_loading)
              Semantics(liveRegion: true, child: Text(reason)),
            if (reviewedOffer != null) ...[
              if (reviewedOffer.offer case final plan?)
                _RouteStepsSection(
                  key: ValueKey('proposed-route-${plan.id}'),
                  title: 'Lộ trình đề xuất',
                  plan: plan,
                  totalMinutes: _routeMinutes(plan),
                ),
              const SizedBox(height: 8),
              FilledButton(
                key: const ValueKey('accept-route-offer'),
                onPressed: enabled ? () => _confirmAccept(reviewedOffer) : null,
                child: const Text('Chấp nhận đề xuất'),
              ),
              OutlinedButton(
                onPressed: enabled ? () => _decline(reviewedOffer) : null,
                child: const Text('Từ chối đề xuất'),
              ),
            ],
            if (currentPlan != null) ...[
              const SizedBox(height: 8),
              _RouteStepsSection(
                key: ValueKey('current-route-${currentPlan.id}'),
                title: currentPlan.isProposed
                    ? 'Lộ trình chờ duyệt'
                    : 'Lộ trình hiện tại',
                plan: currentPlan,
                totalMinutes: _routeMinutes(currentPlan),
              ),
              const SizedBox(height: 8),
            ],
            if (appliedPlan?.acceptedOfferSavedMinutes case final minutes?
                when !roomChangeOffer &&
                    (widget.requestedOfferId == null ||
                        _sameId(appliedPlan?.id, widget.requestedOfferId)))
              Text(
                appliedPlan?.isProposed == true
                    ? 'Phương án đã chọn · Dự kiến tiết kiệm $minutes phút.'
                    : 'Lộ trình đã áp dụng · Dự kiến tiết kiệm $minutes phút.',
              ),
            if (_appliedPlan case final plan?) ...[
              if (_previousPlan case final previous?
                  when previous.id != plan.id) ...[
                const SizedBox(height: 8),
                _RouteStepsSection(
                  key: ValueKey('previous-route-${previous.id}'),
                  title: 'Lộ trình trước khi thay thế',
                  plan: previous,
                  totalMinutes: _routeMinutes(previous),
                ),
              ],
              if (currentPlan?.id != plan.id) ...[
                const SizedBox(height: 8),
                _RouteStepsSection(
                  key: ValueKey('applied-route-${plan.id}'),
                  title: plan.isProposed
                      ? 'Phương án đã chọn'
                      : 'Lộ trình đã áp dụng',
                  plan: plan,
                  totalMinutes: _routeMinutes(plan),
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }
}

class _RoomChange {
  final String service, from, to;
  const _RoomChange(this.service, this.from, this.to);
}

class _RouteStepsSection extends StatelessWidget {
  final String title;
  final ParaclinicalPlanModel plan;
  final double? totalMinutes;

  const _RouteStepsSection({
    super.key,
    required this.title,
    required this.plan,
    this.totalMinutes,
  });

  @override
  Widget build(BuildContext context) {
    const padding = EdgeInsets.symmetric(horizontal: 12);
    final heading = Text(
      title,
      style: const TextStyle(fontWeight: FontWeight.bold),
    );
    final duration = Text(
      journeyMinutes(totalMinutes ?? plan.estimatedTotalMinutes),
    );
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
        borderRadius: BorderRadius.circular(6),
      ),
      child: plan.steps.isEmpty
          ? ListTile(
              contentPadding: padding,
              title: heading,
              subtitle: duration,
              dense: true,
            )
          : ExpansionTile(
              tilePadding: padding,
              shape: const Border(),
              collapsedShape: const Border(),
              title: heading,
              subtitle: duration,
              children: [
                for (final step in plan.steps)
                  ListTile(
                    contentPadding: padding,
                    dense: true,
                    title: Text('${step.stepOrder}. ${step.serviceTypeName}'),
                    subtitle: step.location.isEmpty
                        ? null
                        : Text(step.location),
                  ),
              ],
            ),
    );
  }
}

class _DeclineRouteDialog extends StatefulWidget {
  const _DeclineRouteDialog();

  @override
  State<_DeclineRouteDialog> createState() => _DeclineRouteDialogState();
}

class _DeclineRouteDialogState extends State<_DeclineRouteDialog> {
  String _reason = '';

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Từ chối đề xuất tối ưu?'),
    content: TextField(
      maxLength: 300,
      decoration: const InputDecoration(labelText: 'Lý do (không bắt buộc)'),
      onChanged: (value) => _reason = value,
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Quay lại'),
      ),
      FilledButton(
        onPressed: () => Navigator.pop(context, _reason.trim()),
        child: const Text('Xác nhận từ chối'),
      ),
    ],
  );
}
