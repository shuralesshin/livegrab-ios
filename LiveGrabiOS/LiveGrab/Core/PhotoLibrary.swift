import Foundation
import Photos
import UIKit

/// 相册与文件 App 的跳转/写入
public enum PhotoLibrary {
    /// 只有「添加」权限，足够保存成品
    public static func ensurePermission() async -> Bool {
        let status = PHPhotoLibrary.authorizationStatus(for: .addOnly)
        switch status {
        case .authorized, .limited:
            return true
        case .notDetermined:
            let granted = await withCheckedContinuation { (continuation: CheckedContinuation<Bool, Never>) in
                PHPhotoLibrary.requestAuthorization(for: .addOnly) { newStatus in
                    continuation.resume(returning: newStatus == .authorized || newStatus == .limited)
                }
            }
            return granted
        default:
            return false
        }
    }

    /// 把成品视频写进「相册」，失败时只记录日志（文件仍在「文件」里）
    @discardableResult
    public static func saveVideo(_ url: URL) async -> Bool {
        guard await ensurePermission() else {
            Log.shared.warn("没有相册写入权限，成品只保存在「文件 App」里")
            return false
        }
        do {
            try await PHPhotoLibrary.shared().performChanges {
                PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: url)
            }
            Log.shared.info("已存入相册：\(url.lastPathComponent)")
            return true
        } catch {
            Log.shared.warn("存入相册失败：\(error.localizedDescription)")
            return false
        }
    }

    /// 打开「相册」App
    @MainActor
    public static func openPhotosApp() {
        if let url = URL(string: "photos-redirect://"), UIApplication.shared.canOpenURL(url) {
            UIApplication.shared.open(url)
            return
        }
        if let url = URL(string: "photos-redirect://") {
            UIApplication.shared.open(url)
        }
    }

    /// 打开「文件」App
    @MainActor
    public static func openFilesApp() {
        for scheme in ["shareddocuments://", "com.apple.DocumentsApp://"] {
            if let url = URL(string: scheme), UIApplication.shared.canOpenURL(url) {
                UIApplication.shared.open(url)
                return
            }
        }
        if let url = URL(string: "shareddocuments://") {
            UIApplication.shared.open(url)
        }
    }
}
