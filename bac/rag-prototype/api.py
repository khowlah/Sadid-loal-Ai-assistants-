# -*- coding: utf-8 -*-
"""
FastAPI Server for Sadid Educational Assistant.
Endpoints:
- GET  /         : Health & status summary
- GET  /status   : Readiness check
- POST /upload   : PDF ingestion with Arabic cleanup, scanned-PDF detection, and hybrid indexing
- POST /ask      : Conversational Intent Routing + Hybrid Retrieval + Qwen Reasoning
- POST /generate : Direct Qwen pedagogical generation from Flutter-supplied context & history
"""

import asyncio
import os
import re
import shutil
import time
import uuid
from typing import List, Optional, Dict, Any
from fastapi import FastAPI, UploadFile, File, HTTPException
from fastapi.concurrency import run_in_threadpool
from fastapi.middleware.cors import CORSMiddleware
from pydantic import BaseModel, Field

from retriever import load_pdf, retrieve, has_document
from generated import generate_answer, MODEL_NAME
from answer_validator import validate_answer
from arabic_nlp import normalize_arabic

app = FastAPI(
    title="Sadid Local Educational Assistant API",
    description="Offline-first Arabic AI Educational Assistant powered by Local Qwen & Hybrid RAG",
    version="2.1.0",
)

app.add_middleware(
    CORSMiddleware,
    allow_origins=["*"],
    allow_credentials=True,
    allow_methods=["*"],
    allow_headers=["*"],
)

UPLOAD_DIR = "uploads"
os.makedirs(UPLOAD_DIR, exist_ok=True)


class ChatMessage(BaseModel):
    role: str
    content: str


class QuestionRequest(BaseModel):
    question: str
    history: Optional[List[ChatMessage]] = Field(default_factory=list)
    style: Optional[str] = "simple"
    context: Optional[str] = None


class GenerateRequest(BaseModel):
    question: str
    context: Optional[str] = None
    history: Optional[List[ChatMessage]] = Field(default_factory=list)
    style: Optional[str] = "simple"
    page_number: Optional[int] = None
    response_mode: Optional[str] = "general"
    conversation_summary: Optional[str] = None
    active_topic: Optional[str] = None
    follow_up_hint: Optional[str] = None
    document_digest: Optional[str] = None


def classify_intent(query: str, has_context: bool = False) -> str:
    norm = normalize_arabic(query)
    clean = re.sub(r'[؟?!.,،؛:]', ' ', norm).strip()

    if not clean:
        return "smalltalk"

    greetings = {'مرحبا', 'اهلا', 'اهلين', 'السلام عليكم', 'صباح الخير', 'مساء الخير', 'هلا', 'سلام', 'هاي', 'الو'}
    for g in greetings:
        if clean == g or clean.startswith(f"{g} "):
            return "greeting"

    gratitude = {'شكرا', 'مشكور', 'يعطيك العافيه', 'تسلم', 'ما قصرت', 'ممتاز', 'احسنت', 'برافو', 'رائع', 'انت رائع', 'جميل جدا'}
    for gr in gratitude:
        if gr in clean:
            return "gratitude"

    if any(p in clean for p in ('من انت', 'وش اسمك', 'ما اسمك', 'كيف حالك', 'شخبارك', 'ازيك', 'عامل ايه', 'وظيفتك', 'وش تسوي')):
        return "smalltalk"

    if has_context:
        follow_up_cues = ('لماذا', 'ليش', 'كيف', 'وضح اكثر', 'اشرح اكثر', 'بسطها', 'المزيد', 'كمل', 'مثال', 'اعطني مثال', 'وبعدين')
        for fc in follow_up_cues:
            if clean == fc or clean.startswith(f"{fc} "):
                return "followup"

    return "document_query"


@app.get("/")
def root():
    return {
        "assistant": "Sadid (سديد)",
        "version": "2.1.0",
        "model": MODEL_NAME,
        "status": "ready",
        "has_document": has_document(),
    }


@app.get("/status")
def status():
    return {
        "ready": True,
        "model": MODEL_NAME,
        "has_document": has_document(),
        "message": "جاهز للمحادثة والإجابة عن أسئلتك الدراسية." if has_document() else "المساعد جاهز، يرجى رفع ملف دراسي لمناقشته.",
    }


MAX_UPLOAD_BYTES = 50 * 1024 * 1024  # 50 MB
UPLOAD_JOBS: Dict[str, Dict[str, Any]] = {}


