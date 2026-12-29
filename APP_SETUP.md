# 「AI 深度思考」自用 iOS App 部署与使用指南

这套方案完整保留你现有的 Mac 本地日报与 Antigravity 讨论流程，并额外打通 **Mac 自动推送 → 私人云服务器（Docker）→ 原生 iOS App（离线阅读 + 高亮速记 + 内置 AI 深度对话）** 全链路。

---

## 第一步：在云服务器部署 Docker 后端

将本项目的 `server/` 目录上传到你的云服务器（例如 `/opt/ai-brief/server`），然后按以下 3 步启动：

### 1. 创建环境变量文件 `.env`

```bash
cd /opt/ai-brief/server
cp .env.example .env
```

编辑 `.env`，生成两组随机 Token 并填入你的 OpenAI 兼容大模型配置：

```bash
# 可在终端用 openssl rand -hex 24 生成高强度随机 Token
APP_ACCESS_TOKEN=你的App私有访问Token
SYNC_UPLOAD_TOKEN=你的Mac同步推送Token

# 支持 OpenAI / DeepSeek / OpenRouter / Gemini 兼容接口 / 各类中转站
AI_BASE_URL=https://api.openai.com/v1
AI_API_KEY=sk-你的APIKey
AI_MODEL=gpt-4o

STORAGE_DIR=/app/storage
```

### 2. 一键启动 Docker 服务

```bash
docker compose up -d --build
```

验证服务是否健康：

```bash
curl http://127.0.0.1:8765/api/health
# 返回 {"ok":true} 即启动成功
```

### 3. 配置域名 HTTPS 反向代理（二选一）

**方式 A：Caddy（自动申请 HTTPS 证书，最省心）**

```caddyfile
brief.yourdomain.com {
    reverse_proxy 127.0.0.1:8765 {
        flush_interval -1
    }
}
```

**方式 B：Nginx（注意关闭缓冲以保证 AI 流式输出顺滑）**

```nginx
server {
    listen 443 ssl http2;
    server_name brief.yourdomain.com;

    # 你的 SSL 证书配置 ...
    client_max_body_size 50M;

    location / {
        proxy_pass http://127.0.0.1:8765;
        proxy_http_version 1.1;
        proxy_set_header Host $host;
        proxy_set_header X-Real-IP $remote_addr;
        proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto $scheme;

        # 关键：关闭缓冲以支持 AI 深度讨论 SSE 流式推送
        proxy_buffering off;
        proxy_cache off;
        proxy_read_timeout 300s;
    }
}
```

---

## 第二步：配置 Mac 端自动同步到云服务器

在 Mac 本项目根目录执行一次初始化（配置只存在 `.runtime/cloud_sync.json`，权限 600，不会提交到 Git）：

```bash
cd "/Users/jackteng/Documents/AI 深度思考"
python3 scripts/sync_to_cloud.py --init \
  --url https://brief.yourdomain.com \
  --token 你的Mac同步推送Token
```

执行首次全量推送（会把现有所有历史日报、`assets/` 和 `data/topics.json` 推到云服务器）：

```bash
python3 scripts/sync_to_cloud.py
```

### 接入每日上午 9:00 自动同步

- **方式 1（推荐）**：在你的每日 9:00 日报生成自动化任务末尾追加一行命令：
  ```bash
  python3 "/Users/jackteng/Documents/AI 深度思考/scripts/sync_to_cloud.py"
  ```
- **方式 2**：也可以用 Mac 自带 `crontab -e` 在每天 9:03 自动兜底推送一次：
  ```cron
  3 9 * * * /usr/bin/python3 "/Users/jackteng/Documents/AI 深度思考/scripts/sync_to_cloud.py" >> /tmp/ai_brief_sync.log 2>&1
  ```

---

## 第三步：用 GitHub Actions 云端编译未签名 `.ipa`（零本地 Xcode）

1. 在 GitHub 上新建一个**私有仓库（Private Repository）**。
2. 在本目录初始化 Git 并推送代码到 `main` 分支：
   ```bash
   cd "/Users/jackteng/Documents/AI 深度思考"
   git init -b main
   git add .
   git commit -m "init: AI 深度思考云端同步与 iOS App"
   git remote add origin https://github.com/你的用户名/你的私有仓库名.git
   git push -u origin main
   ```
3. 打开 GitHub 仓库页面 → 点击顶部 **Actions** → 选中 **Build Unsigned iOS IPA**（如果没自动触发，点右侧 **Run workflow** 手动触发一次）。
4. 等待约 2～4 分钟构建完成，进入该次运行详情页，在底部 **Artifacts** 下载 `AIDeepBrief-unsigned-ipa`，解压得到 `AIDeepBrief-unsigned.ipa`。
5. 使用你购买的个人证书和签名工具（如全能签 / 轻松签 / Sideloadly / 爱思等）对 `AIDeepBrief-unsigned.ipa` 自签名并安装到 iPhone。

> 提示：自签名证书通常不支持 iCloud 与苹果远程推送（APNs），因此本 App 的**离线同步完全走你的私有云服务器**、**每日 9:05 提醒走 iOS 本地通知**，无需任何特殊权限即可 100% 稳定运行。

---

## 第四步：零配置自动接入云端（彻底省略手动填地址/测试连接）

从 v2.0 起，支持在 **GitHub Actions / Codemagic 构建时自动注入**你的云服务器地址与访问 Token（代码仓库中**不会出现明文密码**），打包出来的 `.ipa` 安装到手机后**打开即自动连上并同步**，切回前台也会静默刷新。

### 一次性配置 GitHub Secrets（或 Codemagic 环境变量）

1. 打开你的 GitHub 仓库 → **Settings** → **Secrets and variables** → **Actions** → 点击 **New repository secret**。
2. 新建以下 2 个 Secret：
   - `APP_SERVER_URL`：你的云服务器地址（如 `https://brief.yourdomain.com`）
   - `APP_ACCESS_TOKEN`：你在服务器 `.env` 里设置的 `APP_ACCESS_TOKEN`
3. 以后每次触发 **Build Unsigned iOS IPA** 打包安装后，打开 App 即自动连接并同步全部历史内参，无需再进设置页填写或点击「测试连接」。

> 如需在手机端临时切换服务器，也可在 **「偏好」→「高级：切换服务器或 Token」** 中修改，或直接在 Safari 打开深链 `aideepbrief://config?url=你的域名&token=你的Token` 一键导入。

### 阅读交互小技巧

- **深度讨论**：阅读正文时，直接点底部悬浮工具栏的 **「战略深聊」** 或文章里的任意 **「💬 开启深度讨论」** 按钮，App 会自动带入上下文拉起原生流式 AI 对话（支持完整 Markdown 表格/列表/引用排版）。
- **段落高亮与灵感速记**：长按选中文章里的精彩句子，再点底部悬浮栏的 **「摘录」**，即可把摘录和你的创业想法同步存到云服务器，并在原文中自动高亮显示。
- **换 AI 模型**：随时修改云服务器的 `server/.env` 中的 `AI_BASE_URL` / `AI_API_KEY` / `AI_MODEL`，然后 `docker compose up -d` 重启容器即可生效，**无需重新打包安装 iOS App**。
