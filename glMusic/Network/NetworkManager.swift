//
//  NetworkManager.swift
//  glMusic
//
//  Created by go love on 10/23/26.
//  Updated to Native Swift SDK direct connection + VIP Smart Unblock.
//

import Foundation
import AppKit
@preconcurrency import NeteaseCloudMusicAPI

// MARK: - Network Manager (原生直连 + 智能解灰)

final class NetworkManager: @unchecked Sendable {
    static let shared = NetworkManager()

    /// 官方原生 EAPI / WeAPI 直连客户端（无需本地 Node.js 3000 服务）
    public private(set) var client: NCMClient

    /// 第三方智能换源解灰管理器（解决 VIP 试听 30s/45s 限制及无版权灰色歌曲）
    public let unblockManager: UnblockManager

    /// 智能解灰总开关
    public var autoUnblockEnabled: Bool = true

    static func makeClient() -> NCMClient {
        let newClient = NCMClient()
        // 关闭 SDK 内部 autoUnblock，统一由 NetworkManager / PlayerManager 安全接管，避免 Cocoa 字典修改崩溃
        newClient.autoUnblock = false
        return newClient
    }

    func resetClientSession() {
        client = Self.makeClient()
    }

    private init() {
        self.client = Self.makeClient()
        self.unblockManager = UnblockManager()

        // 注册优质解灰音源（GD音乐台，支持全曲 320k 匹配）
        self.unblockManager.register(ServerUnblockSource.gd(name: "GD音乐台"))

        // 恢复保存的网易云 Cookie (从 Keychain 读取，支持从旧版 UserDefaults 自动平滑迁移)
        if let savedCookie = KeychainHelper.loadCookie(), !savedCookie.isEmpty {
            self.client.setCookie(savedCookie)
        } else if let legacyCookie = UserDefaults.standard.string(forKey: "netease_cookie"), !legacyCookie.isEmpty {
            KeychainHelper.saveCookie(legacyCookie)
            UserDefaults.standard.removeObject(forKey: "netease_cookie")
            self.client.setCookie(legacyCookie)
        }
    }

    // MARK: - Cache Invalidation

    func clearCache() async {
        await APICache.shared.clearAll()
    }

    // MARK: - 内部解码工具

    nonisolated func decodeResponse<T: Codable>(_ response: APIResponse, requireSuccessCode: Bool = true) throws -> T {
        if requireSuccessCode, let code = response.body["code"] as? Int, code != 200 {
            throw APIError.serverError(statusCode: code)
        }
        let data = try JSONSerialization.data(withJSONObject: response.body)
        do {
            return try JSONDecoder().decode(T.self, from: data)
        } catch {
            throw APIError.decodingFailed(underlying: error)
        }
    }

    // MARK: - Error

    enum APIError: Error, LocalizedError {
        case invalidURL
        case serverError(statusCode: Int)
        case networkUnreachable
        case timeout
        case decodingFailed(underlying: Error)
        case noData

        var errorDescription: String? {
            switch self {
            case .invalidURL:
                return "无效的网络地址"
            case .serverError(let code):
                return "服务器响应异常 (状态码: \(code))"
            case .networkUnreachable:
                return "网络连接失败，请检查您的网络连接"
            case .timeout:
                return "网络请求超时，请检查服务响应"
            case .decodingFailed:
                return "数据解析异常"
            case .noData:
                return "未获取到有效数据"
            }
        }
    }
}
