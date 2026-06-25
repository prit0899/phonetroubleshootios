//
//  SafetyView.swift
//  phoneTroubleshoot
//
//  Action-based "Safety" tab: a real Wi-Fi speed test, the current connection / VPN status,
//  and a real device security checkup (passcode, biometrics, integrity, OS).
//
//  iOS reality: there is no API to scan other apps for "viruses", and a real VPN needs a
//  paid VPN service + special entitlement. So instead of a fake antivirus, this runs a
//  genuine checkup of the device's own security settings — what reputable iOS apps do.
//

import SwiftUI
import Network
import LocalAuthentication

// MARK: - Network helpers

private nonisolated final class OnceFlag {
    private let lock = NSLock()
    private var fired = false
    func tryFire() -> Bool { lock.lock(); defer { lock.unlock() }; if fired { return false }; fired = true; return true }
}

nonisolated enum NetworkStatus {
    static func current() async -> (type: String, isVPN: Bool) {
        await withCheckedContinuation { cont in
            let monitor = NWPathMonitor()
            let once = OnceFlag()
            monitor.pathUpdateHandler = { path in
                guard once.tryFire() else { return }
                let type: String
                if path.usesInterfaceType(.wifi) { type = "Wi-Fi" }
                else if path.usesInterfaceType(.cellular) { type = "Cellular" }
                else if path.usesInterfaceType(.wiredEthernet) { type = "Ethernet" }
                else { type = path.status == .satisfied ? "Connected" : "Offline" }
                monitor.cancel()
                cont.resume(returning: (type, isVPNActive()))
            }
            monitor.start(queue: DispatchQueue(label: "net.path.monitor"))
        }
    }

    /// Heuristic VPN detection via the system's scoped proxy interfaces.
    static func isVPNActive() -> Bool {
        guard let settings = CFNetworkCopySystemProxySettings()?.takeRetainedValue() as? [String: Any],
              let scoped = settings["__SCOPED__"] as? [String: Any] else { return false }
        let vpnPrefixes = ["tap", "tun", "ppp", "ipsec", "utun"]
        return scoped.keys.contains { key in
            vpnPrefixes.contains { key.lowercased().hasPrefix($0) }
        }
    }
}

enum SpeedTest {
    /// Downloads a fixed payload from Cloudflare's public speed endpoint and returns Mbps.
    static func run(bytes: Int = 10_000_000) async -> Double? {
        guard let url = URL(string: "https://speed.cloudflare.com/__down?bytes=\(bytes)") else { return nil }
        var request = URLRequest(url: url)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        let start = Date()
        do {
            let (data, _) = try await URLSession.shared.data(for: request)
            let seconds = Date().timeIntervalSince(start)
            guard seconds > 0 else { return nil }
            return (Double(data.count) * 8 / seconds) / 1_000_000
        } catch {
            return nil
        }
    }

    /// Plain-language quality label for a measured Mbps value.
    static func quality(_ mbps: Double) -> String {
        switch mbps {
        case 25...: return "Great"
        case 5..<25: return "Okay"
        default: return "Slow"
        }
    }
}

// MARK: - Security checkup

struct SecurityResult: Identifiable {
    let id = UUID()
    let title: String
    let passed: Bool
    let detail: String
    let canOpenSettings: Bool
}

enum SecurityCheckup {
    /// Gathers the real device signals, then builds the result list via the pure `evaluate`.
    static func run() -> [SecurityResult] {
        let ctx = LAContext()
        let hasPasscode = ctx.canEvaluatePolicy(.deviceOwnerAuthentication, error: nil)

        let bioCtx = LAContext()
        let hasBio = bioCtx.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil)
        let bioName = bioCtx.biometryType == .faceID ? "Face ID"
            : bioCtx.biometryType == .touchID ? "Touch ID" : "Biometrics"

        let v = ProcessInfo.processInfo.operatingSystemVersion
        let osVersion = "\(v.majorVersion).\(v.minorVersion)"

