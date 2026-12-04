import 'dart:async';
import 'dart:io';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import '../utils/arabic_text_normalizer.dart';

class AppDatabase {
  static final AppDatabase _instance = AppDatabase._internal();
  factory AppDatabase() => _instance;
  AppDatabase._internal();

  Database? _db;

  Future<Database> get database async {
    if (_db != null) return _db!;
    _db = await _initDatabase();
    return _db!;
  }

  Future<Database> _initDatabase() async {
    // If running on desktop (Windows / Linux), initialize ffi factory
    if (Platform.isWindows || Platform.isLinux) {
      sqfliteFfiInit();
      databaseFactory = databaseFactoryFfi;
    }

    final docsDir = await getApplicationDocumentsDirectory();
    final dbPath = p.join(docsDir.path, 'sadid_app_v1.db');

    return await openDatabase(
      dbPath,
      version: 4,
      onConfigure: (db) async {
        await db.execute('PRAGMA foreign_keys = ON');
      },
      onCreate: _onCreate,
      onUpgrade: _onUpgrade,
      onOpen: (db) async {
        await _fixExistingReversedDataOnce(db);
      },
    );
  }

  Future<void> _onUpgrade(Database db, int oldVersion, int newVersion) async {
    if (oldVersion < 2) {
      final cols = await db.rawQuery('PRAGMA table_info(conversations)');
      final existing = cols.map((c) => c['name'] as String).toSet();
      if (!existing.contains('rolling_summary')) {
        await db.execute('ALTER TABLE conversations ADD COLUMN rolling_summary TEXT');
      }
      if (!existing.contains('active_topic')) {
        await db.execute('ALTER TABLE conversations ADD COLUMN active_topic TEXT');
      }
      if (!existing.contains('key_entities')) {
        await db.execute('ALTER TABLE conversations ADD COLUMN key_entities TEXT');
      }
      if (!existing.contains('last_mode')) {
        await db.execute("ALTER TABLE conversations ADD COLUMN last_mode TEXT DEFAULT 'general'");
      }
    }
    if (oldVersion < 3) {
      final docCols = await db.rawQuery('PRAGMA table_info(documents)');
      final existingDocCols = docCols.map((c) => c['name'] as String).toSet();
      if (!existingDocCols.contains('document_summary')) {
        await db.execute('ALTER TABLE documents ADD COLUMN document_summary TEXT');
      }
      if (!existingDocCols.contains('document_outline')) {
        await db.execute('ALTER TABLE documents ADD COLUMN document_outline TEXT');
      }
    }
    if (oldVersion < 4) {
      final msgCols = await db.rawQuery('PRAGMA table_info(messages)');
      final existingMsgCols = msgCols.map((c) => c['name'] as String).toSet();
      if (!existingMsgCols.contains('model_id')) {
        await db.execute('ALTER TABLE messages ADD COLUMN model_id TEXT');
      }
      if (!existingMsgCols.contains('model_name')) {
        await db.execute('ALTER TABLE messages ADD COLUMN model_name TEXT');
      }
      if (!existingMsgCols.contains('response_mode')) {
        await db.execute('ALTER TABLE messages ADD COLUMN response_mode TEXT');
      }
    }
  }

