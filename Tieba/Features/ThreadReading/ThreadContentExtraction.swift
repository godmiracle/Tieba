import Foundation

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

    static func isAllowedImageURL(_ url: URL) -> Bool {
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