        return evaluate(hasPasscode: hasPasscode,
                        hasBiometrics: hasBio,
                        biometryName: bioName,
                        tampered: isDeviceTampered(),
                        osVersion: osVersion)
    }

    /// 0–100 security score from the gathered signals (pure, testable).
    /// Weights: device integrity 40, passcode 40, biometrics 20. The OS-version check is
    /// informational and doesn't affect the score.
    static func score(hasPasscode: Bool, hasBiometrics: Bool, tampered: Bool) -> Int {
        (hasPasscode ? 40 : 0) + (hasBiometrics ? 20 : 0) + (tampered ? 0 : 40)
    }

    /// Plain-language label for a score.
    static func scoreLabel(_ score: Int) -> String {
        switch score {
        case 90...: return "Protected"
        case 60..<90: return "Mostly protected"
        default: return "Needs attention"
        }
    }

    /// The raw device-security signals, gathered once.
    struct Signals {
        let hasPasscode: Bool
        let hasBiometrics: Bool
        let biometryName: String
        let tampered: Bool
        let osVersion: String
    }

    static func currentSignals() -> Signals {
        let ctx = LAContext()
        let hasPasscode = ctx.canEvaluatePolicy(.deviceOwnerAuthentication, error: nil)

        let bioCtx = LAContext()
        let hasBio = bioCtx.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil)
        let bioName = bioCtx.biometryType == .faceID ? "Face ID"
            : bioCtx.biometryType == .touchID ? "Touch ID" : "Biometrics"

        let v = ProcessInfo.processInfo.operatingSystemVersion
        return Signals(hasPasscode: hasPasscode, hasBiometrics: hasBio, biometryName: bioName,
                       tampered: isDeviceTampered(), osVersion: "\(v.majorVersion).\(v.minorVersion)")
    }

    /// Runs the real device checks once and returns both the result list and the score.
    static func runWithScore() -> (results: [SecurityResult], score: Int, signals: Signals) {
        let s = currentSignals()
        let results = evaluate(hasPasscode: s.hasPasscode, hasBiometrics: s.hasBiometrics,
                               biometryName: s.biometryName, tampered: s.tampered,
                               osVersion: s.osVersion)
        return (results,
                score(hasPasscode: s.hasPasscode, hasBiometrics: s.hasBiometrics, tampered: s.tampered),
                s)
    }

    /// Pure result-building from gathered signals (testable without device APIs).
    static func evaluate(hasPasscode: Bool,
                         hasBiometrics: Bool,
                         biometryName: String,
                         tampered: Bool,
                         osVersion: String) -> [SecurityResult] {
        [
            SecurityResult(
                title: "Lock screen passcode",
                passed: hasPasscode,
                detail: hasPasscode ? "A passcode is set." : "No passcode set — turn one on to protect your phone.",
                canOpenSettings: !hasPasscode),
            SecurityResult(
                title: biometryName,
                passed: hasBiometrics,
                detail: hasBiometrics ? "\(biometryName) is set up." : "Not set up — adds a fast, secure unlock.",
                canOpenSettings: !hasBiometrics),
            SecurityResult(
                title: "Device integrity",
                passed: !tampered,
                detail: tampered ? "Signs of tampering (jailbreak) detected." : "No tampering detected.",
                canOpenSettings: false),
            SecurityResult(
                title: "Software updates",
                passed: true,
                detail: "Running iOS \(osVersion). Keep automatic updates on for the latest fixes.",
                canOpenSettings: false),
        ]
    }

    private static func isDeviceTampered() -> Bool {
        #if targetEnvironment(simulator)
        return false
        #else
        let suspectPaths = ["/Applications/Cydia.app", "/usr/sbin/sshd", "/bin/bash", "/etc/apt", "/private/var/lib/apt/"]
        if suspectPaths.contains(where: { FileManager.default.fileExists(atPath: $0) }) { return true }
        // Can we write outside our sandbox? On a stock device this always fails.
        let probe = "/private/.integrity_probe"
        do {
            try "x".write(toFile: probe, atomically: true, encoding: .utf8)
            try? FileManager.default.removeItem(atPath: probe)
            return true
        } catch {
            return false
        }
        #endif
    }
}

// MARK: - Safety screen

struct SafetyView: View {
    @State private var connectionType: String?
    @State private var isVPN = false
    @State private var speedMbps: Double?
    @State private var testingSpeed = false

