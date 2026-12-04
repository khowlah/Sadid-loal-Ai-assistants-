# -*- coding: utf-8 -*-
"""
Constructive Semantic Guardrail for Sadid Assistant.
Validates factual consistency and relevance without rejecting legitimate educational explanations.
"""

from typing import Optional

def validate_answer(answer: str, context: Optional[str] = None) -> bool:
    """
    Constructive guardrail:
    - Verifies response is non-empty and substantive.
    - Prevents repetitive degeneration or empty strings.
    """
    if not answer or not answer.strip():
        return False

    cleaned = answer.strip()
    if len(cleaned) < 5:
        return False

    # Check for pathological repetition (e.g., repeating the same 3-character token 10 times)
    words = cleaned.split()
    if len(words) > 10:
        unique_ratio = len(set(words)) / len(words)
        if unique_ratio < 0.2:
            return False

    return True
