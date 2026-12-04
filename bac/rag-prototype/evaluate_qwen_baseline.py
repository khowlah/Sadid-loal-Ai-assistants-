# -*- coding: utf-8 -*-
"""
Baseline Evaluation & CPU Latency Profiler for Qwen2.5-0.5B-Instruct in Sadid.
Measures:
1. Natural Arabic conversation & common dialects
2. Contextual follow-up resolution
3. Explanation & reasoning
4. Topic shift outside document context
5. Actual CPU latency breakdown (prompt tokens, generated tokens, tokens/sec, RAM)
"""

import os
import sys
import time
import torch

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import generated  # noqa: E402


def get_rss_mb() -> float:
    try:
        import psutil
        return psutil.Process(os.getpid()).memory_info().rss / (1024 * 1024)
    except Exception:
        return -1.0


def profile_case(name: str, question: str, context: str | None = None, history: list | None = None, max_new_tokens: int = 240):
    messages = [{"role": "system", "content": generated.SADID_SYSTEM_PROMPT}]
    if history:
        messages.extend(history[-6:])

    if context and context.strip():
        user_content = (
            f"السياق المرجعي:\n\"\"\"\n{context.strip()}\n\"\"\"\n\n"
            f"سؤال الطالب: {question.strip()}\n"
            f"التزم بالحقائق الواردة في السياق أعلاه."
        )
        grounded = True
    else:
        user_content = question.strip()
        grounded = False

    messages.append({"role": "user", "content": user_content})
    prompt_text = generated.tokenizer.apply_chat_template(
        messages, tokenize=False, add_generation_prompt=True
    )
    inputs = generated.tokenizer(prompt_text, return_tensors="pt")
    prompt_tokens = int(inputs["input_ids"].shape[1])

    gen_kwargs = {
        "max_new_tokens": max_new_tokens,
        "repetition_penalty": 1.2,
        "no_repeat_ngram_size": 3,
        "pad_token_id": generated.tokenizer.eos_token_id,
    }
    if grounded:
        gen_kwargs["do_sample"] = False
    else:
        gen_kwargs["do_sample"] = True
        gen_kwargs["temperature"] = 0.4
        gen_kwargs["top_p"] = 0.9

    t0 = time.perf_counter()
    with torch.no_grad():
        outputs = generated.model.generate(**inputs, **gen_kwargs)
    elapsed = time.perf_counter() - t0

    gen_ids = outputs[0][prompt_tokens:]
    gen_tokens = int(gen_ids.shape[0])
    answer = generated.tokenizer.decode(gen_ids, skip_special_tokens=True).strip()
    tps = gen_tokens / elapsed if elapsed > 0 else 0.0

    print(f"\n=== [{name}] ===")
    print(f"Prompt tokens: {prompt_tokens} | Generated tokens: {gen_tokens} | Time: {elapsed:.2f}s | Speed: {tps:.2f} tok/s")
    print(f"Answer: {answer}")
    return {
        "name": name,
        "prompt_tokens": prompt_tokens,
        "gen_tokens": gen_tokens,
        "elapsed": elapsed,
        "tps": tps,
    }


def main():
    print(f"Model: {generated.MODEL_NAME}")
    print(f"torch.get_num_threads(): {torch.get_num_threads()} | CPU count: {os.cpu_count()}")
    print(f"Initial RSS (MB): {get_rss_mb():.1f}")

    cases = [
        ("1_MSA_Greeting_Study", "مرحباً سديد، ما رأيك أن نضع خطة خفيفة للمذاكرة اليوم؟", None, None, 160),
        ("2_Gulf_Dialect", "كيفك؟ والله طفشان ومو عارف كيف أبدأ أذاكر", None, None, 160),
        ("3_Egyptian_Dialect", "ازيك، ممكن تشرحلي يعني ايه تطبيع قواعد البيانات ببساطة؟", None, None, 200),
        (
            "4_Contextual_Followup",
            "اشرح النوع الثاني بمثال بسيط",
            None,
            [
                {"role": "user", "content": "ما هي أنواع تسوية قواعد البيانات؟"},
                {"role": "assistant", "content": "أهم الأنواع هي: 1. النموذج الطبيعي الأول (1NF) لمنع التكرار في الخانات. 2. النموذج الطبيعي الثاني (2NF) لإزالة الاعتماد الجزئي على المفتاح. 3. النموذج الطبيعي الثالث (3NF)."},
            ],
            200,
        ),
        (
            "5_Topic_Shift_After_Doc",
            "طيب بعيداً عن الملف، كيف أنظم وقت نومي قبل الاختبارات؟",
            None,
            [
                {"role": "user", "content": "ماذا يقول الملف عن الذكاء الاصطناعي؟"},
                {"role": "assistant", "content": "يذكر الملف [صفحة 2] أن الذكاء الاصطناعي هو محاكاة الذكاء البشري في الآلات."},
            ],
            160,
        ),
        (
            "6_Grounded_Doc_QA",
            "ما فائدة الفهرسة في قواعد البيانات حسب النص؟",
            "[المستند: قواعد البيانات - صفحة: 14]\nتُستخدم الفهرسة (Indexing) لتسريع عمليات البحث والاستعلام عن الصفوف داخل الجداول الكبيرة دون الحاجة لقراءة الجدول بالكامل، لكنها تزيد قليلاً من زمن الإدخال والتعديل.",
            None,
            180,
        ),
    ]

    results = []
    for c in cases:
        results.append(profile_case(*c))

    print("\n=== SUMMARY ===")
    avg_tps = sum(r["tps"] for r in results) / len(results)
    avg_time = sum(r["elapsed"] for r in results) / len(results)
    print(f"Average latency: {avg_time:.2f}s | Average decode+prefill speed: {avg_tps:.2f} tok/s | Final RSS (MB): {get_rss_mb():.1f}")


if __name__ == "__main__":
    main()
