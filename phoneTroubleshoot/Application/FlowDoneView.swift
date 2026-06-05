//
//  DoneView.swift
//  MobileTroubleshooter
//
//  Created on June 03, 2026.
//

import SwiftUI

/// Success screen when troubleshooting is completed
struct DoneView: View {
    let onStartOver: () -> Void
    
    var body: some View {
        VStack(spacing: AppTheme.largePadding) {
            
            Spacer()
            
            // Success content
            successContent
            
            Spacer()
            
            // Action button
            actionButton
        }
        .padding(AppTheme.standardPadding)
        .background(Color(.systemGroupedBackground))
    }
    
    // MARK: - Private Views
    
    private var successContent: some View {
        VStack(spacing: AppTheme.largePadding) {
            
            // Success icon with animation
            if #available(iOS 17.0, *) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 80))
                    .foregroundColor(AppTheme.successColor)
                    .symbolEffect(.bounce, value: true)
            } else {
                // Fallback on earlier versions
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 80))
                    .foregroundColor(AppTheme.successColor)
//                    .symbolEffect(.bounce, value: true)
            }
            
            VStack(spacing: AppTheme.standardPadding) {
                // Success title
                Text("Problem Solved!")
                    .font(AppTheme.headingFont)
                    .foregroundColor(AppTheme.primaryText)
                    .multilineTextAlignment(.center)
                
                // Success message
                Text("Great! Your device should be working properly now.")
                    .font(AppTheme.bodyFont)
                    .foregroundColor(AppTheme.secondaryText)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .cardStyle()
        }
    }
    
    private var actionButton: some View {
        Button("Help with Something Else") {
            onStartOver()
        }
        .primaryButtonStyle()
    }
}

#Preview {
    DoneView {
        print("Start over")
    }
}
