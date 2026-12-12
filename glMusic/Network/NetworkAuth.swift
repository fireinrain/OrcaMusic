//
//  NetworkAuth.swift
//  glMusic
//
//  Created by go love on 10/23/26.
//

import Foundation
import AppKit
import CoreImage
@preconcurrency import NeteaseCloudMusicAPI

// MARK: - NetworkManager Authentication & Account Extensions

extension NetworkManager {

    // MARK: - Cookie 管理 (钥匙串加密安全隔离)

    var cookie: String? {
        get {
            KeychainHelper.loadCookie() ?? UserDefaults.standard.string(forKey: "netease_cookie")
        }
        set {
            if let val = newValue, !val.isEmpty {
                KeychainHelper.saveCookie(val)
                UserDefaults.standard.removeObject(forKey: "netease_cookie")
                client.setCookie(val)
            } else {
                KeychainHelper.deleteCookie()
                UserDefaults.standard.removeObject(forKey: "netease_cookie")
                resetClientSession()
            }
        }
    }

    var isLoggedIn: Bool {
        guard let userCookie = cookie else { return false }
        return !userCookie.isEmpty
    }

    func logout() {
        cookie = nil
        resetClientSession()
        Task { await clearCache() }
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

        // 优先使用服务端返回的 base64 图片
        if let qrimg = dataDict["qrimg"] as? String, !qrimg.isEmpty {
            return qrimg
        }

        // 若仅返回 qrurl，本地通过 CoreImage 生成二维码 Base64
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
