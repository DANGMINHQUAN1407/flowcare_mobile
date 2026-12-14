class VisitSummaryModel {
  final String encounterId;
  final bool isFinalized;
  final String? diagnosis;
  final String? plan;
  final String? consultationServiceName;
  final VisitPaymentSummary? payment;
  final List<VisitPrescriptionItem> prescriptions;
  final List<VisitServiceResult> services;

  const VisitSummaryModel({
    required this.encounterId,
    this.isFinalized = true,
    this.diagnosis,
    this.plan,
    this.consultationServiceName,
    this.payment,
    this.prescriptions = const [],
    this.services = const [],
  });

  static String? _nonEmpty(Object? value) {
    final text = value?.toString().trim();
    return (text == null || text.isEmpty) ? null : text;
  }

  static String? _consultationServiceName(Map<String, dynamic> json) {
    final payment = json['payment'];
    if (payment is Map<String, dynamic>) {
      final items = payment['items'];
      if (items is List) {
        for (final item in items.whereType<Map<String, dynamic>>()) {
          final purpose = item['purpose'];
          final isConsultation =
              purpose == 0 ||
              purpose?.toString().trim().toLowerCase() == 'consultation';
          if (isConsultation) {
            final description = _nonEmpty(item['description']);
            if (description != null) return description;
          }
        }
      }
    }
    return _nonEmpty(json['serviceName']);
  }

  factory VisitSummaryModel.fromJson(Map<String, dynamic> json) =>
      VisitSummaryModel(
        encounterId: json['encounterId'] as String,
        diagnosis: json['diagnosis'] as String?,
        plan: json['plan'] as String?,
        consultationServiceName: _consultationServiceName(json),
        payment: json['payment'] is Map<String, dynamic>
            ? VisitPaymentSummary.fromJson(
                json['payment'] as Map<String, dynamic>,
              )
            : null,
        prescriptions: (json['prescriptions'] as List? ?? const [])
            .map(
              (item) =>
                  VisitPrescriptionItem.fromJson(item as Map<String, dynamic>),
            )
            .toList(),
        services: (json['services'] as List? ?? const [])
            .map(
              (item) =>
                  VisitServiceResult.fromJson(item as Map<String, dynamic>),
            )
            .toList(),
      );
}

class VisitServiceResult {
  final String serviceName;
  final String status;
  final String? result;
  final String? resultNotes;
  final DateTime? resultFinalizedAt;
  final List<VisitResultAttachment> attachments;

  const VisitServiceResult({
    required this.serviceName,
    required this.status,
    this.result,
    this.resultNotes,
    this.resultFinalizedAt,
    this.attachments = const [],
  });

  factory VisitServiceResult.fromJson(Map<String, dynamic> json) =>
      VisitServiceResult(
        serviceName: json['serviceName'] as String,
        status: json['status'] as String,
        result: json['result'] as String?,
        resultNotes: json['resultNotes'] as String?,
        resultFinalizedAt: DateTime.tryParse(
          json['resultFinalizedAt']?.toString() ?? '',
        ),
        attachments: (json['attachments'] as List? ?? const [])
            .whereType<Map<String, dynamic>>()
            .where((file) => file['id'] is String && file['fileName'] is String)
            .map(
              (file) => VisitResultAttachment(
                id: file['id'] as String,
                fileName: file['fileName'] as String,
              ),
            )
            .toList(),
      );
}

class VisitResultAttachment {
  final String id;
  final String fileName;

  const VisitResultAttachment({required this.id, required this.fileName});
}

class VisitPrescriptionItem {
  final String medicationName;
  final int? quantity;
  final String? dosage;
  final String? instructions;

  const VisitPrescriptionItem({
    required this.medicationName,
    this.quantity,
    this.dosage,
    this.instructions,
  });

  factory VisitPrescriptionItem.fromJson(Map<String, dynamic> json) =>
      VisitPrescriptionItem(
        medicationName: json['medicationName'] as String,
        quantity: json['quantity'] as int?,
        dosage: json['dosage'] as String?,
        instructions: json['instructions'] as String?,
      );
}

class VisitPaymentSummary {
  final double totalDue;
  final double totalPaid;
  final double totalOutstanding;
  final double totalRefundable;
  final List<VisitPaymentItem> items;

  const VisitPaymentSummary({
    required this.totalDue,
    required this.totalPaid,
    required this.totalOutstanding,
    this.totalRefundable = 0,
    this.items = const [],
  });

  factory VisitPaymentSummary.fromJson(Map<String, dynamic> json) =>
      VisitPaymentSummary(
        totalDue: (json['totalDue'] as num?)?.toDouble() ?? 0,
        totalPaid: (json['totalPaid'] as num?)?.toDouble() ?? 0,
        totalOutstanding: (json['totalOutstanding'] as num?)?.toDouble() ?? 0,
        totalRefundable: (json['totalRefundable'] as num?)?.toDouble() ?? 0,
        items: (json['items'] as List? ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(VisitPaymentItem.fromJson)
            .toList(),
      );
}

class VisitPaymentItem {
  final String description;
  final double amountDue;
  final double amountPaid;
  final bool isSettled;

  const VisitPaymentItem({
    required this.description,
    required this.amountDue,
    required this.amountPaid,
    required this.isSettled,
  });

  factory VisitPaymentItem.fromJson(Map<String, dynamic> json) =>
      VisitPaymentItem(
        description: json['description']?.toString() ?? 'Khoản phí',
        amountDue: (json['amountDue'] as num?)?.toDouble() ?? 0,
        amountPaid: (json['amountPaid'] as num?)?.toDouble() ?? 0,
        isSettled: json['isSettled'] as bool? ?? false,
      );
}
