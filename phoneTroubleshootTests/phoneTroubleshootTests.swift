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
