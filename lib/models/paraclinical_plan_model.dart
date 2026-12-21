class ParaclinicalPlanModel {
  final String id;
  final String encounterId;
  final String status;
  final String source;
  final String? mode;
  final bool isLocked;
  final int? acceptedOfferSavedMinutes;
  final String? offerTrigger;

  /// The offer's own two totals, measured together against the same queues when
  /// it was made: the route it replaces and the route it offers. Unlike
  /// [estimatedTotalMinutes], which was fixed the day the plan was created,
  /// these still differ by exactly the saving shown.
  final int? offerCurrentTotalMinutes;
  final int? offerOfferedTotalMinutes;

  /// The plan the offer was measured against, so its totals are only shown
  /// beside the route they were measured on.
  final String? offerBasePlanId;
  final String nextAfterPlan;
  final List<ParaclinicalStepModel> steps;
  final double? estimatedTotalMinutes;
  final DateTime? createdAt;
  final ParaclinicalPlanModel? pendingProposal;

  const ParaclinicalPlanModel({
    required this.id,
    required this.encounterId,
    required this.status,
    required this.source,
    this.mode,
    this.isLocked = false,
    this.acceptedOfferSavedMinutes,
    this.offerTrigger,
    this.offerCurrentTotalMinutes,
    this.offerOfferedTotalMinutes,
    this.offerBasePlanId,
    required this.nextAfterPlan,
    required this.steps,
    this.estimatedTotalMinutes,
    this.createdAt,
    this.pendingProposal,
  });

  bool get isProposed => status.toLowerCase() == 'proposed';
  bool get isCompleted => status.toLowerCase() == 'completed';
  bool get isDoctorOrdered => source.toLowerCase() == 'medicalorders';
  bool get followsOriginalOrder => mode == 'OriginalOrder';
  bool get isRoomChangeOffer => const {
    'bottleneckreroute',
    'staffsuggested',
  }.contains(offerTrigger?.toLowerCase());

  factory ParaclinicalPlanModel.fromJson(Map<String, dynamic> json) {
    final steps =
        (json['steps'] as List? ?? [])
            .whereType<Map<String, dynamic>>()
            .map(ParaclinicalStepModel.fromJson)
            .toList()
          ..sort((a, b) => a.stepOrder.compareTo(b.stepOrder));
    return ParaclinicalPlanModel(
      id: json['id']?.toString() ?? '',
      encounterId: json['encounterId']?.toString() ?? '',
      status: json['status']?.toString() ?? '',
      source: json['source']?.toString() ?? '',
      mode: json['mode']?.toString(),
      isLocked: json['isLocked'] == true,
      acceptedOfferSavedMinutes: switch (json['offer']) {
        {'status': 'Accepted', 'savedMinutes': final num minutes} =>
          minutes.round(),
        _ => null,
      },
      offerTrigger: switch (json['offer']) {
        {'trigger': final Object? raw} => _nonEmptyString(raw),
        _ => null,
      },
      offerCurrentTotalMinutes: switch (json['offer']) {
        {'currentTotalMinutes': final num minutes} => minutes.round(),
        _ => null,
      },
      offerOfferedTotalMinutes: switch (json['offer']) {
        {'offeredTotalMinutes': final num minutes} => minutes.round(),
        _ => null,
      },
      offerBasePlanId: switch (json['offer']) {
        {'basePlanId': final Object? raw} => _nonEmptyString(raw),
        _ => null,
      },
      nextAfterPlan: json['nextAfterPlan']?.toString() ?? '',
      estimatedTotalMinutes: readMinutes(json['estimatedTotalMinutes']),
      createdAt: DateTime.tryParse(json['createdAt']?.toString() ?? ''),
      pendingProposal: switch (json['pendingProposal']) {
        final Map<String, dynamic> draft
            when draft['status'] == 'Proposed' &&
                draft['encounterId'] == json['encounterId'] =>
          ParaclinicalPlanModel.fromJson(draft),
        _ => null,
      },
      steps: List.unmodifiable(steps),
    );
  }
}

class ParaclinicalStepModel {
  final String id;
  final String? medicalOrderId;
  final String? preExamOrderId;
  final String? serviceCode;
  final String serviceTypeName;
  final String? assignedRoomId;
  final String roomName;
  final String? floor;
  final String? building;
  final int stepOrder;
  final String status;
  final int? queueNumber;
  final String? instruction;
  final bool isHeldForResult;
  final List<String> waitsForResultOf;
  final String? skipReason;
  final DateTime? estimatedStartTime;
  final DateTime? actualStartTime;
  final DateTime? actualEndTime;
  final DateTime? resultReadyTime;
  final bool? isResultFinalized;
  final bool? requiresFinalizedResult;
  final DateTime? resultFinalizedAt;
  final DateTime? enqueuedAt;
  final double? estimatedTravelMinutes;
  final double? estimatedDurationMinutes;
  final double? estimatedResultWaitMinutes;

