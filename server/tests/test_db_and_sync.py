from __future__ import annotations

import sys
import tempfile
import unittest
from pathlib import Path

WORKSPACE_ROOT = Path(__file__).resolve().parent.parent.parent
SERVER_ROOT = WORKSPACE_ROOT / "server"
if str(SERVER_ROOT) not in sys.path:
    sys.path.insert(0, str(SERVER_ROOT))
if str(WORKSPACE_ROOT / "scripts") not in sys.path:
    sys.path.insert(0, str(WORKSPACE_ROOT / "scripts"))

from app import ai_client, db  # noqa: E402
import sync_to_cloud  # noqa: E402


class BackendStorageAndSyncTests(unittest.TestCase):
    def setUp(self) -> None:
        self.tmp = tempfile.TemporaryDirectory()
        self.db_path = Path(self.tmp.name) / "test_brief.db"
        db.init_db(self.db_path)

    def tearDown(self) -> None:
        self.tmp.cleanup()

    def test_report_state_toggle(self) -> None:
        rf = "reports/2026-12-27-多Agent接管企业与信任重构.html"
        s1 = db.upsert_report_state(self.db_path, rf, is_read=True)
        self.assertTrue(s1["isRead"])
        self.assertFalse(s1["isBookmarked"])
        self.assertIsNotNone(s1["readAt"])

        s2 = db.upsert_report_state(self.db_path, rf, is_bookmarked=True)
        self.assertTrue(s2["isRead"])
        self.assertTrue(s2["isBookmarked"])

        meta = db.get_all_report_meta(self.db_path)
        self.assertTrue(meta[rf]["isRead"])
        self.assertTrue(meta[rf]["isBookmarked"])

    def test_notes_crud(self) -> None:
        rf = "reports/2026-12-27-多Agent接管企业与信任重构.html"
        created = db.create_note(
            self.db_path,
            report_file=rf,
            quote="Agent 生态的下半场，真正的稀缺资产不再是执行力，而是边界感。",
            note="我们可以把 Action Cards 审批组件做成 B 端标准化交付资产",
            section_title="01 前沿现象",
        )
        self.assertEqual(created["reportFile"], rf)

        all_notes = db.list_notes(self.db_path)
        self.assertEqual(len(all_notes), 1)
        self.assertEqual(all_notes[0]["id"], created["id"])

        meta = db.get_all_report_meta(self.db_path)
        self.assertEqual(meta[rf]["noteCount"], 1)

        self.assertTrue(db.delete_note(self.db_path, created["id"]))
        self.assertEqual(len(db.list_notes(self.db_path)), 0)

    def test_discussions_and_messages_crud(self) -> None:
        rf = "reports/2026-12-27-多Agent接管企业与信任重构.html"
        disc = db.create_discussion(
            self.db_path,
            report_file=rf,
            report_date="2026-12-27",
            report_title="多Agent接管企业与信任重构",
            section_title="控制面 UX 与可信任交付",
            section_summary="探讨如何设计人类可接管的 Action Cards",
        )
        self.assertEqual(disc["messageCount"], 0)

        db.add_message(self.db_path, disc["id"], "user", "怎么切入第一批 B 端客户？")
        db.add_message(self.db_path, disc["id"], "assistant", "可以从高风险审批流切入。")

        detail = db.get_discussion(self.db_path, disc["id"])
        self.assertIsNotNone(detail)
        self.assertEqual(len(detail["messages"]), 2)
        self.assertEqual(detail["messages"][0]["role"], "user")
        self.assertEqual(detail["messages"][1]["role"], "assistant")

        listed = db.list_discussions(self.db_path, report_file=rf)
        self.assertEqual(len(listed), 1)
        self.assertEqual(listed[0]["messageCount"], 2)

        self.assertTrue(db.delete_discussion(self.db_path, disc["id"]))
        self.assertIsNone(db.get_discussion(self.db_path, disc["id"]))

    def test_extract_report_text_on_real_report(self) -> None:
        sample = WORKSPACE_ROOT / "reports" / "2026-12-27-多Agent接管企业与信任重构.html"
        text = ai_client.extract_report_text(sample, max_chars=2000)
        self.assertIn("Agent", text)
        self.assertNotIn("<script", text.lower())
        self.assertNotIn("<svg", text.lower())
        self.assertLessEqual(len(text), 2030)

        prompt = ai_client.build_system_prompt(
            {
                "reportDate": "2026-12-27",
                "reportTitle": "多Agent接管企业与信任重构",
                "sectionTitle": "控制面 UX",
                "sectionSummary": "摘要内容",
            },
            report_excerpt=text[:300],
        )
        self.assertIn("软件开发与设计外包", prompt)
        self.assertIn("控制面 UX", prompt)

    def test_sync_payload_builder_discovers_workspace_files(self) -> None:
        payload, manifest = sync_to_cloud.build_sync_payload(WORKSPACE_ROOT)
        paths = [p for p, _ in manifest]
        self.assertIn("assets/style.css", paths)
        self.assertIn("assets/app.js", paths)
        self.assertTrue(any(p.startswith("reports/") and p.endswith(".html") for p in paths))
        self.assertGreaterEqual(len(payload["topicsJson"].get("reports", [])), 3)


if __name__ == "__main__":
    unittest.main()
