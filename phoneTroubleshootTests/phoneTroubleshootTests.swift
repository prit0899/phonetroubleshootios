//
//  phoneTroubleshootTests.swift
//  phoneTroubleshootTests
//
//  Created by prit on 14/05/26.
//
//  These tests cover the app's pure, deterministic logic: the JSON contract with
//  the backend, the iOS step-filtering rules, support-link resolution, and stats
//  formatting. UI, speech, networking and SQLite are intentionally NOT unit-tested
//  here — they depend on simulator services and belong in integration/UI tests.
//

import Testing
import Foundation
@testable import phoneTroubleshoot

// MARK: - DiagnoseResponse decoding (the backend contract)

@MainActor
@Suite("DiagnoseResponse decoding")
struct DiagnoseDecodingTests {

    /// A representative `/diagnose` payload using the backend's snake_case keys.
    private let json = """
    {
      "predicted_intent": "no_internet",
      "confidence": 0.97,
      "needs_clarification": false,
      "symptom": {
        "id": "no_internet",
        "classifier_intent": "NO_INTERNET",
        "causes": [
          {
            "cause": "airplane_mode",
            "action_type": "guide",
            "build_phase": 1,
            "check": "Is airplane mode on?",
            "steps": { "ios": ["Open Control Center", "Turn off airplane mode"] },
            "verify": "Does a page load now?",
            "message": null,
            "os": ["ios"]
          },
          {
            "cause": "android_quirk",
            "action_type": "guide",
            "build_phase": 1,
            "steps": { "android": ["Android only step"] },
            "os": ["android"]
          }
        ],
        "fallback": {
          "action_type": "escalate",
          "message": "Contact your carrier.",
          "link_lookup": "carrier_support_by_region"
        }
      },
      "alternatives": []
    }
    """

    private func decoded() throws -> DiagnoseResponse {
        try JSONDecoder().decode(DiagnoseResponse.self, from: Data(json.utf8))
    }

    @Test("Maps snake_case keys onto the model")
    func mapsTopLevelFields() throws {
        let response = try decoded()
        #expect(response.predictedIntent == "no_internet")
        #expect(response.confidence == 0.97)
        #expect(response.needsClarification == false)
        #expect(response.symptom?.classifierIntent == "NO_INTERNET")
        #expect(response.symptom?.causes.count == 2)
    }

    @Test("Decodes the escalation fallback and its link lookup")
    func decodesFallback() throws {
        let fallback = try #require(try decoded().symptom?.fallback)
        #expect(fallback.actionType == "escalate")
        #expect(fallback.linkLookup == "carrier_support_by_region")
    }

    @Test("Optional fields tolerate missing JSON keys")
    func optionalFieldsAreOptional() throws {
        let android = try #require(try decoded().symptom?.causes.last)
        #expect(android.check == nil)
        #expect(android.verify == nil)
        #expect(android.message == nil)
    }
}

// MARK: - Cause iOS filtering rules

@MainActor
@Suite("Cause iOS rules")
struct CauseFilteringTests {

    private func makeCause(os: [String]?, steps: [String: [String]]?) -> Cause {
        Cause(cause: "c", actionType: "guide", buildPhase: 1,
              check: nil, steps: steps, verify: nil, message: nil, os: os)
    }

    @Test("A nil `os` list applies to every platform, including iOS")
    func nilOSAppliesToiOS() {
        #expect(makeCause(os: nil, steps: nil).appliesToiOS == true)
    }

    @Test("An explicit iOS entry applies; an Android-only entry does not")
    func explicitOSIsRespected() {
        #expect(makeCause(os: ["ios"], steps: nil).appliesToiOS == true)
        #expect(makeCause(os: ["android"], steps: nil).appliesToiOS == false)
        #expect(makeCause(os: ["android", "ios"], steps: nil).appliesToiOS == true)
    }

    @Test("iosSteps returns the iOS bucket, or empty when absent")
    func iosStepsSelectsCorrectBucket() {
        let withIOS = makeCause(os: ["ios"], steps: ["ios": ["A", "B"], "android": ["X"]])
        #expect(withIOS.iosSteps == ["A", "B"])

        let androidOnly = makeCause(os: ["android"], steps: ["android": ["X"]])
        #expect(androidOnly.iosSteps.isEmpty)
    }
}

// MARK: - Support link resolution

