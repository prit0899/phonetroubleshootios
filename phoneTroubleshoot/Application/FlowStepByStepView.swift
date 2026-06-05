//
//  StepByStepView.swift
//  MobileTroubleshooter
//
//  Created on June 03, 2026.
//

import SwiftUI

/// Shows one step at a time with large text and clear navigation
struct StepByStepView: View {
    let cause: Cause
    let stepIndex: Int
    let onNext: () -> Void
    let onComplete: () -> Void
    
    private var currentStep: String {
        let steps = cause.iosSteps
        guard stepIndex < steps.count else { return "" }
        return steps[stepIndex]
    }
    
    private var isLastStep: Bool {
        return stepIndex >= cause.iosSteps.count - 1
    }
    
    private var totalSteps: Int {
        return cause.iosSteps.count
    }
    
    var body: some View {
        VStack(spacing: AppTheme.largePadding) {
            
            // Progress indicator
            progressHeader
            
            // Step content
            stepContent
            
            Spacer()
            
            // Navigation button
            navigationButton
        }
        .padding(AppTheme.standardPadding)
        .background(Color(.systemGroupedBackground))
    }
    
    // MARK: - Private Views
    
    private var progressHeader: some View {
        VStack(spacing: AppTheme.smallPadding) {
            Text("Step \(stepIndex + 1) of \(totalSteps)")
                .font(AppTheme.captionFont)
                .foregroundColor(AppTheme.secondaryText)
            
            Text("Follow this step")
                .font(AppTheme.headingFont)
                .foregroundColor(AppTheme.primaryText)
                .multilineTextAlignment(.center)
        }
    }
    
    private var stepContent: some View {
        VStack(spacing: AppTheme.standardPadding) {
            
            // Step icon
            Image(systemName: "hand.point.right.fill")
                .font(.system(size: 50))
                .foregroundColor(AppTheme.primaryAction)
            
            // Step text - mirror YAML exactly, no technical jargon
            Text(currentStep)
                .font(AppTheme.bodyFont)
                .foregroundColor(AppTheme.primaryText)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, AppTheme.smallPadding)
        }
        .cardStyle()
    }
    
    private var navigationButton: some View {
        Button(isLastStep ? "Done with this step" : "Next step") {
            if isLastStep {
                onComplete()
            } else {
                onNext()
            }
        }
        .primaryButtonStyle()
    }
}

#Preview {
    StepByStepView(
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
        stepIndex: 0
    ) {
        print("Next step")
    } onComplete: {
        print("Steps completed")
    }
}