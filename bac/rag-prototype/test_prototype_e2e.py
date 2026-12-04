# -*- coding: utf-8 -*-
import os
from retriever import load_pdf, retrieve
from generated import generate_answer
from api import classify_intent

def test_e2e_arabic_rag():
    arabic_pdf = os.path.join("rag_pdf_app", "bac", "rag-prototype", "uploads", "كيف استخدم كلاود ؟_260804_194128.pdf")
    if not os.path.exists(arabic_pdf):
        print(f"File not found: {arabic_pdf}")
        return

    print(f"Loading Arabic PDF: {arabic_pdf}")
    res = load_pdf(arabic_pdf)
    print(f"Loaded: chunks={res['chunks']}, pages={res['pages']}")

    # Test 1: Social intent
    intent = classify_intent("السلام عليكم، كيف حالك اليوم؟")
    print(f"Intent for greeting: {intent}")
    assert intent == "greeting", "Should be greeting!"

    # Test 2: RAG query
    query = "ما هي استخدامات كلاود؟"
    results = retrieve(query, top_k=2)
    print(f"Retrieved {len(results)} chunks for '{query}':")
    for r in results:
        print(f"  - Page {r['page']}, score={r['similarity']:.3f}: {r['text'][:80]}...")

    assert len(results) > 0, "Should retrieve at least 1 relevant chunk!"

    # Test 3: LLM generation
    context = "\n\n".join([f"[صفحة {r['page']}]: {r['text']}" for r in results])
    answer = generate_answer(query, context=context)
    print("\n--- GENERATED ANSWER ---")
    print(answer)
    print("------------------------\n")
    assert len(answer) > 20, "Answer should be substantive!"

    print("END-TO-END ARABIC RAG AND GENERATION TEST PASSED!")

if __name__ == "__main__":
    test_e2e_arabic_rag()
