enum ProcessingStatus {
  pending,
  processing,
  completed,
  failed,
  needsOcr,
}

enum ExplanationStyle {
  simple, // شرح مبسط
  beginner, // اشرح لي كأنني مبتدئ
  realLifeExample, // مثال من الحياة اليومية
  stepByStep, // شرح خطوة بخطوة
  summarize, // تلخيص الفكرة
  compare, // مقارنة بين مفهومين
}

extension ExplanationStyleExtension on ExplanationStyle {
  String get labelArabic {
    switch (this) {
      case ExplanationStyle.simple:
        return 'شرح مبسط';
      case ExplanationStyle.beginner:
        return 'كأنني مبتدئ';
      case ExplanationStyle.realLifeExample:
        return 'مثال واقعي';
      case ExplanationStyle.stepByStep:
        return 'خطوة بخطوة';
      case ExplanationStyle.summarize:
        return 'تلخيص مركز';
      case ExplanationStyle.compare:
        return 'مقارنة مفاهيم';
    }
  }

  String get promptInstruction {
    switch (this) {
      case ExplanationStyle.simple:
        return 'اشرح الفكرة بأسلوب مبسط ومباشر يفهمه أي طالب.';
      case ExplanationStyle.beginner:
        return 'اشرح الموضوع وكأن القارئ مبتدئ تماماً في هذا المجال، تجنب المصطلحات المعقدة.';
      case ExplanationStyle.realLifeExample:
        return 'قدم شرحاً مدعوماً بمثال واضح وتشبيه من واقع الحياة اليومية لتثبيت المفهوم.';
      case ExplanationStyle.stepByStep:
        return 'اشرح المفهوم بالتفصيل خطوة بخطوة في نقاط متسلسلة ومرتبة.';
      case ExplanationStyle.summarize:
        return 'لخص الفكرة الجوهرية في نقاط موجزة وأهم النقاط المستفادة.';
      case ExplanationStyle.compare:
        return 'قارن بين المفاهيم المرتبطة في النص ووضح أوجه الشبه والاختلاف.';
    }
  }
}

class LocalProfile {
  final String id;
  final String displayName;
  final String preferredLanguage;
  final DateTime createdAt;
  final DateTime updatedAt;

  LocalProfile({
    required this.id,
    this.displayName = 'طالب سديد',
    this.preferredLanguage = 'ar',
    required this.createdAt,
    required this.updatedAt,
  });

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'display_name': displayName,
      'preferred_language': preferredLanguage,
      'created_at': createdAt.toUtc().toIso8601String(),
      'updated_at': updatedAt.toUtc().toIso8601String(),
    };
  }

  factory LocalProfile.fromMap(Map<String, dynamic> map) {
    return LocalProfile(
      id: map['id'] as String,
      displayName: map['display_name'] as String? ?? 'طالب سديد',
      preferredLanguage: map['preferred_language'] as String? ?? 'ar',
      createdAt: DateTime.parse(map['created_at'] as String),
      updatedAt: DateTime.parse(map['updated_at'] as String),
    );
  }
}

class DocumentEntity {
  final String id;
  final String title;
  final String originalFileName;
  final String localPath;
  final String fileType;
  final int fileSize;
  final String checksum;
  final int pageCount;
  final String language;
  final ProcessingStatus processingStatus;
  final String? processingError;
  final bool extractedTextAvailable;
  final bool needsOcr;
  final String embeddingModelId;
  final String? documentSummary;
  final String? documentOutline;
  final DateTime createdAt;
  final DateTime updatedAt;
  final DateTime? lastProcessedAt;