  const ParaclinicalStepModel({
    required this.id,
    this.medicalOrderId,
    this.preExamOrderId,
    this.serviceCode,
    required this.serviceTypeName,
    this.assignedRoomId,
    required this.roomName,
    required this.stepOrder,
    required this.status,
    this.floor,
    this.building,
    this.queueNumber,
    this.instruction,
    this.isHeldForResult = false,
    this.waitsForResultOf = const [],
    this.skipReason,
    this.estimatedStartTime,
    this.actualStartTime,
    this.actualEndTime,
    this.resultReadyTime,
    this.isResultFinalized,
    this.requiresFinalizedResult,
    this.resultFinalizedAt,
    this.enqueuedAt,
    this.estimatedTravelMinutes,
    this.estimatedDurationMinutes,
    this.estimatedResultWaitMinutes,
  });

  bool get isCompleted => status.toLowerCase() == 'completed';
  bool get hasPublishedResult =>
      isCompleted &&
      (isResultFinalized == true ||
          (requiresFinalizedResult == false && resultReadyTime != null));
  bool get isSkipped => status.toLowerCase() == 'skipped';
  bool get isResolved => hasPublishedResult || isSkipped;
  DateTime? get publishedResultAt =>
      hasPublishedResult ? resultFinalizedAt ?? resultReadyTime : null;

  String get location => [
    if (roomName.isNotEmpty) roomName,
    if (building?.trim().isNotEmpty == true) building!,
    if (floor?.trim().isNotEmpty == true)
      floor!.trim().toLowerCase().startsWith('tầng ')
          ? floor!.trim()
          : 'Tầng ${floor!.trim()}',
  ].join(' · ');

  factory ParaclinicalStepModel.fromJson(
    Map<String, dynamic> json,
  ) => ParaclinicalStepModel(
    id: json['id']?.toString() ?? '',
    medicalOrderId: json['medicalOrderId'] as String?,
    preExamOrderId: json['preExamOrderId'] as String?,
    serviceCode:
        _nonEmptyString(json['serviceCode']) ??
        _nonEmptyString(json['serviceTypeCode']),
    serviceTypeName:
        _nonEmptyString(json['serviceName']) ??
        _nonEmptyString(json['serviceTypeName']) ??
        'Dịch vụ cận lâm sàng',
    assignedRoomId: _nonEmptyString(json['assignedRoomId']),
    roomName: json['assignedRoomName']?.toString() ?? '',
    floor: json['assignedRoomFloor']?.toString(),
    building: json['assignedRoomBuilding']?.toString(),
    stepOrder: (json['stepOrder'] as num?)?.toInt() ?? 0,
    status: json['status']?.toString() ?? 'Pending',
    queueNumber: (json['queueNumber'] as num?)?.toInt(),
    instruction: json['instruction']?.toString(),
    isHeldForResult: json['isHeldForResult'] == true,
    waitsForResultOf: (json['waitsForResultOf'] as List? ?? [])
        .map((e) => e.toString())
        .toList(),
    skipReason: json['skipReason']?.toString(),
    estimatedStartTime: DateTime.tryParse(
      json['estimatedStartTime']?.toString() ?? '',
    ),
    actualStartTime: DateTime.tryParse(
      json['actualStartTime']?.toString() ?? '',
    ),
    actualEndTime: DateTime.tryParse(json['actualEndTime']?.toString() ?? ''),
    resultReadyTime: DateTime.tryParse(
      json['resultReadyTime']?.toString() ?? '',
    ),
    isResultFinalized: json['isResultFinalized'] is bool
        ? json['isResultFinalized'] as bool
        : null,
    requiresFinalizedResult: json['requiresFinalizedResult'] is bool
        ? json['requiresFinalizedResult'] as bool
        : null,
    resultFinalizedAt: DateTime.tryParse(
      json['resultFinalizedAt']?.toString() ?? '',
    ),
    enqueuedAt: DateTime.tryParse(json['enqueuedAt']?.toString() ?? ''),
    estimatedTravelMinutes: readMinutes(json['estimatedTravelMinutes']),
    estimatedDurationMinutes: readMinutes(json['estimatedDurationMinutes']),
    estimatedResultWaitMinutes: readMinutes(json['estimatedResultWaitMinutes']),
  );
}

String? _nonEmptyString(Object? value) =>
    value is String && value.trim().isNotEmpty ? value.trim() : null;

double? readMinutes(dynamic value) =>
    value is num && value.isFinite && value >= 0 ? value.toDouble() : null;
