//
//  EnhancedInputView.swift
//  MobileTroubleshooter
//
//  Created on June 04, 2026.
//

import SwiftUI
import Speech
import AVFoundation

/// Enhanced text field with microphone support optimized for accessibility and user experience
struct EnhancedInputView: View {
    @Binding var text: String
    @StateObject private var speechRecognizer = SpeechRecognizer()
    @FocusState private var isTextFieldFocused: Bool
    
    let placeholder: String
    let onSubmit: () -> Void
    let onClear: () -> Void
    
    // State management
    @State private var isRecording = false
    @State private var showPermissionAlert = false
    @State private var keyboardHeight: CGFloat = 0
    @State private var keyboardObservers: [NSObjectProtocol] = []
    @State private var dragOffset: CGSize = .zero
    @State private var waveformAnimating = false
    @State private var micPressed = false
    
    // Configuration
    private let maxTextLength = 500
    private let animationDuration: Double = 0.2
    
    init(
        text: Binding<String>,
        placeholder: String = "Describe your problem…",
        onSubmit: @escaping () -> Void = {},
        onClear: @escaping () -> Void = {}
    ) {
        self._text = text
        self.placeholder = placeholder
        self.onSubmit = onSubmit
        self.onClear = onClear
    }
    
    var body: some View {
        VStack(spacing: 0) {
            // Main input container
            inputContainer
                .padding(.bottom, isRecording ? AppTheme.standardPadding : 0)
            
            // Recording indicator (when voice input is active)
            if isRecording {
                recordingIndicator
                    .transition(.asymmetric(
                        insertion: .scale.combined(with: .opacity),
                        removal: .opacity
                    ))
            }
        }
        .onAppear {
            setupKeyboardObservers()
            Task {
                _ = await speechRecognizer.requestPermission()
            }
        }
        .onDisappear {
            removeKeyboardObservers()
        }
        .alert("Microphone Permission Required", isPresented: $showPermissionAlert) {
            Button("Settings") { openSettings() }
            Button("Cancel", role: .cancel) { }
        } message: {
            Text("Please allow microphone access in Settings to use voice input.")
        }
        .onChange(of: speechRecognizer.transcript) { newValue in
            // Update text field with voice transcript in real-time
            if isRecording && !newValue.isEmpty {
                text = newValue
            }
        }
        .onChange(of: speechRecognizer.isRecording) { newValue in
            withAnimation(.easeInOut(duration: animationDuration)) {
                isRecording = newValue
                waveformAnimating = newValue
                
                // Auto-focus text field when recording stops
                if !newValue {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                        isTextFieldFocused = true
                    }
                }
            }
        }
    }
    
    // MARK: - Input Container
    
    private var inputContainer: some View {
        HStack(spacing: 12) {
            // Text input field
            textFieldContainer
            
            // Action buttons
            actionButtons
        }
        .padding(.bottom, keyboardHeight > 0 ? 8 : 0) // Add padding when keyboard is visible
        .animation(.easeInOut(duration: 0.3), value: keyboardHeight)
    }
    
    private var textFieldContainer: some View {
        HStack(spacing: 10) {
            // Search/text icon
            Image(systemName: "magnifyingglass")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            
            // Text field
            TextField(placeholder, text: $text, axis: .vertical)
                .focused($isTextFieldFocused)
                .font(AppTheme.bodyFont)
                .textFieldStyle(.plain)
                .submitLabel(.search)
                .lineLimit(1...4) // Allow expansion but limit to 4 lines
                .disabled(isRecording) // Disable during voice input
                .onChange(of: text) { newValue in
                    // Limit text length
                    if newValue.count > maxTextLength {
                        text = String(newValue.prefix(maxTextLength))
                    }
                }
                .onSubmit {
                    handleSubmit()
                }
            
            // Clear button (when text is not empty)
            if !text.isEmpty {
                Button(action: handleClear) {
                    Image(systemName: "xmark.circle.fill")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .transition(.scale.combined(with: .opacity))
                .accessibilityLabel("Clear text")
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(
            // System background so the field stays legible in both Light and Dark Mode.
            // (overlay for the border keeps this compatible with iOS 16.)
            RoundedRectangle(cornerRadius: 16)
                .fill(Color(.secondarySystemGroupedBackground))
                .overlay(
                    RoundedRectangle(cornerRadius: 16)
                        .stroke(
                            isTextFieldFocused ? Color.blue.opacity(0.5) : Color(.systemGray4),
                            lineWidth: isTextFieldFocused ? 2 : 1
                        )
                )
        )
        .shadow(
            color: .black.opacity(isTextFieldFocused ? 0.1 : 0.05),
            radius: isTextFieldFocused ? 6 : 3,
            x: 0,
            y: isTextFieldFocused ? 2 : 1
        )
        .scaleEffect(isTextFieldFocused ? 1.02 : 1.0)
        .animation(.easeInOut(duration: animationDuration), value: isTextFieldFocused)
    }
    
    // MARK: - Action Buttons
    
    private var actionButtons: some View {
        HStack(spacing: 10) {
            // Microphone button
            microphoneButton
            
            // Send button
            sendButton
        }
    }
    
    private var microphoneButton: some View {
        Button(action: {}) {
            ZStack {
                Circle()
                    .fill(micButtonColor)
                    .frame(width: 50, height: 50)
                    .scaleEffect(micPressed ? 0.95 : 1.0)
                    .scaleEffect(isRecording ? 1.1 : 1.0)
                
                Image(systemName: micButtonIcon)
                    .font(.system(size: 20, weight: .medium))
                    .foregroundStyle(.white)
                    .scaleEffect(isRecording && waveformAnimating ? 1.2 : 1.0)
            }
        }
        .offset(dragOffset)
        .simultaneousGesture(
            DragGesture(minimumDistance: 0)
                .onChanged { value in
                    // Start recording on press
                    if !micPressed {
                        handleMicrophonePress()
                    }
                    
                    // Visual feedback during drag
                    withAnimation(.easeInOut(duration: 0.1)) {
                        dragOffset = CGSize(
                            width: value.translation.width * 0.1,
                            height: value.translation.height * 0.1
                        )
                        micPressed = true
                    }
                }
                .onEnded { _ in
                    // Stop recording on release
                    handleMicrophoneRelease()
                    
                    // Reset visual state
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.6)) {
                        dragOffset = .zero
                        micPressed = false
                    }
                }
        )
        .animation(.easeInOut(duration: animationDuration), value: isRecording)
        .accessibilityLabel(isRecording ? "Stop recording" : "Start recording")
        .accessibilityHint("Hold to record voice input")
    }
    
    private var sendButton: some View {
        Button(action: handleSubmit) {
            Image(systemName: "arrow.up.circle.fill")
                .font(.system(size: 50))
                .foregroundStyle(canSubmit ? Color.blue : Color(.systemGray4))
                .scaleEffect(canSubmit ? 1.0 : 0.9)
        }
        .disabled(!canSubmit)
        .animation(.easeInOut(duration: animationDuration), value: canSubmit)
        .accessibilityLabel("Submit")
    }
    
    // MARK: - Recording Indicator
    
    private var recordingIndicator: some View {
        VStack(spacing: 12) {
            // Recording status
            HStack(spacing: 10) {
                Image(systemName: "waveform")
                    .foregroundStyle(.red)
                    .scaleEffect(waveformAnimating ? 1.2 : 0.8)
                    .animation(
                        .easeInOut(duration: 0.8).repeatForever(autoreverses: true),
                        value: waveformAnimating
                    )
                
                Text(speechRecognizer.transcript.isEmpty ? "Listening…" : "Recording")
                    .font(AppTheme.captionFont)
                    .foregroundStyle(.secondary)
                
                Spacer()
                
                Text("Release to stop")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Color(.systemGray6))
                    .clipShape(Capsule())
            }
            
            // Live transcript preview
            if !speechRecognizer.transcript.isEmpty {
                ScrollView {
                    Text(speechRecognizer.transcript)
                        .font(AppTheme.bodyFont)
                        .foregroundStyle(.primary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(12)
                        .background(
                            RoundedRectangle(cornerRadius: 12)
                                .fill(Color(.systemGray6))
                        )
                }
                .frame(maxHeight: 100)
            }
            
            // Error handling
            if let error = speechRecognizer.error {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                    Text(error)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(Color(.systemOrange).opacity(0.1))
                .clipShape(RoundedRectangle(cornerRadius: 8))
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(
            RoundedRectangle(cornerRadius: 16)
                .fill(Color(.systemBackground))
                .shadow(color: .black.opacity(0.05), radius: 4, x: 0, y: 2)
        )
    }
    
    // MARK: - Computed Properties
    
    private var canSubmit: Bool {
        !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !isRecording
    }
    
    private var micButtonColor: Color {
        if isRecording {
            return .red
        }
        return .blue
    }
    
    private var micButtonIcon: String {
        if isRecording {
            return "stop.fill"
        }
        return "mic.fill"
    }
    
    // MARK: - Actions
    
    private func handleSubmit() {
        // Dismiss keyboard
        isTextFieldFocused = false
        
        // Trim whitespace and ensure we have content
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        
        // Call submit handler
        onSubmit()
    }
    
    private func handleClear() {
        // Stop any ongoing recording
        if isRecording {
            speechRecognizer.stopRecording()
        }
        
        // Clear text and call clear handler
        text = ""
        onClear()
        
        // Refocus text field for immediate input
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
            isTextFieldFocused = true
        }
    }
    
    private func handleMicrophonePress() {
        guard !isRecording else { return }
        
        // Dismiss keyboard before starting recording
        isTextFieldFocused = false
        
        // Haptic feedback
        let impactFeedback = UIImpactFeedbackGenerator(style: .medium)
        impactFeedback.impactOccurred()
        
        Task {
            do {
                try await speechRecognizer.startRecording()
            } catch {
                await MainActor.run {
                    if error.localizedDescription.contains("not authorized") ||
                       error.localizedDescription.contains("denied") {
                        showPermissionAlert = true
                    }
                }
            }
        }
    }
    
    private func handleMicrophoneRelease() {
        guard isRecording else { return }
        
        // Haptic feedback
        let impactFeedback = UIImpactFeedbackGenerator(style: .light)
        impactFeedback.impactOccurred()
        
        speechRecognizer.stopRecording()
        
        // Process the final transcript
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            let transcript = speechRecognizer.transcript.trimmingCharacters(in: .whitespacesAndNewlines)
            if !transcript.isEmpty {
                text = transcript
                
                // Auto-submit if we have good content
                let wordCount = transcript.components(separatedBy: .whitespacesAndNewlines).count
                if wordCount >= 3 {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                        handleSubmit()
                    }
                }
            }
        }
    }
    
    private func openSettings() {
        guard let settingsURL = URL(string: UIApplication.openSettingsURLString) else { return }
        UIApplication.shared.open(settingsURL)
    }
    
    // MARK: - Keyboard Handling
    
    private func setupKeyboardObservers() {
        // Avoid registering twice if the view re-appears.
        guard keyboardObservers.isEmpty else { return }

        let center = NotificationCenter.default
        let showToken = center.addObserver(
            forName: UIResponder.keyboardWillShowNotification,
            object: nil,
            queue: .main
        ) { notification in
            handleKeyboardShow(notification)
        }

        let hideToken = center.addObserver(
            forName: UIResponder.keyboardWillHideNotification,
            object: nil,
            queue: .main
        ) { _ in
            withAnimation(.easeInOut(duration: 0.3)) {
                keyboardHeight = 0
            }
        }

        keyboardObservers = [showToken, hideToken]
    }

    private func removeKeyboardObservers() {
        let center = NotificationCenter.default
        keyboardObservers.forEach(center.removeObserver(_:))
        keyboardObservers = []
    }
    
    private func handleKeyboardShow(_ notification: Notification) {
        guard let keyboardFrame = notification.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? NSValue else {
            return
        }
        
        let keyboardRect = keyboardFrame.cgRectValue
        let keyboardTop = UIScreen.main.bounds.height - keyboardRect.height
        
        withAnimation(.easeInOut(duration: 0.3)) {
            keyboardHeight = max(0, UIScreen.main.bounds.height - keyboardTop - 100) // Safe area adjustment
        }
    }
}

// MARK: - Preview

#Preview {
    struct PreviewWrapper: View {
        @State private var text = ""
        
        var body: some View {
            VStack {
                Spacer()
                
                EnhancedInputView(
                    text: $text,
                    onSubmit: {
                        print("Submitted: \(text)")
                    },
                    onClear: {
                        print("Cleared")
                    }
                )
                .padding()
                
                Spacer()
                
                Text("Current text: \(text)")
                    .padding()
                
                Spacer()
            }
            .background(Color(.systemGroupedBackground))
        }
    }
    
    return PreviewWrapper()
}
