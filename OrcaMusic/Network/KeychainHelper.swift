//
//  KeychainHelper.swift
//  OrcaMusic
//
//  Created by go love on 11/10/26.
//

import Foundation
import Security
import os

/// macOS 原生钥匙串安全存取工具 (用于加密安全隔离网易云登录凭据 Cookie，杜绝明文泄露)
enum KeychainHelper {
    private static let service = "com.golove.OrcaMusic"
    private static let cookieAccount = "netease_cookie"
    #if DEBUG
    // Debug 每次 rebuild 签名哈希变化且 cfprefsd 异步刷盘容易丢，直接落盘到 Application Support
    private static var debugCookieFileURL: URL {
        AppPaths.appSupportFile("debug_cookie.txt")
    }
    #endif

    /// 保存 Cookie 到系统 Keychain（优先原子更新现有条目，避免先删后写失败导致凭据丢失）
    @discardableResult
    static func saveCookie(_ cookie: String) -> Bool {
        guard let data = cookie.data(using: .utf8) else { return false }

        let searchQuery: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: cookieAccount
        ]
        let attributesToUpdate: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock
        ]

        let updateStatus = SecItemUpdate(searchQuery as CFDictionary, attributesToUpdate as CFDictionary)
        #if DEBUG
        try? cookie.write(to: debugCookieFileURL, atomically: true, encoding: .utf8)
        #endif
        if updateStatus == errSecSuccess {
            return true
        }
        if updateStatus != errSecItemNotFound {
            AppLogger.network.warning("Keychain 更新 Cookie 失败: status=\(updateStatus)")
            return false
        }

        var addQuery = searchQuery
        addQuery[kSecValueData as String] = data
        addQuery[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        let addStatus = SecItemAdd(addQuery as CFDictionary, nil)
        if addStatus != errSecSuccess {
            AppLogger.network.warning("Keychain 写入 Cookie 失败: status=\(addStatus)")
            return false
        }
        return true
    }

    /// 从系统 Keychain 读取 Cookie
    static func loadCookie() -> String? {
        #if DEBUG
        if let debugCookie = try? String(contentsOf: debugCookieFileURL, encoding: .utf8),
           !debugCookie.isEmpty {
            return debugCookie
        }
        #endif
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: cookieAccount,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]

        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status == errSecSuccess, let data = item as? Data else {
            return nil
        }
        return String(data: data, encoding: .utf8)
    }

    /// 从系统 Keychain 移除 Cookie
    static func deleteCookie() {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: cookieAccount
        ]
        SecItemDelete(query as CFDictionary)
        #if DEBUG
        try? FileManager.default.removeItem(at: debugCookieFileURL)
        #endif
    }
}
