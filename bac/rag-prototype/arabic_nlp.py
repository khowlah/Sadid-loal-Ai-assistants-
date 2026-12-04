# -*- coding: utf-8 -*-
"""
Arabic Natural Language Processing and Hybrid BM25 Engine for Sadid Assistant.
Handles:
- Normalization (Alef, Yaa, Taa Marbuta, Harakat, Tatweel)
- Unicode Presentation Forms restoration
- Bi-directional text (RTL) inversion detection & restoration
- Light stemming and query expansion with dialectal & English cross-lingual synonyms
- Pure Python BM25Okapi ranking for zero-dependency local lexical retrieval
"""

import math
import re
import unicodedata
from typing import List, Dict, Set, Tuple

# Regex patterns
HARAKAT_REGEX = re.compile(r'[\u064B-\u065F\u0670]')
TATWEEL_REGEX = re.compile(r'\u0640+')
BIDI_CONTROL_REGEX = re.compile(r'[\u200B-\u200F\u202A-\u202E\u2066-\u2069\uFEFF]')
PUNCTUATION_REGEX = re.compile(r'[،.؛:!؟?()\[\]{}\-_\/\\"\',]')
ARABIC_INDIC_DIGITS = str.maketrans('٠١٢٣٤٥٦٧٨٩', '0123456789')

# Common Arabic Presentation Forms mapped to standard Arabic Unicode
PRESENTATION_FORMS = {
    0xFE80: '\u0621', 0xFE81: '\u0622', 0xFE82: '\u0622', 0xFE83: '\u0623',
    0xFE84: '\u0623', 0xFE85: '\u0624', 0xFE86: '\u0624', 0xFE87: '\u0625',
    0xFE88: '\u0625', 0xFE89: '\u0626', 0xFE8A: '\u0626', 0xFE8B: '\u0626',
    0xFE8C: '\u0626', 0xFE8D: '\u0627', 0xFE8E: '\u0627', 0xFE8F: '\u0628',
    0xFE90: '\u0628', 0xFE91: '\u0628', 0xFE92: '\u0628', 0xFE93: '\u0629',
    0xFE94: '\u0629', 0xFE95: '\u062A', 0xFE96: '\u062A', 0xFE97: '\u062A',
    0xFE98: '\u062A', 0xFE99: '\u062B', 0xFE9A: '\u062B', 0xFE9B: '\u062B',
    0xFE9C: '\u062B', 0xFE9D: '\u062C', 0xFE9E: '\u062C', 0xFE9F: '\u062C',
    0xFEA0: '\u062C', 0xFEA1: '\u062D', 0xFEA2: '\u062D', 0xFEA3: '\u062D',
    0xFEA4: '\u062D', 0xFEA5: '\u062E', 0xFEA6: '\u062E', 0xFEA7: '\u062E',
    0xFEA8: '\u062E', 0xFEA9: '\u062F', 0xFEAA: '\u062F', 0xFEAB: '\u0630',
    0xFEAC: '\u0630', 0xFEAD: '\u0631', 0xFEAE: '\u0631', 0xFEAF: '\u0632',
    0xFEB0: '\u0632', 0xFEB1: '\u0633', 0xFEB2: '\u0633', 0xFEB3: '\u0633',
    0xFEB4: '\u0633', 0xFEB5: '\u0634', 0xFEB6: '\u0634', 0xFEB7: '\u0634',
    0xFEB8: '\u0634', 0xFEB9: '\u0635', 0xFEBA: '\u0635', 0xFEBB: '\u0635',
    0xFEBC: '\u0635', 0xFEBD: '\u0636', 0xFEBE: '\u0636', 0xFEBF: '\u0636',
    0xFEC0: '\u0636', 0xFEC1: '\u0637', 0xFEC2: '\u0637', 0xFEC3: '\u0637',
    0xFEC4: '\u0637', 0xFEC5: '\u0638', 0xFEC6: '\u0638', 0xFEC7: '\u0638',
    0xFEC8: '\u0638', 0xFEC9: '\u0639', 0xFECA: '\u0639', 0xFECB: '\u0639',
    0xFECC: '\u0639', 0xFECD: '\u063A', 0xFECE: '\u063A', 0xFECF: '\u063A',
    0xFED0: '\u063A', 0xFED1: '\u0641', 0xFED2: '\u0641', 0xFED3: '\u0641',
    0xFED4: '\u0641', 0xFED5: '\u0642', 0xFED6: '\u0642', 0xFED7: '\u0642',
    0xFED8: '\u0642', 0xFED9: '\u0643', 0xFEDA: '\u0643', 0xFEDB: '\u0643',
    0xFEDC: '\u0643', 0xFEDD: '\u0644', 0xFEDE: '\u0644', 0xFEDF: '\u0644',
    0xFEE0: '\u0644', 0xFEE1: '\u0645', 0xFEE2: '\u0645', 0xFEE3: '\u0645',
    0xFEE4: '\u0645', 0xFEE5: '\u0646', 0xFEE6: '\u0646', 0xFEE7: '\u0646',
    0xFEE8: '\u0646', 0xFEE9: '\u0647', 0xFEEA: '\u0647', 0xFEEB: '\u0647',
    0xFEEC: '\u0647', 0xFEED: '\u0648', 0xFEEE: '\u0648', 0xFEEF: '\u0649',
    0xFEF0: '\u0649', 0xFEF1: '\u064A', 0xFEF2: '\u064A', 0xFEF3: '\u064A',
    0xFEF4: '\u064A', 0xFEF5: '\u0644\u0622', 0xFEF6: '\u0644\u0622',
    0xFEF7: '\u0644\u0623', 0xFEF8: '\u0644\u0623', 0xFEF9: '\u0644\u0625',
    0xFEFA: '\u0644\u0625', 0xFEFB: '\u0644\u0627', 0xFEFC: '\u0644\u0627',
}

