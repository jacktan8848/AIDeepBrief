from __future__ import annotations

import os
from dataclasses import dataclass
from pathlib import Path


@dataclass(frozen=True)
class Settings:
    app_access_token: str
    sync_upload_token: str
    ai_base_url: str
    ai_api_key: str
    ai_model: str
    storage_dir: Path

    @property
    def content_dir(self) -> Path:
        return self.storage_dir / "content"

    @property
    def db_path(self) -> Path:
        return self.storage_dir / "brief.db"


def load_settings() -> Settings:
    app_token = os.environ.get("APP_ACCESS_TOKEN", "").strip()
    sync_token = os.environ.get("SYNC_UPLOAD_TOKEN", "").strip() or app_token
    storage_dir = Path(os.environ.get("STORAGE_DIR", "./storage")).resolve()
    return Settings(
        app_access_token=app_token,
        sync_upload_token=sync_token,
        ai_base_url=os.environ.get("AI_BASE_URL", "https://api.openai.com/v1").strip().rstrip("/"),
        ai_api_key=os.environ.get("AI_API_KEY", "").strip(),
        ai_model=os.environ.get("AI_MODEL", "gpt-4o").strip() or "gpt-4o",
        storage_dir=storage_dir,
    )
