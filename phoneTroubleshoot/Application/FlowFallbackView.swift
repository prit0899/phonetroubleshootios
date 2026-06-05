//
//  FallbackView.swift
//  MobileTroubleshooter
//
//  Created on June 03, 2026.
//

import SwiftUI

/// Shows escalation message when automated troubleshooting can't help
struct FallbackView: View {
    let fallback: Fallback
    let onStartOver: () -> Void
    
    @State private var showingLink = false
    
    private var supportURL: URL? {
        guard let linkLookup = fallback.linkLookup else { return nil }
        return LinkLookupResolver.resolveURL(for: linkLookup)
    }
    
    var body: some View {
        VStack(spacing: AppTheme.largePadding) {
            
            // Header
            header
            
            // Escalation message
            messageSection
            
            Spacer()
            
            // Action buttons
            actionButtons
        }
        .padding(AppTheme.standardPadding)
        .background(Color(.systemGroupedBackground))
        .sheet(isPresented: $showingLink) {
            if let url = supportURL {
                SafariView(url: url)
            }
        }
    }
    
    // MARK: - Private Views
    
    private var header: some View {
        VStack(spacing: AppTheme.smallPadding) {
            Text("Need More Help")
                .font(AppTheme.headingFont)
                .foregroundColor(AppTheme.primaryText)
                .multilineTextAlignment(.center)
            
            Text("Let's get you connected with additional support")
                .font(AppTheme.captionFont)
                .foregroundColor(AppTheme.secondaryText)
                .multilineTextAlignment(.center)
        }
    }
    
    private var messageSection: some View {
        VStack(spacing: AppTheme.standardPadding) {
            
            // Info icon
            Image(systemName: "info.circle.fill")
                .font(.system(size: 60))
                .foregroundColor(AppTheme.warningColor)
            
            // Escalation message - mirror API response exactly
            Text(fallback.message)
                .font(AppTheme.bodyFont)
                .foregroundColor(AppTheme.primaryText)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, AppTheme.smallPadding)
        }
        .cardStyle()
    }
    
    private var actionButtons: some View {
        VStack(spacing: AppTheme.standardPadding) {
            
            // Support link button (if available)
            if supportURL != nil {
                Button("Get Official Support") {
                    showingLink = true
                }
                .primaryButtonStyle()
            }
            
            // Try again button
            Button("Try Describing Again") {
                onStartOver()
            }
            .secondaryButtonStyle()
        }
    }
}

// MARK: - Safari View

import SafariServices

struct SafariView: UIViewControllerRepresentable {
    let url: URL
    
    func makeUIViewController(context: Context) -> SFSafariViewController {
        let safari = SFSafariViewController(url: url)
        safari.preferredControlTintColor = UIColor.systemBlue
        return safari
    }
    
    func updateUIViewController(_ uiViewController: SFSafariViewController, context: Context) {
        // No updates needed
    }
}

#Preview {
    FallbackView(
        fallback: Fallback(
            actionType: "escalate",
            message: "If internet still does not work, ask a trusted person to check the router or carrier signal.",
            linkLookup: "carrier_support_by_region"
        )
    ) {
        print("Start over")
    }
}