# Cross-lingual and dialectal synonym map
SYNONYM_CLUSTERS: Dict[str, List[str]] = {
    # Dialectal fruits & everyday items
    'بطيخ': ['حبحب', 'جح', 'رقي', 'دلاع', 'watermelon'],
    'حبحب': ['بطيخ', 'جح', 'رقي', 'دلاع', 'watermelon'],
    'جح': ['بطيخ', 'حبحب', 'رقي', 'دلاع', 'watermelon'],
    'رقي': ['بطيخ', 'حبحب', 'جح', 'دلاع', 'watermelon'],
    'دلاع': ['بطيخ', 'حبحب', 'جح', 'رقي', 'watermelon'],
    'طماطم': ['بندورة', 'قوطة', 'tomato', 'tomatoes'],
    'بندورة': ['طماطم', 'قوطة', 'tomato'],

    # AI, Computing, & Technical Terms
    'التعلم الالي': ['تعلم الالة', 'تعلم الالي', 'machine learning', 'ml', 'خوارزميات التعلم'],
    'تعلم الالة': ['التعلم الالي', 'تعلم الالي', 'machine learning', 'ml'],
    'machine learning': ['التعلم الالي', 'تعلم الالة', 'تعلم الة', 'ml'],
    'ml': ['machine learning', 'التعلم الالي', 'تعلم الالة'],
    'الذكاء الاصطناعي': ['ذكاء صناعي', 'ذكاء الي', 'artificial intelligence', 'ai'],
    'ذكاء اصطناعي': ['الذكاء الاصطناعي', 'artificial intelligence', 'ai'],
    'artificial intelligence': ['الذكاء الاصطناعي', 'ذكاء صناعي', 'ai'],
    'ai': ['artificial intelligence', 'الذكاء الاصطناعي', 'ذكاء اصطناعي'],
    'قواعد البيانات': ['قاعدة بيانات', 'بيانات', 'database', 'dbms', 'sql'],
    'قاعدة بيانات': ['قواعد البيانات', 'database', 'dbms'],
    'database': ['قواعد البيانات', 'قاعدة بيانات', 'dbms', 'sql'],
    'شبكات': ['شبكة', 'network', 'networks', 'networking'],
    'شبكة': ['شبكات', 'network', 'networking'],
    'خوارزمية': ['خوارزميات', 'طريقة حل', 'algorithm', 'algorithms'],
    'algorithm': ['خوارزمية', 'خوارزميات'],
    'برمجة': ['تطوير', 'اكواد', 'كود', 'programming', 'code', 'coding'],
    'حاسوب': ['كمبيوتر', 'حاسب', 'جهاز', 'لابتوب', 'computer'],
    'كمبيوتر': ['حاسوب', 'حاسب', 'computer'],
    'نظام التشغيل': ['انظمة تشغيل', 'operating system', 'os', 'ويندوز', 'لينكس'],
    'operating system': ['نظام التشغيل', 'انظمة تشغيل', 'os'],

    # Education, Study, & Academic
    'طالب': ['تلميذ', 'دارس', 'متعلم', 'باحث', 'student'],
    'تلميذ': ['طالب', 'متعلم', 'دارس'],
    'معلم': ['استاذ', 'مدرس', 'مدرب', 'دكتور', 'محاضر', 'teacher', 'instructor'],
    'استاذ': ['معلم', 'مدرس', 'دكتور', 'محاضر'],
    'امتحان': ['اختبار', 'تقييم', 'فحص', 'سبر', 'كويز', 'exam', 'test', 'quiz'],
    'اختبار': ['امتحان', 'تقييم', 'فحص', 'كويز', 'exam', 'test'],
    'درس': ['محاضرة', 'فصل', 'وحدة', 'مبحث', 'جلسة', 'lesson', 'lecture'],
    'محاضرة': ['درس', 'فصل', 'lecture'],
    'كتاب': ['ملف', 'مستند', 'مذكرة', 'مرجع', 'مقرر', 'ملزمة', 'book', 'pdf'],
    'مستند': ['ملف', 'كتاب', 'وثيقة', 'document'],
    'شرح': ['توضيح', 'تفسير', 'بيان', 'تبسيط', 'تفصيل', 'explanation'],
    'توضيح': ['شرح', 'تفسير', 'بيان', 'تبسيط'],
    'تلخيص': ['موجز', 'ملخص', 'خلاصة', 'ايجاز', 'مختصر', 'summary'],
    'ملخص': ['موجز', 'تلخيص', 'خلاصة', 'مختصر', 'summary'],
    'مقارنة': ['مفاضلة', 'فرق', 'فروقات', 'اوجه الشبه', 'اختلاف', 'comparison'],
    'سؤال': ['استفسار', 'طلب', 'مسالة', 'استيضاح', 'question'],
    'اجابة': ['جواب', 'حل', 'رد', 'answer', 'solution'],
    'مفهوم': ['فكرة', 'معنى', 'مدلول', 'تعريف', 'concept'],
    'تعريف': ['مفهوم', 'معنى', 'ايضاح', 'definition'],
    'سبب': ['علة', 'داعي', 'مبرر', 'باعث', 'cause', 'reason'],
    'نتيجة': ['محصلة', 'اثر', 'عاقبة', 'مآل', 'result', 'outcome'],
    'هدف': ['غاية', 'مقصد', 'مراد', 'طموح', 'goal', 'objective'],
}

