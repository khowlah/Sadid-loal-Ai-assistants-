# -*- coding: utf-8 -*-
"""Test script for Sadid Hybrid RAG and Arabic NLP."""
import sys
from arabic_nlp import fix_arabic_text, normalize_arabic, expand_query, BM25Okapi
from retriever import chunk_page_text, BM25Okapi as RetBM25

def test_arabic_nlp():
    print("Testing Arabic NLP...")
    text = "ةياغلا نم ةساردلا يف بتكلا"
    # test reversal detection
    fixed = fix_arabic_text(text)
    print(f"Original: {text} -> Fixed: {fixed}")
    
    # test query expansion for synonyms
    expanded = expand_query("ما هو الحبحب؟")
    print(f"Expanded for 'الحبحب': {expanded}")
    assert any("بطيخ" in term for term in expanded), "Synonym 'بطيخ' should be in expansion of 'حبحب'!"
    
    # test cross lingual expansion
    ml_expanded = expand_query("machine learning")
    print(f"Expanded for 'machine learning': {ml_expanded}")
    assert any("تعلم" in term for term in ml_expanded), "Arabic translation should be in expansion of 'machine learning'!"

    # test BM25 Okapi
    corpus = [
        "تعتبر الفواكه الصيفية مثل البطيخ والشمام مفيدة جداً لترطيب الجسم في الطقس الحار.",
        "تعتمد خوارزميات التعلم الآلي والذكاء الاصطناعي على البيانات الضخمة لتدريب النماذج.",
        "قواعد البيانات العلائقية تستخدم لغة SQL لإدارة الجداول والاستعلامات."
    ]
    bm25 = BM25Okapi(corpus)
    
    # Search for synonym "حبحب" -> should rank doc 0 highest!
    scores = bm25.get_scores("فوائد الحبحب في الصيف")
    print(f"BM25 Scores for 'فوائد الحبحب في الصيف': {scores}")
    assert scores[0] > scores[1] and scores[0] > scores[2], "Doc 0 (watermelon) must rank 1st for 'الحبحب'!"
    
    # Search for cross-lingual "Machine Learning" -> should rank doc 1 highest!
    ml_scores = bm25.get_scores("applications of Machine Learning")
    print(f"BM25 Scores for 'applications of Machine Learning': {ml_scores}")
    assert ml_scores[1] > ml_scores[0] and ml_scores[1] > ml_scores[2], "Doc 1 (ML) must rank 1st for 'Machine Learning'!"

    print("ALL ARABIC NLP AND HYBRID BM25 TESTS PASSED SUCCESSFULLY!")

if __name__ == "__main__":
    test_arabic_nlp()