async def _save_upload_stream(file: UploadFile) -> tuple[str, str]:
    if not file.filename:
        raise HTTPException(status_code=400, detail="لم يتم تحديد أي ملف.")

    if not file.filename.lower().endswith(".pdf"):
        raise HTTPException(status_code=400, detail="يُسمح فقط بملفات PDF.")

    filename = os.path.basename(file.filename)
    file_path = os.path.join(UPLOAD_DIR, filename)

    total_bytes = 0
    try:
        with open(file_path, "wb") as buffer:
            while True:
                chunk = await file.read(1024 * 1024)
                if not chunk:
                    break
                total_bytes += len(chunk)
                if total_bytes > MAX_UPLOAD_BYTES:
                    raise HTTPException(
                        status_code=413,
                        detail="حجم الملف يتجاوز الحد الأقصى المسموح به (50 ميجابايت).",
                    )
                buffer.write(chunk)
    except Exception:
        if os.path.exists(file_path):
            os.remove(file_path)
        raise

    return file_path, filename


@app.post("/upload")
async def upload_pdf(file: UploadFile = File(...)):
    file_path, filename = await _save_upload_stream(file)

    try:
        result = await run_in_threadpool(load_pdf, file_path, filename)

        return {
            "message": f"تمت معالجة وفهرسة ملف «{result['filename']}» بنجاح!",
            **result,
        }
    except HTTPException:
        if os.path.exists(file_path):
            os.remove(file_path)
        raise
    except ValueError as e:
        if os.path.exists(file_path):
            os.remove(file_path)
        raise HTTPException(status_code=400, detail=str(e))
    except Exception as e:
        if os.path.exists(file_path):
            os.remove(file_path)
        raise HTTPException(status_code=500, detail=f"فشلت معالجة المستند: {str(e)}")


async def _run_upload_job(job_id: str, file_path: str, filename: str) -> None:
    def _on_progress(progress: float, stage: str) -> None:
        job = UPLOAD_JOBS.get(job_id)
        if job is not None:
            job["progress"] = round(progress, 2)
            job["stage"] = stage

    try:
        result = await run_in_threadpool(load_pdf, file_path, filename, _on_progress)
        UPLOAD_JOBS[job_id] = {
            "job_id": job_id,
            "status": "completed",
            "progress": 1.0,
            "stage": "اكتملت المعالجة بنجاح!",
            "result": {
                "message": f"تمت معالجة وفهرسة ملف «{result['filename']}» بنجاح!",
                **result,
            },
        }
    except Exception as e:
        if os.path.exists(file_path):
            os.remove(file_path)
        UPLOAD_JOBS[job_id] = {
            "job_id": job_id,
            "status": "failed",
            "progress": 0.0,
            "stage": "فشلت المعالجة",
            "error": str(e),
        }


@app.post("/upload/async")
async def upload_pdf_async(file: UploadFile = File(...)):
    file_path, filename = await _save_upload_stream(file)
    job_id = str(uuid.uuid4())
    UPLOAD_JOBS[job_id] = {
        "job_id": job_id,
        "status": "processing",
        "filename": filename,
        "progress": 0.05,
        "stage": "تم استلام الملف، جارٍ بدء الفهرسة...",
    }
    asyncio.create_task(_run_upload_job(job_id, file_path, filename))
    return {
        "job_id": job_id,
        "status": "processing",
        "filename": filename,
    }


@app.get("/upload/status/{job_id}")
def get_upload_status(job_id: str):
    job = UPLOAD_JOBS.get(job_id)
    if job is None:
        raise HTTPException(status_code=404, detail="معرّف عملية الرفع غير موجود.")
    return job


@app.post("/generate")
def generate_from_context(request: GenerateRequest):
    """Generates a grounded or conversational pedagogical answer from Flutter-supplied context & state."""
    t0 = time.time()
    history_list = [{"role": m.role, "content": m.content} for m in request.history]
    answer = generate_answer(
        question=request.question,
        context=request.context,
        chat_history=history_list,
        style=request.style or "simple",
        page_number=request.page_number,
        response_mode=request.response_mode or "general",
        conversation_summary=request.conversation_summary,
        active_topic=request.active_topic,
        follow_up_hint=request.follow_up_hint,
        document_digest=request.document_digest,
    )
    validated = validate_answer(answer, request.context)
    return {
        "answer": answer,
        "validated": validated,
        "response_mode": request.response_mode or "general",
        "model": MODEL_NAME,
        "elapsed_ms": round((time.time() - t0) * 1000, 1),
    }


