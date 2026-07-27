import Foundation
import WebKit

/// 网页阅读模式的版本化配置。
///
/// 此配置只影响当前 WebView 已经加载的公开网页：规则拦截明确的广告/统计资源，
/// 脚本只隐藏页面 Chrome 并注入样式。它不读取页面内容、Cookie 或请求头，也不
/// 点击、提交或发起任何额外网络请求。
enum ThreadWebReadingConfiguration {
    static let contentRuleListIdentifier = "tieba-reader-rules-v1"

    /// 规则范围刻意很窄：只覆盖已知的百度统计和广告域名，且不匹配 document，
    /// 以避免误拦截帖子正文或贴吧图片资源。
    static let contentRuleJSON = #"""
    [
      {
        "trigger": { "url-filter": "https?://hm\\.baidu\\.com/.*" },
        "action": { "type": "block" }
      },
      {
        "trigger": { "url-filter": "https?://tongji\\.baidu\\.com/.*" },
        "action": { "type": "block" }
      },
      {
        "trigger": { "url-filter": "https?://cpro\\.baidu\\.com/.*" },
        "action": { "type": "block" }
      },
      {
        "trigger": { "url-filter": "https?://pos\\.baidu\\.com/.*" },
        "action": { "type": "block" }
      }
    ]
    """#

    /// documentEnd + mainFrameOnly。通过固定样式 ID 使重复注入无副作用。
    static let readerScriptSource = #"""
    (() => {
      const root = document.documentElement;
      if (!root) return;
      root.classList.add('tieba-reader-mode');

      if (!document.getElementById('tieba-reader-style-v1')) {
        const style = document.createElement('style');
        style.id = 'tieba-reader-style-v1';
        style.textContent = `
          html.tieba-reader-mode { background: #f6f6f8 !important; }
          html.tieba-reader-mode body { margin: 0 !important; background: #f6f6f8 !important; color: #1c1c1e !important; font-size: 18px !important; line-height: 1.75 !important; -webkit-text-size-adjust: 100% !important; }
          html.tieba-reader-mode #tb_nav,
          html.tieba-reader-mode .tb_nav,
          html.tieba-reader-mode .tb_footer,
          html.tieba-reader-mode #footer,
          html.tieba-reader-mode .footer,
          html.tieba-reader-mode .thread_top,
          html.tieba-reader-mode .pb_head,
          html.tieba-reader-mode .j_head_focus_btn,
          html.tieba-reader-mode .app_download,
          html.tieba-reader-mode .download-app,
          html.tieba-reader-mode .open-app,
          html.tieba-reader-mode [data-tieba-reader-chrome] { display: none !important; }
          html.tieba-reader-mode .l_post,
          html.tieba-reader-mode .j_l_post,
          html.tieba-reader-mode .post_item,
          html.tieba-reader-mode .post-item,
          html.tieba-reader-mode article,
          html.tieba-reader-mode main { max-width: 760px !important; margin: 0 auto !important; padding: 16px !important; box-sizing: border-box !important; }
          html.tieba-reader-mode .d_post_content,
          html.tieba-reader-mode .j_d_post_content,
          html.tieba-reader-mode .post_content,
          html.tieba-reader-mode .post-content { color: #1c1c1e !important; font-size: 18px !important; line-height: 1.8 !important; word-break: break-word !important; }
          html.tieba-reader-mode .d_post_content img,
          html.tieba-reader-mode .j_d_post_content img,
          html.tieba-reader-mode .post_content img,
          html.tieba-reader-mode .post-content img,
          html.tieba-reader-mode article img,
          html.tieba-reader-mode main img { max-width: 100% !important; height: auto !important; border-radius: 12px !important; }
        `;
        (document.head || root).appendChild(style);
      }

      const restricted = document.querySelector(
        '#captcha, [class*="captcha" i], [class*="verify" i], .app_download, .download-app, .open-app'
      );
      root.dataset.tiebaReaderState = restricted ? 'restricted' : 'reader';
    })();
    """#

    static func makeReaderScript() -> WKUserScript {
        WKUserScript(
            source: readerScriptSource,
            injectionTime: .atDocumentEnd,
            forMainFrameOnly: true
        )
    }

    static func contentRuleList(
        completion: @escaping @MainActor (WKContentRuleList?, Error?) -> Void
    ) {
        WKContentRuleListStore.default().compileContentRuleList(
            forIdentifier: contentRuleListIdentifier,
            encodedContentRuleList: contentRuleJSON
        ) { list, error in
            Task { @MainActor in
                // 规则编译失败只能降级为无资源拦截；不能因此阻断公开页面阅读。
                completion(list, error)
            }
        }
    }
}

enum ThreadWebPageSignal: String, Equatable {
    case reader
    case restricted
    case unknown

    static func fromJavaScriptResult(_ result: Any?) -> Self {
        guard let raw = result as? String else { return .unknown }
        return Self(rawValue: raw) ?? .unknown
    }
}
