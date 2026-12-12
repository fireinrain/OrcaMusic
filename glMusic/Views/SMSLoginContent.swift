import SwiftUI
import AppKit
import os

struct SMSLoginContent: View {
    var onSuccess: ((UserProfile) -> Void)?
    var dismiss: DismissAction

    @State private var phone = ""
    @State private var captcha = ""
    @State private var status: SMSLoginStatus = .idle
    @State private var isSendingCode = false
    @State private var isLoggingIn = false
    @State private var countdown = 0
    @State private var countdownTask: Task<Void, Never>?

    var body: some View {
        VStack(spacing: 16) {
            // Phone icon
            Image(systemName: "iphone.gen2")
                .font(.system(size: 40))
                .foregroundStyle(.pink.gradient)
                .padding(.bottom, 4)

            // Phone number
            HStack(spacing: 8) {
                Text("+86")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .background(.quaternary, in: RoundedRectangle(cornerRadius: 8))

                TextField("手机号码".localized, text: $phone)
                    .textFieldStyle(.plain)
                    .font(.system(size: 14))
                    .padding(10)
                    .background(.quaternary, in: RoundedRectangle(cornerRadius: 8))
            }
            .padding(.horizontal, 30)

            // Captcha row
            HStack(spacing: 8) {
                TextField("验证码".localized, text: $captcha)
                    .textFieldStyle(.plain)
                    .font(.system(size: 14))
                    .padding(10)
                    .background(.quaternary, in: RoundedRectangle(cornerRadius: 8))

                Button {
                    Task { await sendCode() }
                } label: {
                    if isSendingCode {
                        ProgressView()
                            .controlSize(.small)
                            .frame(width: 90, height: 36)
                    } else {
                        Text(countdown > 0 ? "\(countdown)s" : "获取验证码".localized)
                            .font(.system(size: 13, weight: .medium))
                            .frame(width: 90, height: 36)
                    }
                }
                .buttonStyle(.bordered)
                .disabled(phone.count < 11 || countdown > 0 || isSendingCode)
            }
            .padding(.horizontal, 30)

            // Status message
            Text(status.displayText)
                .font(.caption)
                .foregroundStyle(status.isSuccess ? .green : .secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 30)

            // Login / Done button
            if status.isSuccess {
                Button("完成".localized) { dismiss() }
                    .buttonStyle(.borderedProminent)
                    .tint(.pink)
                    .controlSize(.large)
            } else {
                Button {
                    Task { await login() }
                } label: {
                    HStack(spacing: 6) {
                        if isLoggingIn {
                            ProgressView()
                                .controlSize(.small)
                        }
                        Text("登录".localized)
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 36)
                }
                .buttonStyle(.borderedProminent)
                .tint(.pink)
                .controlSize(.large)
                .padding(.horizontal, 30)
                .disabled(phone.count < 11 || captcha.count < 4 || isLoggingIn)
            }

            Button("取消".localized) {
                countdownTask?.cancel()
                dismiss()
            }
            .buttonStyle(.bordered)
            .controlSize(.small)

            Spacer()
        }
        .onDisappear {
            countdownTask?.cancel()
        }
    }

    private func sendCode() async {
        isSendingCode = true
        status = .sendingCode
        do {
            try await NetworkManager.shared.sendCaptcha(phone: phone)
            status = .codeSent(phone: phone)
            countdown = 60
            countdownTask?.cancel()
            countdownTask = Task {
                while countdown > 0, !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(1))
                    if !Task.isCancelled { countdown -= 1 }
                }
            }
        } catch {
            status = .sendCodeFailed(error: error.localizedDescription)
            AppLogger.network.error("发送验证码失败: \(error.localizedDescription, privacy: .public)")
        }
        isSendingCode = false
    }

    private func login() async {
        isLoggingIn = true
        status = .loggingIn
        do {
            let cookie = try await NetworkManager.shared.loginWithCaptcha(phone: phone, captcha: captcha)
            if cookie != nil {
                status = .success
                // 获取用户信息
                if let profile = try? await NetworkManager.shared.loginStatus() {
                    onSuccess?(profile)
                }
            } else {
                status = .invalidCaptcha
            }
        } catch {
            status = .loginFailed(error: error.localizedDescription)
            AppLogger.network.error("验证码登录失败: \(error.localizedDescription, privacy: .public)")
        }
        isLoggingIn = false
    }
}

#Preview {
    LoginView()
        .environment(ThemeManager.shared)
        .environment(LanguageManager.shared)
}
