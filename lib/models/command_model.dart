import 'dart:ui';

enum CommandType {
  cutEngine,
  restoreEngine,
  lockDoors,
  unlockDoors,
  soundHorn,
  rebootDevice,
  requestLocation,
  enableTracking,
  disableTracking,
  updateSettings,
  activateAlarm,
  deactivateAlarm,
}

enum CommandStatus {
  pending,
  sent,
  delivered,
  executed,
  failed,
}

class CommandModel {
  final String id;
  final String vehicleId;
  final CommandType type;
  final String description;
  final CommandStatus status;
  final DateTime createdAt;
  final DateTime? executedAt;
  final String? response;
  final Map<String, dynamic> parameters;

  CommandModel({
    required this.id,
    required this.vehicleId,
    required this.type,
    required this.description,
    required this.status,
    required this.createdAt,
    this.executedAt,
    this.response,
    this.parameters = const {},
  });

  String get statusLabel {
    switch (status) {
      case CommandStatus.pending:
        return 'Pending';
      case CommandStatus.sent:
        return 'Sent';
      case CommandStatus.delivered:
        return 'Delivered';
      case CommandStatus.executed:
        return 'Executed';
      case CommandStatus.failed:
        return 'Failed';
    }
  }

  Color get statusColor {
    switch (status) {
      case CommandStatus.pending:
        return const Color(0xFFFFB547);
      case CommandStatus.sent:
        return const Color(0xFF4F8EF7);
      case CommandStatus.delivered:
        return const Color(0xFF7C5FF5);
      case CommandStatus.executed:
        return const Color(0xFF00E5A0);
      case CommandStatus.failed:
        return const Color(0xFFFF4F6A);
    }
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'vehicleId': vehicleId,
    'type': type.name,
    'description': description,
    'status': status.name,
    'createdAt': createdAt.toIso8601String(),
    'executedAt': executedAt?.toIso8601String(),
    'response': response,
    'parameters': parameters,
  };

  factory CommandModel.fromJson(Map<String, dynamic> json) => CommandModel(
    id: json['id'] as String,
    vehicleId: json['vehicleId'] as String,
    type: CommandType.values.byName(json['type'] as String),
    description: json['description'] as String,
    status: CommandStatus.values.byName(json['status'] as String),
    createdAt: DateTime.parse(json['createdAt'] as String),
    executedAt: json['executedAt'] != null ? DateTime.parse(json['executedAt'] as String) : null,
    response: json['response'] as String?,
    parameters: json['parameters'] as Map<String, dynamic>? ?? {},
  );

  CommandModel copyWith({
    String? id,
    String? vehicleId,
    CommandType? type,
    String? description,
    CommandStatus? status,
    DateTime? createdAt,
    DateTime? executedAt,
    String? response,
    Map<String, dynamic>? parameters,
  }) => CommandModel(
    id: id ?? this.id,
    vehicleId: vehicleId ?? this.vehicleId,
    type: type ?? this.type,
    description: description ?? this.description,
    status: status ?? this.status,
    createdAt: createdAt ?? this.createdAt,
    executedAt: executedAt ?? this.executedAt,
    response: response ?? this.response,
    parameters: parameters ?? this.parameters,
  );
}