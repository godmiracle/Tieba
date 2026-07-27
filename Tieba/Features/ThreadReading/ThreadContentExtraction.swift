import Foundation

/// 未来原生帖子详情的纯数据边界。
/// 当前点击热门帖子时不会调用此提取器；公开 WebKit 页面未提供稳定的正文 DOM，
/// 因此当前路径使用受控网页阅读模式呈现已返回的公开页面。

enum ThreadContentExtractionError: Error, Equatable {
    case invalidPayload
    case noReadableFloors
}

enum ThreadContentExtractor {
    static let script = #"""
    (() => {
      const maxFloors = 30;
      const maxImages = 8;
      const maxTextLength = 6000;
      const normalize = (value) => (value || '').replace(/\s+/g, ' ').trim();
      const isNonContentNode = (node) => Boolean(node && node.closest([
        'nav',
        'header',
        'footer',
        '[role="navigation"]',
        '.app-download',
        '.download-app',
        '.ad',
        '.advertisement',
        '[data-ad]',
        '[data-advertisement]'
      ].join(',')));
      const firstText = (root, selectors) => {
        for (const selector of selectors) {
          const node = root.querySelector(selector);
          const text = normalize(node && node.innerText);
          if (text) return text;
        }
        return '';
      };
      const candidates = [];
      const addCandidate = (node) => {
        if (node && !candidates.includes(node)) candidates.push(node);
      };
      document.querySelectorAll('.l_post, .j_l_post, [data-field]').forEach(addCandidate);
      document.querySelectorAll('.d_post_content').forEach((node) => addCandidate(node.closest('.l_post, .j_l_post') || node));

      const floors = [];
      for (const root of candidates) {
        if (floors.length >= maxFloors) break;
        if (isNonContentNode(root)) continue;
        const content = root.matches('.d_post_content')
          ? root
          : root.querySelector('.d_post_content, .j_d_post_content, [data-field] .d_post_content');
        if (isNonContentNode(content)) continue;
        const body = normalize(content && content.innerText).slice(0, maxTextLength);
        if (body.length < 2) continue;

        const images = [];
        if (content) {
          content.querySelectorAll('img').forEach((image) => {
            if (images.length >= maxImages) return;
            const raw = image.getAttribute('data-original') || image.getAttribute('data-src') || image.getAttribute('src');
            try {
              const url = new URL(raw, document.location.href).href;
              if (url.startsWith('https://') && !images.includes(url)) images.push(url);
            } catch (_) {}
          });
        }

        floors.push({
          id: root.getAttribute('data-pid') || root.id || `floor-${floors.length + 1}`,
          authorName: firstText(root, ['.p_author_name', '.j_user_card', '.d_name']),
          timestamp: firstText(root, ['.post-tail-wrap .tail-info:last-child', '.tail-info', 'time']),
          floorLabel: firstText(root, ['.post-tail-wrap .tail-info:first-child', '.l_reply_num']),
          body,
          imageURLs: images
        });
      }

      const title = firstText(document, ['.core_title_txt', '.thread_title', 'h1', 'title']);
      return JSON.stringify({ title, floors });
    })()
    """#

#if DEBUG
    /// 仅供 Debug/测试路径使用的只读 DOM 统计。脚本不会返回正文、用户名、URL、
    /// Cookie、HTML 或任意属性值；它只暴露预定义选择器的计数和布尔受限信号。
    static let diagnosticScript = #"""
    (() => {
      const count = (selector) => document.querySelectorAll(selector).length;
      const postPath = document.location.pathname.replace(/(\/p\/)[^/]+/, '$1:thread-id');
      const template = `${document.location.protocol}//${document.location.hostname}${postPath}`;
      const classCategories = {
        post: 0, content: 0, reply: 0, thread: 0, floor: 0, article: 0, main: 0
      };
      document.querySelectorAll('[class]').forEach((node) => {
        for (const name of node.classList) {
          const lower = name.toLowerCase();
          for (const key of Object.keys(classCategories)) {
            if (lower.includes(key)) classCategories[key] += 1;
          }
        }
      });
      const visible = document.body ? (document.body.innerText || '') : '';
      const lowerVisible = visible.toLowerCase();
      const hasAny = (values) => values.some((value) => lowerVisible.includes(value));
      return JSON.stringify({
        documentTemplate: template,
        titleLength: (document.title || '').length,
        bodyTextLength: visible.length,
        selectorCounts: {
          legacyFloor: count('.l_post, .j_l_post'),
          legacyContent: count('.d_post_content, .j_d_post_content'),
          dataField: count('[data-field]'),
          dataPost: count('[data-pid], [data-post-id]'),
          mobilePost: count('.post_item, .post-item, .post_list_item, .postListItem, [class*="PostItem"], [class*="post-item"]'),
          mobileContent: count('.post_content, .post-content, .postContent, [class*="PostContent"], [class*="post-content"]'),
          articles: count('article')
        },
        elementCategories: classCategories,
        signals: {
          verification: Boolean(document.querySelector('#captcha, [class*="captcha" i], [class*="verify" i], input[name*="verify" i], input[name*="captcha" i]')) || hasAny(['安全验证', '验证码', 'security verification']),
          appGuidance: hasAny(['打开百度贴吧', '下载百度贴吧', 'open baidu tieba', 'download the app']),
          hasMain: Boolean(document.querySelector('main, [role="main"]'))
        }
      });
    })()
    """#
#endif

    static func diagnostic(from rawJSON: String) throws -> ThreadDOMDiagnostic {
        guard let data = rawJSON.data(using: .utf8) else {
            throw ThreadContentExtractionError.invalidPayload
        }
        do {
            return try JSONDecoder().decode(ThreadDOMDiagnostic.self, from: data)
        } catch {
            throw ThreadContentExtractionError.invalidPayload
        }
    }
    static func detail(from rawJSON: String, fallbackTitle: String) throws -> ThreadDetail {
        guard let data = rawJSON.data(using: .utf8) else {
            throw ThreadContentExtractionError.invalidPayload
        }

        let payload: Payload
        do {
            payload = try JSONDecoder().decode(Payload.self, from: data)
        } catch {
            throw ThreadContentExtractionError.invalidPayload
        }

        let floors = payload.floors.prefix(30).compactMap { floor -> ThreadFloor? in
            let body = normalized(floor.body, limit: 6_000)
            guard body.count >= 2 else { return nil }

            let images = floor.imageURLs
                .prefix(8)
                .compactMap(URL.init(string:))
                .filter(isAllowedImageURL)

            return ThreadFloor(
                id: nonEmpty(floor.id) ?? UUID().uuidString,
                authorName: nonEmpty(floor.authorName),
                timestamp: nonEmpty(floor.timestamp),
                floorLabel: nonEmpty(floor.floorLabel),
                body: body,
                imageURLs: Array(images)
            )
        }

        guard !floors.isEmpty else {
            throw ThreadContentExtractionError.noReadableFloors
        }

        return ThreadDetail(title: nonEmpty(payload.title) ?? fallbackTitle, floors: floors)
    }

    nonisolated static func isAllowedImageURL(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "https", let host = url.host?.lowercased() else {
            return false
        }

        return [
            "tieba.baidu.com",
            "tiebapic.baidu.com",
            "img.baidu.com",
            "imgsrc.baidu.com",
            "tb.himg.baidu.com"
        ].contains(host)
    }

    private static func normalized(_ value: String, limit: Int) -> String {
        String(
            value.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .prefix(limit)
        )
    }

    private static func nonEmpty(_ value: String?) -> String? {
        guard let value else { return nil }
        let normalized = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return normalized.isEmpty ? nil : normalized
    }

    private struct Payload: Decodable {
        let title: String?
        let floors: [Floor]
    }

    private struct Floor: Decodable {
        let id: String?
        let authorName: String?
        let timestamp: String?
        let floorLabel: String?
        let body: String
        let imageURLs: [String]
    }
}

struct ThreadDOMDiagnostic: Decodable, Equatable, Sendable {
    struct Signals: Decodable, Equatable, Sendable {
        let verification: Bool
        let appGuidance: Bool
        let hasMain: Bool
    }

    let documentTemplate: String
    let titleLength: Int
    let bodyTextLength: Int
    let selectorCounts: [String: Int]
    let elementCategories: [String: Int]
    let signals: Signals

    /// 适合测试附件和本地工作报告的最小化摘要；不含任何页面文字或属性值。
    var redactedSummary: String {
        let selectors = selectorCounts.keys.sorted().map { "\($0)=\(selectorCounts[$0, default: 0])" }.joined(separator: ",")
        let categories = elementCategories.keys.sorted().map { "\($0)=\(elementCategories[$0, default: 0])" }.joined(separator: ",")
        return "template=\(documentTemplate);titleLength=\(titleLength);bodyTextLength=\(bodyTextLength);selectors=[\(selectors)];categories=[\(categories)];verification=\(signals.verification);appGuidance=\(signals.appGuidance);hasMain=\(signals.hasMain)"
    }
}