@MainActor
@Suite("LinkLookupResolver")
struct LinkLookupResolverTests {

    @Test("A known key resolves to its mapped URL")
    func knownKeyResolves() {
        let url = LinkLookupResolver.resolveURL(for: "account_recovery_by_os_and_region")
        #expect(url.absoluteString == "https://iforgot.apple.com")
        #expect(LinkLookupResolver.isSupported("account_recovery_by_os_and_region"))
    }

    @Test("An unknown key falls back to Apple Support and is reported unsupported")
    func unknownKeyFallsBack() {
        let url = LinkLookupResolver.resolveURL(for: "totally_made_up_key")
        #expect(url.absoluteString == "https://support.apple.com")
        #expect(LinkLookupResolver.isSupported("totally_made_up_key") == false)
    }
}

// MARK: - Stats formatting

@MainActor
@Suite("QueryStats formatting")
struct QueryStatsTests {

    @Test("Success rate is rendered as a one-decimal percentage")
    func formatsSuccessRate() {
        let stats = QueryStats(totalQueries: 10, successfulQueries: 7,
                               averageConfidence: 0.834, successRate: 0.7)
        #expect(stats.formattedSuccessRate == "70.0%")
        #expect(stats.formattedAverageConfidence == "83.4%")
    }

    @Test("A missing average confidence renders as N/A")
    func missingConfidenceIsNA() {
        let stats = QueryStats(totalQueries: 0, successfulQueries: 0,
                               averageConfidence: nil, successRate: 0)
        #expect(stats.formattedAverageConfidence == "N/A")
    }
}

// MARK: - Storage breakdown math (Clean Up tab)

@MainActor
@Suite("StorageBreakdown math")
struct StorageBreakdownTests {

    @Test("used and other are derived from the measured parts")
    func derivesUsedAndOther() {
        let b = StorageBreakdown(total: 100, free: 40, thisApp: 10,
                                 photos: 20, videos: 5, photosKnown: true)
        #expect(b.used == 60)
        #expect(b.other == 25)   // 60 used − 10 app − 20 photos − 5 videos
    }

    @Test("other never goes negative when measured parts exceed used")
    func otherClampsToZero() {
        let b = StorageBreakdown(total: 100, free: 90, thisApp: 8,
                                 photos: 20, videos: 0, photosKnown: true)
        #expect(b.used == 10)
        #expect(b.other == 0)    // 10 used − 28 measured would be negative → clamped
    }
}

// MARK: - Diagnose route classification (Evaluation harness)

@MainActor
@Suite("DiagnoseRoute")
struct DiagnoseRouteTests {

    @Test("confidence of exactly 1.0 is a keyword hit")
    func exactlyOneIsKeyword() {
        #expect(DiagnoseRoute.classify(confidence: 1.0) == "keyword")
    }

    @Test("any other confidence (or nil) is the classifier")
    func otherwiseClassifier() {
        #expect(DiagnoseRoute.classify(confidence: 0.999) == "classifier")
        #expect(DiagnoseRoute.classify(confidence: 0.0) == "classifier")
        #expect(DiagnoseRoute.classify(confidence: nil) == "classifier")
    }
}

// MARK: - Duplicate photo grouping (Clean Up tab)

@MainActor
@Suite("PhotoDuplicateFinder")
struct PhotoDuplicateFinderTests {
    typealias Item = PhotoDuplicateFinder.Item

    @Test("identical dimensions and byte size are grouped as duplicates")
    func groupsExactMatches() {
        let groups = PhotoDuplicateFinder.groups(from: [
            Item(id: "a", width: 4032, height: 3024, size: 2_000_000),
            Item(id: "b", width: 4032, height: 3024, size: 2_000_000),
            Item(id: "c", width: 1080, height: 1080, size: 500_000),
        ])
        #expect(groups.count == 1)
        #expect(Set(groups[0]) == ["a", "b"])
    }

    @Test("same dimensions but different byte size are not duplicates")
    func differentSizeNotGrouped() {
        let groups = PhotoDuplicateFinder.groups(from: [
            Item(id: "a", width: 1000, height: 1000, size: 100),
            Item(id: "b", width: 1000, height: 1000, size: 200),
        ])
        #expect(groups.isEmpty)
    }

