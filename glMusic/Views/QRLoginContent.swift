import SwiftUI
import AppKit
import ImageIO
import os

struct QRLoginContent: View {
    var onSuccess: ((UserProfile) -> Void)?
    var dismiss: DismissAction

    @State private var qrKey = ""
    @State private var qrImage: NSImage?
    @State private var status: QRLoginStatus = .generating
    @State private var qrExpired = false
    @State private var loginSuccess = false
    @State private var pollingTask: Task<Void, Never>?

    var body: some View {
        VStack(spacing: 16) {
            // QR Code
            ZStack {
                RoundedRectangle(cornerRadius: 12)
                    .fill(.quaternary)
                    .frame(width: 200, height: 200)

                if let img = qrImage {
                    Image(nsImage: img)
                        .resizable()
                        .interpolation(.none)
                        .frame(width: 180, height: 180)
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                        .opacity(qrExpired ? 0.3 : 1.0)

                    if qrExpired {
                        VStack(spacing: 6) {
                            Image(systemName: "arrow.clockwise")
                                .font(.title2)
                                .foregroundStyle(.white)
                            Text("已过期".localized)
                                .font(.caption.bold())
                                .foregroundStyle(.white)
                        }
                        .padding(10)
                        .background(.black.opacity(0.6), in: RoundedRectangle(cornerRadius: 8))
                    }
                } else if !loginSuccess {
                    ProgressView()
                        .controlSize(.large)
                }

                if loginSuccess {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 50))
                        .foregroundStyle(.green)
                        .background(.white, in: Circle())
                }
            }

            Text(status.displayText)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)

            HStack(spacing: 14) {
                if loginSuccess {
                    Button("完成".localized) { dismiss() }
                        .buttonStyle(.borderedProminent)
                        .tint(.pink)
                } else {
                    Button("刷新二维码".localized) {
                        Task { await generateQR() }
                    }
                    .buttonStyle(.bordered)
                    .disabled(!qrExpired && qrImage != nil)

                    Button("取消".localized) {
                        pollingTask?.cancel()
                        dismiss()
                    }
                    .buttonStyle(.bordered)
                }
            }
            .padding(.top, 4)

            Spacer()
        }
        .task {
            await generateQR()
        }
        .onDisappear {
            pollingTask?.cancel()
        }
    }

    private func generateQR() async {
        qrImage = nil
        qrExpired = false
        loginSuccess = false
        status = .generating
        pollingTask?.cancel()

        do {
            let key = try await NetworkManager.shared.getQRKey()
            qrKey = key

            let base64Str = try await NetworkManager.shared.createQR(key: key)
            let cgImage = await Task.detached(priority: .userInitiated) { () -> CGImage? in
                let cleaned = base64Str
                    .replacingOccurrences(of: "data:image/png;base64,", with: "")
                    .replacingOccurrences(of: "data:image/jpeg;base64,", with: "")
                guard let data = Data(base64Encoded: cleaned),
                      let source = CGImageSourceCreateWithData(data as CFData, nil) else {
                    return nil
                }
                let options: [CFString: Any] = [kCGImageSourceShouldCacheImmediately: true]
                return CGImageSourceCreateImageAtIndex(source, 0, options as CFDictionary)
            }.value

            if let cgImage {
                qrImage = NSImage(
                    cgImage: cgImage,
                    size: NSSize(width: cgImage.width, height: cgImage.height)
                )
            }

            status = .scanPrompt
            pollingTask = Task { await pollStatus() }
        } catch {
            status = .failure("生成二维码失败，请检查 API 服务是否运行")
            AppLogger.network.error("QR 生成失败: \(error.localizedDescription, privacy: .public)")
        }
    }

    private func pollStatus() async {
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled else { return }

            do {
                let result = try await NetworkManager.shared.checkQR(key: qrKey)

                switch result.code {
                case 800:
                    status = .expired
                    qrExpired = true
                    return
                case 801:
                    status = .scanPrompt
                case 802:
                    status = .scanned
                case 803:
                    if let cookie = result.cookie {
                        NetworkManager.shared.cookie = cookie
                    }
                    status = .success
                    loginSuccess = true

                    if let profile = try? await NetworkManager.shared.loginStatus() {
                        onSuccess?(profile)
                    }
                    return
                default:
                    break
                }
            } catch {
                // polling error ignored
            }
        }
    }
}

// MARK: - SMS Captcha Login

enum SMSLoginStatus {
    case idle
    case sendingCode
    case codeSent(phone: String)
    case sendCodeFailed(error: String)
    case loggingIn
    case success
    case invalidCaptcha
    case loginFailed(error: String)

    var displayText: String {
        switch self {
        case .idle:
            return "输入手机号获取验证码".localized
        case .sendingCode:
            return "正在发送验证码...".localized
        case .codeSent(let phone):
            return "验证码已发送到 %@".localized(with: phone)
        case .sendCodeFailed(let err):
            return "发送验证码失败: %@".localized(with: err)
        case .loggingIn:
            return "正在登录...".localized
        case .success:
            return "登录成功！".localized
        case .invalidCaptcha:
            return "登录失败，请检查验证码是否正确".localized
        case .loginFailed(let err):
            return "登录失败: %@".localized(with: err)
        }
    }

    var isSuccess: Bool {
        if case .success = self { return true }
        return false
    }
}

