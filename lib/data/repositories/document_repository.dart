import 'dart:convert';
import 'package:sqflite/sqflite.dart';
import '../../core/database/app_database.dart';
import '../../domain/entities/document_entity.dart';

class DocumentRepository {
  final AppDatabase _dbHelper;
  DocumentRepository({AppDatabase? dbHelper}) : _dbHelper = dbHelper ?? AppDatabase();

  Future<void> insertDocument(DocumentEntity doc) async {
    final db = await _dbHelper.database;
    await db.insert('documents', doc.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<void> updateDocument(DocumentEntity doc) async {
    final db = await _dbHelper.database;
    await db.update('documents', doc.toMap(), where: 'id = ?', whereArgs: [doc.id]);
  }

  Future<DocumentEntity?> getDocumentById(String id) async {
    final db = await _dbHelper.database;
    final results = await db.query('documents', where: 'id = ?', whereArgs: [id]);
    if (results.isEmpty) return null;
    return DocumentEntity.fromMap(results.first);
  }

  Future<List<DocumentEntity>> getAllDocuments() async {
    final db = await _dbHelper.database;
    final results = await db.query('documents', orderBy: 'created_at DESC');
    return results.map((map) => DocumentEntity.fromMap(map)).toList();
  }

  Future<void> deleteDocument(String id) async {
    final db = await _dbHelper.database;
    await db.delete('documents', where: 'id = ?', whereArgs: [id]);
  }

  Future<void> deletePagesByDocumentId(String documentId) async {
    final db = await _dbHelper.database;
    await db.delete('document_pages', where: 'document_id = ?', whereArgs: [documentId]);
  }

  Future<void> insertPages(List<DocumentPageEntity> pages) async {
    final db = await _dbHelper.database;
    final batch = db.batch();
    for (final page in pages) {
      batch.insert('document_pages', page.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
    }
    await batch.commit(noResult: true);
  }

  Future<List<DocumentPageEntity>> getPagesForDocument(String documentId) async {
    final db = await _dbHelper.database;
    final results = await db.query(
      'document_pages',
      where: 'document_id = ?',
      whereArgs: [documentId],
      orderBy: 'page_number ASC',
    );
    return results.map((m) => DocumentPageEntity.fromMap(m)).toList();
  }

  Future<void> insertChunks(List<DocumentChunkEntity> chunks) async {
    final db = await _dbHelper.database;
    final batch = db.batch();
    for (final chunk in chunks) {
      batch.insert('document_chunks', chunk.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
      if (chunk.embedding.isNotEmpty) {
        batch.insert('chunk_embeddings', {
          'chunk_id': chunk.id,
          'document_id': chunk.documentId,
          'embedding_data': jsonEncode(chunk.embedding),
          'dimension': chunk.embedding.length,
          'created_at': DateTime.now().toUtc().toIso8601String(),
        }, conflictAlgorithm: ConflictAlgorithm.replace);
      }
    }
    await batch.commit(noResult: true);
  }

  Future<List<DocumentChunkEntity>> getChunksForDocument(String documentId) async {
    final db = await _dbHelper.database;
    final results = await db.query(
      'document_chunks',
      where: 'document_id = ?',
      whereArgs: [documentId],
      orderBy: 'chunk_index ASC',
    );
    return results.map((m) => DocumentChunkEntity.fromMap(m)).toList();
  }
}
