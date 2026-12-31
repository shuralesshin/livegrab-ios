import Foundation
import UIKit

/// 剪贴板读取：优先走系统「模式检测」接口，这类读取不会弹出「允许粘贴」提示
public enum Clipboard {
    /// 静默取系统识别到的链接（不弹窗）
    public static func detectedLink() async -> String? {
        let board = UIPasteboard.general
        do {
            let values = try await board.detectedValues(for: [.probableWebURL])
            if let url = values[.probableWebURL] as? URL {
                return url.absoluteString
            }
            if let text = values[.probableWebURL] as? String {
                return text
            }
        } catch {
            Log.shared.warn("剪贴板模式检测失败：\(error.localizedDescription)")
        }
        return nil
    }

    /// 仅判断有没有链接，不读取内容（同样不弹窗）
    public static func hasLink() async -> Bool {
        do {
            let patterns = try await UIPasteboard.general.detectedPatterns(for: [.probableWebURL])
            return patterns.contains(.probableWebURL)
        } catch {
            return false
        }
    }
}
