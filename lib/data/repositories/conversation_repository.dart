import 'package:sqflite/sqflite.dart';
import '../../core/database/app_database.dart';
import '../../domain/entities/conversation_entity.dart';

class ConversationRepository {
  final AppDatabase _dbHelper;
  ConversationRepository({AppDatabase? dbHelper}) : _dbHelper = dbHelper ?? AppDatabase();

  Future<void> createConversation(ConversationEntity conv) async {
    final db = await _dbHelper.database;
    await db.transaction((txn) async {
      await txn.insert('conversations', conv.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
      for (final docId in conv.documentIds) {
        await txn.insert('conversation_documents', {
          'id': '${conv.id}_$docId',
          'conversation_id': conv.id,
          'document_id': docId,
        }, conflictAlgorithm: ConflictAlgorithm.ignore);
      }
    });
  }

  Future<List<ConversationEntity>> getAllConversations() async {
    final db = await _dbHelper.database;
    final convMaps = await db.query('conversations', where: 'is_archived = 0', orderBy: 'updated_at DESC');
    final List<ConversationEntity> list = [];

    for (final c in convMaps) {
      final docLinks = await db.query(
        'conversation_documents',
        where: 'conversation_id = ?',
        whereArgs: [c['id']],
      );
      final docIds = docLinks.map((m) => m['document_id'] as String).toList();
      list.add(ConversationEntity.fromMap(c, documentIds: docIds));
    }
    return list;
  }

  Future<ConversationEntity?> getConversationById(String id) async {
    final db = await _dbHelper.database;
    final results = await db.query('conversations', where: 'id = ?', whereArgs: [id]);
    if (results.isEmpty) return null;

    final docLinks = await db.query('conversation_documents', where: 'conversation_id = ?', whereArgs: [id]);
    final docIds = docLinks.map((m) => m['document_id'] as String).toList();
    return ConversationEntity.fromMap(results.first, documentIds: docIds);
  }

  Future<void> insertMessage(MessageEntity message) async {
    final db = await _dbHelper.database;
    await db.transaction((txn) async {
      await txn.insert('messages', message.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
      for (final src in message.sources) {
        await txn.insert('message_sources', src.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
      }
      // Update conversation's updated_at
      await txn.update(
        'conversations',
        {'updated_at': message.createdAt.toUtc().toIso8601String()},
        where: 'id = ?',
        whereArgs: [message.conversationId],
      );
    });
  }

  Future<List<MessageEntity>> getMessagesForConversation(String conversationId) async {
    final db = await _dbHelper.database;
    final msgMaps = await db.query(
      'messages',
      where: 'conversation_id = ?',
      whereArgs: [conversationId],
      orderBy: 'created_at ASC',
    );

    final List<MessageEntity> messages = [];
    for (final m in msgMaps) {
      final srcMaps = await db.query(
        'message_sources',
        where: 'message_id = ?',
        whereArgs: [m['id']],
      );

      final sources = <MessageSourceEntity>[];
      for (final s in srcMaps) {
        final docRes = await db.query('documents', columns: ['title'], where: 'id = ?', whereArgs: [s['document_id']]);
        final docTitle = docRes.isNotEmpty ? docRes.first['title'] as String : '';
        sources.add(MessageSourceEntity.fromMap(s, documentTitle: docTitle));
      }

      messages.add(MessageEntity.fromMap(m, sources: sources));
    }
    return messages;
  }

  Future<void> deleteConversation(String conversationId) async {
    final db = await _dbHelper.database;
    await db.delete('conversations', where: 'id = ?', whereArgs: [conversationId]);
  }

  Future<void> updateConversationTitle(String conversationId, String newTitle) async {
    final db = await _dbHelper.database;
    await db.update(
      'conversations',
      {'title': newTitle, 'updated_at': DateTime.now().toUtc().toIso8601String()},
      where: 'id = ?',
      whereArgs: [conversationId],
    );
  }

  Future<void> updateConversationContextState(
    String conversationId, {
    String? rollingSummary,
    String? activeTopic,
    String? keyEntities,
    String? lastMode,
  }) async {
    final db = await _dbHelper.database;
    final updates = <String, dynamic>{};
    if (rollingSummary != null) updates['rolling_summary'] = rollingSummary;
    if (activeTopic != null) updates['active_topic'] = activeTopic;
    if (keyEntities != null) updates['key_entities'] = keyEntities;
    if (lastMode != null) updates['last_mode'] = lastMode;
    if (updates.isEmpty) return;

    await db.update(
      'conversations',
      updates,
      where: 'id = ?',
      whereArgs: [conversationId],
    );
  }

  Future<void> linkDocumentToConversation(String conversationId, String documentId) async {
    final db = await _dbHelper.database;
    await db.insert(
      'conversation_documents',
      {
        'id': '${conversationId}_$documentId',
        'conversation_id': conversationId,
        'document_id': documentId,
      },
      conflictAlgorithm: ConflictAlgorithm.ignore,
    );
  }

  Future<List<String>> getDocumentIdsForConversation(String conversationId) async {
    final db = await _dbHelper.database;
    final rows = await db.query(
      'conversation_documents',
      columns: ['document_id'],
      where: 'conversation_id = ?',
      whereArgs: [conversationId],
    );
    return rows.map((r) => r['document_id'] as String).toList();
  }
}
