#!/usr/bin/env python3
"""
On-demand local server for the AI 深度思考 daily brief portal & Antigravity discussion bridge.

- Serves static HTML/CSS/JS/JSON from the workspace directory on http://127.0.0.1:8765
- Exposes GET /api/health
- Exposes POST /api/discuss -> calls Antigravity ConversationService/CreateConversation
- Exposes POST /api/shutdown -> cleanly stops the server immediately
- Automatically exits after IDLE_TIMEOUT_SECONDS (default 15 minutes) of inactivity
"""

import json
import os
import sys
import threading
import time
import urllib.error
import urllib.request
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

WORKSPACE_DIR = Path(__file__).resolve().parent.parent
RUNTIME_ENV_FILE = WORKSPACE_DIR / ".runtime" / "ls_env.json"
DEFAULT_PROJECT_ID = "bd0dd3f7-4f13-4596-bf56-d937b71abc59"
DEFAULT_PORT = int(os.environ.get("AI_BRIEF_PORT", "8765"))
IDLE_TIMEOUT_SECONDS = int(os.environ.get("AI_BRIEF_IDLE_SECONDS", "900"))

_last_activity = time.monotonic()
_activity_lock = threading.Lock()


def touch_activity():
    global _last_activity
    with _activity_lock:
        _last_activity = time.monotonic()


def get_idle_seconds() -> float:
    with _activity_lock:
        return time.monotonic() - _last_activity


def load_ls_config():
    """Load LS address, CSRF token, and project ID from .runtime/ls_env.json or os.environ."""
    cfg = {
        "ls_address": os.environ.get("ANTIGRAVITY_LS_ADDRESS", ""),
        "csrf_token": os.environ.get("ANTIGRAVITY_CSRF_TOKEN", ""),
        "project_id": os.environ.get("ANTIGRAVITY_PROJECT_ID", DEFAULT_PROJECT_ID),
    }
    if RUNTIME_ENV_FILE.exists():
        try:
            saved = json.loads(RUNTIME_ENV_FILE.read_text(encoding="utf-8"))
            if saved.get("ls_address"):
                cfg["ls_address"] = saved["ls_address"]
            if saved.get("csrf_token"):
                cfg["csrf_token"] = saved["csrf_token"]
            if saved.get("project_id"):
                cfg["project_id"] = saved["project_id"]
        except Exception:
            pass
    return cfg


def build_discussion_prompt(payload: dict) -> str:
    report_date = payload.get("reportDate", "").strip()
    report_title = payload.get("reportTitle", "今日 AI 深度思考").strip()
    report_file = payload.get("reportFile", "").strip()
    section_title = payload.get("sectionTitle", "全文深度讨论").strip()
    section_summary = payload.get("sectionSummary", "").strip()
    user_question = payload.get("userQuestion", "").strip()

    abs_report_path = ""
    if report_file:
        p = (WORKSPACE_DIR / report_file).resolve()
        if p.exists():
            abs_report_path = str(p)

    parts = [
        "你现在是我的专属 AI 战略顾问与前沿洞察伙伴。我是一名创业公司负责人（目前主营软件开发与设计外包），我希望能**以自身业务为观察锚点，跳出单一外包局限，放眼窥探整个 AI 界的前沿发展动向、底层规律与跨界新机会**。",
        "我刚刚在每日深度思考日报中点击了「开启深度讨论」：",
        f"- 日报日期：{report_date or '今日'}",
        f"- 日报标题：《{report_title}》",
        f"- 本次聚焦模块/观点：{section_title}",
    ]
    if abs_report_path:
        parts.append(f"- 日报完整文件路径：`{abs_report_path}`（如需完整细节请先读取该文件）")
    if section_summary:
        parts.append(f"- 该观点核心摘要：\n{section_summary}")
    if user_question:
        parts.append(f"- **我当前最想先探讨的问题/困惑**：\n{user_question}")

    parts.append(
        "请你严格围绕以下分析闭环来回复我：\n"
        "1. **全局 AI 趋势预判 + 垂类深度分析**：先跳出外包本身，讲透这个趋势在整个 AI 产业链/生态中的真实演进逻辑（未来 6–24 个月会如何分化？谁是赢家、谁在被重构？）。\n"
        "2. **从实际应用场景上升到战略分析**：把具体技术/产品现象上升到商业模式、价值链迁移、护城河与生态位层面做深度拆解。\n"
        "3. **从战略分析回到可发展、可落地的现实场景**：以我「懂技术开发 + 懂设计体验」的创业者基因为出发点，给出 2–3 个既可以赋能现有业务、也可以帮我跨界切入新蓝海的具体现实场景与探索抓手。\n"
        "4. **互动引导**：在结尾主动抛出 2 个有启发性的深水区问题，帮我拓宽视野并把讨论继续往深处推。"
    )
    return "\n\n".join(parts)