    @State private var checkResults: [SecurityResult] = []
    @State private var hasRunCheckup = false
    @State private var securityScore: Int = 0
    @State private var driftItems: [ProtectionDrift.Item] = []

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: AppTheme.largePadding) {
                    if !driftItems.isEmpty {
                        ProtectionDriftBanner(items: driftItems)
                    }
                    scoreCard
                    scamAnalyzerCard
                    connectionCard
                    securityCard
                }
                .padding(AppTheme.standardPadding)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Safety")
            .task {
                runCheckup()
                let net = await NetworkStatus.current()
                connectionType = net.type
                isVPN = net.isVPN
            }
        }
    }

    private func runCheckup() {
        let outcome = SecurityCheckup.runWithScore()
        checkResults = outcome.results
        securityScore = outcome.score
        hasRunCheckup = true
        driftItems = ProtectionDriftMonitor.check(signals: outcome.signals)
    }

    // MARK: Security score

    private var scoreColor: Color {
        switch securityScore {
        case 90...: return .green
        case 60..<90: return .orange
        default: return .red
        }
    }

    private var scoreCard: some View {
        VStack(spacing: AppTheme.standardPadding) {
            ZStack {
                Circle()
                    .stroke(Color(.systemGray5), lineWidth: 16)
                Circle()
                    .trim(from: 0, to: hasRunCheckup ? CGFloat(securityScore) / 100 : 0)
                    .stroke(
                        LinearGradient(colors: [scoreColor, scoreColor.opacity(0.55)],
                                       startPoint: .top, endPoint: .bottom),
                        style: StrokeStyle(lineWidth: 16, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .shadow(color: scoreColor.opacity(0.45), radius: 10)
                    .animation(.easeOut(duration: 0.8), value: securityScore)
                VStack(spacing: 2) {
                    Text("\(securityScore)")
                        .font(.system(size: 54, weight: .heavy, design: .rounded))
                        .foregroundStyle(scoreColor)
                        .contentTransition(.numericText())
                    Text("of 100")
                        .font(AppTheme.captionFont)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(width: 175, height: 175)
            .padding(.top, 6)
            .accessibilityLabel("Security score \(securityScore) of 100")

            Text(SecurityCheckup.scoreLabel(securityScore))
                .font(AppTheme.headingFont)
                .foregroundStyle(scoreColor)

            if securityScore < 100 {
                Text("See the checkup below for what to fix.")
                    .font(AppTheme.captionFont)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity)
        .cardStyle()
    }

    // MARK: Scam analyzer entry

    private var scamAnalyzerCard: some View {
        NavigationLink {
            ScamAnalyzerView()
        } label: {
            HStack(spacing: 14) {
                IconBadge(systemName: "exclamationmark.shield.fill", color: .orange)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Is this a scam?")
                        .font(AppTheme.bodyFont)
                        .foregroundStyle(.primary)
                    Text("Paste a suspicious message or link and I'll check it")
                        .font(AppTheme.captionFont)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .foregroundStyle(.tertiary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardStyle()
    }

    // MARK: Connection + speed

    private var connectionCard: some View {
        VStack(alignment: .leading, spacing: AppTheme.standardPadding) {
            Text("Internet")
                .font(AppTheme.headingFont)

            HStack {
                Label(connectionType ?? "Checking…", systemImage: "wifi")
                Spacer()
                Label(isVPN ? "VPN on" : "No VPN", systemImage: isVPN ? "lock.shield.fill" : "lock.shield")
                    .foregroundStyle(isVPN ? .green : .secondary)
            }
            .font(AppTheme.captionFont)

            if let speedMbps {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(String(format: "%.0f", speedMbps))
                        .font(.system(size: 44, weight: .bold))
                    Text("Mbps")
                        .font(AppTheme.bodyFont).foregroundStyle(.secondary)
                    Spacer()
                    Text(SpeedTest.quality(speedMbps))
                        .font(AppTheme.captionFont)
                        .foregroundStyle(speedMbps >= 25 ? .green : speedMbps >= 5 ? .orange : .red)
                }
            }

            Button {
                runSpeedTest()
            } label: {
                HStack {
                    if testingSpeed { ProgressView().tint(.white) }
                    Text(testingSpeed ? "Testing…" : (speedMbps == nil ? "Test my speed" : "Test again"))
                }
            }
            .primaryButtonStyle(isEnabled: !testingSpeed)
            .disabled(testingSpeed)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardStyle()
    }

    private func runSpeedTest() {
        testingSpeed = true
        speedMbps = nil
        Task {
            let result = await SpeedTest.run()
            let net = await NetworkStatus.current()
            connectionType = net.type
            isVPN = net.isVPN
            speedMbps = result
            testingSpeed = false
        }
    }

    // MARK: Security checkup

    private var securityCard: some View {
        VStack(alignment: .leading, spacing: AppTheme.standardPadding) {
            HStack {
                Text("Security checkup").font(AppTheme.headingFont)
                Spacer()
                if hasRunCheckup {
                    let passed = checkResults.filter(\.passed).count
                    Text("\(passed)/\(checkResults.count)")
                        .font(AppTheme.bodyFont.weight(.bold))
                        .foregroundStyle(passed == checkResults.count ? .green : .orange)
                }
            }

            if hasRunCheckup {
                ForEach(checkResults) { result in
                    HStack(alignment: .top, spacing: 12) {
                        Image(systemName: result.passed ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                            .font(.title2)
                            .foregroundStyle(result.passed ? .green : .orange)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(result.title).font(AppTheme.bodyFont)
                            Text(result.detail).font(AppTheme.captionFont).foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                            if !result.passed && result.canOpenSettings {
                                Button("Open Settings") {
                                    if let url = URL(string: UIApplication.openSettingsURLString) {
                                        UIApplication.shared.open(url)
                                    }
                                }
                                .font(AppTheme.captionFont)
                                .padding(.top, 2)
                            }
                        }
                        Spacer()
                    }
                    .padding(.vertical, 4)
                    if result.id != checkResults.last?.id { Divider() }
                }
            } else {
                Text("Check that your phone's protections are switched on.")
                    .font(AppTheme.captionFont).foregroundStyle(.secondary)
            }

            Button {
                runCheckup()
            } label: {
                Text(hasRunCheckup ? "Run checkup again" : "Run checkup")
                    .frame(maxWidth: .infinity)
            }
            .primaryButtonStyle()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardStyle()
    }
}
