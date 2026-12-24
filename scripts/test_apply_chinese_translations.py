#!/usr/bin/env python3
import contextlib
import io
import json
import tempfile
import unittest
from pathlib import Path

from apply_chinese_translations import (
    TRANSLATIONS,
    apply_translations,
    source_hash,
)


BANKS = [("sample", "scraped/sample/sample_all.json")]


def single_question(**overrides):
    return {
        "question_id": "1",
        "question_key": "key-1",
        "question": "徐行する。",
        "explanation": "設問のとおりです。",
        "answer": "○",
        **overrides,
    }


def scenario_question():
    return {
        "question_id": None,
        "question_key": "ja-2",
        "question": "どのようなことに注意しますか？",
        "explanation": "速度を落とします。",
        "answer": "○",
        "subquestions": [
            {"text": "減速する。", "answer": "○"},
            {"text": "加速する。", "answer": "×"},
        ],
    }


def translation_for(source, **fields):
    return {"source_hash": source_hash(source), **fields}


class ApplyChineseTranslationsTest(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.root = Path(directory.name)
        self.bank_path = self.root / BANKS[0][1]
        self.bank_path.parent.mkdir(parents=True)

    def run_with(self, questions, translations, **options):
        self.bank_path.write_text(
            json.dumps({"questions": questions}, ensure_ascii=False, indent=2) + "\n",
            encoding="utf-8",
        )
        (self.root / TRANSLATIONS).write_text(
            json.dumps({"translations": translations}, ensure_ascii=False),
            encoding="utf-8",
        )
        with contextlib.redirect_stdout(io.StringIO()):
            return apply_translations(self.root, BANKS, **options)

    def saved_questions(self):
        return json.loads(self.bank_path.read_text(encoding="utf-8"))["questions"]

    def test_adds_translations_and_keeps_the_original_fields(self):
        single = single_question()
        scenario = scenario_question()
        skipped = self.run_with(
            [single, scenario],
            {
                "1": translation_for(single, question="徐行。", explanation="正确。"),
                "ja-2": translation_for(
                    scenario,
                    question="应注意什么？",
                    explanation="应减速。",
                    subquestions=["减速。", "加速。"],
                ),
            },
        )

        self.assertEqual(skipped, {})
        saved_single, saved_scenario = self.saved_questions()
        self.assertEqual(
            saved_single,
            {**single, "question_zh": "徐行。", "explanation_zh": "正确。"},
        )
        self.assertEqual(
            saved_scenario["subquestions"],
            [
                {"text": "減速する。", "answer": "○", "text_zh": "减速。"},
                {"text": "加速する。", "answer": "×", "text_zh": "加速。"},
            ],
        )

    def test_running_twice_changes_nothing(self):
        question = single_question()
        translations = {
            "1": translation_for(question, question="徐行。", explanation="正确。")
        }
        self.run_with([question], translations)
        first = self.bank_path.read_bytes()
        self.run_with(self.saved_questions(), translations)
        self.assertEqual(self.bank_path.read_bytes(), first)

    def test_drops_a_translation_whose_japanese_source_changed(self):
        old = single_question(question="一時停止する。")
        current = single_question(question_zh="暂时停止。", explanation_zh="正确。")
        skipped = self.run_with(
            [current],
            {"1": translation_for(old, question="暂时停止。", explanation="正确。")},
        )

        self.assertEqual(skipped, {"1": "source changed"})
        self.assertEqual(self.saved_questions(), [single_question()])

    def test_reports_missing_and_incomplete_translations(self):
        scenario = scenario_question()
        skipped = self.run_with(
            [single_question(), scenario],
            {
                "ja-2": translation_for(
                    scenario,
                    question="应注意什么？",
                    explanation="应减速。",
                    subquestions=["减速。"],
                ),
            },
        )

        self.assertEqual(skipped, {"1": "missing", "ja-2": "incomplete"})
        self.assertEqual(self.saved_questions(), [single_question(), scenario])

    def test_check_only_leaves_the_bank_untouched(self):
        question = single_question()
        skipped = self.run_with(
            [question],
            {"1": translation_for(question, question="徐行。", explanation="正确。")},
            check_only=True,
        )

        self.assertEqual(skipped, {})
        self.assertEqual(self.saved_questions(), [question])


if __name__ == "__main__":
    unittest.main()
