from __future__ import annotations

import base64
import hashlib
import hmac
import json
import mimetypes
import os
import tempfile
from pathlib import Path
from typing import Any

from fastapi import Depends, FastAPI, Header, HTTPException, Query, status
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import FileResponse, StreamingResponse
from pydantic import BaseModel, Field

from . import ai_client, db
from .config import Settings, load_settings

settings: Settings = load_settings()
settings.content_dir.mkdir(parents=True, exist_ok=True)
db.init_db(settings.db_path)

app = FastAPI(title="AI 深度思考 · 私有云端服务", version="1.0.0")
app.add_middleware(
    CORSMiddleware,
    allow_origins=["*"],
    allow_credentials=True,
    allow_methods=["*"],
    allow_headers=["*"],
)


def _extract_bearer(authorization: str | None) -> str:
    if not authorization:
        return ""
    parts = authorization.split(" ", 1)
    if len(parts) == 2 and parts[0].lower() == "bearer":
        return parts[1].strip()
    return ""


def _verify_token(candidate: str, expected: str) -> None:
    if not expected:
        raise HTTPException(
            status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
            detail="服务端未配置访问 Token（APP_ACCESS_TOKEN）",
        )
    if not candidate or not hmac.compare_digest(candidate, expected):
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="访问凭证无效或缺失",
        )


def require_app_auth(
    authorization: str | None = Header(default=None),
    token: str | None = Query(default=None),
) -> None:
    candidate = _extract_bearer(authorization) or (token or "").strip()
    _verify_token(candidate, settings.app_access_token)


def require_sync_auth(authorization: str | None = Header(default=None)) -> None:
    candidate = _extract_bearer(authorization)
    _verify_token(candidate, settings.sync_upload_token)


def _safe_content_path(rel_path: str) -> Path:
    normalized = rel_path.replace("\\", "/").lstrip("/")
    if not normalized or ".." in Path(normalized).parts:
        raise HTTPException(status_code=400, detail=f"非法文件路径: {rel_path}")
    base = settings.content_dir.resolve()
    target = (base / normalized).resolve()
    try:
        target.relative_to(base)
    except ValueError:
        raise HTTPException(status_code=400, detail=f"非法文件路径: {rel_path}")
    return target


def _atomic_write_bytes(target: Path, data: bytes) -> None:
    target.parent.mkdir(parents=True, exist_ok=True)
    fd, tmp_name = tempfile.mkstemp(dir=str(target.parent), prefix=".tmp_")
    try:
        with os.fdopen(fd, "wb") as f:
            f.write(data)
        os.replace(tmp_name, target)
    except Exception:
        if os.path.exists(tmp_name):
            os.unlink(tmp_name)
        raise


def _compute_assets_version() -> str:
    h = hashlib.sha256()
    for rel in ("assets/style.css", "assets/app.js"):
        p = settings.content_dir / rel
        if p.exists():
            h.update(rel.encode("utf-8"))
            h.update(p.read_bytes())
    return h.hexdigest()[:12]


# --- Pydantic Models ---

class SyncFileItem(BaseModel):
    path: str
    contentBase64: str


class SyncUploadRequest(BaseModel):
    topicsJson: dict[str, Any]
    files: list[SyncFileItem] = Field(default_factory=list)


class ReportStateUpdate(BaseModel):
    reportFile: str
    isRead: bool | None = None
    isBookmarked: bool | None = None


class NoteCreateRequest(BaseModel):
    reportFile: str
    quote: str = ""
    note: str
    sectionTitle: str = ""
    color: str = "yellow"


class DiscussionCreateRequest(BaseModel):
    reportFile: str
    reportDate: str = ""
    reportTitle: str = ""
    sectionTitle: str = "全文深度讨论"
    sectionSummary: str = ""
    title: str = ""


class StreamMessageRequest(BaseModel):
    content: str


# --- Routes ---

@app.get("/api/health")
def health() -> dict[str, Any]:
    return {"ok": True}


@app.get("/api/auth/verify", dependencies=[Depends(require_app_auth)])
def auth_verify() -> dict[str, Any]:
    return {
        "ok": True,
        "aiConfigured": bool(settings.ai_api_key),
        "model": settings.ai_model,
    }


