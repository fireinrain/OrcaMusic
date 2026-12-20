//
//  LoginView.swift
//  OrcaMusic
//
//  Created by go love on 10/23/26.
//

import SwiftUI
import AppKit

struct LoginView: View {
    var onSuccess: ((UserProfile) -> Void)?
    @Environment(\.dismiss) private var dismiss

    // MARK: - Tab
    enum LoginTab: String, CaseIterable {
        case qrcode = "扫码登录"
        case sms    = "短信登录"

        var title: String {
            rawValue.localized
        }
    }
    @State private var selectedTab: LoginTab = .sms

    var body: some View {
        VStack(spacing: 0) {
            // Title
            HStack {
                Spacer()
                Text("登录网易云音乐".localized)
                    .font(.title2.bold())
                Spacer()
            }
            .padding(.top, 24)
            .padding(.bottom, 16)

            // Tab Picker
            Picker("", selection: $selectedTab) {
                ForEach(LoginTab.allCases, id: \.self) { tab in
                    Text(tab.title).tag(tab)
                }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 40)
            .padding(.bottom, 20)

            // Content
            switch selectedTab {
            case .qrcode:
                QRLoginContent(onSuccess: onSuccess, dismiss: dismiss)
            case .sms:
                SMSLoginContent(onSuccess: onSuccess, dismiss: dismiss)
            }
        }
        .frame(width: 360, height: 480)
    }
}

// MARK: - QR Code Login

enum QRLoginStatus {
    case generating
    case scanPrompt
    case scanned
    case expired
    case success
    case failure(String)

    var displayText: String {
        switch self {
        case .generating:
            return "正在生成二维码...".localized
        case .scanPrompt:
            return "请用网易云音乐 App 扫码登录".localized
        case .scanned:
            return "已扫码，请在手机上点击确认 ✓".localized
        case .expired:
            return "二维码已过期，请点击刷新".localized
        case .success:
            return "登录成功！".localized
        case .failure(let msg):
            return msg.localized
        }
    }
}