STOP_WORDS = {
    'في', 'من', 'على', 'إلى', 'الي', 'عن', 'مع', 'هذا', 'هذه', 'ذلك', 'تلك',
    'الذي', 'التي', 'الذين', 'اللاتي', 'هو', 'هي', 'هم', 'هن', 'انت', 'أنت',
    'انا', 'أنا', 'نحن', 'كان', 'كانت', 'يكون', 'تكون', 'ما', 'ماذا', 'كيف',
    'متى', 'أين', 'اين', 'لماذا', 'كم', 'هل', 'لا', 'لم', 'لن', 'ان', 'أن',
    'إن', 'قد', 'ثم', 'أو', 'او', 'بل', 'لكن', 'غير', 'كل', 'بعض', 'بين',
    'قبل', 'بعد', 'عند', 'حيث', 'لو', 'إذا', 'اذا', 'إنما', 'انما', 'يا',
    'لي', 'لك', 'له', 'لها', 'لنا', 'لهم', 'بها', 'به', 'بهم', 'بنا'
}

def clean_presentation_forms(text: str) -> str:
    """Restores Unicode Arabic Presentation Forms (A & B) and fixes PDF ligature artifacts."""
    if not text:
        return text
    # Strip invisible BiDi control markers & kashida
    res = BIDI_CONTROL_REGEX.sub('', text)
    res = TATWEEL_REGEX.sub('', res)
    # Apply explicit presentation form table first, then NFKC for Presentation Forms-A/ligatures
    chars = [PRESENTATION_FORMS.get(ord(ch), ch) for ch in res]
    res = unicodedata.normalize('NFKC', ''.join(chars))
    # Fix swapped Lam-Alef artifacts emitted by PDF encoders
    res = res.replace('األ', 'الأ').replace('اإل', 'الإ').replace('اآل', 'الآ')
    # Remove floating harakat at word start or before punctuation
    res = re.sub(r'(?:(?<=^)|(?<=[\s،.؛:!؟()\[\]"\-]))[\u064B-\u065F\u0670]+', '', res)
    res = re.sub(r'[\u064B-\u065F\u0670]+(?=[،.؛:!؟)\]])', '', res)
    return res

