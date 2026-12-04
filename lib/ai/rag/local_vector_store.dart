import 'dart:convert';
import 'dart:isolate';
import 'dart:math';
import 'package:sqflite/sqflite.dart';
import '../../core/database/app_database.dart';
import '../../core/utils/arabic_linguistics.dart';
import '../../domain/contracts/contracts.dart';
import '../../domain/entities/document_entity.dart';

class LocalVectorStore implements VectorStoreContract {
  final AppDatabase _dbHelper;
  LocalVectorStore({AppDatabase? dbHelper}) : _dbHelper = dbHelper ?? AppDatabase();

  @override
  Future<void> saveChunks(List<DocumentChunkEntity> chunks) async {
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

  @override
  Future<List<Map<String, dynamic>>> searchSimilar(
    List<double> queryEmbedding, {
    String? queryText,
    String? queryEmbeddingModelId,
    int topK = 3,
    double threshold = 0.20,
    List<String>? documentIds,
  }) async {
    final db = await _dbHelper.database;

    final Set<String> expandedQueryTerms = (queryText != null && queryText.trim().isNotEmpty)
        ? ArabicLinguistics.expandQuery(queryText)
        : const {};

    // Fetch chunk embeddings along with embedding_model_id to avoid cross-space comparisons
    String query = 'SELECT ce.chunk_id, ce.document_id, ce.embedding_data, dc.chunk_index, dc.content, dc.page_start, dc.page_end, dc.embedding_model_id, d.title as doc_title '
        'FROM chunk_embeddings ce '
        'JOIN document_chunks dc ON ce.chunk_id = dc.id '
        'JOIN documents d ON ce.document_id = d.id ';

    List<dynamic> args = [];
    if (documentIds != null && documentIds.isNotEmpty) {
      final placeholders = List.filled(documentIds.length, '?').join(',');
      query += 'WHERE ce.document_id IN ($placeholders) ';
      args.addAll(documentIds);
    }

    final rows = await db.rawQuery(query, args);
    if (rows.isEmpty) return [];

    // Offload JSON embedding decoding + BM25 + cosine scoring to a worker isolate
    // so large PDF libraries never block the UI thread.
    final rawRows = rows
        .map((r) => <String, dynamic>{
              'chunk_id': r['chunk_id'] as String,
              'document_id': r['document_id'] as String,
              'document_title': r['doc_title'] as String? ?? '',
              'chunk_index': r['chunk_index'] as int,
              'content': r['content'] as String,
              'page_start': r['page_start'] as int,
              'page_end': r['page_end'] as int,
              'embedding_model_id': r['embedding_model_id'] as String? ?? '',
              'embedding_data': r['embedding_data'] as String,
            })
        .toList();

    return Isolate.run(
      () => _scoreRowsInIsolate(
        rows: rawRows,
        queryEmbedding: queryEmbedding,
        queryEmbeddingModelId: queryEmbeddingModelId,
        expandedQueryTerms: expandedQueryTerms,
        topK: topK,
        threshold: threshold,
      ),
    );
  }

  static List<Map<String, dynamic>> _scoreRowsInIsolate({
    required List<Map<String, dynamic>> rows,
    required List<double> queryEmbedding,
    required String? queryEmbeddingModelId,
    required Set<String> expandedQueryTerms,
    required int topK,
    required double threshold,
  }) {
    final int nDocs = rows.length;
    final List<List<String>> docTokensList = List.filled(nDocs, const []);
    final Map<String, int> docFreq = {};
    int totalDocLength = 0;

    if (expandedQueryTerms.isNotEmpty) {
      for (int i = 0; i < nDocs; i++) {
        final content = rows[i]['content'] as String;
        final norm = ArabicLinguistics.normalize(content)
            .replaceAll(RegExp(r'[،.؛:!؟?()\[\]{}\-_\/\\]'), ' ');
        final rawTokens = norm.split(RegExp(r'\s+')).where((t) => t.isNotEmpty).toList();
        final tokens = <String>[];
        final seenInDoc = <String>{};
        for (final t in rawTokens) {
          tokens.add(t);
          seenInDoc.add(t);
          final stem = ArabicLinguistics.stemWord(t);
          if (stem != t) {
            tokens.add(stem);
            seenInDoc.add(stem);
          }
        }
        docTokensList[i] = tokens;
        totalDocLength += tokens.length;
        for (final term in expandedQueryTerms) {
          if (seenInDoc.contains(term) || norm.contains(term)) {
            docFreq[term] = (docFreq[term] ?? 0) + 1;
          }
        }
      }
    }

    final double avgDocLen = nDocs > 0 ? max(1.0, totalDocLength / nDocs) : 1.0;
    const double k1 = 1.5;
    const double b = 0.75;

    final List<double> bm25Raw = List.filled(nDocs, 0.0);
    double maxBm25 = 0.0;

    if (expandedQueryTerms.isNotEmpty) {
      for (int i = 0; i < nDocs; i++) {
        final tokens = docTokensList[i];
        if (tokens.isEmpty) continue;
        final tfMap = <String, int>{};
        for (final t in tokens) {
          tfMap[t] = (tfMap[t] ?? 0) + 1;
        }
        double score = 0.0;
        for (final term in expandedQueryTerms) {
          final tf = tfMap[term] ?? 0;
          if (tf == 0) continue;
          final df = docFreq[term] ?? 0;
          final idf = log(((nDocs - df + 0.5) / (df + 0.5)) + 1.0);
          final denom = tf + k1 * (1.0 - b + b * (tokens.length / avgDocLen));
          score += idf * ((tf * (k1 + 1.0)) / denom);
        }
        bm25Raw[i] = score;
        if (score > maxBm25) maxBm25 = score;
      }
    }

    final List<Map<String, dynamic>> scoredChunks = [];
    for (int i = 0; i < nDocs; i++) {
      final row = rows[i];
      final String content = row['content'] as String;
      final String chunkModelId = row['embedding_model_id'] as String? ?? '';

      // Only compute cosine similarity when query & chunk share the same embedding space
      // (or when legacy chunks have no explicit model tag and query uses hash).
      final bool compatibleVectorSpace = queryEmbeddingModelId == null ||
          chunkModelId.isEmpty ||
          chunkModelId == queryEmbeddingModelId ||
          (chunkModelId == 'local-minilm-v2' && queryEmbeddingModelId == 'local-hash-v1');

      double vectorSim = 0.0;
      if (compatibleVectorSpace) {
        final List<dynamic> parsed = jsonDecode(row['embedding_data'] as String);
        final List<double> chunkVector = parsed.map((e) => (e as num).toDouble()).toList();
        vectorSim = _cosineSimilarityStatic(queryEmbedding, chunkVector);
      }

      final lexicalOverlap = expandedQueryTerms.isNotEmpty
          ? ArabicLinguistics.scoreText(expandedQueryTerms, content)
          : 0.0;
      final bm25Norm = maxBm25 > 0.0 ? (bm25Raw[i] / maxBm25).clamp(0.0, 1.0) : 0.0;
      final lexicalCombined = max(bm25Norm, lexicalOverlap);

      final hybridScore = expandedQueryTerms.isNotEmpty
          ? (compatibleVectorSpace ? (vectorSim * 0.45) + (lexicalCombined * 0.55) : lexicalCombined)
          : vectorSim;
      final finalScore = max(hybridScore, vectorSim);

      final bool isRelevant = expandedQueryTerms.isNotEmpty
          ? ((lexicalCombined > 0.0 && finalScore >= threshold) || vectorSim >= 0.34)
          : (vectorSim >= 0.32);

      if (isRelevant) {
        scoredChunks.add({
          'chunk_id': row['chunk_id'] as String,
          'document_id': row['document_id'] as String,
          'document_title': row['document_title'] as String,
          'chunk_index': row['chunk_index'] as int,
          'content': content,
          'page_start': row['page_start'] as int,
          'page_end': row['page_end'] as int,
          'score': finalScore,
        });
      }
    }

    scoredChunks.sort((a, b) => (b['score'] as double).compareTo(a['score'] as double));
    return scoredChunks.take(topK).toList();
  }

  static double _cosineSimilarityStatic(List<double> v1, List<double> v2) {
    if (v1.length != v2.length || v1.isEmpty) return 0.0;
    double dotProduct = 0.0;
    for (int i = 0; i < v1.length; i++) {
      dotProduct += v1[i] * v2[i];
    }
    return dotProduct;
  }

  /// Expands retrieved chunks with adjacent neighbor chunks (chunk_index ± [radius])
  /// from the same document so explanations are not cut off mid-concept.
  Future<List<Map<String, dynamic>>> expandWithNeighbors(
    List<Map<String, dynamic>> hits, {
    int radius = 1,
  }) async {
    if (hits.isEmpty) return hits;
    final db = await _dbHelper.database;
    final List<Map<String, dynamic>> expanded = [];

    for (final hit in hits) {
      final docId = hit['document_id'] as String;
      final idx = hit['chunk_index'] as int?;
      if (idx == null) {
        expanded.add(hit);
        continue;
      }

      final neighborRows = await db.query(
        'document_chunks',
        columns: ['chunk_index', 'content'],
        where: 'document_id = ? AND chunk_index >= ? AND chunk_index <= ?',
        whereArgs: [docId, (idx - radius).clamp(0, 1000000), idx + radius],
        orderBy: 'chunk_index ASC',
      );

      if (neighborRows.isEmpty) {
        expanded.add(hit);
        continue;
      }

      final mergedContent = neighborRows
          .map((r) => (r['content'] as String).trim())
          .where((c) => c.isNotEmpty)
          .join('\n');

      expanded.add({
        ...hit,
        'expanded_content': mergedContent,
      });
    }

    return expanded;
  }

  @override
  Future<void> deleteByDocumentId(String documentId) async {
    final db = await _dbHelper.database;
    await db.delete('chunk_embeddings', where: 'document_id = ?', whereArgs: [documentId]);
    await db.delete('document_chunks', where: 'document_id = ?', whereArgs: [documentId]);
  }
}