@app.post("/api/sync/upload", dependencies=[Depends(require_sync_auth)])
def sync_upload(payload: SyncUploadRequest) -> dict[str, Any]:
    topics_path = _safe_content_path("data/topics.json")
    topics_bytes = json.dumps(payload.topicsJson, ensure_ascii=False, indent=2).encode("utf-8")
    _atomic_write_bytes(topics_path, topics_bytes)

    synced = 0
    for item in payload.files:
        target = _safe_content_path(item.path)
        try:
            raw = base64.b64decode(item.contentBase64.encode("ascii"))
        except Exception as exc:
            raise HTTPException(status_code=400, detail=f"文件 {item.path} Base64 解码失败: {exc}")
        _atomic_write_bytes(target, raw)
        synced += 1

    reports = payload.topicsJson.get("reports") or []
    return {
        "ok": True,
        "syncedFiles": synced,
        "reportCount": len(reports),
        "assetsVersion": _compute_assets_version(),
    }


@app.get("/api/reports", dependencies=[Depends(require_app_auth)])
def list_reports() -> dict[str, Any]:
    topics_path = settings.content_dir / "data" / "topics.json"
    if not topics_path.exists():
        return {
            "dimensionsRotation": [],
            "assetsVersion": _compute_assets_version(),
            "reports": [],
        }

    topics_data = json.loads(topics_path.read_text(encoding="utf-8"))
    meta_map = db.get_all_report_meta(settings.db_path)

    merged: list[dict[str, Any]] = []
    for item in topics_data.get("reports") or []:
        file_rel = item.get("file", "")
        meta = meta_map.get(file_rel, {})
        merged.append(
            {
                "issue": int(item.get("issue", 0)),
                "date": str(item.get("date", "")),
                "title": str(item.get("title", "")),
                "dimension": str(item.get("dimension", "")),
                "tags": list(item.get("tags") or []),
                "summary": str(item.get("summary", "")),
                "file": file_rel,
                "isRead": bool(meta.get("isRead", False)),
                "isBookmarked": bool(meta.get("isBookmarked", False)),
                "noteCount": int(meta.get("noteCount", 0)),
                "discussionCount": int(meta.get("discussionCount", 0)),
            }
        )

    merged.sort(key=lambda r: (r["date"], r["issue"]), reverse=True)
    return {
        "dimensionsRotation": list(topics_data.get("dimensions_rotation") or []),
        "assetsVersion": _compute_assets_version(),
        "reports": merged,
    }


@app.get("/api/content/{file_path:path}", dependencies=[Depends(require_app_auth)])
def get_content(file_path: str) -> FileResponse:
    target = _safe_content_path(file_path)
    if not target.exists() or not target.is_file():
        raise HTTPException(status_code=404, detail="文件不存在")
    media_type, _ = mimetypes.guess_type(str(target))
    if target.suffix.lower() == ".html":
        media_type = "text/html; charset=utf-8"
    elif target.suffix.lower() == ".css":
        media_type = "text/css; charset=utf-8"
    elif target.suffix.lower() == ".js":
        media_type = "application/javascript; charset=utf-8"
    elif target.suffix.lower() == ".json":
        media_type = "application/json; charset=utf-8"
    return FileResponse(path=target, media_type=media_type or "application/octet-stream")


@app.put("/api/reports/state", dependencies=[Depends(require_app_auth)])
def update_report_state(payload: ReportStateUpdate) -> dict[str, Any]:
    return db.upsert_report_state(
        settings.db_path,
        report_file=payload.reportFile,
        is_read=payload.isRead,
        is_bookmarked=payload.isBookmarked,
    )


@app.get("/api/notes", dependencies=[Depends(require_app_auth)])
def get_notes(reportFile: str | None = Query(default=None)) -> dict[str, Any]:
    return {"notes": db.list_notes(settings.db_path, report_file=reportFile)}


@app.post("/api/notes", dependencies=[Depends(require_app_auth)])
def post_note(payload: NoteCreateRequest) -> dict[str, Any]:
    if not payload.note.strip() and not payload.quote.strip():
        raise HTTPException(status_code=400, detail="灵感笔记或高亮内容不能为空")
    created = db.create_note(
        settings.db_path,
        report_file=payload.reportFile,
        note=payload.note.strip(),
        quote=payload.quote.strip(),
        section_title=payload.sectionTitle.strip(),
        color=payload.color,
    )
    return {"note": created}