    @Test("handles multiple groups and ignores singletons")
    func multipleGroups() {
        let groups = PhotoDuplicateFinder.groups(from: [
            Item(id: "a", width: 10, height: 10, size: 1),
            Item(id: "b", width: 10, height: 10, size: 1),
            Item(id: "c", width: 10, height: 10, size: 1),
            Item(id: "d", width: 20, height: 20, size: 2),
            Item(id: "e", width: 20, height: 20, size: 2),
            Item(id: "f", width: 30, height: 30, size: 3),   // singleton — excluded
        ])
        #expect(groups.count == 2)
        #expect(groups.contains { Set($0) == ["a", "b", "c"] })
        #expect(groups.contains { Set($0) == ["d", "e"] })
    }

    @Test("empty input yields no groups")
    func emptyInput() {
        #expect(PhotoDuplicateFinder.groups(from: []).isEmpty)
    }
}

// MARK: - Test fixtures

private func guideCause(_ name: String, steps: [String], os: [String]? = ["ios"]) -> Cause {
    Cause(cause: name, actionType: "guide", buildPhase: 1,
          check: "Does \(name) apply?", steps: ["ios": steps],
          verify: "Fixed?", message: nil, os: os)
}

private func escalateCause(_ name: String, os: [String]? = ["ios"]) -> Cause {
    Cause(cause: name, actionType: "escalate", buildPhase: 1,
          check: "Does \(name) apply?", steps: nil, verify: nil,
          message: "Escalate \(name)", os: os)
}

private func makeResponse(_ causes: [Cause],
                          needsClarification: Bool = false,
                          fallback: Fallback = Fallback(actionType: "escalate",
                                                        message: "Contact support",
                                                        linkLookup: "carrier_support_by_region")) -> DiagnoseResponse {
    DiagnoseResponse(
        predictedIntent: "no_internet",
        confidence: 0.9,
        needsClarification: needsClarification,
        symptom: Symptom(id: "no_internet", classifierIntent: "NO_INTERNET",
                         causes: causes, fallback: fallback),
        alternatives: [])
}

// MARK: - Flow state machine (the heart of the app)

@MainActor
@Suite("TroubleshootFlowViewModel")
struct FlowViewModelTests {

    @Test("startFlow shows the first iOS cause as a check question")
    func startsAtFirstCause() {
        let vm = TroubleshootFlowViewModel()
        vm.startFlow(with: makeResponse([guideCause("airplane", steps: ["A", "B"])]))
        guard case .checkQuestion(let cause, let index) = vm.state else {
            #expect(Bool(false), "expected checkQuestion"); return
        }
        #expect(index == 0)
        #expect(cause.cause == "airplane")
        #expect(vm.totalCauses == 1)
    }

    @Test("Android-only causes are filtered out of the flow")
    func filtersAndroidOnlyCauses() {
        let vm = TroubleshootFlowViewModel()
        vm.startFlow(with: makeResponse([
            escalateCause("android_thing", os: ["android"]),
            guideCause("ios_fix", steps: ["X"], os: ["ios"]),
        ]))
        #expect(vm.totalCauses == 1)
        guard case .checkQuestion(let cause, _) = vm.state else {
            #expect(Bool(false), "expected checkQuestion"); return
        }
        #expect(cause.cause == "ios_fix")
    }

    @Test("Confirming a guided cause moves to the first step")
    func confirmGuideGoesToSteps() {
        let vm = TroubleshootFlowViewModel()
        vm.startFlow(with: makeResponse([guideCause("airplane", steps: ["A", "B"])]))
        vm.handleCheckAnswer(true)
        guard case .steps(_, let stepIndex) = vm.state else {
            #expect(Bool(false), "expected steps"); return
        }
        #expect(stepIndex == 0)
    }

