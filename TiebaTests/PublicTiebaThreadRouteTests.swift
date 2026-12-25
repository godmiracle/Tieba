import Foundation
import Testing
@testable import Tieba

struct PublicTiebaThreadRouteTests {
    @Test func canonicalPublicThreadIDIgnoresQueryAndFloorWithoutForwarding() {
        #expect(PublicTiebaThreadRoute.parse("  https://tieba.baidu.com/p/123456?see_lz=0&pid=999#floor  ")?.threadID == 123456)
        #expect(PublicTiebaThreadRoute.parse("https://TIEBA.BAIDU.COM:443/p/9223372036854775807")?.threadID == Int64.max)
    }

    @Test(arguments: [
        "http://tieba.baidu.com/p/123", "https://tieba.baidu.com.evil/p/123",
        "https://c.tieba.baidu.com/p/123", "https://example.invalid/p/123",
        "https://user:secret@tieba.baidu.com/p/123", "https://tieba.baidu.com:8443/p/123",
        "https://%74ieba.baidu.com/p/123", "https://tieba.baidu.com/p/１２３",
        "https://tieba.baidu.com/p/%31%32%33", "https://tieba.baidu.com/p/0",
        "https://tieba.baidu.com/p/001", "https://tieba.baidu.com/p/-1",
        "https://tieba.baidu.com/p/9223372036854775808",
        "https://tieba.baidu.com/p/123/extra", "https://tieba.baidu.com/f?kw=123",
        "https://tieba.baidu.com/?tid=123", "baidutieba://open?tid=123", ""
    ])
    func refusesUnverifiedRoute(_ input: String) {
        #expect(PublicTiebaThreadRoute.parse(input) == nil)
    }
}
