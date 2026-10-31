import 'recording_service.dart';

DateTime? _date(dynamic value) =>
    value == null ? null : DateTime.parse(value as String);

class ReadAloudEvent {
  const ReadAloudEvent({
    required this.sequence,
    required this.state,
    this.deviceAt,
    this.observedAt,
  });
  final int sequence;
  final String state;
  final DateTime? deviceAt, observedAt;
  Map<String, dynamic> toJson() => {
    'sequence': sequence,
    'state': state,
    'deviceAt': deviceAt?.toIso8601String(),
    if (observedAt != null) 'observedAt': observedAt!.toIso8601String(),
  };
  factory ReadAloudEvent.fromJson(Map<String, dynamic> m) => ReadAloudEvent(
    sequence: m['sequence'] as int,
    state: m['state'] as String,
    deviceAt: _date(m['deviceAt']),
    observedAt: _date(m['observedAt']),
  );
}

class ReadAloudTake {
  const ReadAloudTake({
    required this.id,
    required this.ordinal,
    required this.origin,
    required this.state,
    this.superseded = false,
    this.sequence = 0,
    this.startedAt,
    this.deviceStartedAt,
    this.feedback,
    this.reviewedAt,
    this.receipt,
    this.events = const [],
  });
  final String id, origin, state;
  final int ordinal, sequence;
  final bool superseded;
  final DateTime? startedAt, deviceStartedAt, reviewedAt;
  final String? feedback;
  final RecordingReceipt? receipt;
  final List<ReadAloudEvent> events;
  bool get received => receipt?.acceptedAt != null && receipt?.takeId == id;
  bool get unverified => origin == 'offline';
  Map<String, dynamic> toJson() => {
    'id': id,
    'ordinal': ordinal,
    'origin': origin,
    'state': state,
    'superseded': superseded,
    'sequence': sequence,
    'startedAt': startedAt?.toIso8601String(),
    'deviceStartedAt': deviceStartedAt?.toIso8601String(),
    'feedback': feedback,
    'reviewedAt': reviewedAt?.toIso8601String(),
    'receipt': receipt?.toJson(),
    'events': events.map((e) => e.toJson()).toList(),
  };
  factory ReadAloudTake.fromJson(Map<String, dynamic> m) => ReadAloudTake(
    id: m['id'] as String,
    ordinal: m['ordinal'] as int,
    origin: m['origin'] as String,
    state: m['state'] as String,
    superseded: m['superseded'] == true,
    sequence: m['sequence'] as int? ?? 0,
    startedAt: _date(m['startedAt']),
    deviceStartedAt: _date(m['deviceStartedAt']),
    feedback: m['feedback'] as String?,
    reviewedAt: _date(m['reviewedAt']),
    receipt: m['receipt'] == null
        ? null
        : RecordingReceipt.fromJson(
            Map<String, dynamic>.from(m['receipt'] as Map),
          ),
    events: (m['events'] as List? ?? [])
        .map(
          (e) => ReadAloudEvent.fromJson(Map<String, dynamic>.from(e as Map)),
        )
        .toList(),
  );
  ReadAloudTake copyWith({
    String? state,
    bool? superseded,
    RecordingReceipt? receipt,
    List<ReadAloudEvent>? events,
  }) => ReadAloudTake(
    id: id,
    ordinal: ordinal,
    origin: origin,
    state: state ?? this.state,
    superseded: superseded ?? this.superseded,
    sequence: events == null ? sequence : events.length,
    startedAt: startedAt,
    deviceStartedAt: deviceStartedAt,
    feedback: feedback,
    reviewedAt: reviewedAt,
    receipt: receipt ?? this.receipt,
    events: events ?? this.events,
  );
}

class ReadAloudHistory {
  const ReadAloudHistory({
    required this.assignmentId,
    required this.mode,
    required this.takes,
    required this.remainingStarts,
    this.requiredTakeId,
    this.currentFinalTakeId,
    this.legacyReceipt,
  });
  final String assignmentId, mode;
  final String? requiredTakeId, currentFinalTakeId;
  final int remainingStarts;
  final List<ReadAloudTake> takes;
  final RecordingReceipt? legacyReceipt;
  Map<String, dynamic> toJson() => {
    'assignmentId': assignmentId,
    'mode': mode,
    'takes': takes.map((t) => t.toJson()).toList(),
    'remainingStarts': remainingStarts,
    'requiredTakeId': requiredTakeId,
    'currentFinalTakeId': currentFinalTakeId,
    'legacyReceipt': legacyReceipt?.toJson(),
  };
  factory ReadAloudHistory.fromJson(Map<String, dynamic> m) => ReadAloudHistory(
    assignmentId: m['assignmentId'] as String,
    mode: m['mode'] as String,
    takes: (m['takes'] as List)
        .map((t) => ReadAloudTake.fromJson(Map<String, dynamic>.from(t as Map)))
        .toList(),
    remainingStarts: m['remainingStarts'] as int,
    requiredTakeId: m['requiredTakeId'] as String?,
    currentFinalTakeId: m['currentFinalTakeId'] as String?,
    legacyReceipt: m['legacyReceipt'] == null
        ? null
        : RecordingReceipt.fromJson(
            Map<String, dynamic>.from(m['legacyReceipt'] as Map),
          ),
  );
}