    @Test("Stepping past the last step moves to verify")
    func stepsThenVerify() {
        let vm = TroubleshootFlowViewModel()
        vm.startFlow(with: makeResponse([guideCause("airplane", steps: ["A", "B"])]))
        vm.handleCheckAnswer(true)        // -> steps 0
        vm.nextStep()                     // -> steps 1
        guard case .steps(_, let i) = vm.state else { #expect(Bool(false)); return }
        #expect(i == 1)
        vm.nextStep()                     // past last -> verify
        guard case .verify = vm.state else { #expect(Bool(false), "expected verify"); return }
    }

    @Test("Confirming the fix ends at done")
    func verifyFixedGoesToDone() {
        let vm = TroubleshootFlowViewModel()
        vm.startFlow(with: makeResponse([guideCause("airplane", steps: ["A"])]))
        vm.handleCheckAnswer(true)
        vm.completeSteps()
        vm.handleVerifyFixed()
        #expect(vm.state == .done)
    }

    @Test("Confirming an escalate cause goes straight to fallback")
    func confirmEscalateGoesToFallback() {
        let vm = TroubleshootFlowViewModel()
        vm.startFlow(with: makeResponse([escalateCause("hardware")]))
        vm.handleCheckAnswer(true)
        guard case .fallback(let fb) = vm.state else {
            #expect(Bool(false), "expected fallback"); return
        }
        #expect(fb.message == "Escalate hardware")
    }

    @Test("Rejecting causes walks to the next, then to fallback when exhausted")
    func rejectAdvancesThenFallback() {
        let vm = TroubleshootFlowViewModel()
        vm.startFlow(with: makeResponse([
            guideCause("first", steps: ["A"]),
            guideCause("second", steps: ["B"]),
        ]))
        vm.handleCheckAnswer(false)       // -> second cause
        guard case .checkQuestion(let cause, let idx) = vm.state else {
            #expect(Bool(false)); return
        }
        #expect(idx == 1)
        #expect(cause.cause == "second")
        vm.handleCheckAnswer(false)       // exhausted -> fallback
        guard case .fallback = vm.state else { #expect(Bool(false), "expected fallback"); return }
    }

    @Test("If a fix didn't work, the next cause is offered")
    func notFixedTriesNextCause() {
        let vm = TroubleshootFlowViewModel()
        vm.startFlow(with: makeResponse([
            guideCause("first", steps: ["A"]),
            guideCause("second", steps: ["B"]),
        ]))
        vm.handleCheckAnswer(true)        // steps for "first"
        vm.completeSteps()                // verify
        vm.handleVerifyNotFixed()         // -> next cause
        guard case .checkQuestion(let cause, _) = vm.state else {
            #expect(Bool(false)); return
        }
        #expect(cause.cause == "second")
    }

    @Test("needs_clarification routes straight to the fallback")
    func clarificationGoesToFallback() {
        let vm = TroubleshootFlowViewModel()
        vm.startFlow(with: makeResponse([guideCause("x", steps: ["A"])], needsClarification: true))
        guard case .fallback = vm.state else { #expect(Bool(false), "expected fallback"); return }
    }

    @Test("startOver resets to idle")
    func startOverResets() {
        let vm = TroubleshootFlowViewModel()
        vm.startFlow(with: makeResponse([guideCause("x", steps: ["A"])]))
        vm.problemText = "something"
        vm.startOver()
        #expect(vm.state == .idle)
        #expect(vm.problemText == "")
        #expect(vm.totalCauses == 0)
    }
}

// MARK: - FlowState equality

@MainActor
@Suite("FlowState equality")
struct FlowStateTests {
    @Test("simple cases compare by case") func simple() {
        #expect(FlowState.idle == .idle)
        #expect(FlowState.done == .done)
        #expect(FlowState.idle != .done)
    }
    @Test("error compares by message") func error() {
        #expect(FlowState.error("a") == .error("a"))
        #expect(FlowState.error("a") != .error("b"))
    }
}

// MARK: - Security checkup result building

@MainActor
@Suite("SecurityCheckup.evaluate")
struct SecurityCheckupTests {

    @Test("a missing passcode fails and is fixable in Settings")
    func passcodeFailure() {
        let results = SecurityCheckup.evaluate(hasPasscode: false, hasBiometrics: true,
                                               biometryName: "Face ID", tampered: false, osVersion: "17.0")
        #expect(results.count == 4)
        let passcode = results[0]
        #expect(passcode.passed == false)
        #expect(passcode.canOpenSettings == true)
        #expect(results[1].passed == true)        // biometrics
        #expect(results[2].passed == true)        // integrity (not tampered)
        #expect(results[3].passed == true)        // software (informational)
    }

    @Test("a tampered device fails the integrity check")
    func tamperedFailsIntegrity() {
        let results = SecurityCheckup.evaluate(hasPasscode: true, hasBiometrics: true,
                                               biometryName: "Touch ID", tampered: true, osVersion: "16.4")
        #expect(results[2].title == "Device integrity")
        #expect(results[2].passed == false)
    }
}

// MARK: - Speed quality labels

@MainActor
@Suite("SpeedTest.quality")
struct SpeedQualityTests {
    @Test("thresholds map to Great / Okay / Slow") func thresholds() {
        #expect(SpeedTest.quality(100) == "Great")
        #expect(SpeedTest.quality(25) == "Great")
        #expect(SpeedTest.quality(24.9) == "Okay")
        #expect(SpeedTest.quality(5) == "Okay")
        #expect(SpeedTest.quality(4.9) == "Slow")
        #expect(SpeedTest.quality(0) == "Slow")
    }
}

// MARK: - Directory sizing (real filesystem)

@MainActor
@Suite("StorageInfo.directorySize")
struct DirectorySizeTests {
    @Test("sums the bytes of files in a directory")
    func sumsFileBytes() throws {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent("sizetest-\(UUID().uuidString)")
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: dir) }

        let payload = Data(repeating: 0, count: 5000)
        try payload.write(to: dir.appendingPathComponent("a.bin"))
        try payload.write(to: dir.appendingPathComponent("b.bin"))

        // Allocated size rounds up to block boundaries, so assert a sane lower bound.
        #expect(StorageInfo.directorySize(dir) >= 10_000)
    }

    @Test("an empty directory is zero-ish")
    func emptyDirectory() throws {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent("emptytest-\(UUID().uuidString)")
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: dir) }
        #expect(StorageInfo.directorySize(dir) == 0)
    }
}

