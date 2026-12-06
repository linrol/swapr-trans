import SwiftUI
import AppKit
import ApplicationServices
import SwaprTransKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    /// One-time smooth migration for legacy ad-hoc (v1.0.6 and earlier) users upgrading to a
    /// persistent-certificate build (via in-app update, DMG drag, or Homebrew).
    /// Clears the stale cdhash-bound zombie TCC entry once so macOS can cleanly prompt for re-approval,
    /// after which all future releases signed with the same certificate retain Accessibility automatically.
    private func migrateLegacyAdHocAccessibilityIfNeeded() {
        let migratedKey = "swapr_trans_tcc_migrated_signed_cert"
        let defaults = UserDefaults.standard
        guard !defaults.bool(forKey: migratedKey) else { return }

        let bundlePath = Bundle.main.bundlePath
        guard bundlePath.hasSuffix(".app"),
              hasCertificateAuthority(bundlePath: bundlePath) else {
            return
        }

        let isExistingInstall =
            defaults.object(forKey: "swapr_trans_favorites_enabled") != nil ||
            defaults.object(forKey: "swapr_trans_enabled") != nil

        defaults.set(true, forKey: migratedKey)

        if isExistingInstall && !AXIsProcessTrusted() {
            let bundleId = Bundle.main.bundleIdentifier ?? "com.linrol.SwaprTrans"
            let reset = Process()
            reset.executableURL = URL(fileURLWithPath: "/usr/bin/tccutil")
            reset.arguments = ["reset", "Accessibility", bundleId]
            reset.standardOutput = Pipe()
            reset.standardError = Pipe()
            try? reset.run()
            reset.waitUntilExit()

            let promptKey = "AXTrustedCheckOptionPrompt" as CFString
            let options = [promptKey: true] as CFDictionary
            _ = AXIsProcessTrustedWithOptions(options)
        }
    }

    private func hasCertificateAuthority(bundlePath: String) -> Bool {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/codesign")
        process.arguments = ["-dvv", bundlePath]
        let stderrPipe = Pipe()
        process.standardOutput = Pipe()
        process.standardError = stderrPipe
        do {
            try process.run()
            process.waitUntilExit()
            let output = String(data: stderrPipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
            return output.contains("Authority=")
        } catch {
            return false
        }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Run as an accessory app: no Dock icon, stays in the menu bar
        NSApp.setActivationPolicy(.accessory)
        ProcessInfo.processInfo.disableAutomaticTermination("SwaprTrans MenuBar Daemon")
        ProcessInfo.processInfo.disableSuddenTermination()

        // Must run before setting first-launch UserDefaults keys below
        migrateLegacyAdHocAccessibilityIfNeeded()

        // Enable favorites by default for standalone SwaprTrans menu bar app
        if UserDefaults.standard.object(forKey: "swapr_trans_favorites_enabled") == nil {
            SwaprTransConfig.shared.isFavoritesEnabled = true
        }

        // Enable Pro feature system by default for standalone SwaprTrans menu bar app
        if UserDefaults.standard.object(forKey: "swapr_trans_pro_enabled") == nil {
            SwaprTransConfig.shared.isProFeatureEnabled = true
        }

        // Configure Creem Pro License SDK
        CreemLicenseManager.shared.configure(
            CreemLicenseConfig(
                appName: "SwaprTrans",
                productId: "prod_4DbzRAS3zGQqIxCufT244M",
                purchaseURL: URL(string: "https://www.creem.io/payment/prod_4DbzRAS3zGQqIxCufT244M")!,
                displayPrice: "$6.99",
                proxyBaseURL: URL(string: "https://mac-license.linrol.workers.dev")!,
                storageKey: "swapr_trans_license_info",
                features: [
                    ProFeatureItem(icon: "star.fill", color: .yellow, title: "原生生词本与毫秒检索", subtitle: "基于系统内置 SQLite3 事务存储，零延迟极速搜索"),
                    ProFeatureItem(icon: "square.and.arrow.up.fill", color: .blue, title: "多格式数据导出", subtitle: "一键导出 CSV / JSON，无缝导入 Anki 或欧路词典"),
                    ProFeatureItem(icon: "macbook.and.iphone", color: .purple, title: "多台 Mac 授权与灵活换机", subtitle: "支持多台设备绑定与随时解绑迁移，一次买断终生更新")
                ]
            )
        )

        // Silent background validation for Pro license
        Task {
            await CreemLicenseManager.shared.validateInBackground()
        }

        UpdateManager.shared.startBackgroundCheck()
    }
}

@main
struct SwaprTransApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    @StateObject private var config = SwaprTransConfig.shared

    var body: some Scene {
        MenuBarExtra {
            StandaloneMenuBarPopup()
        } label: {
            if config.isEnabled && config.hasAccessibilityPermission {
                Image(systemName: "translate")
            } else {
                Image(systemName: "translate")
                    .symbolRenderingMode(.palette)
                    .foregroundStyle(.secondary)
            }
        }
        .menuBarExtraStyle(.window)
    }
}
