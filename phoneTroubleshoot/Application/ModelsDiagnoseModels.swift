//
//  DiagnoseModels.swift
//  MobileTroubleshooter
//
//  Created on June 03, 2026.
//

import Foundation

// MARK: - Request/Response Models

struct DiagnoseRequest: Encodable {
    let text: String
    let os: String           // always "ios"
    let includeAlternatives: Bool

    enum CodingKeys: String, CodingKey {
        case text, os
        case includeAlternatives = "include_alternatives"
    }
    
    init(text: String, includeAlternatives: Bool = true) {
        self.text = text
        self.os = "ios"
        self.includeAlternatives = includeAlternatives
    }
}

struct DiagnoseResponse: Decodable {
    let predictedIntent: String
    let confidence: Double?
    let needsClarification: Bool
    let symptom: Symptom?
    let alternatives: [Alternative]

    enum CodingKeys: String, CodingKey {
        case predictedIntent = "predicted_intent"
        case confidence
        case needsClarification = "needs_clarification"
        case symptom, alternatives
    }
}

struct Symptom: Decodable {
    let id: String
    let classifierIntent: String
    let causes: [Cause]
    let fallback: Fallback

    enum CodingKeys: String, CodingKey {
        case id
        case classifierIntent = "classifier_intent"
        case causes, fallback
    }
}

struct Cause: Decodable {
    let cause: String
    let actionType: String       // "guide" or "escalate"
    let buildPhase: Int
    let check: String?
    let steps: [String: [String]]?   // keyed "ios" / "android"
    let verify: String?
    let message: String?
    let os: [String]?            // nil means all platforms

    enum CodingKeys: String, CodingKey {
        case cause
        case actionType = "action_type"
        case buildPhase = "build_phase"
        case check, steps, verify, message, os
    }
    
    /// Returns the iOS-specific steps for this cause
    var iosSteps: [String] {
        return steps?["ios"] ?? []
    }
    
    /// Checks if this cause applies to iOS
    var appliesToiOS: Bool {
        guard let supportedOS = os else { return true } // nil means all platforms
        return supportedOS.contains("ios")
    }
}

struct Fallback: Decodable {
    let actionType: String
    let message: String
    let linkLookup: String?

    enum CodingKeys: String, CodingKey {
        case actionType = "action_type"
        case message
        case linkLookup = "link_lookup"
    }
}

struct Alternative: Decodable {
    let intent: String
    let confidence: Double
    let source: String?
}

// MARK: - Health Check Response

struct HealthResponse: Decodable {
    let status: String
    let modelLoaded: Bool
    let schemaType: String
    let intentCount: Int
    
    enum CodingKeys: String, CodingKey {
        case status
        case modelLoaded = "model_loaded"
        case schemaType = "schema_type"
        case intentCount = "intent_count"
    }
}

