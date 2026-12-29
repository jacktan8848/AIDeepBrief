import SwiftUI
import WebKit

enum ReaderPaperTheme: String, CaseIterable, Identifiable {
    case warm
    case white
    case sage
    case dark

    var id: String { rawValue }

    var label: String {
        switch self {
        case .warm: return "暖纸"
        case .white: return "纯白"
        case .sage: return "护眼"
        case .dark: return "深墨"
        }
    }

    var swatchBackground: Color {
        switch self {
        case .warm:  return Color(red: 0.980, green: 0.973, blue: 0.957)
        case .white: return .white
        case .sage:  return Color(red: 0.937, green: 0.953, blue: 0.925)
        case .dark:  return Color(red: 0.067, green: 0.063, blue: 0.055)
        }
    }

    var swatchInk: Color {
        switch self {
        case .warm:  return Color(red: 0.110, green: 0.098, blue: 0.090)
        case .white: return Color(red: 0.07, green: 0.07, blue: 0.07)
        case .sage:  return Color(red: 0.106, green: 0.141, blue: 0.106)
        case .dark:  return Color(red: 0.949, green: 0.937, blue: 0.914)
        }
    }
}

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

    func applyReaderStyle(paper: ReaderPaperTheme, fontSize: Double) {
        guard let webView else { return }
        webView.evaluateJavaScript("window.__aiBriefSetReaderStyle && window.__aiBriefSetReaderStyle('\(paper.rawValue)', \(fontSize));", completionHandler: nil)
    }
}

struct ReportWebView: UIViewRepresentable {
    let fileURL: URL
    let readAccessURL: URL
    let paperTheme: ReaderPaperTheme
    let fontSize: Double
    let highlightQuotes: [String]
    let controller: ReportWebController
    let onScrollProgress: (Double) -> Void
    let onDiscuss: (DiscussContext) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeUIView(context: Context) -> WKWebView {
        let contentController = WKUserContentController()
        contentController.add(context.coordinator, name: "discuss")
        contentController.add(context.coordinator, name: "progress")

        let script = WKUserScript(
            source: Self.bridgeScript(initialPaper: paperTheme.rawValue, initialFontSize: fontSize),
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
            controller.applyReaderStyle(paper: paperTheme, fontSize: fontSize)
            controller.applyHighlights(highlightQuotes)
        }
    }

    static func dismantleUIView(_ uiView: WKWebView, coordinator: Coordinator) {
        uiView.configuration.userContentController.removeScriptMessageHandler(forName: "discuss")
        uiView.configuration.userContentController.removeScriptMessageHandler(forName: "progress")
    }

    final class Coordinator: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
        var parent: ReportWebView
        var loadedURL: URL?

        init(parent: ReportWebView) {
            self.parent = parent
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            parent.controller.applyReaderStyle(paper: parent.paperTheme, fontSize: parent.fontSize)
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
            if message.name == "progress", let ratio = message.body as? Double {
                DispatchQueue.main.async {
                    self.parent.onScrollProgress(max(0, min(1, ratio)))
                }
                return
            }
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

    private static func bridgeScript(initialPaper: String, initialFontSize: Double) -> String {
        """
        (function() {
          if (window.__aiBriefBridgeInstalled) return;
          window.__aiBriefBridgeInstalled = true;

          // Inject native magazine-grade overrides (strip heavy web borders & boxes)
          const style = document.createElement('style');
          style.textContent = `
            header.topbar { display: none !important; }
            body {
              -webkit-text-size-adjust: 100%;
              padding-bottom: 108px;
              transition: background-color 0.2s ease, color 0.2s ease;
            }
            main.container { padding: 18px 20px 108px !important; max-width: 720px !important; }
            .report-header { border-bottom: 1px solid var(--border) !important; padding-bottom: 20px !important; margin-bottom: 24px !important; }
            .header-cta { border-top: none !important; padding-top: 8px !important; }
            .loop-strip { display: none !important; }
            .tldr-box {
              background: transparent !important;
              border: none !important;
              border-left: 3px solid var(--accent) !important;
              border-radius: 0 !important;
              padding: 4px 0 4px 16px !important;
              box-shadow: none !important;
            }
            .stat-card {
              background: transparent !important;
              border: none !important;
              border-top: 1px solid var(--border) !important;
              border-radius: 0 !important;
              padding: 12px 4px 6px !important;
              box-shadow: none !important;
            }
            .section-head { border-bottom: 1px solid var(--border) !important; }
            svg { max-width: 100% !important; height: auto !important; }
            .discuss-input-row { flex-direction: column !important; }
            .discuss-input { width: 100% !important; box-sizing: border-box !important; }
            mark.app-highlight {
              background: rgba(226, 157, 72, 0.30);
              color: inherit;
              border-radius: 3px;
              padding: 1px 2px;
            }

            /* 4 Native Magazine Paper Themes */
            html[data-paper="warm"] {
              --bg: #FAF8F4; --surface: #FFFFFF; --surface-alt: #F2EEE7;
              --border: rgba(28,25,23,0.10); --ink: #1C1917; --ink-secondary: #57534E; --ink-muted: #8C857B; --accent: #B45309;
            }
            html[data-paper="white"] {
              --bg: #FFFFFF; --surface: #FAFAFA; --surface-alt: #F4F4F5;
              --border: rgba(0,0,0,0.09); --ink: #111111; --ink-secondary: #525252; --ink-muted: #8A8A8A; --accent: #B45309;
            }
            html[data-paper="sage"] {
              --bg: #EFF3EC; --surface: #F7FAF5; --surface-alt: #E5ECE1;
              --border: rgba(27,36,27,0.11); --ink: #1B241B; --ink-secondary: #4A594A; --ink-muted: #728272; --accent: #2D6A4F;
            }
            html[data-paper="dark"] {
              --bg: #11100E; --surface: #1A1815; --surface-alt: #23201C;
              --border: rgba(245,242,236,0.10); --ink: #F2EFE9; --ink-secondary: #BEB7AC; --ink-muted: #80786D; --accent: #E29D48;
            }
          `;
          document.head.appendChild(style);

          window.__aiBriefSetReaderStyle = function(paper, fontSize) {
            document.documentElement.setAttribute('data-paper', paper);
            document.documentElement.setAttribute('data-theme', paper === 'dark' ? 'dark' : 'light');
            if (fontSize) {
              document.body.style.fontSize = fontSize + 'px';
            }
          };
          window.__aiBriefSetReaderStyle('\(initialPaper)', \(initialFontSize));

          // Report scroll progress back to SwiftUI
          let rafPending = false;
          window.addEventListener('scroll', function() {
            if (rafPending) return;
            rafPending = true;
            requestAnimationFrame(function() {
              rafPending = false;
              const doc = document.documentElement;
              const maxScroll = Math.max(1, doc.scrollHeight - window.innerHeight);
              const ratio = Math.max(0, Math.min(1, window.scrollY / maxScroll));
              if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.progress) {
                window.webkit.messageHandlers.progress.postMessage(ratio);
              }
            });
          }, { passive: true });

          window.__aiBriefGetSelection = function() {
            const sel = window.getSelection();
            return sel ? sel.toString().trim() : '';
          };

          window.__aiBriefApplyHighlights = function(quotes) {
            if (!Array.isArray(quotes)) return;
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