def is_visually_reversed(text: str) -> bool:
    """Heuristic check if an Arabic string was extracted in reversed visual order."""
    if not text or len(text.strip()) < 3:
        return False
    
    # Common reversed Arabic markers
    reversed_tokens = {'نم', 'يف', 'ىلع', 'ىلإ', 'يلا', 'عاونأ', 'عاونا', 'بتك', 'ةزهجا', 'ةسارد', 'يتلا', 'يذلا', 'نإ', 'دق', 'اذه', 'نكل'}
    normal_tokens = {'من', 'في', 'على', 'إلى', 'الى', 'أنواع', 'انواع', 'كتب', 'أجهزة', 'دراسة', 'التي', 'الذي', 'إن', 'قد', 'هذا', 'لكن'}
    
    clean = HARAKAT_REGEX.sub('', text)
    tokens = set(clean.split())
    rev_hits = len(tokens.intersection(reversed_tokens))
    norm_hits = len(tokens.intersection(normal_tokens))
    
    # Check for Taa Marbuta at the beginning of words followed by Arabic letters
    taa_starts = sum(1 for w in tokens if len(w) > 1 and w.startswith('ة') and re.match(r'^ة[\u0621-\u064A]', w))
    
    if (rev_hits > norm_hits) or (taa_starts >= 1 and norm_hits == 0):
        return True
    return False

def _collapse_vertical_pdf_breaks(text: str) -> str:
    """Joins single-word vertical line breaks produced by some RTL PDF generators while keeping headings/paragraphs."""
    lines = [ln.strip() for ln in text.split('\n')]
    merged: List[str] = []
    short_run: List[str] = []

    def flush_run():
        if short_run:
            merged.append(' '.join(short_run))
            short_run.clear()

    for ln in lines:
        if not ln:
            flush_run()
            continue
        is_bullet_or_heading = bool(re.match(r'^([0-9]+[\.\-\)]|[•\-*]|الفصل|الوحدة|الدرس|Chapter|Section)\b', ln))
        if len(ln.split()) <= 2 and not ln.endswith(('.', '؟', '!', ':', '：')) and not is_bullet_or_heading:
            short_run.append(ln)
        else:
            flush_run()
            merged.append(ln)
    flush_run()
    return '\n'.join(merged)

