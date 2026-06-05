//
//  LinkLookupResolver.swift
//  MobileTroubleshooter
//
//  Created on June 03, 2026.
//

import Foundation

/// Resolves link_lookup keys from the API to actual URLs
/// In production, these should be fetched from remote config
struct LinkLookupResolver {
    
    // These keys come from the API fallback.link_lookup field.
    // Resolve to region-appropriate official pages — never hardcode
    // support phone numbers. These URLs should be fetched from a
    // remote config in production; hardcode for MVP only.
    private static let linkLookupMap: [String: URL] = [
        "official_support_by_os_and_region": URL(string: "https://support.apple.com")!,
        "carrier_support_by_region": URL(string: "https://www.apple.com/contact")!,
        "account_recovery_by_os_and_region": URL(string: "https://iforgot.apple.com")!,
        "account_recovery_by_provider": URL(string: "https://support.apple.com/apple-id")!,
        "authorized_repair_by_region": URL(string: "https://getsupport.apple.com")!,
        "data_backup_help": URL(string: "https://support.apple.com/icloud")!,
        "scam_safety_guidance_by_region": URL(string: "https://consumer.ftc.gov/articles/how-recognize-and-report-spam-text-messages")!,
    ]
    
    /// Resolve a link_lookup key to a URL
    /// - Parameter key: The link_lookup key from the API response
    /// - Returns: The resolved URL, or Apple Support as fallback
    static func resolveURL(for key: String) -> URL {
        return linkLookupMap[key] ?? URL(string: "https://support.apple.com")!
    }
    
    /// Check if a link_lookup key is supported
    /// - Parameter key: The link_lookup key to check
    /// - Returns: Whether the key can be resolved
    static func isSupported(_ key: String) -> Bool {
        return linkLookupMap[key] != nil
    }
}

// TODO: Replace with a remote config fetch keyed on Locale.current.region
// This would allow for proper localization and region-specific support URLs