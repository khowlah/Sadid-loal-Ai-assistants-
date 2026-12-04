# -*- coding: utf-8 -*-
"""
High-Performance Arabic Hybrid Retrieval Engine for Sadid Assistant.
Combines:
1. Dense Semantic Embeddings (SentenceTransformer, offline-cached)
2. Sparse Lexical BM25Okapi with Arabic light stemming and bilingual synonym expansion
3. Page-attributed, heading-aware Arabic chunking + scanned-PDF OCR detection
"""

import os
import re
import time
from typing import List, Dict, Any, Optional, Callable
from pypdf import PdfReader
from sentence_transformers import SentenceTransformer
from sklearn.metrics.pairwise import cosine_similarity
import numpy as np

from arabic_nlp import (
    fix_arabic_text,
    normalize_arabic,
    expand_query,
    BM25Okapi,
)

# ==========================================
# 1. Offline-First Embedding Model Setup
# ==========================================
EMBEDDING_MODEL_NAME = os.environ.get("SADID_EMBEDDING_MODEL", "all-MiniLM-L6-v2")
print(f"\n[Sadid RAG] Loading embedding model: {EMBEDDING_MODEL_NAME} ...")
try:
    embedding_model = SentenceTransformer(EMBEDDING_MODEL_NAME, local_files_only=True)
except Exception:
    embedding_model = SentenceTransformer(EMBEDDING_MODEL_NAME)
print("[Sadid RAG] Embedding model ready!")

# ==========================================
# 2. State & In-Memory Store
# ==========================================
chunks: List[str] = []
chunk_metadata: List[Dict[str, Any]] = []
chunk_embeddings: Optional[np.ndarray] = None
bm25_index: Optional[BM25Okapi] = None
current_filename: Optional[str] = None

MIN_HYBRID_SCORE = 0.35


def _looks_like_heading(line: str) -> bool:
    trimmed = line.strip()
    if not trimmed or len(trimmed) > 80:
        return False
    if trimmed.endswith((':', '：')):
        return True
    return bool(re.match(r'^(?:الفصل|الوحدة|الدرس|المبحث|المحور|Chapter|Section|Unit)\b', trimmed))


# ==========================================
# 3. Arabic-Aware Page Chunking
# ==========================================
def chunk_page_text(
    text: str,
    page_number: int,
    filename: str,
    target_size: int = 480,
    overlap: int = 90,
) -> List[Dict[str, Any]]:
    """Splits a single page's text along paragraph, heading, and Arabic punctuation boundaries."""
    cleaned = fix_arabic_text(text).strip()
    if not cleaned:
        return []

    if len(cleaned) <= target_size:
        return [{"text": cleaned, "page": page_number, "filename": filename}]

    lines = [ln.strip() for ln in cleaned.split('\n') if ln.strip()]
    segments: List[str] = []
    for ln in lines:
        raw_sentences = re.split(r'(?<=[.!?؟])\s+', ln)
        for s in raw_sentences:
            st = s.strip()
            if st:
                segments.append(st)

    if not segments:
        segments = [cleaned]

    page_chunks: List[Dict[str, Any]] = []
    current_chunk = ""

    for seg in segments:
        is_heading = _looks_like_heading(seg)
        current_is_short_heading = len(current_chunk.strip()) <= 65 and _looks_like_heading(current_chunk.strip())

        if len(current_chunk) + len(seg) > target_size and current_chunk and not current_is_short_heading:
            page_chunks.append({
                "text": current_chunk.strip(),
                "page": page_number,
                "filename": filename,
            })
            if not is_heading and len(current_chunk) > overlap:
                tail = current_chunk[-overlap:]
                space_idx = tail.find(' ')
                current_chunk = tail[space_idx + 1:].strip() if space_idx != -1 else ''
            else:
                current_chunk = ""

        sep = "\n" if is_heading else " "
        current_chunk += (sep if current_chunk else "") + seg

    if current_chunk.strip():
        page_chunks.append({
            "text": current_chunk.strip(),
            "page": page_number,
            "filename": filename,
        })

    return page_chunks


# ==========================================
# 4. Load PDF & Ingestion
# ==========================================
MAX_PDF_PAGES = 500