def fix_arabic_text(text: str) -> str:
    """Cleans presentation forms, fixes reversed text, collapses broken vertical lines, and normalizes spacing."""
    if not text:
        return text
    
    lines = text.split('\n')
    fixed_lines = []
    for line in lines:
        cleaned = clean_presentation_forms(line)
        if is_visually_reversed(cleaned):
            # Strip misplaced harakat before reversing so diacritics don't shift letters
            stripped = HARAKAT_REGEX.sub('', cleaned)
            words = stripped.split()
            fixed_words = []
            for w in reversed(words):
                if re.search(r'[\u0600-\u06FF]', w):
                    fixed_words.append(w[::-1])
                else:
                    fixed_words.append(w)
            fixed_lines.append(' '.join(fixed_words))
        else:
            fixed_lines.append(cleaned)
    joined = '\n'.join(fixed_lines).strip()
    return _collapse_vertical_pdf_breaks(joined)

def normalize_arabic(text: str) -> str:
    """Normalizes Arabic text for index matching and lexical searching (does NOT overwrite source text)."""
    if not text:
        return ""
    res = clean_presentation_forms(text)
    res = HARAKAT_REGEX.sub('', res)
    res = TATWEEL_REGEX.sub('', res)
    res = re.sub(r'[أإآٱ]', 'ا', res)
    res = res.replace('ى', 'ي').replace('ة', 'ه').replace('ؤ', 'و').replace('ئ', 'ي')
    res = res.translate(ARABIC_INDIC_DIGITS)
    return res.strip().lower()

def light_stem(word: str) -> str:
    """Applies a high-precision, non-aggressive light stemmer for Arabic."""
    if len(word) <= 3:
        return word
    
    w = word
    # Strip common prefixes
    for pref in ('كال', 'فال', 'بال', 'وال', 'لل', 'ال'):
        if w.startswith(pref) and len(w) - len(pref) >= 3:
            w = w[len(pref):]
            break
            
    # Strip leading single-letter conjunctions if word remains long enough
    if len(w) >= 4 and w[0] in ('و', 'ف', 'ب', 'ك', 'ل'):
        w = w[1:]

    # Strip common suffixes
    for suff in ('كما', 'هما', 'تان', 'تين', 'يون', 'يين', 'يات', 'وات', 'ها', 'ان', 'ات', 'ون', 'ين', 'هم', 'كم', 'نا', 'ية', 'يه'):
        if w.endswith(suff) and len(w) - len(suff) >= 3:
            w = w[:-len(suff)]
            break

    return w

def tokenize_arabic(text: str, stem: bool = True) -> List[str]:
    """Tokenizes, normalizes, removes stop words, and optionally stems Arabic text."""
    norm = normalize_arabic(text)
    # Replace punctuation with whitespace
    clean = PUNCTUATION_REGEX.sub(' ', norm)
    tokens = [t.strip() for t in clean.split() if len(t.strip()) > 1]
    
    result = []
    for t in tokens:
        if t not in STOP_WORDS:
            if stem:
                result.append(light_stem(t))
            else:
                result.append(t)
    return result

def expand_query(query: str) -> Set[str]:
    """Expands query terms using dialectal, academic, and cross-lingual synonym clusters."""
    norm_q = normalize_arabic(query)
    tokens = tokenize_arabic(query, stem=False)
    expanded = set(tokens)
    
    # Direct match on tokens or subphrases
    for phrase, synonyms in SYNONYM_CLUSTERS.items():
        norm_phrase = normalize_arabic(phrase)
        if norm_phrase in norm_q or any(t == norm_phrase for t in tokens):
            for syn in synonyms:
                norm_syn = normalize_arabic(syn)
                for s_token in tokenize_arabic(norm_syn, stem=False):
                    expanded.add(s_token)
                expanded.add(norm_syn)

    # Also include stems
    stemmed_expansion = set(expanded)
    for term in expanded:
        stemmed_expansion.add(light_stem(term))
        
    return stemmed_expansion

