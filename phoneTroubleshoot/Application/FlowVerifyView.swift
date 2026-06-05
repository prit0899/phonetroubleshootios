//
//  VerifyView.swift
//  MobileTroubleshooter
//
//  Created on June 03, 2026.
//

import SwiftUI

/// Asks if the troubleshooting steps worked
struct VerifyView: View {
    let cause: Cause
    let onFixed: () -> Void
    let onNotFixed: () -> Void
    
    var body: some View {
        VStack(spacing: AppTheme.largePadding) {
            
            // Header
            header
            
            // Verification question
            verificationSection
            
            Spacer()
            
            // Answer buttons
            answerButtons
        }
        .padding(AppTheme.standardPadding)
        .background(Color(.systemGroupedBackground))
    }
    
    // MARK: - Private Views
    
    private var header: some View {
        VStack(spacing: AppTheme.smallPadding) {
            Text("Did it work?")
                .font(AppTheme.headingFont)
                .foregroundColor(AppTheme.primaryText)
                .multilineTextAlignment(.center)
            
            Text("Let's check if the problem is fixed")
                .font(AppTheme.captionFont)
                .foregroundColor(AppTheme.secondaryText)
        }
    }
    
    private var verificationSection: some View {
        VStack(spacing: AppTheme.standardPadding) {
            
            // Check icon
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 60))
                .foregroundColor(AppTheme.primaryAction)
            
            // Verification question from API
            Text(cause.verify ?? "Is your problem now fixed?")
                .font(AppTheme.bodyFont)
                .foregroundColor(AppTheme.primaryText)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, AppTheme.smallPadding)
        }
        .cardStyle()
    }
    
    private var answerButtons: some View {
        VStack(spacing: AppTheme.standardPadding) {
            
            // Fixed button
            Button("Yes, it's working now") {
                onFixed()
            }
            .primaryButtonStyle(backgroundColor: AppTheme.successColor)
            
            // Still broken button
            Button("No, still not working") {
                onNotFixed()
            }
            .secondaryButtonStyle(
                borderColor: AppTheme.warningColor,
                foregroundColor: AppTheme.warningColor
            )
        }
    }
}

#Preview {
    VerifyView(
        cause: Cause(
            cause: "connection_setting_or_airplane_mode",
            actionType: "guide",
            buildPhase: 1,
            check: "Do you see an airplane icon, no Wi-Fi fan shape, or no mobile data bars at the top?",
            steps: [
                "ios": [
                    "Swipe down from the top-right corner.",
                    "Turn off the airplane icon if it is on.",
                    "Turn on the Wi-Fi fan icon or open Settings and turn on Cellular Data.",
                    "Wait 10 seconds, then try one webpage."
                ]
            ],
            verify: "Can a webpage or WhatsApp message load now?",
            message: nil,
            os: nil
        )
    ) {
        print("Fixed")
    } onNotFixed: {
        print("Not fixed")
    }
}