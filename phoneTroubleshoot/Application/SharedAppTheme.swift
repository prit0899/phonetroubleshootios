//
//  AppTheme.swift
//  MobileTroubleshooter
//
//  Created on June 03, 2026.
//

import SwiftUI

/// Design system optimized for users aged 50+ 
struct AppTheme {
    
    // MARK: - Typography
    //
    // Built on Dynamic Type text styles so the app honors the user's system text-size
    // setting (critical for 45+ users) instead of locking in fixed point sizes. Each
    // maps to a generous baseline that still scales with the Accessibility sizes.

    /// Readable body text (~20pt at default, scales with Dynamic Type).
    static let bodyFont = Font.title3

    /// Section / screen headings (~28pt at default, scales).
    static let headingFont = Font.title.weight(.semibold)

    /// Large text for primary action buttons (~20pt, scales).
    static let buttonFont = Font.title3.weight(.medium)

    /// Secondary information (~16pt, scales).
    static let captionFont = Font.callout
    
    // MARK: - Colors
    
    /// High contrast primary text
    static let primaryText = Color.primary
    
    /// Secondary text with sufficient contrast
    static let secondaryText = Color(.systemGray)
    
    /// Success/positive actions (green)
    static let successColor = Color(.systemGreen)
    
    /// Warning/attention (orange) 
    static let warningColor = Color(.systemOrange)
    
    /// Destructive/negative actions (red)
    static let errorColor = Color(.systemRed)
    
    /// Primary action buttons (blue)
    static let primaryAction = Color(.systemBlue)
    
    // MARK: - Spacing
    
    /// Standard padding between elements
    static let standardPadding: CGFloat = 20
    
    /// Larger padding for major sections
    static let largePadding: CGFloat = 32
    
    /// Smaller padding for compact areas
    static let smallPadding: CGFloat = 12
    
    // MARK: - Button Dimensions
    
    /// Minimum button height for easy tapping
    static let buttonHeight: CGFloat = 60
    
    /// Corner radius for buttons and cards
    static let cornerRadius: CGFloat = 12
    
    // MARK: - Components
    
    /// Large, accessible button style
    struct PrimaryButton: ButtonStyle {
        let backgroundColor: Color
        let foregroundColor: Color
        let isEnabled: Bool
        
        init(
            backgroundColor: Color = AppTheme.primaryAction,
            foregroundColor: Color = .white,
            isEnabled: Bool = true
        ) {
            self.backgroundColor = backgroundColor
            self.foregroundColor = foregroundColor
            self.isEnabled = isEnabled
        }
        
        func makeBody(configuration: Configuration) -> some View {
            configuration.label
                .font(AppTheme.buttonFont)
                .foregroundColor(isEnabled ? foregroundColor : .gray)
                .frame(maxWidth: .infinity)
                .frame(height: AppTheme.buttonHeight)
                .background(
                    RoundedRectangle(cornerRadius: AppTheme.cornerRadius)
                        .fill(isEnabled ? backgroundColor : Color(.systemGray5))
                )
                .scaleEffect(configuration.isPressed ? 0.98 : 1.0)
                .animation(.easeInOut(duration: 0.1), value: configuration.isPressed)
        }
    }
    
    /// Secondary button style with outline
    struct SecondaryButton: ButtonStyle {
        let borderColor: Color
        let foregroundColor: Color
        let isEnabled: Bool
        
        init(
            borderColor: Color = AppTheme.primaryAction,
            foregroundColor: Color = AppTheme.primaryAction,
            isEnabled: Bool = true
        ) {
            self.borderColor = borderColor
            self.foregroundColor = foregroundColor
            self.isEnabled = isEnabled
        }
        
        func makeBody(configuration: Configuration) -> some View {
            configuration.label
                .font(AppTheme.buttonFont)
                .foregroundColor(isEnabled ? foregroundColor : .gray)
                .frame(maxWidth: .infinity)
                .frame(height: AppTheme.buttonHeight)
                .background(
                    RoundedRectangle(cornerRadius: AppTheme.cornerRadius)
                        .stroke(isEnabled ? borderColor : Color(.systemGray4), lineWidth: 2)
                )
                .scaleEffect(configuration.isPressed ? 0.98 : 1.0)
                .animation(.easeInOut(duration: 0.1), value: configuration.isPressed)
        }
    }
    
    /// Card container style
    struct Card: ViewModifier {
        func body(content: Content) -> some View {
            content
                .padding(AppTheme.standardPadding)
                .background(
                    RoundedRectangle(cornerRadius: AppTheme.cornerRadius)
                        .fill(Color(.systemBackground))
                        .shadow(color: .black.opacity(0.1), radius: 4, x: 0, y: 2)
                )
        }
    }
}

// MARK: - View Extensions

extension View {
    /// Apply card styling
    func cardStyle() -> some View {
        modifier(AppTheme.Card())
    }
    
    /// Apply primary button style
    func primaryButtonStyle(
        backgroundColor: Color = AppTheme.primaryAction,
        foregroundColor: Color = .white,
        isEnabled: Bool = true
    ) -> some View {
        buttonStyle(AppTheme.PrimaryButton(
            backgroundColor: backgroundColor,
            foregroundColor: foregroundColor,
            isEnabled: isEnabled
        ))
    }
    
    /// Apply secondary button style
    func secondaryButtonStyle(
        borderColor: Color = AppTheme.primaryAction,
        foregroundColor: Color = AppTheme.primaryAction,
        isEnabled: Bool = true
    ) -> some View {
        buttonStyle(AppTheme.SecondaryButton(
            borderColor: borderColor,
            foregroundColor: foregroundColor,
            isEnabled: isEnabled
        ))
    }
    
    /// Apply card styling with shadow and background
//    func cardStyle() -> some View {
//        self
//            .padding(AppTheme.standardPadding)
//            .background(
//                RoundedRectangle(cornerRadius: AppTheme.cornerRadius)
//                    .fill(Color(.systemBackground))
//                    .shadow(color: .black.opacity(0.06), radius: 8, x: 0, y: 2)
//            )
//    }
}