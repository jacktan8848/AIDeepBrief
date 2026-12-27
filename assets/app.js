(function () {
  const BRIDGE_BASE =
    window.location.protocol === "http:" || window.location.protocol === "https:"
      ? ""
      : "http://127.0.0.1:8765";

  // --- Theme toggle ---
  function initTheme() {
    const saved = localStorage.getItem("ai-brief-theme");
    const preferred =
      saved ||
      (window.matchMedia && window.matchMedia("(prefers-color-scheme: dark)").matches
        ? "dark"
        : "light");
    document.documentElement.setAttribute("data-theme", preferred);
    updateThemeBtn(preferred);
  }

  function updateThemeBtn(theme) {
    const btn = document.getElementById("theme-toggle");
    if (btn) {
      btn.textContent = theme === "dark" ? "☀️ 浅色" : "🌙 深色";
    }
  }

  window.toggleTheme = function () {
    const current = document.documentElement.getAttribute("data-theme") || "light";
    const next = current === "dark" ? "light" : "dark";
    document.documentElement.setAttribute("data-theme", next);
    localStorage.setItem("ai-brief-theme", next);
    updateThemeBtn(next);
  };

  // --- Toast helper ---
  function ensureToastContainer() {
    let el = document.getElementById("toast-container");
    if (!el) {
      el = document.createElement("div");
      el.id = "toast-container";
      el.className = "toast-container";
      document.body.appendChild(el);
    }
    return el;
  }

  function showToast({ type = "info", title, message, copyText = null, duration = 7000 }) {
    const container = ensureToastContainer();
    const toast = document.createElement("div");
    toast.className = `toast ${type}`;
    toast.innerHTML = `
      <div class="toast-title">${escapeHtml(title)}</div>
      <div>${escapeHtml(message)}</div>
    `;
    if (copyText) {
      const actions = document.createElement("div");
      actions.className = "toast-actions";
      const copyBtn = document.createElement("button");
      copyBtn.className = "toast-btn";
      copyBtn.textContent = "复制讨论提示词";
      copyBtn.onclick = () => {
        navigator.clipboard.writeText(copyText).then(() => {
          copyBtn.textContent = "✓ 已复制";
        });
      };
      actions.appendChild(copyBtn);
      toast.appendChild(actions);
    }
    container.appendChild(toast);
    setTimeout(() => {
      toast.remove();
    }, duration);
  }

  function escapeHtml(str) {
    return String(str || "")
      .replace(/&/g, "&amp;")
      .replace(/</g, "&lt;")
      .replace(/>/g, "&gt;")
      .replace(/"/g, "&quot;");
  }

  // --- Bridge health check + manual shutdown button ---
  function ensureShutdownButton(pill) {
    if (document.getElementById("shutdown-server-btn")) return;
    const btn = document.createElement("button");
    btn.id = "shutdown-server-btn";
    btn.type = "button";
    btn.className = "icon-btn";
    btn.title = "看完后一键关闭本地服务释放内存（空闲 15 分钟也会自动关闭）";
    btn.textContent = "⏻ 关闭服务";
    btn.onclick = async () => {
      btn.disabled = true;
      btn.textContent = "关闭中…";
      try {
        await fetch(`${BRIDGE_BASE}/api/shutdown`, { method: "POST" });
      } catch {
        // Server closes immediately after replying
      }
      pill.className = "status-pill offline";
      pill.innerHTML = `<span class="status-dot"></span><span>本地服务已关闭</span>`;
      btn.remove();
      showToast({
        type: "success",
        title: "本地服务已关闭",
        message: "后台进程已彻底退出，不占用机器性能。下次想看日报或发起讨论时，双击「打开AI深度思考.command」即可按需启动。"
      });
    };
    pill.insertAdjacentElement("afterend", btn);
  }

  async function checkBridgeHealth() {
    const pill = document.getElementById("bridge-status");
    if (!pill) return;
    try {
      const res = await fetch(`${BRIDGE_BASE}/api/health`, { cache: "no-store" });
      if (!res.ok) throw new Error("HTTP " + res.status);
      const data = await res.json();
      if (data.ok && data.lsConfigured) {
        pill.className = "status-pill online";
        pill.innerHTML = `<span class="status-dot"></span><span>讨论服务已连接</span>`;
        ensureShutdownButton(pill);
      } else {
        pill.className = "status-pill offline";
        pill.innerHTML = `<span class="status-dot"></span><span>等待连接 Antigravity</span>`;
        ensureShutdownButton(pill);
      }
    } catch {
      pill.className = "status-pill offline";
      pill.innerHTML = `<span class="status-dot"></span><span>本地服务未启动</span>`;
    }
  }

  function buildFallbackPrompt(payload) {
    const lines = [
      `请基于日报《${payload.reportTitle}》（${payload.reportDate}，文件：${payload.reportFile}）与我展开深度讨论和答疑解惑。`,
      payload.sectionTitle ? `本次聚焦观点：${payload.sectionTitle}` : "",
      payload.sectionSummary ? `观点核心内容：${payload.sectionSummary}` : "",
      payload.userQuestion ? `我最想先聊的困惑：${payload.userQuestion}` : "",
      `请先放眼整个 AI 界的前沿趋势与产业链演变，再以「软件开发+设计创意创业者」为观察锚点，按「实际应用场景 → 全局 AI 趋势预判与垂类分析 → 战略分析 → 回到可发展可落地的现实场景」的闭环为我拆解，并提出 2 个有启发性的深水区问题。`
    ].filter(Boolean);
    return lines.join("\n\n");
  }

  // --- Start Discussion ---
  async function startDiscussion(btn, customQuestion) {
    const reportMeta = window.REPORT_META || {};
    const payload = {
      reportDate: btn.dataset.date || reportMeta.date || "",
      reportTitle: btn.dataset.reportTitle || reportMeta.title || document.title,
      reportFile: btn.dataset.reportFile || reportMeta.file || "",
      sectionTitle: btn.dataset.sectionTitle || "全文深度讨论",
      sectionSummary: btn.dataset.sectionSummary || reportMeta.summary || "",
      userQuestion: customQuestion || ""
    };

    const originalText = btn.innerHTML;
    btn.disabled = true;
    btn.innerHTML = "⏳ 正在创建讨论窗口…";

    try {
      const res = await fetch(`${BRIDGE_BASE}/api/discuss`, {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify(payload)
      });
      const data = await res.json().catch(() => ({}));
      if (!res.ok || !data.ok) {
        throw new Error(data.error || `请求失败 (${res.status})`);
      }

      btn.innerHTML = "✓ 已创建讨论窗口";
      showToast({
        type: "success",
        title: "已在「AI 深度思考」项目下新建讨论窗口",
        message: `窗口标题：${data.title || payload.sectionTitle}。请切回 Antigravity 左侧会话列表点击进入。`,
        duration: 9000
      });
      setTimeout(() => {
        btn.disabled = false;
        btn.innerHTML = originalText;
      }, 3000);
    } catch (err) {
      btn.disabled = false;
      btn.innerHTML = originalText;
      const fallback = buildFallbackPrompt(payload);
      showToast({
        type: "error",
        title: "无法自动唤起 Antigravity 新窗口",
        message: `${err.message}。你可以点击下方按钮复制讨论提示词，直接粘贴到 Antigravity 新会话中。`,
        copyText: fallback,
        duration: 12000
      });
    }
  }

  function bindDiscussButtons() {
    document.addEventListener("click", (e) => {
      const btn = e.target.closest("[data-discuss]");
      if (!btn || btn.disabled) return;
      const inputId = btn.dataset.questionInput;
      const inputEl = inputId ? document.getElementById(inputId) : null;
      const q = inputEl ? inputEl.value.trim() : "";
      startDiscussion(btn, q);
    });
  }

  document.addEventListener("DOMContentLoaded", () => {
    initTheme();
    checkBridgeHealth();
    bindDiscussButtons();
    const themeBtn = document.getElementById("theme-toggle");
    if (themeBtn) themeBtn.addEventListener("click", window.toggleTheme);
  });
})();
