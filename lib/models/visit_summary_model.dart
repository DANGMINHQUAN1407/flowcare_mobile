class VisitSummaryModel {
  final String encounterId;
  final bool isFinalized;
  final String? diagnosis;
  final String? plan;
  final String? consultationServiceName;
  final VisitPaymentSummary? payment;
  final VisitBill? _bill;
  final List<VisitPrescriptionItem> prescriptions;
  final List<VisitServiceResult> services;

  VisitBill? get bill =>
      _bill ??
      (payment != null ? VisitBill.fromPaymentItems(payment!.items) : null);

  const VisitSummaryModel({
    required this.encounterId,
    this.isFinalized = true,
    this.diagnosis,
    this.plan,
    this.consultationServiceName,
    this.payment,
    VisitBill? bill,
    this.prescriptions = const [],
    this.services = const [],
  }) : _bill = bill;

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
        bill: VisitBill.fromPayment(json['payment']),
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
  final String? purpose;
  final String description;
  final double amountDue;
  final double amountPaid;
  final bool isSettled;

  const VisitPaymentItem({
    this.purpose,
    required this.description,
    required this.amountDue,
    required this.amountPaid,
    required this.isSettled,
  });

  factory VisitPaymentItem.fromJson(Map<String, dynamic> json) =>
      VisitPaymentItem(
        purpose: json['purpose']?.toString(),
        description: json['description']?.toString() ?? 'Khoản phí',
        amountDue: (json['amountDue'] as num?)?.toDouble() ?? 0,
        amountPaid: (json['amountPaid'] as num?)?.toDouble() ?? 0,
        isSettled: json['isSettled'] as bool? ?? false,
      );
}

typedef VisitFee = ({String description, num due, num paid});

class VisitBill {
  final List<VisitFee> fees;
  VisitBill._(this.fees);

  num get total => fees.fold<num>(0, (sum, fee) => sum + fee.due);
  num get paid => fees.fold<num>(0, (sum, fee) => sum + fee.paid);
  num get outstanding => fees.fold<num>(
    0,
    (sum, fee) => sum + (fee.due - fee.paid).clamp(0, double.infinity),
  );

  static String? _labelForPurpose(Object? purpose) =>
      switch (purpose?.toString().trim().toLowerCase()) {
        'consultation' || '0' => 'Gói khám',
        'medicalorder' || '1' || 'preexamorder' || '2' => 'Dịch vụ CLS',
        _ => null,
      };

  // The API totals can also include pharmacy charges. Use visit items only.
  static VisitBill? fromPayment(Object? payment) {
    if (payment is! Map || payment['items'] is! List) return null;
    final fees = <VisitFee>[];
    for (final item in (payment['items'] as List).whereType<Map>()) {
      final label = _labelForPurpose(item['purpose']);
      if (label == null) continue;
      final due = num.tryParse(item['amountDue'].toString());
      final paid = num.tryParse(item['amountPaid'].toString());
      if (due == null || paid == null || !due.isFinite || !paid.isFinite) {
        return null;
      }
      final name = item['description']?.toString().trim() ?? '';
      fees.add((
        description: name.isEmpty ? label : name,
        due: due,
        paid: paid,
      ));
    }
    return fees.isEmpty ? null : VisitBill._(List.unmodifiable(fees));
  }

  static VisitBill? fromPaymentItems(List<VisitPaymentItem> items) {
    final fees = <VisitFee>[];
    for (final item in items) {
      final label = _labelForPurpose(item.purpose);
      if (label == null) continue;
      final name = item.description.trim();
      fees.add((
        description: name.isEmpty ? label : name,
        due: item.amountDue,
        paid: item.amountPaid,
      ));
    }
    return fees.isEmpty ? null : VisitBill._(List.unmodifiable(fees));
  }
}
