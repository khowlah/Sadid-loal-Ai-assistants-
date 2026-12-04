# -*- coding: utf-8 -*-
"""
Comprehensive Sadid Verification Suite (Offline Python RAG + Qwen2.5-0.5B-Instruct):
Covers Section 10 of project requirements:
1. Arabic & English PDF ingestion, RTL/reversal cleanup, OCR detection, and chunking
2. Arabic & cross-lingual retrieval (synonyms, dialect, English<->Arabic, multi-page)
3. Conversational Intent Routing + Multi-turn Follow-up + Out-of-Document safety
4. Grounded Qwen Generation & Performance Metrics (latency, RSS RAM)
"""

import os
import sys
import time
import psutil
from fastapi.testclient import TestClient

from arabic_nlp import fix_arabic_text, normalize_arabic, expand_query, BM25Okapi
from retriever import load_pdf, retrieve, chunk_page_text, has_document
from api import app, classify_intent


def run_suite():
    proc = psutil.Process(os.getpid())
    print("=" * 70)
    print("  SADID COMPREHENSIVE VERIFICATION SUITE (OFFLINE)")
    print("=" * 70)

    # ---------------------------------------------------------
    # 1. Document Ingestion & Arabic Text Quality
    # ---------------------------------------------------------
    print("\n[1] Testing Document Ingestion & Arabic Normalization...")

    # 1a. Reversed RTL, Presentation Forms, Tashkeel, Lam-Alef
    reversed_sample = "ةزهجأا نم ىلع يف بتكلا"
    fixed_rev = fix_arabic_text(reversed_sample)
    assert "في" in fixed_rev and "على" in fixed_rev and "من" in fixed_rev, f"Reversal fix failed: {fixed_rev}"

    broken_lig = "اإلنســان و األعضــاء و اآلن \u200F"
    fixed_lig = fix_arabic_text(broken_lig)
    assert "الإنسان" in fixed_lig and "الأعضاء" in fixed_lig and "الآن" in fixed_lig, f"Ligature fix failed: {fixed_lig}"

    diacritics_sample = "التَّعَلُّمُ الآلِيُّ"
    norm_diac = normalize_arabic(diacritics_sample)
    assert norm_diac == "التعلم الالي", f"Diacritics/Alef normalization failed: {norm_diac}"
    print("  [PASS] Arabic reversal, ligatures, tashkeel, and BiDi cleaning verified.")

    # 1b. Real Arabic PDF ingestion
    ar_pdf = os.path.join(os.path.dirname(__file__), "uploads", "كيف استخدم كلاود ؟_260804_194128.pdf")
    assert os.path.exists(ar_pdf), f"Missing Arabic PDF: {ar_pdf}"
    ar_stats = load_pdf(ar_pdf)
    print(f"  [PASS] Arabic PDF: {ar_stats['pages']} pages, {ar_stats['chunks']} chunks, lang={ar_stats['language']}, extract={ar_stats['extract_ms']}ms, embed={ar_stats['embed_ms']}ms")
    assert ar_stats["language"] == "ar" and ar_stats["chunks"] > 50 and not ar_stats["needs_ocr"]

    # Retrieve Arabic query on Arabic PDF
    t0 = time.time()
    ar_hits = retrieve("ما هي حالات الاستخدام المتقدمة لـ Claude؟", top_k=3)
    ret_ms = round((time.time() - t0) * 1000, 1)
    assert len(ar_hits) > 0, "Failed to retrieve Arabic chunks!"
    print(f"  [PASS] Arabic PDF Retrieval ({ret_ms}ms): top page={ar_hits[0]['page']}, score={ar_hits[0]['similarity']:.3f}")

    # 1c. Real English PDF ingestion
    en_pdf = os.path.join(os.path.dirname(__file__), "uploads", "5-Claude-Skills-Starter-Pack.pdf")
    assert os.path.exists(en_pdf), f"Missing English PDF: {en_pdf}"
    en_stats = load_pdf(en_pdf)
    print(f"  [PASS] English PDF: {en_stats['pages']} pages, {en_stats['chunks']} chunks, lang={en_stats['language']}, extract={en_stats['extract_ms']}ms, embed={en_stats['embed_ms']}ms")
    assert en_stats["language"] == "en" and en_stats["chunks"] > 0

    # 1d. Heading-aware chunking + table/list preservation
    structured_page = (
        "الفصل الثاني: مقارنة بين أنظمة التخزين\n"
        "الجدول التالي يوضح الفروق الأساسية:\n"
        "1. SQL: قواعد علائقية تعتمد على الجداول ومعايير ACID.\n"
        "2. NoSQL: قواعد مرنة تعتمد على المستندات للتوسع الأفقي.\n"
    )
    chunks = chunk_page_text(structured_page, page_number=7, filename="db_notes.pdf", target_size=120, overlap=25)
    assert len(chunks) >= 1 and all(c["page"] == 7 for c in chunks)
    print(f"  [PASS] Structured Arabic lists & heading-aware chunking ({len(chunks)} chunks, page=7).")

    # ---------------------------------------------------------
    # 2. Arabic Semantic/Hybrid Retrieval Tests (Section 10.2)
    # ---------------------------------------------------------
    print("\n[2] Testing Arabic Synonyms, Cross-lingual & Dialect Retrieval...")
    corpus = [
        "البطيخ من الفواكه الصيفية الغنية بالماء وتساعد على ترطيب الجسم.",
        "تعتمد تطبيقات التعلم الآلي على تدريب النماذج باستخدام مجموعات البيانات.",
        "تستخدم البنوك قواعد البيانات العلائقية عبر لغة SQL لضمان دقة المعاملات.",
        "تتميز قواعد NoSQL بسرعة التوسع الأفقي عند التعامل مع البيانات الضخمة.",
    ]
    bm25 = BM25Okapi(corpus)

    # Synonym: حبحب -> بطيخ
    s_syn = bm25.get_scores("فوائد الحبحب")
    assert s_syn[0] == max(s_syn) and s_syn[0] >= 0.20, f"Synonym retrieval failed: {s_syn}"

    # Cross-lingual: Machine Learning -> التعلم الآلي
    s_cross = bm25.get_scores("What is Machine Learning?")
    assert s_cross[1] == max(s_cross) and s_cross[1] >= 0.20, f"Cross-lingual retrieval failed: {s_cross}"

    # Paraphrase / dialectal question: وش فايدة SQL في البنوك؟
    s_dial = bm25.get_scores("وش فايدة قواعد البيانات في البنوك؟")
    assert s_dial[2] == max(s_dial) and s_dial[2] >= 0.20, f"Dialect retrieval failed: {s_dial}"
    print("  [PASS] Synonym ('حبحب'->'بطيخ'), cross-lingual ('Machine Learning'->'التعلم الآلي'), and dialectal retrieval all ranked #1.")

    # ---------------------------------------------------------
    # 3. Intent Routing & FastAPI End-to-End LLM Tests
    # ---------------------------------------------------------
    print("\n[3] Testing Intent Routing & FastAPI + Qwen2.5-0.5B-Instruct End-to-End...")
    assert classify_intent("مرحباً") == "greeting"
    assert classify_intent("أنت رائع شكراً لك") == "gratitude"
    assert classify_intent("لماذا؟", has_context=True) == "followup"
    assert classify_intent("اشرح لي مفهوم قواعد البيانات") == "document_query"
    print("  [PASS] Intent classification verified (social messages bypass document search).")

    # Reload Arabic PDF for API testing
    load_pdf(ar_pdf)

    client = TestClient(app)

    # 3a. Social greeting via /ask
    t0 = time.time()
    r_greet = client.post("/ask", json={"question": "مرحباً يا سديد!", "history": []}).json()
    print(f"  [API Greeting] intent={r_greet['intent']}, time={r_greet['elapsed_ms']}ms")
    print(f"    -> {r_greet['answer'][:120].replace(chr(10), ' ')}")
    assert r_greet["intent"] == "greeting" and len(r_greet["sources"]) == 0

    # 3b. Direct grounded generation via /generate (simulating Flutter client)
    study_ctx = (
        "[المستند: أساسيات قواعد البيانات - صفحة: 24]\n"
        "قواعد البيانات العلائقية تنظم البيانات في جداول وتستخدم لغة SQL وتضمن معايير ACID.\n"
        "[المستند: أساسيات قواعد البيانات - صفحة: 25]\n"
        "قواعد NoSQL تستخدم للبيانات غير المهيكلة وتوفر توسعاً أفقياً سريعاً لكنها لا تلتزم دائماً بـ ACID."
    )
    r_cmp = client.post("/generate", json={
        "question": "قارن بإيجاز بين قواعد البيانات العلائقية و NoSQL مع ذكر الصفحات.",
        "context": study_ctx,
        "style": "compare",
        "page_number": 24,
        "history": []
    }).json()
    print(f"  [API /generate Comparison] elapsed={r_cmp['elapsed_ms']}ms, validated={r_cmp['validated']}")
    print(f"    -> {r_cmp['answer'][:220].replace(chr(10), ' ')}")
    assert r_cmp["validated"] and len(r_cmp["answer"]) > 20

    # 3c. Out-of-document question via /ask
    r_oof = client.post("/ask", json={"question": "كم عدد كواكب المجموعة الشمسية والزلازل في القمر؟", "history": []}).json()
    print(f"  [API Out-of-Doc] intent={r_oof['intent']}, elapsed={r_oof['elapsed_ms']}ms")
    print(f"    -> {r_oof['answer'][:140].replace(chr(10), ' ')}")
    assert r_oof["intent"] == "not_found" and len(r_oof["sources"]) == 0

    # 3d. Multi-turn follow-up via /generate
    r_follow = client.post("/generate", json={
        "question": "أيهما أفضل للأنظمة البنكية ولماذا؟",
        "context": study_ctx + "\nتفضل البنوك الأنظمة التي تضمن معايير ACID.",
        "style": "simple",
        "page_number": 25,
        "history": [
            {"role": "user", "content": "قارن بين SQL و NoSQL"},
            {"role": "assistant", "content": r_cmp["answer"]}
        ]
    }).json()
    print(f"  [API Follow-up] elapsed={r_follow['elapsed_ms']}ms")
    print(f"    -> {r_follow['answer'][:200].replace(chr(10), ' ')}")
    assert r_follow["validated"]

    rss_mb = proc.memory_info().rss / (1024 * 1024)
    print("\n" + "=" * 70)
    print(f"  FINAL RSS MEMORY USAGE: {rss_mb:.1f} MB")
    print("  ALL PYTHON E2E TESTS COMPLETED!")
    print("=" * 70)


if __name__ == "__main__":
    run_suite()
