#!/usr/bin/env python3
"""Sync current Antigravity LS connection info into .runtime/ls_env.json (chmod 0600)."""

import json
import os
from pathlib import Path

WORKSPACE_DIR = Path(__file__).resolve().parent.parent
RUNTIME_DIR = WORKSPACE_DIR / ".runtime"
RUNTIME_ENV_FILE = RUNTIME_DIR / "ls_env.json"
DEFAULT_PROJECT_ID = "bd0dd3f7-4f13-4596-bf56-d937b71abc59"


def main():
    RUNTIME_DIR.mkdir(parents=True, exist_ok=True)
    data = {
        "ls_address": os.environ.get("ANTIGRAVITY_LS_ADDRESS", ""),
        "csrf_token": os.environ.get("ANTIGRAVITY_CSRF_TOKEN", ""),
        "project_id": os.environ.get("ANTIGRAVITY_PROJECT_ID", DEFAULT_PROJECT_ID),
    }
    RUNTIME_ENV_FILE.write_text(
        json.dumps(data, ensure_ascii=False, indent=2), encoding="utf-8"
    )
    os.chmod(RUNTIME_ENV_FILE, 0o600)
    print(
        f"Synced LS env -> {RUNTIME_ENV_FILE} (ls_address={data['ls_address'] or 'MISSING'}, project_id={data['project_id']})"
    )


if __name__ == "__main__":
    main()
