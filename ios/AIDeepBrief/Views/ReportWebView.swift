import SwiftUI
import WebKit

@MainActor
final class ReportWebController: ObservableObject {
    weak var webView: WKWebView?

    func getSelectedText() async -> String {
        guard let webView else { return "" }
        do {
            let result = try await webView.evaluateJavaScript("window.__aiBriefGetSelection ? window.__aiBriefGetSelection() : ''")
            return (result as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        } catch {
            return ""
        }
    }

    func applyHighlights(_ quotes: [String]) {
        guard let webView else { return }
        let nonEmpty = quotes.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { $0.count >= 4 }
        guard let data = try? JSONSerialization.data(withJSONObject: nonEmpty),
              let jsonStr = String(data: data, encoding: .utf8) else {
            return
        }
        webView.evaluateJavaScript("window.__aiBriefApplyHighlights && window.__aiBriefApplyHighlights(\(jsonStr));", completionHandler: nil)
    }

    func setTheme(_ isDark: Bool) {
        guard let webView else { return }
        let theme = isDark ? "dark" : "light"
        webView.evaluateJavaScript("window.__aiBriefSetTheme && window.__aiBriefSetTheme('\(theme)');", completionHandler: nil)
    }
}

struct ReportWebView: UIViewRepresentable {
    let fileURL: URL
    let readAccessURL: URL
    let isDark: Bool
    let highlightQuotes: [String]
    let controller: ReportWebController
    let onDiscuss: (DiscussContext) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeUIView(context: Context) -> WKWebView {
        let contentController = WKUserContentController()
        contentController.add(context.coordinator, name: "discuss")

        let script = WKUserScript(
            source: Self.bridgeScript(initialTheme: isDark ? "dark" : "light"),
            injectionTime: .atDocumentEnd,
            forMainFrameOnly: true
        )
        contentController.addUserScript(script)

        let config = WKWebViewConfiguration()
        config.userContentController = contentController
        config.allowsInlineMediaPlayback = true

        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator
        webView.isOpaque = false
        webView.backgroundColor = .clear
        webView.scrollView.backgroundColor = .clear

        controller.webView = webView
        context.coordinator.loadedURL = fileURL
        webView.loadFileURL(fileURL, allowingReadAccessTo: readAccessURL)
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        context.coordinator.parent = self
        controller.webView = webView

        if context.coordinator.loadedURL != fileURL {
            context.coordinator.loadedURL = fileURL
            webView.loadFileURL(fileURL, allowingReadAccessTo: readAccessURL)
        } else {
            controller.setTheme(isDark)
            controller.applyHighlights(highlightQuotes)
        }
    }

    static func dismantleUIView(_ uiView: WKWebView, coordinator: Coordinator) {
        uiView.configuration.userContentController.removeScriptMessageHandler(forName: "discuss")
    }

    final class Coordinator: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
        var parent: ReportWebView
        var loadedURL: URL?

        init(parent: ReportWebView) {
            self.parent = parent
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            parent.controller.setTheme(parent.isDark)
            parent.controller.applyHighlights(parent.highlightQuotes)
        }

        func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            if navigationAction.navigationType == .linkActivated,
               let url = navigationAction.request.url,
               let scheme = url.scheme,
               (scheme == "http" || scheme == "https") {
                UIApplication.shared.open(url)
                decisionHandler(.cancel)
                return
            }
            decisionHandler(.allow)
        }

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            guard message.name == "discuss",
                  let dict = message.body as? [String: Any] else {
                return
            }
            let ctx = DiscussContext(
                reportDate: dict["reportDate"] as? String ?? "",
                reportTitle: dict["reportTitle"] as? String ?? "",
                reportFile: dict["reportFile"] as? String ?? "",
                sectionTitle: dict["sectionTitle"] as? String ?? "全文深度讨论",
                sectionSummary: dict["sectionSummary"] as? String ?? "",
                userQuestion: dict["userQuestion"] as? String ?? ""
            )
            DispatchQueue.main.async {
                self.parent.onDiscuss(ctx)
            }
        }
    }

    private static func bridgeScript(initialTheme: String) -> String {
        """
        (function() {
          if (window.__aiBriefBridgeInstalled) return;
          window.__aiBriefBridgeInstalled = true;

          // Inject mobile-friendly CSS overrides & hide web topbar
          const style = document.createElement('style');
          style.textContent = `
            header.topbar { display: none !important; }
            body { -webkit-text-size-adjust: 100%; padding-bottom: 40px; }
            main.container { padding: 14px 14px 48px !important; }
            svg { max-width: 100% !important; height: auto !important; }
            .discuss-input-row { flex-direction: column !important; }
            .discuss-input { width: 100% !important; box-sizing: border-box !important; }
            mark.app-highlight {
              background: rgba(250, 204, 21, 0.38);
              color: inherit;
              border-radius: 3px;
              padding: 1px 2px;
            }
          `;
          document.head.appendChild(style);

          window.__aiBriefSetTheme = function(theme) {
            document.documentElement.setAttribute('data-theme', theme);
          };
          window.__aiBriefSetTheme('\(initialTheme)');

          window.__aiBriefGetSelection = function() {
            const sel = window.getSelection();
            return sel ? sel.toString().trim() : '';
          };

          window.__aiBriefApplyHighlights = function(quotes) {
            if (!Array.isArray(quotes)) return;
            // Clear existing highlights first
            document.querySelectorAll('mark.app-highlight').forEach(function(mark) {
              const parent = mark.parentNode;
              if (!parent) return;
              parent.replaceChild(document.createTextNode(mark.textContent || ''), mark);
              parent.normalize();
            });
            const root = document.querySelector('main') || document.body;
            quotes.forEach(function(q) {
              if (!q || q.length < 4) return;
              const walker = document.createTreeWalker(root, NodeFilter.SHOW_TEXT);
              let node;
              while ((node = walker.nextNode())) {
                const parentTag = node.parentElement ? node.parentElement.tagName : '';
                if (['SCRIPT', 'STYLE', 'SVG', 'MARK', 'TEXTAREA', 'INPUT'].includes(parentTag)) continue;
                const idx = node.nodeValue.indexOf(q);
                if (idx !== -1) {
                  const range = document.createRange();
                  range.setStart(node, idx);
                  range.setEnd(node, idx + q.length);
                  const mark = document.createElement('mark');
                  mark.className = 'app-highlight';
                  try {
                    range.surroundContents(mark);
                  } catch (e) {}
                  break;
                }
              }
            });
          };

          // Intercept [data-discuss] clicks in capture phase before app.js handles them
          document.addEventListener('click', function(e) {
            const btn = e.target.closest('[data-discuss]');
            if (!btn) return;
            e.preventDefault();
            e.stopImmediatePropagation();
            const meta = window.REPORT_META || {};
            const inputId = btn.dataset.questionInput;
            const inputEl = inputId ? document.getElementById(inputId) : null;
            const q = inputEl ? (inputEl.value || '').trim() : '';
            if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.discuss) {
              window.webkit.messageHandlers.discuss.postMessage({
                reportDate: btn.dataset.date || meta.date || '',
                reportTitle: btn.dataset.reportTitle || meta.title || document.title || '',
                reportFile: btn.dataset.reportFile || meta.file || '',
                sectionTitle: btn.dataset.sectionTitle || '全文深度讨论',
                sectionSummary: btn.dataset.sectionSummary || meta.summary || '',
                userQuestion: q
              });
            }
          }, true);
        })();
        """
    }
}
