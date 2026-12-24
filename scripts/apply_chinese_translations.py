#!/usr/bin/env python3
"""Copy the local Chinese translations into the question-bank JSON files.

The translations live in scraped/translations_zh_full.json, which is ignored by
Git like the rest of scraped/. Run this again after re-scraping a bank.
"""

import argparse
import hashlib
import json
import os
import sys
import unicodedata
from pathlib import Path

from generate_question_bank_manifest import BANKS, ROOT


TRANSLATIONS = "scraped/translations_zh_full.json"


def canonical_id(question):
    return question.get("question_id") or question["question_key"]


def source_hash(question):
    """Identify the Japanese text that a translation was made from."""
    texts = [
        question["question"],
        *(item["text"] for item in question.get("subquestions") or []),
        question.get("explanation") or "",
    ]
    normalized = [unicodedata.normalize("NFKC", text).strip() for text in texts]
    return hashlib.sha256("\0".join(normalized).encode()).hexdigest()[:16]


def is_complete(question, translation):
    subquestions = translation.get("subquestions") or []
    texts = [translation.get("question"), *subquestions]
    if question.get("explanation"):
        texts.append(translation.get("explanation"))
    return len(subquestions) == len(question.get("subquestions") or []) and all(
        isinstance(text, str) and text.strip() for text in texts
    )


def clear_translation(question):
    question.pop("question_zh", None)
    question.pop("explanation_zh", None)
    for item in question.get("subquestions") or []:
        item.pop("text_zh", None)


def apply_to_question(question, translations):
    """Update one question and return None, or the reason it was skipped."""
    clear_translation(question)
    translation = translations.get(canonical_id(question))
    if translation is None:
        return "missing"
    if translation.get("source_hash") != source_hash(question):
        return "source changed"
    if not is_complete(question, translation):
        return "incomplete"

    question["question_zh"] = translation["question"]
    if question.get("explanation"):
        question["explanation_zh"] = translation["explanation"]
    for item, text in zip(
        question.get("subquestions") or [], translation.get("subquestions") or []
    ):
        item["text_zh"] = text
    return None


def replace_text(path, text):
    temporary = path.with_name(path.name + ".tmp")
    temporary.write_text(text, encoding="utf-8")
    os.replace(temporary, path)


def apply_translations(root, banks=BANKS, check_only=False):
    """Update every bank and return {canonical id: reason} for skipped questions."""
    root = Path(root)
    source = json.loads((root / TRANSLATIONS).read_text(encoding="utf-8"))
    translations = source["translations"]

    skipped = {}
    for bank_id, relative_path in banks:
        path = root / relative_path
        original = path.read_text(encoding="utf-8")
        bank = json.loads(original)
        questions = bank.get("questions", [])
        applied = 0
        for question in questions:
            reason = apply_to_question(question, translations)
            if reason is None:
                applied += 1
            else:
                skipped[canonical_id(question)] = reason
        updated = json.dumps(bank, ensure_ascii=False, indent=2) + "\n"
        if not check_only and updated != original:
            replace_text(path, updated)
        print(f"{bank_id}: {applied}/{len(questions)} translated")
    return skipped


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--check",
        action="store_true",
        help="report questions without a usable translation; change nothing",
    )
    arguments = parser.parse_args()

    if not (ROOT / TRANSLATIONS).is_file():
        sys.exit(f"Missing translations: {ROOT / TRANSLATIONS}")
    skipped = apply_translations(ROOT, check_only=arguments.check)
    for question_id, reason in sorted(skipped.items()):
        print(f"  {question_id}: {reason}", file=sys.stderr)
    if skipped:
        sys.exit(f"{len(skipped)} questions have no usable translation")


if __name__ == "__main__":
    main()