def _is_explicit_doc_request(query: str) -> bool:
    norm = normalize_arabic(query).lower()
    return bool(re.search(
        r'(?:في الملف|من الملف|في المستند|من المستند|في الكتاب|من الكتاب|حسب الملف|حسب المستند|صفحه\s*\d+|الفصل\s*\d+|in the file|in the document|according to the file)',
        norm,
    ))


@app.post("/ask")
def ask_question(request: QuestionRequest):
    t0 = time.time()
    question = request.question.strip()
    if not question:
        return {
            "answer": "مرحباً بك! تفضل بطرح سؤالك حول الملف الدراسي وسأشرحه لك بكل سرور.",
            "similarity": 1.0,
            "validated": True,
            "sources": [],
            "elapsed_ms": 0.0,
        }

    history_list = [{"role": m.role, "content": m.content} for m in request.history]
    has_history = len(history_list) > 0

    # If client already provided grounded context, generate directly
    if request.context and request.context.strip():
        answer = generate_answer(
            question=question,
            context=request.context,
            chat_history=history_list,
            style=request.style or "simple",
        )
        return {
            "answer": answer,
            "similarity": 1.0,
            "validated": validate_answer(answer, request.context),
            "sources": [],
            "intent": "client_grounded",
            "elapsed_ms": round((time.time() - t0) * 1000, 1),
        }

    intent = classify_intent(question, has_context=has_history)

    if intent in ("greeting", "gratitude", "smalltalk"):
        answer = generate_answer(
            question=question,
            context=None,
            chat_history=history_list,
            style=request.style or "simple",
        )
        return {
            "answer": answer,
            "similarity": 1.0,
            "validated": True,
            "sources": [],
            "intent": intent,
            "elapsed_ms": round((time.time() - t0) * 1000, 1),
        }

    retrieval_query = question
    if intent == "followup" and has_history:
        last_user_turn = next((m["content"] for m in reversed(history_list) if m["role"] == "user"), "")
        if last_user_turn:
            retrieval_query = f"{last_user_turn} {question}"

    t_ret = time.time()
    results = retrieve(retrieval_query, top_k=3) if has_document() else []
    retrieval_ms = round((time.time() - t_ret) * 1000, 1)

    if not results:
        if has_document() and _is_explicit_doc_request(question):
            answer = generate_answer(
                question=question,
                context=None,
                chat_history=history_list,
                style=request.style or "simple",
                response_mode="notFoundInDocument",
            )
            return {
                "answer": answer,
                "similarity": 0.0,
                "validated": True,
                "sources": [],
                "intent": "not_found",
                "response_mode": "notFoundInDocument",
                "retrieval_ms": retrieval_ms,
                "elapsed_ms": round((time.time() - t0) * 1000, 1),
            }
        else:
            answer = generate_answer(
                question=question,
                context=None,
                chat_history=history_list,
                style=request.style or "simple",
                response_mode="general",
            )
            return {
                "answer": answer,
                "similarity": 0.0,
                "validated": True,
                "sources": [],
                "intent": "general_knowledge",
                "response_mode": "general",
                "retrieval_ms": retrieval_ms,
                "elapsed_ms": round((time.time() - t0) * 1000, 1),
            }

    context_blocks = []
    sources = []
    top_similarity = results[0]["similarity"]
    primary_page = results[0].get("page", 1)

    for r in results:
        p_num = r.get("page", 1)
        c_text = r["text"]
        context_blocks.append(f"[المستند: {r.get('filename', '')} - صفحة: {p_num}]\n{c_text}")
        sources.append({
            "rank": r["rank"],
            "page": p_num,
            "filename": r.get("filename", ""),
            "score": round(r["similarity"], 3),
            "snippet": c_text[:160] + "..." if len(c_text) > 160 else c_text,
        })

    combined_context = "\n\n".join(context_blocks)

    answer = generate_answer(
        question=question,
        context=combined_context,
        chat_history=history_list,
        style=request.style or "simple",
        page_number=primary_page,
    )

    validated = validate_answer(answer, combined_context)

    return {
        "answer": answer,
        "similarity": round(top_similarity, 4),
        "validated": validated,
        "source": primary_page,
        "sources": sources,
        "intent": intent,
        "retrieval_ms": retrieval_ms,
        "elapsed_ms": round((time.time() - t0) * 1000, 1),
    }
