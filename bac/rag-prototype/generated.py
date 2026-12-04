# -*- coding: utf-8 -*-
"""
Pedagogical Arabic LLM Reasoning and Generation Engine for Sadid Assistant.
Powered by local Qwen2.5-Instruct (offline cached) with:
- Multi-turn chat template formatting
- Fact-anchored Arabic pedagogical prompting (reduces hallucination in compact models)
- Pedagogical style instructions (simple, beginner, realLifeExample, stepByStep, summarize, compare)
- Source citation with page numbers
"""

import os
import torch
from transformers import AutoTokenizer, AutoModelForCausalLM
from typing import List, Dict, Optional

MODEL_NAME = os.environ.get("SADID_LLM_MODEL", "Qwen/Qwen2.5-0.5B-Instruct")

print(f"\n[Sadid LLM] Loading local model: {MODEL_NAME} ...")
try:
    tokenizer = AutoTokenizer.from_pretrained(MODEL_NAME, local_files_only=True)
    model = AutoModelForCausalLM.from_pretrained(
        MODEL_NAME,
        dtype=torch.float32,
        local_files_only=True,
    )
except Exception:
    tokenizer = AutoTokenizer.from_pretrained(MODEL_NAME)
    model = AutoModelForCausalLM.from_pretrained(MODEL_NAME, dtype=torch.float32)

print("[Sadid LLM] Model loaded successfully into memory!")

SADID_SYSTEM_PROMPT = """أنت «سديد» (Sadid)، المساعد التعليمي الذكي والمرشد الدراسي المحلي.
قواعدك الأساسية:
1. أجب بلغة عربية سليمة وواضحة ومباشرة (أو بالإنجليزية إذا سألك الطالب بالإنجليزية)، وافهم اللهجات العربية الشائعة.
2. لا تكرر الترحيب أو التعريف بنفسك في كل رسالة، وأجب مباشرة على طلب المستخدم.
3. التزم بنوع الاستجابة المطلوب:
   - في الإجابة المستندية (documentGrounded): اعتمد على الحقائق الواردة في السياق المرفق واستشهد برقم الصفحة [صفحة X]، ولا تنسب أي معلومة خارجية إلى الملف.
   - في الإجابة الهجينة (hybrid): افصل بوضوح بين ما ورد في المستند [صفحة X] وبين الشرح أو المثال الإضافي من معرفتك العامة.
   - عند عدم العثور في المستند (notFoundInDocument): اذكر بوضوح أن المعلومة غير موجودة في المستند المرفق، ويمكنك بعدها تقديم شرح عام منفصل مع توضيح أنه معرفة عامة.
   - في المحادثة العامة (general): تحاور بشكل طبيعي وودود ومختصر وأجب من معرفتك العامة حتى لو سبق رفع ملف في نفس المحادثة."""

STYLE_INSTRUCTIONS = {
    "simple": "قدم إجابة واضحة ومباشرة ومرتبطة بالسياق.",
    "beginner": "اشرح بأسلوب مبسط جداً مناسب للمبتدئين مع توضيح الفكرة الأساسية خطوة بخطوة.",
    "realLifeExample": "اشرح المفهوم ثم اربطه بمثال توضيحي قريب مما ورد في السياق.",
    "stepByStep": "رتب الإجابة في خطوات مرقمة واضحة (1، 2، 3...).",
    "summarize": "لخص أهم الأفكار في نقاط مركزة وموجزة.",
    "compare": "اعرض مقارنة منظمة تبرز أوجه الاختلاف والتشابه بناءً على السياق.",
}