  Future<void> _fixExistingReversedDataOnce(Database db) async {
    try {
      final flag = await db.query(
        'app_settings',
        where: 'setting_key = ?',
        whereArgs: ['arabic_migration_v1_done'],
      );
      if (flag.isNotEmpty) return;
      await _fixExistingReversedData(db);
      await db.insert(
        'app_settings',
        {
          'id': 'cfg_arabic_mig_v1',
          'setting_key': 'arabic_migration_v1_done',
          'setting_value': 'true',
          'updated_at': DateTime.now().toUtc().toIso8601String(),
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    } catch (_) {}
  }

  Future<void> _fixExistingReversedData(Database db) async {
    try {
      // 1. Fix document titles
      final docs = await db.query('documents', columns: ['id', 'title']);
      for (final doc in docs) {
        final id = doc['id'] as String;
        final title = doc['title'] as String? ?? '';
        if (ArabicTextNormalizer.isVisuallyReversed(title)) {
          final fixed = ArabicTextNormalizer.fix(title);
          await db.update('documents', {'title': fixed}, where: 'id = ?', whereArgs: [id]);
        }
      }

      // 2. Fix document pages
      final pages = await db.query('document_pages', columns: ['id', 'extracted_text']);
      for (final page in pages) {
        final id = page['id'] as String;
        final text = page['extracted_text'] as String? ?? '';
        if (ArabicTextNormalizer.isVisuallyReversed(text)) {
          final fixed = ArabicTextNormalizer.fix(text);
          await db.update('document_pages', {'extracted_text': fixed}, where: 'id = ?', whereArgs: [id]);
        }
      }

      // 3. Fix document chunks
      final chunks = await db.query('document_chunks', columns: ['id', 'content']);
      for (final chunk in chunks) {
        final id = chunk['id'] as String;
        final content = chunk['content'] as String? ?? '';
        if (ArabicTextNormalizer.isVisuallyReversed(content)) {
          final fixed = ArabicTextNormalizer.fix(content);
          await db.update('document_chunks', {'content': fixed}, where: 'id = ?', whereArgs: [id]);
        }
      }

      // 4. Fix messages
      final messages = await db.query('messages', columns: ['id', 'content']);
      for (final msg in messages) {
        final id = msg['id'] as String;
        final content = msg['content'] as String? ?? '';
        if (ArabicTextNormalizer.isVisuallyReversed(content)) {
          final fixed = ArabicTextNormalizer.fix(content);
          await db.update('messages', {'content': fixed}, where: 'id = ?', whereArgs: [id]);
        }
      }

      // 5. Fix message sources
      final sources = await db.query('message_sources', columns: ['id', 'quoted_text', 'document_title']);
      for (final src in sources) {
        final id = src['id'] as String;
        final quoted = src['quoted_text'] as String? ?? '';
        final title = src['document_title'] as String? ?? '';
        final updates = <String, dynamic>{};
        if (ArabicTextNormalizer.isVisuallyReversed(quoted)) {
          updates['quoted_text'] = ArabicTextNormalizer.fix(quoted);
        }
        if (ArabicTextNormalizer.isVisuallyReversed(title)) {
          updates['document_title'] = ArabicTextNormalizer.fix(title);
        }
        if (updates.isNotEmpty) {
          await db.update('message_sources', updates, where: 'id = ?', whereArgs: [id]);
        }
      }
    } catch (_) {
      // Best-effort database migration
    }
  }

  Future<void> _onCreate(Database db, int version) async {
    final batch = db.batch();

    // 1. Local Profile
    batch.execute('''
      CREATE TABLE local_profile (
        id TEXT PRIMARY KEY,
        display_name TEXT,
        preferred_language TEXT DEFAULT 'ar',
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL
      )
    ''');

    // 2. Documents
    batch.execute('''
      CREATE TABLE documents (
        id TEXT PRIMARY KEY,
        title TEXT NOT NULL,
        original_file_name TEXT NOT NULL,
        local_path TEXT NOT NULL,
        file_type TEXT DEFAULT 'pdf',
        file_size INTEGER DEFAULT 0,
        checksum TEXT,
        page_count INTEGER DEFAULT 0,
        language TEXT DEFAULT 'ar',
        processing_status TEXT DEFAULT 'pending',
        processing_error TEXT,
        extracted_text_available INTEGER DEFAULT 0,
        needs_ocr INTEGER DEFAULT 0,
        embedding_model_id TEXT DEFAULT 'local-minilm-v2',
        document_summary TEXT,
        document_outline TEXT,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL,
        last_processed_at TEXT
      )
    ''');

    // 3. Document Pages
    batch.execute('''
      CREATE TABLE document_pages (
        id TEXT PRIMARY KEY,
        document_id TEXT NOT NULL,
        page_number INTEGER NOT NULL,
        extracted_text TEXT,
        extraction_status TEXT DEFAULT 'success',
        created_at TEXT NOT NULL,
        FOREIGN KEY (document_id) REFERENCES documents (id) ON DELETE CASCADE
      )
    ''');
    batch.execute('CREATE INDEX idx_pages_doc_id ON document_pages(document_id)');

    // 4. Document Chunks
    batch.execute('''
      CREATE TABLE document_chunks (
        id TEXT PRIMARY KEY,
        document_id TEXT NOT NULL,
        page_id TEXT,
        chunk_index INTEGER NOT NULL,
        content TEXT NOT NULL,
        page_start INTEGER NOT NULL,
        page_end INTEGER NOT NULL,
        token_count INTEGER DEFAULT 0,
        embedding_model_id TEXT DEFAULT 'local-minilm-v2',
        document_summary TEXT,
        document_outline TEXT,
        created_at TEXT NOT NULL,
        FOREIGN KEY (document_id) REFERENCES documents (id) ON DELETE CASCADE,
        FOREIGN KEY (page_id) REFERENCES document_pages (id) ON DELETE SET NULL
      )
    ''');
    batch.execute('CREATE INDEX idx_chunks_doc_id ON document_chunks(document_id)');

    // 5. Chunk Vector Embeddings (stored locally in SQLite)
    batch.execute('''
      CREATE TABLE chunk_embeddings (
        chunk_id TEXT PRIMARY KEY,
        document_id TEXT NOT NULL,
        embedding_data TEXT NOT NULL,
        dimension INTEGER DEFAULT 384,
        created_at TEXT NOT NULL,
        FOREIGN KEY (chunk_id) REFERENCES document_chunks (id) ON DELETE CASCADE,
        FOREIGN KEY (document_id) REFERENCES documents (id) ON DELETE CASCADE
      )
    ''');
    batch.execute('CREATE INDEX idx_embeddings_doc_id ON chunk_embeddings(document_id)');

    // 6. Conversations
    batch.execute('''
      CREATE TABLE conversations (
        id TEXT PRIMARY KEY,
        title TEXT NOT NULL,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL,
        is_archived INTEGER DEFAULT 0,
        rolling_summary TEXT,
        active_topic TEXT,
        key_entities TEXT,
        last_mode TEXT DEFAULT 'general'
      )
    ''');

    // 7. Conversation Documents
    batch.execute('''
      CREATE TABLE conversation_documents (
        id TEXT PRIMARY KEY,
        conversation_id TEXT NOT NULL,
        document_id TEXT NOT NULL,
        FOREIGN KEY (conversation_id) REFERENCES conversations (id) ON DELETE CASCADE,
        FOREIGN KEY (document_id) REFERENCES documents (id) ON DELETE CASCADE,
        UNIQUE (conversation_id, document_id)
      )
    ''');

    // 8. Messages
    batch.execute('''
      CREATE TABLE messages (
        id TEXT PRIMARY KEY,
        conversation_id TEXT NOT NULL,
        role TEXT NOT NULL,
        content TEXT NOT NULL,
        status TEXT DEFAULT 'completed',
        created_at TEXT NOT NULL,
        error_message TEXT,
        model_id TEXT,
        model_name TEXT,
        response_mode TEXT,
        FOREIGN KEY (conversation_id) REFERENCES conversations (id) ON DELETE CASCADE
      )
    ''');
    batch.execute('CREATE INDEX idx_messages_conv_id ON messages(conversation_id)');

    // 9. Message Sources
    batch.execute('''
      CREATE TABLE message_sources (
        id TEXT PRIMARY KEY,
        message_id TEXT NOT NULL,
        chunk_id TEXT NOT NULL,
        document_id TEXT NOT NULL,
        page_number INTEGER NOT NULL,
        relevance_score REAL NOT NULL,
        quoted_text TEXT,
        FOREIGN KEY (message_id) REFERENCES messages (id) ON DELETE CASCADE,
        FOREIGN KEY (chunk_id) REFERENCES document_chunks (id) ON DELETE CASCADE,
        FOREIGN KEY (document_id) REFERENCES documents (id) ON DELETE CASCADE
      )
    ''');
    batch.execute('CREATE INDEX idx_sources_msg_id ON message_sources(message_id)');

    // 10. Quizzes
    batch.execute('''
      CREATE TABLE quizzes (
        id TEXT PRIMARY KEY,
        title TEXT NOT NULL,
        document_id TEXT,
        created_at TEXT NOT NULL,
        difficulty TEXT DEFAULT 'medium',
        question_count INTEGER DEFAULT 5,
        status TEXT DEFAULT 'ready',
        FOREIGN KEY (document_id) REFERENCES documents (id) ON DELETE SET NULL
      )
    ''');

    // 11. Quiz Questions
    batch.execute('''
      CREATE TABLE quiz_questions (
        id TEXT PRIMARY KEY,
        quiz_id TEXT NOT NULL,
        question_text TEXT NOT NULL,
        question_type TEXT DEFAULT 'multipleChoice',
        correct_answer TEXT NOT NULL,
        explanation TEXT,
        difficulty TEXT DEFAULT 'medium',
        source_chunk_id TEXT,
        source_page_number INTEGER DEFAULT 1,
        question_order INTEGER DEFAULT 0,
        FOREIGN KEY (quiz_id) REFERENCES quizzes (id) ON DELETE CASCADE
      )
    ''');
    batch.execute('CREATE INDEX idx_quiz_questions_quiz_id ON quiz_questions(quiz_id)');

    // 12. Quiz Options
    batch.execute('''
      CREATE TABLE quiz_options (
        id TEXT PRIMARY KEY,
        question_id TEXT NOT NULL,
        option_text TEXT NOT NULL,
        is_correct INTEGER DEFAULT 0,
        option_order INTEGER DEFAULT 0,
        FOREIGN KEY (question_id) REFERENCES quiz_questions (id) ON DELETE CASCADE
      )
    ''');

    // 13. Quiz Attempts
    batch.execute('''
      CREATE TABLE quiz_attempts (
        id TEXT PRIMARY KEY,
        quiz_id TEXT NOT NULL,
        started_at TEXT NOT NULL,
        completed_at TEXT,
        total_questions INTEGER DEFAULT 0,
        correct_answers INTEGER DEFAULT 0,
        score REAL DEFAULT 0.0,
        duration_seconds INTEGER DEFAULT 0,
        FOREIGN KEY (quiz_id) REFERENCES quizzes (id) ON DELETE CASCADE
      )
    ''');

    // 14. Quiz Answers
    batch.execute('''
      CREATE TABLE quiz_answers (
        id TEXT PRIMARY KEY,
        attempt_id TEXT NOT NULL,
        question_id TEXT NOT NULL,
        selected_answer TEXT NOT NULL,
        is_correct INTEGER DEFAULT 0,
        answered_at TEXT NOT NULL,
        FOREIGN KEY (attempt_id) REFERENCES quiz_attempts (id) ON DELETE CASCADE,
        FOREIGN KEY (question_id) REFERENCES quiz_questions (id) ON DELETE CASCADE
      )
    ''');

    // 15. Flashcards
    batch.execute('''
      CREATE TABLE flashcards (
        id TEXT PRIMARY KEY,
        document_id TEXT,
        source_chunk_id TEXT,
        front_text TEXT NOT NULL,
        back_text TEXT NOT NULL,
        source_page_number INTEGER DEFAULT 1,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL,
        interval_days INTEGER DEFAULT 1,
        repetitions INTEGER DEFAULT 0,
        ease_factor REAL DEFAULT 2.5,
        next_review_at TEXT NOT NULL,
        FOREIGN KEY (document_id) REFERENCES documents (id) ON DELETE SET NULL
      )
    ''');
    batch.execute('CREATE INDEX idx_flashcards_next_review ON flashcards(next_review_at)');

    // 16. Flashcard Reviews
    batch.execute('''
      CREATE TABLE flashcard_reviews (
        id TEXT PRIMARY KEY,
        flashcard_id TEXT NOT NULL,
        reviewed_at TEXT NOT NULL,
        recall_rating INTEGER NOT NULL,
        previous_interval INTEGER NOT NULL,
        next_interval INTEGER NOT NULL,
        next_review_at TEXT NOT NULL,
        was_correct INTEGER DEFAULT 1,
        FOREIGN KEY (flashcard_id) REFERENCES flashcards (id) ON DELETE CASCADE
      )
    ''');

    // 17. Daily Study Sessions
    batch.execute('''
      CREATE TABLE daily_study_sessions (
        id TEXT PRIMARY KEY,
        session_date TEXT UNIQUE NOT NULL,
        status TEXT DEFAULT 'pending',
        created_at TEXT NOT NULL,
        completed_at TEXT,
        total_questions INTEGER DEFAULT 3,
        correct_answers INTEGER DEFAULT 0
      )
    ''');

    // 18. Daily Study Questions
    batch.execute('''
      CREATE TABLE daily_study_questions (
        id TEXT PRIMARY KEY,
        session_id TEXT NOT NULL,
        question_text TEXT NOT NULL,
        question_type TEXT DEFAULT 'multipleChoice',
        correct_answer TEXT NOT NULL,
        explanation TEXT,
        source_chunk_id TEXT,
        source_page_number INTEGER DEFAULT 1,
        question_order INTEGER DEFAULT 0,
        options_json TEXT,
        FOREIGN KEY (session_id) REFERENCES daily_study_sessions (id) ON DELETE CASCADE
      )
    ''');

    // 19. Stickers
    batch.execute('''
      CREATE TABLE stickers (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        description TEXT NOT NULL,
        image_asset TEXT NOT NULL,
        achievement_type TEXT NOT NULL,
        achievement_threshold INTEGER DEFAULT 1,
        is_active INTEGER DEFAULT 1
      )
    ''');

    // 20. User Stickers
    batch.execute('''
      CREATE TABLE user_stickers (
        id TEXT PRIMARY KEY,
        sticker_id TEXT NOT NULL,
        earned_at TEXT NOT NULL,
        achievement_event_id TEXT,
        achievement_details TEXT,
        FOREIGN KEY (sticker_id) REFERENCES stickers (id) ON DELETE CASCADE,
        UNIQUE (sticker_id)
      )
    ''');

    // 21. Achievement Events
    batch.execute('''
      CREATE TABLE achievement_events (
        id TEXT PRIMARY KEY,
        event_type TEXT NOT NULL,
        reference_id TEXT NOT NULL,
        event_details TEXT,
        created_at TEXT NOT NULL
      )
    ''');

    // 22. App Settings & Model Assets
    batch.execute('''
      CREATE TABLE app_settings (
        id TEXT PRIMARY KEY,
        setting_key TEXT UNIQUE NOT NULL,
        setting_value TEXT NOT NULL,
        updated_at TEXT NOT NULL
      )
    ''');

    batch.execute('''
      CREATE TABLE model_assets (
        id TEXT PRIMARY KEY,
        model_name TEXT NOT NULL,
        model_version TEXT NOT NULL,
        model_type TEXT NOT NULL,
        model_format TEXT NOT NULL,
        local_path TEXT NOT NULL,
        checksum TEXT,
        file_size INTEGER DEFAULT 0,
        status TEXT DEFAULT 'ready',
        created_at TEXT NOT NULL
      )
    ''');

    // Insert Default Local Profile
    final now = DateTime.now().toUtc().toIso8601String();
    batch.execute('''
      INSERT INTO local_profile (id, display_name, preferred_language, created_at, updated_at)
      VALUES ('profile_default', 'طالب سديد', 'ar', '$now', '$now')
    ''');

    // Insert Default System Stickers
    _seedDefaultStickers(batch);

    await batch.commit(noResult: true);
  }

  void _seedDefaultStickers(Batch batch) {
    final stickers = [
      {
        'id': 'stk_first_file',
        'name': 'مستكشف المعرفة',
        'description': 'استيراد أول ملف دراسي ومعالجته بنجاح في مكتبتك.',
        'image_asset': 'assets/branding/logo.svg',
        'achievement_type': 'knowledgeExplorer',
        'achievement_threshold': 1,
      },
      {
        'id': 'stk_first_quiz',
        'name': 'أول خطوة',
        'description': 'إكمال أول اختبار ذكي تم إنشاؤه من ملفاتك.',
        'image_asset': 'assets/branding/logo.svg',
        'achievement_type': 'firstStep',
        'achievement_threshold': 1,
      },
      {
        'id': 'stk_review_hero',
        'name': 'بطل المراجعة',
        'description': 'إكمال جلسة مراجعة بطاقات بنجاح.',
        'image_asset': 'assets/branding/logo.svg',
        'achievement_type': 'reviewHero',
        'achievement_threshold': 1,
      },
      {
        'id': 'stk_bright_mind',
        'name': 'عقل متقد',
        'description': 'تحقيق نسبة 100% في أي اختبار دراسي.',
        'image_asset': 'assets/branding/logo.svg',
        'achievement_type': 'brightMind',
        'achievement_threshold': 1,
      },
      {
        'id': 'stk_perseverant',
        'name': 'مثابر ومجتهد',
        'description': 'إكمال 5 جلسات دراسية ومراجعات مختلفة.',
        'image_asset': 'assets/branding/logo.svg',
        'achievement_type': 'perseverant',
        'achievement_threshold': 5,
      },
      {
        'id': 'stk_concept_master',
        'name': 'سيد المفاهيم',
        'description': 'إتقان ومراجعة 10 بطاقات تعليمية متباعدة.',
        'image_asset': 'assets/branding/logo.svg',
        'achievement_type': 'conceptMaster',
        'achievement_threshold': 10,
      },
    ];

    for (final s in stickers) {
      batch.execute('''
        INSERT INTO stickers (id, name, description, image_asset, achievement_type, achievement_threshold, is_active)
        VALUES ('${s['id']}', '${s['name']}', '${s['description']}', '${s['image_asset']}', '${s['achievement_type']}', ${s['achievement_threshold']}, 1)
      ''');
    }
  }
}
