#!/usr/bin/env python3
"""
Sync daily AI 深度思考 reports, assets, and data/topics.json from Mac to the cloud server.

Pure Python 3 standard library (no pip packages required on Mac).

Usage:
  # Save server URL & sync token once to .runtime/cloud_sync.json
  python3 scripts/sync_to_cloud.py --init --url https://brief.example.com --token YOUR_SYNC_TOKEN

  # Preview files to be synced without sending network requests
  python3 scripts/sync_to_cloud.py --dry-run

  # Sync everything to the cloud server
  python3 scripts/sync_to_cloud.py
"""

from __future__ import annotations

import argparse
import base64
import json
import os
import sys
import urllib.error
import urllib.request
from pathlib import Path
from typing import Any

WORKSPACE_DIR = Path(__file__).resolve().parent.parent
CONFIG_FILE = WORKSPACE_DIR / ".runtime" / "cloud_sync.json"


def load_config() -> dict[str, str]:
    cfg = {
        "url": os.environ.get("AI_BRIEF_CLOUD_URL", "").strip(),
        "token": os.environ.get("AI_BRIEF_SYNC_TOKEN", "").strip(),
    }
    if CONFIG_FILE.exists():
        try:
            saved = json.loads(CONFIG_FILE.read_text(encoding="utf-8"))
            if not cfg["url"] and saved.get("url"):
                cfg["url"] = str(saved["url"]).strip()
            if not cfg["token"] and saved.get("token"):
                cfg["token"] = str(saved["token"]).strip()
        except Exception as exc:
            print(f"[warn] 读取 {CONFIG_FILE} 失败: {exc}", file=sys.stderr)
    cfg["url"] = cfg["url"].rstrip("/")
    return cfg


def save_config(url: str, token: str) -> None:
    CONFIG_FILE.parent.mkdir(parents=True, exist_ok=True)
    CONFIG_FILE.write_text(
        json.dumps({"url": url.strip().rstrip("/"), "token": token.strip()}, ensure_ascii=False, indent=2) + "\n",
        encoding="utf-8",
    )
    os.chmod(CONFIG_FILE, 0o600)


def build_sync_payload(workspace_dir: Path = WORKSPACE_DIR) -> tuple[dict[str, Any], list[tuple[str, int]]]:
    topics_path = workspace_dir / "data" / "topics.json"
    if not topics_path.exists():
        raise FileNotFoundError(f"未找到选题目录文件: {topics_path}")

    topics_json = json.loads(topics_path.read_text(encoding="utf-8"))

    file_entries: list[dict[str, str]] = []
    manifest: list[tuple[str, int]] = []

    def add_file(rel_path: str) -> None:
        full_path = workspace_dir / rel_path
        if not full_path.exists() or not full_path.is_file():
            return
        raw = full_path.read_bytes()
        file_entries.append(
            {
                "path": rel_path.replace("\\", "/"),
                "contentBase64": base64.b64encode(raw).decode("ascii"),
            }
        )
        manifest.append((rel_path.replace("\\", "/"), len(raw)))

    # Static assets required by report HTML
    assets_dir = workspace_dir / "assets"
    if assets_dir.exists():
        for p in sorted(assets_dir.rglob("*")):
            if p.is_file() and not p.name.startswith("."):
                add_file(str(p.relative_to(workspace_dir)))

    # All HTML reports under reports/
    reports_dir = workspace_dir / "reports"
    if reports_dir.exists():
        for p in sorted(reports_dir.glob("*.html")):
            if p.is_file():
                add_file(str(p.relative_to(workspace_dir)))

    payload = {
        "topicsJson": topics_json,
        "files": file_entries,
    }
    return payload, manifest


def upload_payload(url: str, token: str, payload: dict[str, Any], timeout: int = 60) -> dict[str, Any]:
    endpoint = f"{url.rstrip('/')}/api/sync/upload"
    body = json.dumps(payload, ensure_ascii=False).encode("utf-8")
    req = urllib.request.Request(
        endpoint,
        data=body,
        headers={
            "Content-Type": "application/json; charset=utf-8",
            "Authorization": f"Bearer {token}",
        },
        method="POST",
    )
    try:
        with urllib.request.urlopen(req, timeout=timeout) as resp:
            return json.loads(resp.read().decode("utf-8"))
    except urllib.error.HTTPError as exc:
        detail = exc.read().decode("utf-8", errors="replace")
        raise RuntimeError(f"云端返回 HTTP {exc.code}: {detail[:300]}") from exc
    except urllib.error.URLError as exc:
        raise RuntimeError(f"无法连接到云端服务器 ({endpoint}): {exc.reason}") from exc


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="将 AI 深度思考日报同步到私人云服务器")
    parser.add_argument("--init", action="store_true", help="初始化并保存云端服务器地址和同步 Token")
    parser.add_argument("--url", default="", help="云服务器基础地址，如 https://brief.example.com")
    parser.add_argument("--token", default="", help="SYNC_UPLOAD_TOKEN")
    parser.add_argument("--dry-run", action="store_true", help="仅检查待同步文件清单与体积，不发起网络请求")
    args = parser.parse_args(argv)

    if args.init:
        url = args.url.strip() or input("请输入云服务器地址（例如 https://brief.example.com）: ").strip()
        token = args.token.strip() or input("请输入 SYNC_UPLOAD_TOKEN: ").strip()
        if not url or not token:
            print("错误：服务器地址和 Token 均不能为空。", file=sys.stderr)
            return 1
        save_config(url, token)
        print(f"✓ 配置已保存到 {CONFIG_FILE}（权限 600，不会被 git 提交）")
        return 0

    payload, manifest = build_sync_payload(WORKSPACE_DIR)
    reports = payload["topicsJson"].get("reports") or []
    total_raw_bytes = sum(size for _, size in manifest)
    json_size = len(json.dumps(payload, ensure_ascii=False).encode("utf-8"))

    if args.dry_run:
        print(f"[dry-run] 发现 {len(reports)} 篇日报记录、{len(manifest)} 个静态/HTML 文件：")
        for rel, size in manifest:
            print(f"  - {rel} ({size / 1024:.1f} KB)")
        print(f"[dry-run] 原始文件总计 {total_raw_bytes / 1024:.1f} KB，请求体约 {json_size / 1024:.1f} KB")
        return 0

    cfg = load_config()
    url = args.url.strip().rstrip("/") or cfg["url"]
    token = args.token.strip() or cfg["token"]
    if not url or not token:
        print(
            "错误：尚未配置云服务器地址或同步 Token。\n"
            "请先运行：python3 scripts/sync_to_cloud.py --init",
            file=sys.stderr,
        )
        return 1

    print(f"正在同步 {len(manifest)} 个文件（{len(reports)} 期日报）到 {url} ...")
    result = upload_payload(url, token, payload)
    latest = max(reports, key=lambda r: (r.get("date", ""), r.get("issue", 0))) if reports else None
    latest_desc = f"NO.{int(latest.get('issue', 0)):03d} {latest.get('date', '')}" if latest else "无"
    print(
        f"✓ 同步完成：已上传 {result.get('syncedFiles', len(manifest))} 个文件，"
        f"共 {result.get('reportCount', len(reports))} 期日报（最新：{latest_desc}）"
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