// MARK: - Security score (Safety tab)

@MainActor
@Suite("SecurityCheckup score")
struct SecurityScoreTests {

    @Test("a fully protected device scores 100")
    func fullProtection() {
        #expect(SecurityCheckup.score(hasPasscode: true, hasBiometrics: true, tampered: false) == 100)
    }

    @Test("weights: integrity 40, passcode 40, biometrics 20")
    func weights() {
        #expect(SecurityCheckup.score(hasPasscode: false, hasBiometrics: true, tampered: false) == 60)
        #expect(SecurityCheckup.score(hasPasscode: true, hasBiometrics: false, tampered: false) == 80)
        #expect(SecurityCheckup.score(hasPasscode: true, hasBiometrics: true, tampered: true) == 60)
        #expect(SecurityCheckup.score(hasPasscode: false, hasBiometrics: false, tampered: true) == 0)
    }

    @Test("labels map to score bands")
    func labels() {
        #expect(SecurityCheckup.scoreLabel(100) == "Protected")
        #expect(SecurityCheckup.scoreLabel(90) == "Protected")
        #expect(SecurityCheckup.scoreLabel(60) == "Mostly protected")
        #expect(SecurityCheckup.scoreLabel(40) == "Needs attention")
    }
}

// MARK: - Scam analyzer rules

@MainActor
@Suite("ScamAnalyzer")
struct ScamAnalyzerTests {

    @Test("a fake virus pop-up with a call-now number is a likely scam")
    func virusPopupIsScam() {
        // Mirrors eval query #28.
        let result = ScamAnalyzer.analyze("A popup says my phone has a virus, call this number now")
        #expect(result.verdict == .likelyScam)
        #expect(!result.reasons.isEmpty)
    }

    @Test("support impersonation asking for a password is a likely scam")
    func supportPasswordIsScam() {
        // Mirrors eval query #46.
        let result = ScamAnalyzer.analyze("Someone called saying they're from support and need my password")
        #expect(result.verdict == .likelyScam)
    }

    @Test("a prize that requires payment to claim is a likely scam")
    func prizeWithFeeIsScam() {
        // Mirrors eval query #29.
        let result = ScamAnalyzer.analyze("Congratulations, you won a prize! Pay to claim it today")
        #expect(result.verdict == .likelyScam)
    }

    @Test("a single weak signal is only suspicious, not condemned")
    func singleSignalIsSuspicious() {
        let result = ScamAnalyzer.analyze("Please verify your account when you get a chance")
        #expect(result.verdict == .suspicious)
    }

    @Test("an ordinary message looks OK")
    func benignMessageLooksOK() {
        let result = ScamAnalyzer.analyze("Are we still on for lunch tomorrow at noon?")
        #expect(result.verdict == .looksOK)
        #expect(result.reasons.isEmpty)
        #expect(!result.advice.isEmpty)
    }