def generate_answer(
    question: str,
    context: Optional[str] = None,
    chat_history: Optional[List[Dict[str, str]]] = None,
    style: str = "simple",
    page_number: Optional[int] = None,
    max_new_tokens: Optional[int] = None,
    response_mode: str = "general",
    conversation_summary: Optional[str] = None,
    active_topic: Optional[str] = None,
    follow_up_hint: Optional[str] = None,
    document_digest: Optional[str] = None,
) -> str:
    """
    Generates a pedagogically grounded or natural conversational answer using Qwen2.5-Instruct.
    Supports response modes: general, documentGrounded, hybrid, notFoundInDocument.
    """
    system_content = SADID_SYSTEM_PROMPT
    context_meta = []
    if document_digest and document_digest.strip():
        context_meta.append(f"الملفات الدراسية المتاحة:\n{document_digest.strip()}")
    if active_topic and active_topic.strip():
        context_meta.append(f"الموضوع الجاري: {active_topic.strip()}")
    if conversation_summary and conversation_summary.strip():
        context_meta.append(f"ملخص ما سبق في المحادثة: {conversation_summary.strip()}")
    if context_meta:
        system_content = f"{system_content}\n\n" + "\n".join(context_meta)

    messages: List[Dict[str, str]] = [
        {"role": "system", "content": system_content}
    ]

    if chat_history:
        for turn in chat_history[-6:]:
            role = turn.get("role", "user")
            content = turn.get("content", "").strip()
            if role in ("user", "assistant") and content:
                messages.append({"role": role, "content": content})

    style_hint = STYLE_INSTRUCTIONS.get(style, STYLE_INSTRUCTIONS["simple"])
    hint_line = f"\nتوضيح المرجع: {follow_up_hint.strip()}" if follow_up_hint and follow_up_hint.strip() else ""

    if context and context.strip():
        page_tag = f" [صفحة: {page_number}]" if page_number else ""
        if response_mode == "hybrid":
            mode_instruction = (
                "أجب بوضوح مع الفصل التام بين المصادر:\n"
                "1. ما ورد في المستند (مع رقم الصفحة).\n"
                "2. الاستنتاج أو التوضيح الإضافي (معرفة عامة) في فقرة منفصلة."
            )
        else:
            mode_instruction = (
                "التزم بالحقائق الواردة في السياق أعلاه واذكر رقم الصفحة، "
                "وإذا تضمن السؤال استنتاجاً أو مقارنة فميّز بين النص الصريح والاستنتاج المنطقي."
            )

        user_content = (
            f"السياق المرجعي{page_tag}:\n"
            f"\"\"\"\n{context.strip()}\n\"\"\"\n\n"
            f"سؤال الطالب: {question.strip()}{hint_line}\n"
            f"توجيه الأسلوب: {style_hint}\n"
            f"{mode_instruction}"
        )
        grounded = response_mode != "hybrid"
    elif response_mode == "notFoundInDocument":
        user_content = (
            f"سؤال الطالب عن المستند: {question.strip()}{hint_line}\n"
            f"تنبيه مهم: لم يُعثر على معلومة مطابقة في المستند المرفق. "
            f"أخبر الطالب بوضوح أن هذه المعلومة غير موجودة في المستند، "
            f"وإذا أمكن قدّم شرحاً موجزاً من معرفتك العامة مع التصريح بأنه ليس من الملف."
        )
        grounded = False
    else:
        user_content = f"{question.strip()}{hint_line}"
        grounded = False

    messages.append({"role": "user", "content": user_content})

    prompt_text = tokenizer.apply_chat_template(
        messages,
        tokenize=False,
        add_generation_prompt=True,
    )
    inputs = tokenizer(prompt_text, return_tensors="pt")

    effective_max_tokens = max_new_tokens or (200 if context and context.strip() else 140)

    # Use greedy decoding for grounded queries so compact models stay faithful to facts
    gen_kwargs = {
        "max_new_tokens": effective_max_tokens,
        "repetition_penalty": 1.2,
        "no_repeat_ngram_size": 3,
        "pad_token_id": tokenizer.eos_token_id,
    }
    if grounded:
        gen_kwargs["do_sample"] = False
    else:
        gen_kwargs["do_sample"] = True
        gen_kwargs["temperature"] = 0.4
        gen_kwargs["top_p"] = 0.9

    with torch.no_grad():
        outputs = model.generate(**inputs, **gen_kwargs)

    generated_tokens = outputs[0][inputs["input_ids"].shape[1]:]
    raw_answer = tokenizer.decode(generated_tokens, skip_special_tokens=True).strip()

    for prefix in ("الجواب:", "الإجابة:", "Answer:", "المساعد:", "سديد:"):
        if raw_answer.startswith(prefix):
            raw_answer = raw_answer[len(prefix):].strip()

    if not raw_answer:
        return "لم أتمكن من استخلاص إجابة واضحة من السياق. هل يمكنك إعادة صياغة السؤال بشكل محدد؟"

    return raw_answer