def load_pdf(
    pdf_path: str,
    filename: Optional[str] = None,
    progress_callback: Optional[Callable[[float, str], None]] = None,
) -> Dict[str, Any]:
    global chunks, chunk_metadata, chunk_embeddings, bm25_index, current_filename

    display_name = filename or os.path.basename(pdf_path)
    print(f"\n[Sadid RAG] Loading document: {display_name}")
    if progress_callback:
        progress_callback(0.05, "جارٍ قراءة صفحات الملف...")

    t_extract_start = time.time()
    reader = PdfReader(pdf_path)
    if len(reader.pages) > MAX_PDF_PAGES:
        raise ValueError(
            f"عدد صفحات الملف ({len(reader.pages)}) يتجاوز الحد الأقصى المسموح به ({MAX_PDF_PAGES} صفحة)."
        )
    all_chunks_meta: List[Dict[str, Any]] = []
    scanned_pages: List[int] = []
    total_chars = 0
    arabic_chars = 0

    for page_idx, page in enumerate(reader.pages, start=1):
        try:
            page_text = page.extract_text() or ""
        except Exception as e:
            print(f"[Sadid RAG] Warning extracting page {page_idx}: {e}")
            page_text = ""

        cleaned_page = fix_arabic_text(page_text).strip()
        total_chars += len(cleaned_page)
        arabic_chars += len(re.findall(r'[\u0600-\u06FF]', cleaned_page))

        if len(cleaned_page) < 15:
            scanned_pages.append(page_idx)

        page_chunks = chunk_page_text(cleaned_page, page_number=page_idx, filename=display_name)
        all_chunks_meta.extend(page_chunks)

    extract_ms = round((time.time() - t_extract_start) * 1000, 1)
    page_count = len(reader.pages)
    needs_ocr = (total_chars < 20) or (page_count > 0 and len(scanned_pages) == page_count)

    if needs_ocr or not all_chunks_meta:
        raise ValueError(
            "المستند مصور أو لا يحتوي على طبقة نصية قابلة للاستخراج (يحتاج OCR محلي لقراءة الصور)."
        )

    language = "ar" if arabic_chars > 10 else "en"
    chunk_texts = [c["text"] for c in all_chunks_meta]
    print(f"[Sadid RAG] Extracted {len(chunk_texts)} chunks across {page_count} pages in {extract_ms}ms (lang={language}).")

    t_embed_start = time.time()
    if progress_callback:
        progress_callback(0.35, f"تم استخراج {len(chunk_texts)} مقطعاً، جارٍ التضمين الدلالي...")

    embed_batch_size = 128
    embedding_parts = []
    total_chunks = len(chunk_texts)
    for start_idx in range(0, total_chunks, embed_batch_size):
        batch_texts = chunk_texts[start_idx:start_idx + embed_batch_size]
        part = embedding_model.encode(
            batch_texts,
            batch_size=32,
            show_progress_bar=False,
            convert_to_numpy=True,
        )
        embedding_parts.append(part)
        if progress_callback and total_chunks > 0:
            done_ratio = min(1.0, (start_idx + len(batch_texts)) / total_chunks)
            progress_callback(
                0.35 + (0.55 * done_ratio),
                f"جارٍ فهرسة المقاطع ({min(start_idx + len(batch_texts), total_chunks)}/{total_chunks})...",
            )

    embeddings = np.vstack(embedding_parts) if len(embedding_parts) > 1 else embedding_parts[0]
    bm25 = BM25Okapi(chunk_texts)
    embed_ms = round((time.time() - t_embed_start) * 1000, 1)

    chunks = chunk_texts
    chunk_metadata = all_chunks_meta
    chunk_embeddings = embeddings
    bm25_index = bm25
    current_filename = display_name

    print(f"[Sadid RAG] Indexed '{current_filename}' in {embed_ms}ms!")

    return {
        "filename": current_filename,
        "chunks": len(chunks),
        "pages": page_count,
        "scanned_pages": scanned_pages,
        "needs_ocr": needs_ocr,
        "language": language,
        "extract_ms": extract_ms,
        "embed_ms": embed_ms,
    }


def has_document() -> bool:
    return len(chunks) > 0 and chunk_embeddings is not None and bm25_index is not None


# ==========================================
# 5. Hybrid Retrieval (Dense + Sparse BM25 + Synonyms)
# ==========================================
def retrieve(question: str, top_k: int = 3) -> List[Dict[str, Any]]:
    if not has_document():
        return []

    clean_question = question.strip()
    if not clean_question:
        return []

    # 1. Dense Semantic Cosine Similarity
    q_emb = embedding_model.encode([clean_question], convert_to_numpy=True)
    dense_sims = cosine_similarity(q_emb, chunk_embeddings)[0]

    # 2. Sparse Arabic Lexical BM25 Scores with query expansion
    bm25_scores = bm25_index.get_scores(clean_question)

    # 3. Hybrid Fusion
    has_arabic = any('\u0600' <= c <= '\u06FF' for c in clean_question)
    combined_scores = []
    for i in range(len(chunks)):
        d_score = float(dense_sims[i])
        s_score = float(bm25_scores[i])
        if has_arabic and s_score == 0.0:
            # all-MiniLM-L6-v2 is English-centric and uncalibrated on Arabic without lexical/synonym overlap
            hybrid = 0.0
        elif s_score < 0.12 and d_score < 0.65:
            # Reject weak incidental lexical overlap paired with uncalibrated dense similarity
            hybrid = 0.0
        elif s_score > 0.0:
            hybrid = (0.40 * max(d_score, 0.0)) + (0.60 * s_score)
        else:
            hybrid = 0.40 * max(d_score, 0.0)
        combined_scores.append(hybrid)

    combined_scores_np = np.array(combined_scores)

    valid_indices = np.where(combined_scores_np >= MIN_HYBRID_SCORE)[0]
    if len(valid_indices) == 0:
        return []

    sorted_sub_indices = np.argsort(-combined_scores_np[valid_indices])
    top_indices = valid_indices[sorted_sub_indices[:top_k]]

    results = []
    for rank, idx in enumerate(top_indices, start=1):
        meta = chunk_metadata[idx]
        results.append({
            "rank": rank,
            "similarity": float(combined_scores_np[idx]),
            "text": meta["text"],
            "page": meta.get("page", 1),
            "filename": meta.get("filename", current_filename or ""),
            "dense_score": float(dense_sims[idx]),
            "bm25_score": float(bm25_scores[idx]),
        })

    return results
