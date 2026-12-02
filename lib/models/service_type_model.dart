class ServiceTypeModel {
  final String id;
  final String name;
  final String? code;
  final String? description;
  final String? serviceType;
  final String? examType;
  final String? defaultDepartmentId;
  final bool isActive;
  final double? price;
  final int? estimatedDurationMinutes;

  const ServiceTypeModel({
    required this.id,
    required this.name,
    this.code,
    this.description,
    this.serviceType,
    this.examType,
    this.defaultDepartmentId,
    this.isActive = true,
    this.price,
    this.estimatedDurationMinutes,
  });

  static String? _nonEmpty(Object? value) {
    final text = value?.toString().trim();
    return (text == null || text.isEmpty) ? null : text;
  }

  String? get normalizedExamType => _nonEmpty(examType)?.toLowerCase();

  /// Check if this service belongs to Prenatal & Obstetrics category
  bool get isPrenatal {
    if (normalizedExamType != null) {
      return normalizedExamType == 'prenatal';
    }
    final lower = (name + (code ?? '') + (description ?? '')).toLowerCase();
    return lower.contains('thai') ||
        lower.contains('sản') ||
        lower.contains('prenatal') ||
        lower.contains('obstetric') ||
        lower.contains('mẹ & bé') ||
        lower.contains('ctg');
  }

  /// Check if this service belongs to Gynecology category
  bool get isGynecology {
    if (normalizedExamType != null) {
      return normalizedExamType == 'gynecology';
    }
    final lower = (name + (code ?? '') + (description ?? '')).toLowerCase();
    return lower.contains('phụ khoa') ||
        lower.contains('gynecology') ||
        lower.contains('gyn') ||
        lower.contains('soi cổ tử cung') ||
        lower.contains('pap') ||
        lower.contains('hpv') ||
        lower.contains('kinh');
  }

  /// Check if this service is Emergency
  bool get isEmergency {
    final lower = (name + (code ?? '')).toLowerCase();
    return normalizedExamType == 'obstetricemergency' ||
        lower.contains('cấp cứu') ||
        lower.contains('emergency');
  }

  /// Category tag for grouping in UI
  String get category {
    if (isPrenatal) return 'prenatal';
    if (isGynecology) return 'gynecology';
    return 'other';
  }

  String get categoryLabel {
    if (isPrenatal) return 'Khám thai & Quản lý thai kỳ';
    if (isGynecology) return 'Khám phụ khoa & Tầm soát';
    return 'Sản - Phụ khoa khác & Cận lâm sàng';
  }

  factory ServiceTypeModel.fromJson(Map<String, dynamic> json) {
    return ServiceTypeModel(
      id: json['id']?.toString() ?? '',
      name: json['name']?.toString() ?? '',
      code: _nonEmpty(json['code']),
      description: _nonEmpty(json['description']),
      serviceType: _nonEmpty(json['serviceType']),
      examType: _nonEmpty(json['examType']),
      defaultDepartmentId:
          _nonEmpty(json['defaultDepartmentId']) ??
          _nonEmpty(json['departmentId']),
      isActive: json['isActive'] is bool ? json['isActive'] as bool : true,
      price: json['price'] != null
          ? (json['price'] as num).toDouble()
          : (json['basePrice'] != null ? (json['basePrice'] as num).toDouble() : null),
      estimatedDurationMinutes: json['estimatedDurationMinutes'] is int
          ? json['estimatedDurationMinutes'] as int
          : null,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'name': name,
      'code': code,
      'description': description,
      if (serviceType != null) 'serviceType': serviceType,
      if (examType != null) 'examType': examType,
      if (defaultDepartmentId != null)
        'defaultDepartmentId': defaultDepartmentId,
      'isActive': isActive,
      'price': price,
      'estimatedDurationMinutes': estimatedDurationMinutes,
    };
  }
}