  DocumentEntity({
    required this.id,
    required this.title,
    required this.originalFileName,
    required this.localPath,
    this.fileType = 'pdf',
    required this.fileSize,
    required this.checksum,
    this.pageCount = 0,
    this.language = 'ar',
    this.processingStatus = ProcessingStatus.pending,
    this.processingError,
    this.extractedTextAvailable = false,
    this.needsOcr = false,
    this.embeddingModelId = 'local-minilm-v2',
    this.documentSummary,
    this.documentOutline,
    required this.createdAt,
    required this.updatedAt,
    this.lastProcessedAt,
  });

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'title': title,
      'original_file_name': originalFileName,
      'local_path': localPath,
      'file_type': fileType,
      'file_size': fileSize,
      'checksum': checksum,
      'page_count': pageCount,
      'language': language,
      'processing_status': processingStatus.name,
      'processing_error': processingError,
      'extracted_text_available': extractedTextAvailable ? 1 : 0,
      'needs_ocr': needsOcr ? 1 : 0,
      'embedding_model_id': embeddingModelId,
      'document_summary': documentSummary,
      'document_outline': documentOutline,
      'created_at': createdAt.toUtc().toIso8601String(),
      'updated_at': updatedAt.toUtc().toIso8601String(),
      'last_processed_at': lastProcessedAt?.toUtc().toIso8601String(),
    };
  }

  factory DocumentEntity.fromMap(Map<String, dynamic> map) {
    return DocumentEntity(
      id: map['id'] as String,
      title: map['title'] as String,
      originalFileName: map['original_file_name'] as String,
      localPath: map['local_path'] as String,
      fileType: map['file_type'] as String? ?? 'pdf',
      fileSize: map['file_size'] as int? ?? 0,
      checksum: map['checksum'] as String? ?? '',
      pageCount: map['page_count'] as int? ?? 0,
      language: map['language'] as String? ?? 'ar',
      processingStatus: ProcessingStatus.values.firstWhere(
        (e) => e.name == (map['processing_status'] as String? ?? 'pending'),
        orElse: () => ProcessingStatus.pending,
      ),
      processingError: map['processing_error'] as String?,
      extractedTextAvailable: (map['extracted_text_available'] as int? ?? 0) == 1,
      needsOcr: (map['needs_ocr'] as int? ?? 0) == 1,
      embeddingModelId: map['embedding_model_id'] as String? ?? 'local-minilm-v2',
      documentSummary: map['document_summary'] as String?,
      documentOutline: map['document_outline'] as String?,
      createdAt: DateTime.parse(map['created_at'] as String),
      updatedAt: DateTime.parse(map['updated_at'] as String),
      lastProcessedAt: map['last_processed_at'] != null
          ? DateTime.parse(map['last_processed_at'] as String)
          : null,
    );
  }
}

class DocumentPageEntity {
  final String id;
  final String documentId;
  final int pageNumber;
  final String extractedText;
  final String extractionStatus;
  final DateTime createdAt;

  DocumentPageEntity({
    required this.id,
    required this.documentId,
    required this.pageNumber,
    required this.extractedText,
    this.extractionStatus = 'success',
    required this.createdAt,
  });

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'document_id': documentId,
      'page_number': pageNumber,
      'extracted_text': extractedText,
      'extraction_status': extractionStatus,
      'created_at': createdAt.toUtc().toIso8601String(),
    };
  }

  factory DocumentPageEntity.fromMap(Map<String, dynamic> map) {
    return DocumentPageEntity(
      id: map['id'] as String,
      documentId: map['document_id'] as String,
      pageNumber: map['page_number'] as int,
      extractedText: map['extracted_text'] as String? ?? '',
      extractionStatus: map['extraction_status'] as String? ?? 'success',
      createdAt: DateTime.parse(map['created_at'] as String),
    );
  }
}

class DocumentChunkEntity {
  final String id;
  final String documentId;
  final String? pageId;
  final int chunkIndex;
  final String content;
  final int pageStart;
  final int pageEnd;
  final int tokenCount;
  final List<double> embedding;
  final String embeddingModelId;
  final DateTime createdAt;

  DocumentChunkEntity({
    required this.id,
    required this.documentId,
    this.pageId,
    required this.chunkIndex,
    required this.content,
    required this.pageStart,
    required this.pageEnd,
    this.tokenCount = 0,
    this.embedding = const [],
    this.embeddingModelId = 'local-minilm-v2',
    required this.createdAt,
  });

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'document_id': documentId,
      'page_id': pageId,
      'chunk_index': chunkIndex,
      'content': content,
      'page_start': pageStart,
      'page_end': pageEnd,
      'token_count': tokenCount,
      'embedding_model_id': embeddingModelId,
      'created_at': createdAt.toUtc().toIso8601String(),
    };
  }

  factory DocumentChunkEntity.fromMap(Map<String, dynamic> map, {List<double> embedding = const []}) {
    return DocumentChunkEntity(
      id: map['id'] as String,
      documentId: map['document_id'] as String,
      pageId: map['page_id'] as String?,
      chunkIndex: map['chunk_index'] as int? ?? 0,
      content: map['content'] as String,
      pageStart: map['page_start'] as int? ?? 1,
      pageEnd: map['page_end'] as int? ?? 1,
      tokenCount: map['token_count'] as int? ?? 0,
      embedding: embedding,
      embeddingModelId: map['embedding_model_id'] as String? ?? 'local-minilm-v2',
      createdAt: DateTime.parse(map['created_at'] as String),
    );
  }
}
