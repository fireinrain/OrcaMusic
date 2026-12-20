//
//  NetworkAuth.swift
//  OrcaMusic
//
//  Created by go love on 10/23/26.
//

import Foundation
import AppKit
import CoreImage
import os
@preconcurrency import NeteaseCloudMusicAPI

// MARK: - NetworkManager Authentication & Account Extensions

extension NetworkManager {

    // MARK: - Cookie 管理 (钥匙串持久化 + O(1) 内存热缓存)

    var cookie: String? {
        get {
            cookieCacheLock.withLock { $0 }
        }
        set {
            let normalized = (newValue?.isEmpty == false) ? newValue : nil
            let previous = cookieCacheLock.withLock { current -> String? in
                let prev = current
                current = normalized
                return prev
            }
            if let val = normalized {
                KeychainHelper.saveCookie(val)
                UserDefaults.standard.removeObject(forKey: "netease_cookie")
                client.setCookie(val)
            } else {
                KeychainHelper.deleteCookie()
                UserDefaults.standard.removeObject(forKey: "netease_cookie")
                resetClientSession()
            }
            if previous != normalized {
                Task { await clearCache() }
            }
        }
    }

    var isLoggedIn: Bool {
        cookieCacheLock.withLock { !($0?.isEmpty ?? true) }
    }

    func logout() {
        cookie = nil
    }

    // MARK: - 游客登录（获取基础 Cookie）

    func registerAnonymous() async throws {
        let resp = try await client.registerAnonimous()
        if let cookieString = resp.body["cookie"] as? String {
            self.cookie = cookieString
        }
    }

    // MARK: - 二维码登录

    func getQRKey() async throws -> String {
        let resp = try await client.loginQrKey()
        guard let key = (resp.body["data"] as? [String: Any])?["unikey"] as? String
                ?? resp.body["unikey"] as? String else {
            throw APIError.noData
        }
        return key
    }

    func createQR(key: String) async throws -> String {
        let resp = try await client.loginQrCreate(key: key, qrimg: true)
        let dataDict = resp.body["data"] as? [String: Any] ?? resp.body

        if let qrimg = dataDict["qrimg"] as? String, !qrimg.isEmpty {
            return qrimg
        }

        if let qrurl = dataDict["qrurl"] as? String,
           let qrData = qrurl.data(using: .utf8),
           let filter = CIFilter(name: "CIQRCodeGenerator") {
            filter.setValue(qrData, forKey: "inputMessage")
            filter.setValue("M", forKey: "inputCorrectionLevel")
            if let ciImage = filter.outputImage {
                let rep = NSCIImageRep(ciImage: ciImage.transformed(by: CGAffineTransform(scaleX: 8, y: 8)))
                let nsImage = NSImage(size: rep.size)
                nsImage.addRepresentation(rep)
                if let tiff = nsImage.tiffRepresentation,
                   let bitmap = NSBitmapImageRep(data: tiff),
                   let png = bitmap.representation(using: .png, properties: [:]) {
                    return "data:image/png;base64," + png.base64EncodedString()
                }
            }
        }

        throw APIError.noData
    }

    func checkQR(key: String) async throws -> QRCheckResponse {
        let resp = try await client.loginQrCheck(key: key)
        let response: QRCheckResponse = try decodeResponse(resp, requireSuccessCode: false)
        if let cookieString = response.cookie, !cookieString.isEmpty {
            self.cookie = cookieString
        }
        return response
    }

    // MARK: - 短信验证码登录

    func sendCaptcha(phone: String) async throws {
        _ = try await client.captchaSent(phone: phone)
    }

    func loginWithCaptcha(phone: String, captcha: String) async throws -> String? {
        let resp = try await client.loginCellphone(phone: phone, captcha: captcha)
        if let cookieString = resp.body["cookie"] as? String {
            self.cookie = cookieString
            return cookieString
        }
        return nil
    }

    // MARK: - 登录状态

    func loginStatus() async throws -> UserProfile? {
        let resp = try await client.loginStatus()
        if let profileDict = resp.body["profile"] as? [String: Any]
            ?? (resp.body["data"] as? [String: Any])?["profile"] as? [String: Any] {
            let data = try JSONSerialization.data(withJSONObject: profileDict)
            return try? JSONDecoder().decode(UserProfile.self, from: data)
        }
        return nil
    }
}