    @Test("links to raw IP addresses are flagged")
    func ipLinkFlagged() {
        #expect(ScamAnalyzer.suspiciousLinkReason(in: "login at http://192.168.4.20/secure") != nil)
        #expect(ScamAnalyzer.suspiciousLinkReason(in: "see https://12.34.56.78/pay") != nil)
    }

    @Test("link shorteners and look-alike brand names are flagged")
    func shortenersAndLookalikesFlagged() {
        #expect(ScamAnalyzer.suspiciousLinkReason(in: "check bit.ly/win-now") != nil)
        #expect(ScamAnalyzer.suspiciousLinkReason(in: "sign in at app1e-support.com") != nil)
    }

    @Test("clean links are not flagged")
    func cleanLinksNotFlagged() {
        #expect(ScamAnalyzer.suspiciousLinkReason(in: "read it on https://support.apple.com/guide") == nil)
    }
}

// MARK: - Protection drift detection (Safety tab)

@MainActor
@Suite("ProtectionDrift")
struct ProtectionDriftTests {

    private func snapshot(passcode: Bool = true, biometrics: Bool = true, tampered: Bool = false,
                          everPhotos: Bool = false, everMic: Bool = false) -> ProtectionSnapshot {
        ProtectionSnapshot(hasPasscode: passcode, hasBiometrics: biometrics, tampered: tampered,
                           everPhotosGranted: everPhotos, everMicGranted: everMic, date: Date())
    }

    private func observation(passcode: Bool = true, biometrics: Bool = true, tampered: Bool = false,
                             photos: Bool? = nil, mic: Bool? = nil) -> ProtectionDrift.Observation {
        ProtectionDrift.Observation(hasPasscode: passcode, hasBiometrics: biometrics,
                                    biometryName: "Face ID", tampered: tampered,
                                    photosGranted: photos, micGranted: mic)
    }

    @Test("the first run establishes a baseline with no alerts")
    func firstRunIsQuiet() {
        let items = ProtectionDrift.detect(previous: nil,
                                           current: observation(passcode: false, tampered: true))
        #expect(items.isEmpty)
    }

    @Test("a passcode that was on and is now off raises an alert")
    func passcodeDriftDetected() {
        let items = ProtectionDrift.detect(previous: snapshot(passcode: true),
                                           current: observation(passcode: false))
        #expect(items.map(\.id) == ["passcode"])
        #expect(items[0].canOpenSettings)
    }

    @Test("an unchanged state raises nothing")
    func noChangeNoAlerts() {
        let items = ProtectionDrift.detect(previous: snapshot(),
                                           current: observation())
        #expect(items.isEmpty)
    }

    @Test("new tampering since the last visit is flagged")
    func tamperingDriftDetected() {
        let items = ProtectionDrift.detect(previous: snapshot(tampered: false),
                                           current: observation(tampered: true))
        #expect(items.map(\.id) == ["integrity"])
    }

    @Test("a revoked permission only alerts if it was ever granted")
    func permissionDriftRespectsHighWaterMark() {
        // Granted before, off now -> alert.
        let revoked = ProtectionDrift.detect(previous: snapshot(everPhotos: true),
                                             current: observation(photos: false))
        #expect(revoked.map(\.id) == ["photos"])

        // Never granted, off now -> stay quiet (don't nag).
        let neverGranted = ProtectionDrift.detect(previous: snapshot(everPhotos: false),
                                                  current: observation(photos: false))
        #expect(neverGranted.isEmpty)
    }

    @Test("multiple regressions are all reported")
    func multipleDrifts() {
        let items = ProtectionDrift.detect(
            previous: snapshot(passcode: true, biometrics: true, everPhotos: true, everMic: true),
            current: observation(passcode: false, biometrics: false, photos: false, mic: false))
        #expect(Set(items.map(\.id)) == ["passcode", "biometrics", "photos", "microphone"])
    }

    @Test("the next snapshot keeps permission high-water marks even when access is off")
    func highWaterMarkPersists() {
        let next = ProtectionDrift.nextSnapshot(previous: snapshot(everPhotos: true),
                                                current: observation(photos: false))
        #expect(next.everPhotosGranted == true)

        let granted = ProtectionDrift.nextSnapshot(previous: snapshot(everMic: false),
                                                   current: observation(mic: true))
        #expect(granted.everMicGranted == true)
    }
}
