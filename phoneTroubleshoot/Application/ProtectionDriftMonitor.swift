//
//  ProtectionDriftMonitor.swift
//  phoneTroubleshoot
//
//  "Drift repair": notices when a protection that used to be ON has been switched OFF and
//  surfaces an amber banner with a one-tap fix. iOS apps can't silently re-enable system
//  settings or permissions, so the honest repair action is a deep-link to the exact
//  Settings page plus plain language about what broke.
//
//  Two kinds of drift are tracked:
//  - Security signals (passcode, biometrics, integrity): compared against the LAST visit.
//    These are one-shot alerts — the Security Checkup below carries the persistent state.
//  - Feature permissions (Photos, microphone): compared against the best state ever seen.
//    If the user granted access once and it's off now, the item stays until re-enabled.
//

import SwiftUI
import Photos
import AVFoundation

// MARK: - Snapshot

/// What we knew about the device's protections at a point in time.
struct ProtectionSnapshot: Codable, Equatable {
    var hasPasscode: Bool
    var hasBiometrics: Bool
    var tampered: Bool
    /// High-water marks: true once the user has EVER granted the permission.
    var everPhotosGranted: Bool
    var everMicGranted: Bool
    var date: Date
}

// MARK: - Pure drift detection

nonisolated enum ProtectionDrift {

    struct Item: Identifiable, Equatable {
        let id: String
        let title: String
        let detail: String
        let canOpenSettings: Bool
    }

    /// Current observed state used for detection.
    struct Observation {
        let hasPasscode: Bool
        let hasBiometrics: Bool
        let biometryName: String
        let tampered: Bool
        /// nil = permission not determined yet (never nag about something never granted).
        let photosGranted: Bool?
        let micGranted: Bool?
    }

    /// Compares the current observation against the previous snapshot.
    /// A nil `previous` is the first run — that visit only establishes the baseline.
    static func detect(previous: ProtectionSnapshot?, current: Observation) -> [Item] {
        guard let previous else { return [] }
        var items: [Item] = []

        if previous.hasPasscode && !current.hasPasscode {
            items.append(Item(
                id: "passcode",
                title: "Your passcode was turned off",
                detail: "Anyone who picks up your phone can open it. Turn the passcode back on.",
                canOpenSettings: true))
        }

        if previous.hasBiometrics && !current.hasBiometrics {
            items.append(Item(
                id: "biometrics",
                title: "\(current.biometryName) was turned off",
                detail: "Unlocking is less secure without it. Set it up again in Settings.",
                canOpenSettings: true))
        }

        if !previous.tampered && current.tampered {
            items.append(Item(
                id: "integrity",
                title: "Device integrity changed",
                detail: "Signs of tampering (jailbreak) appeared since your last check.",
                canOpenSettings: false))
        }

        if previous.everPhotosGranted && current.photosGranted == false {
            items.append(Item(
                id: "photos",
                title: "Photos access was switched off",
                detail: "Clean Up can't find large videos or duplicates without it.",
                canOpenSettings: true))
        }

        if previous.everMicGranted && current.micGranted == false {
            items.append(Item(
                id: "microphone",
                title: "Microphone access was switched off",
                detail: "Voice input on the Fix tab won't work without it.",
                canOpenSettings: true))
        }

        return items
    }

    /// Builds the snapshot to persist after a visit, carrying permission
    /// high-water marks forward (they never go back down).
    static func nextSnapshot(previous: ProtectionSnapshot?,
                             current: Observation,
                             date: Date = Date()) -> ProtectionSnapshot {
        ProtectionSnapshot(
            hasPasscode: current.hasPasscode,
            hasBiometrics: current.hasBiometrics,
            tampered: current.tampered,
            everPhotosGranted: (previous?.everPhotosGranted ?? false) || (current.photosGranted == true),
            everMicGranted: (previous?.everMicGranted ?? false) || (current.micGranted == true),
            date: date)
    }
}

// MARK: - Gathering + persistence

@MainActor
enum ProtectionDriftMonitor {
    private static let storeKey = "protection.snapshot.v1"

    static func loadSnapshot() -> ProtectionSnapshot? {
        guard let data = UserDefaults.standard.data(forKey: storeKey) else { return nil }
        return try? JSONDecoder().decode(ProtectionSnapshot.self, from: data)
    }

    static func save(_ snapshot: ProtectionSnapshot) {
        if let data = try? JSONEncoder().encode(snapshot) {
            UserDefaults.standard.set(data, forKey: storeKey)
        }
    }

    /// Reads the real device state (no permission prompts are triggered).
    static func observe(signals: SecurityCheckup.Signals) -> ProtectionDrift.Observation {
        let photos: Bool?
        switch PHPhotoLibrary.authorizationStatus(for: .readWrite) {
        case .authorized, .limited: photos = true
        case .denied, .restricted: photos = false
        default: photos = nil
        }

        let mic: Bool?
        if #available(iOS 17.0, *) {
            switch AVAudioApplication.shared.recordPermission {
            case .granted: mic = true
            case .denied: mic = false
            default: mic = nil
            }
        } else {
            switch AVAudioSession.sharedInstance().recordPermission {
            case .granted: mic = true
            case .denied: mic = false
            default: mic = nil
            }
        }

        return ProtectionDrift.Observation(
            hasPasscode: signals.hasPasscode,
            hasBiometrics: signals.hasBiometrics,
            biometryName: signals.biometryName,
            tampered: signals.tampered,
            photosGranted: photos,
            micGranted: mic)
    }

    /// One call per Safety-tab visit: detect drift, persist the new baseline, return items.
    static func check(signals: SecurityCheckup.Signals) -> [ProtectionDrift.Item] {
        let previous = loadSnapshot()
        let current = observe(signals: signals)
        let items = ProtectionDrift.detect(previous: previous, current: current)
        save(ProtectionDrift.nextSnapshot(previous: previous, current: current))
        return items
    }
}

// MARK: - Banner view

struct ProtectionDriftBanner: View {
    let items: [ProtectionDrift.Item]

    var body: some View {
        VStack(alignment: .leading, spacing: AppTheme.standardPadding) {
            Label("Protection changed", systemImage: "exclamationmark.triangle.fill")
                .font(AppTheme.bodyFont.weight(.semibold))
                .foregroundStyle(.orange)

            ForEach(items) { item in
                VStack(alignment: .leading, spacing: 4) {
                    Text(item.title)
                        .font(AppTheme.bodyFont)
                        .foregroundStyle(.primary)
                    Text(item.detail)
                        .font(AppTheme.captionFont)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    if item.canOpenSettings {
                        Button("Open Settings") {
                            if let url = URL(string: UIApplication.openSettingsURLString) {
                                UIApplication.shared.open(url)
                            }
                        }
                        .font(AppTheme.captionFont.weight(.medium))
                        .padding(.top, 2)
                    }
                }
                if item.id != items.last?.id { Divider() }
            }
        }
        .padding(AppTheme.standardPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: AppTheme.cornerRadius)
                .fill(Color.orange.opacity(0.12))
        )
        .overlay(
            RoundedRectangle(cornerRadius: AppTheme.cornerRadius)
                .stroke(Color.orange.opacity(0.4), lineWidth: 1)
        )
    }
}
