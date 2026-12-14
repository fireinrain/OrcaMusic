import Foundation
import QuartzCore

// MARK: - Download Delegate (带进度节流与 512B 头部 HTML 检测，杜绝大文件全量读入内存)

final class UpdateDownloadDelegate: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    var onProgress: ((Double, Int64, Int64) -> Void)?
    var onComplete: ((URL?, Error?) -> Void)?
    let fileExtension: String
    let expectedSize: Int64

    private var hasCompleted = false
    private var lastReportTime: CFTimeInterval = 0
    private var lastReportedProgress: Double = -1
    private let lock = NSLock()

    init(fileExtension: String = "zip", expectedSize: Int64 = 0) {
        self.fileExtension = fileExtension
        self.expectedSize = expectedSize
        super.init()
    }

    private func notifyComplete(url: URL?, error: Error?) {
        lock.lock()
        guard !hasCompleted else {
            lock.unlock()
            return
        }
        hasCompleted = true
        lock.unlock()
        onComplete?(url, error)
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64,
        totalBytesExpectedToWrite: Int64
    ) {
        guard totalBytesExpectedToWrite > 0 else { return }
        let progress = Double(totalBytesWritten) / Double(totalBytesExpectedToWrite)
        let now = CACurrentMediaTime()

        lock.lock()
        let shouldReport = (now - lastReportTime) >= 0.1 || abs(progress - lastReportedProgress) >= 0.02 || progress >= 1.0
        if shouldReport {
            lastReportTime = now
            lastReportedProgress = progress
        }
        lock.unlock()

        if shouldReport {
            onProgress?(progress, totalBytesWritten, totalBytesExpectedToWrite)
        }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        if let httpResponse = downloadTask.response as? HTTPURLResponse,
           !(200...299).contains(httpResponse.statusCode) {
            let statusCode = httpResponse.statusCode
            let desc = statusCode == 504
                ? NSLocalizedString("下载服务器连接超时 (504)，请重试", comment: "")
                : String(format: NSLocalizedString("服务器响应错误 (HTTP %d)", comment: ""), statusCode)
            notifyComplete(url: nil, error: NSError(domain: "UpdateManager", code: statusCode, userInfo: [NSLocalizedDescriptionKey: desc]))
            return
        }

        let fileSize = (try? FileManager.default.attributesOfItem(atPath: location.path)[.size] as? Int64) ?? 0
        if fileSize < 50_000 || (expectedSize > 0 && fileSize != expectedSize) {
            let isHtml = Self.fileStartsWithHTML(at: location)
            let desc = isHtml
                ? NSLocalizedString("下载服务器网关超时或网络异常，请重试", comment: "")
                : NSLocalizedString("下载文件损坏或大小校验不匹配", comment: "")
            notifyComplete(url: nil, error: NSError(domain: "UpdateManager", code: -1001, userInfo: [NSLocalizedDescriptionKey: desc]))
            return
        }

        let ext = fileExtension.isEmpty ? "zip" : fileExtension
        let tempFile = FileManager.default.temporaryDirectory.appendingPathComponent("update_\(UUID().uuidString).\(ext)")
        do {
            try FileManager.default.moveItem(at: location, to: tempFile)
            notifyComplete(url: tempFile, error: nil)
        } catch {
            notifyComplete(url: nil, error: error)
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if let error { notifyComplete(url: nil, error: error) }
    }

    private static func fileStartsWithHTML(at url: URL) -> Bool {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return false }
        defer { try? handle.close() }
        let head = handle.readData(ofLength: 512)
        return String(data: head, encoding: .utf8)?.lowercased().contains("<html") ?? false
    }
}
