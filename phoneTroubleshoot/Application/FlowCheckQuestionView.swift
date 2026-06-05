//
//  CheckQuestionView.swift
//  MobileTroubleshooter
//
//  Created on June 03, 2026.
//

import SwiftUI

/// Displays a single yes/no question to check if a cause applies
struct CheckQuestionView: View {
    let cause: Cause
    let causeIndex: Int
    let totalCauses: Int
    let onAnswer: (Bool) -> Void
    
    var body: some View {
        VStack(spacing: AppTheme.largePadding) {
            
            // Progress indicator
            progressHeader
            
            // Question
            questionSection
            
            Spacer()
            
            // Answer buttons
            answerButtons
        }
        .padding(AppTheme.standardPadding)
        .background(Color(.systemGroupedBackground))
    }
    
    // MARK: - Private Views
    
    private var progressHeader: some View {
        VStack(spacing: AppTheme.smallPadding) {
            Text("Step \(causeIndex + 1) of \(totalCauses)")
                .font(AppTheme.captionFont)
                .foregroundColor(AppTheme.secondaryText)
            
            Text("Let's check what might be causing this")
                .font(AppTheme.headingFont)
                .foregroundColor(AppTheme.primaryText)
                .multilineTextAlignment(.center)
        }
    }
    
    private var questionSection: some View {
        VStack(spacing: AppTheme.standardPadding) {
            
            // Question icon
            Image(systemName: "questionmark.circle.fill")
                .font(.system(size: 60))
                .foregroundColor(AppTheme.primaryAction)
            
            // Question text
            Text(cause.check ?? "Does this apply to your situation?")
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
            
            // Yes button
            Button("Yes, this matches") {
                onAnswer(true)
            }
            .primaryButtonStyle(backgroundColor: AppTheme.successColor)
            
            // No button
            Button("No, this doesn't match") {
                onAnswer(false)
            }
            .secondaryButtonStyle(
                borderColor: AppTheme.secondaryText,
                foregroundColor: AppTheme.secondaryText
            )
        }
    }
}

#Preview {
    CheckQuestionView(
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
        ),
        causeIndex: 0,
        totalCauses: 3
    ) { answer in
        print("Answer: \(answer)")
    }
}