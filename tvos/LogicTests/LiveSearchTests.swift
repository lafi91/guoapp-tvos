import Testing
@testable import GuoAppLogic

struct LiveSearchTests {
    @Test func trimsSurroundingWhitespace() {
        #expect(LiveSearch.query(from: "  霸总 ") == "霸总")
        #expect(LiveSearch.query(from: "霸总 第二部") == "霸总 第二部")
    }

    @Test func emptyOrBlankDoesNotSearch() {
        #expect(LiveSearch.query(from: "") == nil)
        #expect(LiveSearch.query(from: "   ") == nil)
    }

    @Test func searchesAfterTypingPauses() {
        #expect(LiveSearch.debounce == .milliseconds(600))
    }

    @Test func stripsTrailingDictationPunctuation() {
        #expect(LiveSearch.query(from: "星际穿越。") == "星际穿越")
        #expect(LiveSearch.query(from: "庆余年？！") == "庆余年")
        #expect(LiveSearch.query(from: "Re:从零开始。") == "Re:从零开始")
        #expect(LiveSearch.query(from: "。。。") == nil)
    }
}
