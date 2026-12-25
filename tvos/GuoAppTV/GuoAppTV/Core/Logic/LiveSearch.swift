import Foundation

/// 边输入边搜索：停止输入 0.6 秒后，用去掉首尾空白与语音听写末尾标点的关键词调用原有的搜索（核心 catalog 的 query）。
enum LiveSearch {
    static let debounce: Duration = .milliseconds(600)

    /// Siri Remote 语音听写常在句尾自动补标点（如「庆余年。」），搜前去掉末尾标点。
    private static let trailingDictationPunctuation = CharacterSet(charactersIn: "。？！，、；：.,?!;:")

    /// 实际拿去搜索的关键词；空白时为 nil（不搜，清空结果）。
    static func query(from text: String) -> String? {
        var trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        while let last = trimmed.unicodeScalars.last, trailingDictationPunctuation.contains(last) {
            trimmed.unicodeScalars.removeLast()
            trimmed = trimmed.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return trimmed.isEmpty ? nil : trimmed
    }
}
