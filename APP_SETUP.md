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

## 第四步：iPhone 首次配置与日常使用

1. 打开手机上的 **「AI 深度思考」** App → 切换到右下角 **「设置」**。
2. 填入：
   - **云服务器地址**：`https://brief.yourdomain.com`
   - **访问 Token**：你在服务器 `.env` 里填的 `APP_ACCESS_TOKEN`
3. 点击 **「测试连接并立即同步」**，看到 `✓ 连接成功` 后即可回到首页阅读全部历史内参。
4. 可按需在设置页开启 **「每日阅读提醒」**（默认每天 09:05），以及点 **「一键离线缓存全部内参」** 方便通勤地铁/飞机断网阅读。

### 阅读交互小技巧

- **深度讨论**：阅读正文时，直接点文章里的任意 **「💬 开启深度讨论」** 按钮（或右上角对话图标），App 会自动带入该段落上下文拉起原生流式 AI 对话，聊天记录自动保存在你的云服务器。
- **段落高亮与灵感速记**：长按选中文章里的精彩句子，再点右上角 **高亮笔图标**，即可把摘录和你的创业想法同步存到云服务器，并在原文中自动高亮显示。
- **换 AI 模型**：随时修改云服务器的 `server/.env` 中的 `AI_BASE_URL` / `AI_API_KEY` / `AI_MODEL`，然后 `docker compose up -d` 重启容器即可生效，**无需重新打包安装 iOS App**。