class BM25Okapi:
    """Pure Python, high-performance BM25Okapi ranking implementation."""
    def __init__(self, corpus: List[str], k1: float = 1.5, b: float = 0.75):
        self.k1 = k1
        self.b = b
        self.corpus_size = len(corpus)
        self.doc_lengths = []
        self.doc_token_counts: List[Dict[str, int]] = []
        self.inverted_index: Dict[str, Dict[int, int]] = {}
        self.idf: Dict[str, float] = {}
        
        total_len = 0
        for doc_id, doc_text in enumerate(corpus):
            tokens = tokenize_arabic(doc_text, stem=True)
            doc_len = len(tokens)
            self.doc_lengths.append(doc_len)
            total_len += doc_len
            
            counts: Dict[str, int] = {}
            for token in tokens:
                counts[token] = counts.get(token, 0) + 1
            self.doc_token_counts.append(counts)
            
            for token, freq in counts.items():
                if token not in self.inverted_index:
                    self.inverted_index[token] = {}
                self.inverted_index[token][doc_id] = freq
                
        self.avg_doc_len = (total_len / self.corpus_size) if self.corpus_size > 0 else 1.0
        
        # Calculate IDF for all unique terms
        for term, postings in self.inverted_index.items():
            n = len(postings)
            self.idf[term] = math.log(1.0 + ((self.corpus_size - n + 0.5) / (n + 0.5)))

    def get_scores(self, query: str) -> List[float]:
        """Calculates coverage-calibrated BM25 scores in [0.0, 1.0] across all corpus documents."""
        scores = [0.0] * self.corpus_size
        if self.corpus_size == 0:
            return scores

        base_tokens = tokenize_arabic(query, stem=False)
        if not base_tokens:
            return scores

        # Each original query token maps to a group of its stems & synonyms for coverage tracking
        token_groups: List[Set[str]] = []
        all_query_stems: Set[str] = set()
        for tok in base_tokens:
            grp = {light_stem(t) for t in expand_query(tok)}
            grp.add(light_stem(tok))
            token_groups.append(grp)
            all_query_stems.update(grp)

        # Also include multi-word phrase expansions (e.g. "machine learning", "التعلم الالي")
        phrase_terms = {light_stem(t) for t in expand_query(query)}
        all_query_stems.update(phrase_terms)

        for term in all_query_stems:
            if term not in self.inverted_index:
                continue
            idf_val = self.idf.get(term, 0.0)
            if idf_val <= 0:
                continue

            postings = self.inverted_index[term]
            for doc_id, freq in postings.items():
                doc_len = self.doc_lengths[doc_id]
                numerator = freq * (self.k1 + 1.0)
                denominator = freq + self.k1 * (1.0 - self.b + self.b * (doc_len / self.avg_doc_len))
                scores[doc_id] += idf_val * (numerator / denominator)

        calibrated: List[float] = []
        num_groups = len(token_groups)
        for doc_id, raw in enumerate(scores):
            if raw <= 0.0:
                calibrated.append(0.0)
                continue
            doc_terms = self.doc_token_counts[doc_id]
            matched_groups = sum(
                1 for grp in token_groups if any(t in doc_terms for t in grp)
            )
            coverage = matched_groups / num_groups if num_groups > 0 else 0.0
            # Cross-lingual phrase match fallback (e.g., "Machine Learning" -> "التعلم الالي")
            if coverage == 0.0 and any(t in doc_terms for t in phrase_terms):
                coverage = 0.5
            sat = raw / (raw + 2.2)
            calibrated.append(sat * (0.20 + 0.80 * coverage))

        return calibrated