@app.delete("/api/notes/{note_id}", dependencies=[Depends(require_app_auth)])
def remove_note(note_id: str) -> dict[str, Any]:
    deleted = db.delete_note(settings.db_path, note_id)
    if not deleted:
        raise HTTPException(status_code=404, detail="笔记不存在")
    return {"ok": True}


@app.get("/api/discussions", dependencies=[Depends(require_app_auth)])
def get_discussions(reportFile: str | None = Query(default=None)) -> dict[str, Any]:
    return {"discussions": db.list_discussions(settings.db_path, report_file=reportFile)}


@app.get("/api/discussions/{discussion_id}", dependencies=[Depends(require_app_auth)])
def get_discussion_detail(discussion_id: str) -> dict[str, Any]:
    disc = db.get_discussion(settings.db_path, discussion_id)
    if not disc:
        raise HTTPException(status_code=404, detail="讨论记录不存在")
    return {"discussion": disc}


@app.post("/api/discussions", dependencies=[Depends(require_app_auth)])
def post_discussion(payload: DiscussionCreateRequest) -> dict[str, Any]:
    created = db.create_discussion(
        settings.db_path,
        report_file=payload.reportFile,
        report_date=payload.reportDate,
        report_title=payload.reportTitle,
        section_title=payload.sectionTitle,
        section_summary=payload.sectionSummary,
        title=payload.title,
    )
    return {"discussion": created}


@app.delete("/api/discussions/{discussion_id}", dependencies=[Depends(require_app_auth)])
def remove_discussion(discussion_id: str) -> dict[str, Any]:
    deleted = db.delete_discussion(settings.db_path, discussion_id)
    if not deleted:
        raise HTTPException(status_code=404, detail="讨论记录不存在")
    return {"ok": True}


@app.post("/api/discussions/{discussion_id}/messages/stream", dependencies=[Depends(require_app_auth)])
async def stream_discussion_message(discussion_id: str, payload: StreamMessageRequest) -> StreamingResponse:
    disc = db.get_discussion(settings.db_path, discussion_id)
    if not disc:
        raise HTTPException(status_code=404, detail="讨论记录不存在")

    user_text = payload.content.strip()
    if not user_text:
        raise HTTPException(status_code=400, detail="消息内容不能为空")

    db.add_message(settings.db_path, discussion_id, role="user", content=user_text)
    updated_disc = db.get_discussion(settings.db_path, discussion_id)
    assert updated_disc is not None

    report_excerpt = ""
    if updated_disc.get("reportFile"):
        try:
            report_path = _safe_content_path(updated_disc["reportFile"])
            report_excerpt = ai_client.extract_report_text(report_path)
        except HTTPException:
            report_excerpt = ""

    system_prompt = ai_client.build_system_prompt(updated_disc, report_excerpt=report_excerpt)
    llm_messages = [{"role": "system", "content": system_prompt}]
    for m in updated_disc.get("messages", []):
        if m["role"] in ("user", "assistant"):
            llm_messages.append({"role": m["role"], "content": m["content"]})

    async def event_generator():
        chunks: list[str] = []
        try:
            async for delta in ai_client.stream_chat_completion(settings, llm_messages):
                chunks.append(delta)
                yield f"data: {json.dumps({'type': 'delta', 'content': delta}, ensure_ascii=False)}\n\n"

            full_reply = "".join(chunks).strip()
            if not full_reply:
                full_reply = "（模型未返回文本内容，请检查模型配置后重试）"
            saved = db.add_message(settings.db_path, discussion_id, role="assistant", content=full_reply)
            yield f"data: {json.dumps({'type': 'done', 'messageId': saved['id']}, ensure_ascii=False)}\n\n"
        except Exception as exc:
            yield f"data: {json.dumps({'type': 'error', 'error': str(exc)}, ensure_ascii=False)}\n\n"

    return StreamingResponse(
        event_generator(),
        media_type="text/event-stream",
        headers={
            "Cache-Control": "no-cache",
            "Connection": "keep-alive",
            "X-Accel-Buffering": "no",
        },
    )
