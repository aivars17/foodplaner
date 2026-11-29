/// A plan change the AI proposed in the chat: re-make [dayOfWeek] following
/// [instruction] (the same day correction as "Koreguoti su AI"). Nothing
/// changes until the user taps "Pritaikyti".
class ChatChange {
  final int dayOfWeek; // 0=Monday .. 6=Sunday
  final String instruction;
  final bool applied;

  const ChatChange({
    required this.dayOfWeek,
    required this.instruction,
    this.applied = false,
  });

  ChatChange copyWith({String? instruction, bool? applied}) => ChatChange(
        dayOfWeek: dayOfWeek,
        instruction: instruction ?? this.instruction,
        applied: applied ?? this.applied,
      );

  Map<String, dynamic> toJson() => {
        'dayOfWeek': dayOfWeek,
        'instruction': instruction,
        'applied': applied,
      };

  factory ChatChange.fromJson(Map<String, dynamic> j) => ChatChange(
        dayOfWeek: (j['dayOfWeek'] as num?)?.toInt() ?? 0,
        instruction: (j['instruction'] ?? '').toString(),
        applied: j['applied'] == true,
      );
}

/// One line of an AI chat: the user's question or the AI's answer (which
/// may carry proposed [changes]).
class ChatMessage {
  static const roleUser = 'user';
  static const roleAssistant = 'assistant';

  final String id;
  final String role;
  final String text;
  final String createdAt;
  final List<ChatChange> changes;

  const ChatMessage({
    required this.id,
    required this.role,
    required this.text,
    required this.createdAt,
    this.changes = const [],
  });

  bool get isUser => role == roleUser;

  /// Proposed changes not applied yet.
  List<ChatChange> get pendingChanges =>
      changes.where((c) => !c.applied).toList();

  ChatMessage copyWith({List<ChatChange>? changes}) => ChatMessage(
        id: id,
        role: role,
        text: text,
        createdAt: createdAt,
        changes: changes ?? this.changes,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'role': role,
        'text': text,
        'createdAt': createdAt,
        'changes': changes.map((c) => c.toJson()).toList(),
      };

  factory ChatMessage.fromJson(Map<String, dynamic> j) => ChatMessage(
        id: (j['id'] ?? '').toString(),
        role: j['role'] == roleUser ? roleUser : roleAssistant,
        text: (j['text'] ?? '').toString(),
        createdAt: (j['createdAt'] ?? '').toString(),
        changes: (j['changes'] as List<dynamic>? ?? [])
            .whereType<Map>()
            .map((e) => ChatChange.fromJson(Map<String, dynamic>.from(e)))
            .toList(),
      );
}

/// The chat about one plan: the whole week ([day] null) or one day. Stored
/// as its own document so the plan itself is not rewritten on every message.
class ChatThread {
  final String id;
  final String planId;
  final int? day;
  final List<ChatMessage> messages;
  final String updatedAt;
  final int version;

  const ChatThread({
    required this.id,
    required this.planId,
    this.day,
    this.messages = const [],
    required this.updatedAt,
    required this.version,
  });

  /// `<planId>:week` or `<planId>:day3`.
  static String idFor(String planId, int? day) =>
      day == null ? '$planId:week' : '$planId:day$day';

  ChatThread copyWith({
    List<ChatMessage>? messages,
    String? updatedAt,
    int? version,
  }) =>
      ChatThread(
        id: id,
        planId: planId,
        day: day,
        messages: messages ?? this.messages,
        updatedAt: updatedAt ?? this.updatedAt,
        version: version ?? this.version,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'planId': planId,
        'day': day,
        'messages': messages.map((m) => m.toJson()).toList(),
        'updatedAt': updatedAt,
        'version': version,
      };

  factory ChatThread.fromJson(Map<String, dynamic> j) => ChatThread(
        id: (j['id'] ?? '').toString(),
        planId: (j['planId'] ?? '').toString(),
        day: (j['day'] as num?)?.toInt(),
        messages: (j['messages'] as List<dynamic>? ?? [])
            .whereType<Map>()
            .map((e) => ChatMessage.fromJson(Map<String, dynamic>.from(e)))
            .toList(),
        updatedAt: (j['updatedAt'] ?? '').toString(),
        version: (j['version'] as num?)?.toInt() ?? 0,
      );
}

/// What the AI answered in the chat, parsed.
class ChatReply {
  final String reply;
  final List<ChatChange> changes;
  const ChatReply({required this.reply, this.changes = const []});
}
