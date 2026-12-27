from __future__ import annotations

import html as html_lib
import json
import re
from pathlib import Path
from typing import AsyncGenerator

from .config import Settings

_STRIP_BLOCK_RE = re.compile(r"<(script|style|svg)\b[^>]*>.*?</\1>", re.IGNORECASE | re.DOTALL)
_TAG_RE = re.compile(r"<[^>]+>")
_WHITESPACE_RE = re.compile(r"[ \t\r\f\v]+")
_MULTI_NEWLINE_RE = re.compile(r"\n{3,}")


def extract_report_text(html_path: Path, max_chars: int = 8000) -> str:
    """Extract clean readable plain text from a report HTML file for LLM context."""
    if not html_path.exists() or not html_path.is_file():
        return ""
    raw = html_path.read_text(encoding="utf-8", errors="replace")
    cleaned = _STRIP_BLOCK_RE.sub("\n", raw)
    cleaned = re.sub(r"</(p|div|h1|h2|h3|h4|li|section|header|tr|br)>", "\n", cleaned, flags=re.IGNORECASE)
    cleaned = _TAG_RE.sub(" ", cleaned)
    cleaned = html_lib.unescape(cleaned)
    lines = [_WHITESPACE_RE.sub(" ", line).strip() for line in cleaned.splitlines()]
    text = "\n".join(line for line in lines if line)
    text = _MULTI_NEWLINE_RE.sub("\n\n", text).strip()
    if len(text) > max_chars:
        text = text[:max_chars].rstrip() + "\n...(后文已截断)"
    return text


def build_system_prompt(discussion: dict, report_excerpt: str = "") -> str:
    parts = [
        "你现在是我的专属 AI 战略顾问与前沿洞察伙伴。我是一名创业公司负责人（目前主营软件开发与设计外包），我希望能**以自身业务为观察锚点，跳出单一外包局限，放眼窥探整个 AI 界的前沿发展动向、底层规律与跨界新机会**。",
        f"- 日报日期：{discussion.get('reportDate') or '今日'}",
        f"- 日报标题：《{discussion.get('reportTitle') or '今日 AI 深度思考'}》",
        f"- 本次聚焦模块/观点：{discussion.get('sectionTitle') or '全文深度讨论'}",
    ]
    summary = (discussion.get("sectionSummary") or "").strip()
    if summary:
        parts.append(f"- 该观点核心摘要：\n{summary}")

    if report_excerpt:
        parts.append(f"- 日报原文摘录（供精准引用细节）：\n{report_excerpt}")

    parts.append(
        "请你严格围绕以下分析闭环来回复我（支持清晰 Markdown 排版，适合手机端阅读）：\n"
        "1. **全局 AI 趋势预判 + 垂类深度分析**：先跳出外包本身，讲透这个趋势在整个 AI 产业链/生态中的真实演进逻辑（未来 6–24 个月会如何分化？谁是赢家、谁在被重构？）。\n"
        "2. **从实际应用场景上升到战略分析**：把具体技术/产品现象上升到商业模式、价值链迁移、护城河与生态位层面做深度拆解。\n"
        "3. **从战略分析回到可发展、可落地的现实场景**：以我「懂技术开发 + 懂设计体验」的创业者基因为出发点，给出 2–3 个既可以赋能现有业务、也可以帮我跨界切入新蓝海的具体现实场景与探索抓手。\n"
        "4. **互动引导**：在结尾主动抛出 2 个有启发性的深水区问题，帮我拓宽视野并把讨论继续往深处推。\n"
        "后续多轮追问时，请顺着对话上下文直接切入重点、保持犀利务实，无需机械重复四段模板。"
    )
    return "\n\n".join(parts)


async def stream_chat_completion(
    settings: Settings,
    messages: list[dict[str, str]],
) -> AsyncGenerator[str, None]:
    """Stream text deltas from an OpenAI-compatible /chat/completions endpoint."""
    if not settings.ai_api_key:
        raise RuntimeError("服务器尚未配置 AI_API_KEY，请在 server/.env 中填入大模型 API Key")

    import httpx

    url = f"{settings.ai_base_url}/chat/completions"
    headers = {
        "Authorization": f"Bearer {settings.ai_api_key}",
        "Content-Type": "application/json",
    }
    payload = {
        "model": settings.ai_model,
        "messages": messages,
        "stream": True,
    }

    async with httpx.AsyncClient(timeout=httpx.Timeout(120.0, connect=20.0)) as client:
        async with client.stream("POST", url, headers=headers, json=payload) as resp:
            if resp.status_code >= 400:
                body = (await resp.aread()).decode("utf-8", errors="replace")
                raise RuntimeError(f"AI 接口返回错误 ({resp.status_code}): {body[:300]}")

            async for line in resp.aiter_lines():
                if not line:
                    continue
                if not line.startswith("data:"):
                    continue
                data_str = line[5:].strip()
                if not data_str or data_str == "[DONE]":
                    continue
                try:
                    chunk = json.loads(data_str)
                except json.JSONDecodeError:
                    continue
                choices = chunk.get("choices") or []
                if not choices:
                    continue
                delta = choices[0].get("delta") or {}
                content = delta.get("content")
                if content:
                    yield content
