class ConversationEntity {
  final String id;
  final String title;
  final DateTime createdAt;
  final DateTime updatedAt;
  final bool isArchived;
  final List<String> documentIds;
  final String? rollingSummary;
  final String? activeTopic;
  final String? keyEntities;
  final String lastMode;

  ConversationEntity({
    required this.id,
    required this.title,
    required this.createdAt,
    required this.updatedAt,
    this.isArchived = false,
    this.documentIds = const [],
    this.rollingSummary,
    this.activeTopic,
    this.keyEntities,
    this.lastMode = 'general',
  });

  ConversationEntity copyWith({
    String? title,
    DateTime? updatedAt,
    bool? isArchived,
    List<String>? documentIds,
    String? rollingSummary,
    String? activeTopic,
    String? keyEntities,
    String? lastMode,
  }) {
    return ConversationEntity(
      id: id,
      title: title ?? this.title,
      createdAt: createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      isArchived: isArchived ?? this.isArchived,
      documentIds: documentIds ?? this.documentIds,
      rollingSummary: rollingSummary ?? this.rollingSummary,
      activeTopic: activeTopic ?? this.activeTopic,
      keyEntities: keyEntities ?? this.keyEntities,
      lastMode: lastMode ?? this.lastMode,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'title': title,
      'created_at': createdAt.toUtc().toIso8601String(),
      'updated_at': updatedAt.toUtc().toIso8601String(),
      'is_archived': isArchived ? 1 : 0,
      'rolling_summary': rollingSummary,
      'active_topic': activeTopic,
      'key_entities': keyEntities,
      'last_mode': lastMode,
    };
  }

  factory ConversationEntity.fromMap(Map<String, dynamic> map, {List<String> documentIds = const []}) {
    return ConversationEntity(
      id: map['id'] as String,
      title: map['title'] as String,
      createdAt: DateTime.parse(map['created_at'] as String),
      updatedAt: DateTime.parse(map['updated_at'] as String),
      isArchived: (map['is_archived'] as int? ?? 0) == 1,
      documentIds: documentIds,
      rollingSummary: map['rolling_summary'] as String?,
      activeTopic: map['active_topic'] as String?,
      keyEntities: map['key_entities'] as String?,
      lastMode: map['last_mode'] as String? ?? 'general',
    );
  }
}

class MessageEntity {
  final String id;
  final String conversationId;
  final String role; // 'user' | 'assistant' | 'system'
  final String content;
  final String status; // 'sent' | 'processing' | 'completed_llm' | 'fallback_offline' | 'error'
  final DateTime createdAt;
  final String? errorMessage;
  final String? modelId;
  final String? modelName;
  final String? responseMode;
  final List<MessageSourceEntity> sources;

  MessageEntity({
    required this.id,
    required this.conversationId,
    required this.role,
    required this.content,
    this.status = 'completed',
    required this.createdAt,
    this.errorMessage,
    this.modelId,
    this.modelName,
    this.responseMode,
    this.sources = const [],
  });

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'conversation_id': conversationId,
      'role': role,
      'content': content,
      'status': status,
      'created_at': createdAt.toUtc().toIso8601String(),
      'error_message': errorMessage,
      'model_id': modelId,
      'model_name': modelName,
      'response_mode': responseMode,
    };
  }

  factory MessageEntity.fromMap(Map<String, dynamic> map, {List<MessageSourceEntity> sources = const []}) {
    return MessageEntity(
      id: map['id'] as String,
      conversationId: map['conversation_id'] as String,
      role: map['role'] as String,
      content: map['content'] as String,
      status: map['status'] as String? ?? 'completed',
      createdAt: DateTime.parse(map['created_at'] as String),
      errorMessage: map['error_message'] as String?,
      modelId: map['model_id'] as String?,
      modelName: map['model_name'] as String?,
      responseMode: map['response_mode'] as String?,
      sources: sources,
    );
  }
}

class MessageSourceEntity {
  final String id;
  final String messageId;
  final String chunkId;
  final String documentId;
  final String documentTitle;
  final int pageNumber;
  final double relevanceScore;
  final String? quotedText;

  MessageSourceEntity({
    required this.id,
    required this.messageId,
    required this.chunkId,
    required this.documentId,
    this.documentTitle = '',
    required this.pageNumber,
    required this.relevanceScore,
    this.quotedText,
  });

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'message_id': messageId,
      'chunk_id': chunkId,
      'document_id': documentId,
      'page_number': pageNumber,
      'relevance_score': relevanceScore,
      'quoted_text': quotedText,
    };
  }

  factory MessageSourceEntity.fromMap(Map<String, dynamic> map, {String documentTitle = ''}) {
    return MessageSourceEntity(
      id: map['id'] as String,
      messageId: map['message_id'] as String,
      chunkId: map['chunk_id'] as String,
      documentId: map['document_id'] as String,
      documentTitle: documentTitle,
      pageNumber: map['page_number'] as int? ?? 1,
      relevanceScore: (map['relevance_score'] as num? ?? 0.0).toDouble(),
      quotedText: map['quoted_text'] as String?,
    );
  }
}