def create_antigravity_conversation(payload: dict) -> dict:
    cfg = load_ls_config()
    if not cfg["ls_address"] or not cfg["csrf_token"]:
        raise RuntimeError(
            "未检测到 Antigravity 连接配置（请先在 Antigravity 中运行一次 scripts/sync_ls_env.py）"
        )

    report_date = payload.get("reportDate", "").strip()
    section_title = payload.get("sectionTitle", "深度讨论").strip()
    report_title = payload.get("reportTitle", "").strip()
    short_section = section_title[:24] + ("…" if len(section_title) > 24 else "")
    conv_title = (
        f"讨论｜{report_date} {short_section}"
        if report_date
        else f"深度讨论｜{short_section or report_title[:24]}"
    )

    body = {
        "projectId": cfg["project_id"],
        "title": conv_title,
        "model": "pro",
        "tags": ["ai-daily-discuss"] + ([report_date] if report_date else []),
        "prompt": [{"text": build_discussion_prompt(payload)}],
    }

    url = f"http://{cfg['ls_address']}/product.v1.ConversationService/CreateConversation"
    req = urllib.request.Request(
        url,
        data=json.dumps(body, ensure_ascii=False).encode("utf-8"),
        headers={
            "Content-Type": "application/json",
            "Connect-Protocol-Version": "1",
            "x-antigravity-csrf-token": cfg["csrf_token"],
        },
        method="POST",
    )
    opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
    try:
        with opener.open(req, timeout=15) as resp:
            data = json.loads(resp.read().decode("utf-8"))
            conv = data.get("conversation", {})
            return {
                "ok": True,
                "conversationId": conv.get("id", ""),
                "title": conv_title,
            }
    except urllib.error.HTTPError as e:
        detail = e.read().decode("utf-8", "replace")
        raise RuntimeError(f"Antigravity API 返回错误 ({e.code}): {detail[:200]}")
    except urllib.error.URLError as e:
        raise RuntimeError(
            f"无法连接到 Antigravity 服务 ({cfg['ls_address']})，可能已重启，请在 Antigravity 中重新同步连接状态：{e.reason}"
        )


class BriefHandler(SimpleHTTPRequestHandler):
    def __init__(self, *args, **kwargs):
        super().__init__(*args, directory=str(WORKSPACE_DIR), **kwargs)

    def end_headers(self):
        self.send_header("Access-Control-Allow-Origin", "*")
        self.send_header("Access-Control-Allow-Methods", "GET, POST, OPTIONS")
        self.send_header("Access-Control-Allow-Headers", "Content-Type")
        self.send_header("Cache-Control", "no-store")
        super().end_headers()

    def do_OPTIONS(self):
        touch_activity()
        self.send_response(204)
        self.end_headers()

    def _send_json(self, status: int, obj: dict):
        raw = json.dumps(obj, ensure_ascii=False).encode("utf-8")
        self.send_response(status)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(raw)))
        self.end_headers()
        self.wfile.write(raw)

    def do_GET(self):
        touch_activity()
        if self.path.split("?")[0] == "/api/health":
            cfg = load_ls_config()
            self._send_json(
                200,
                {
                    "ok": True,
                    "lsConfigured": bool(cfg["ls_address"] and cfg["csrf_token"]),
                    "projectId": cfg["project_id"],
                    "idleTimeoutSeconds": IDLE_TIMEOUT_SECONDS,
                },
            )
            return
        super().do_GET()

    def do_POST(self):
        touch_activity()
        path = self.path.split("?")[0]
        if path == "/api/shutdown":
            self._send_json(200, {"ok": True, "message": "本地服务正在关闭，已释放系统资源"})
            threading.Thread(target=self.server.shutdown, daemon=True).start()
            return
        if path == "/api/discuss":
            length = int(self.headers.get("Content-Length", "0"))
            raw = self.rfile.read(length) if length > 0 else b"{}"
            try:
                payload = json.loads(raw.decode("utf-8"))
                result = create_antigravity_conversation(payload)
                self._send_json(200, result)
            except Exception as e:
                self._send_json(500, {"ok": False, "error": str(e)})
            return
        self._send_json(404, {"ok": False, "error": "Not found"})

    def log_message(self, format, *args):
        sys.stderr.write(f"[ai-brief-server] {self.address_string()} - {format % args}\n")


def start_idle_watchdog(server: ThreadingHTTPServer):
    if IDLE_TIMEOUT_SECONDS <= 0:
        return

    def watch():
        while True:
            time.sleep(15)
            if get_idle_seconds() >= IDLE_TIMEOUT_SECONDS:
                sys.stderr.write(
                    f"[ai-brief-server] Idle for {IDLE_TIMEOUT_SECONDS}s, shutting down cleanly.\n"
                )
                server.shutdown()
                break

    threading.Thread(target=watch, daemon=True).start()


def main():
    server = ThreadingHTTPServer(("127.0.0.1", DEFAULT_PORT), BriefHandler)
    start_idle_watchdog(server)
    print(
        f"AI 深度思考按需服务已启动：http://127.0.0.1:{DEFAULT_PORT}（空闲 {IDLE_TIMEOUT_SECONDS // 60} 分钟自动退出）",
        flush=True,
    )
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass
    finally:
        server.server_close()


if __name__ == "__main__":
    main()
