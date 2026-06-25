//
//  TroubleshootFlowView.swift
//  MobileTroubleshooter
//
//  Created on June 03, 2026.
//

import SwiftUI
import Combine

/// Main view that manages the troubleshooting flow state machine
struct TroubleshootFlowView: View {
    @StateObject private var viewModel = TroubleshootFlowViewModel()
    @State private var showingEval = false

    var body: some View {
        NavigationStack {
            Group {
                switch viewModel.state {
                case .idle:
                    idleView

                case .loading:
                    loadingView
                    
                case .checkQuestion(let cause, let causeIndex):
                    CheckQuestionView(
                        cause: cause,
                        causeIndex: causeIndex,
                        totalCauses: viewModel.totalCauses
                    ) { answer in
                        viewModel.handleCheckAnswer(answer)
                    }
                    
                case .steps(let cause, let stepIndex):
                    StepByStepView(
                        cause: cause,
                        stepIndex: stepIndex
                    ) {
                        viewModel.nextStep()
                    } onComplete: {
                        viewModel.completeSteps()
                    }
                    
                case .verify(let cause):
                    VerifyView(cause: cause) {
                        viewModel.handleVerifyFixed()
                    } onNotFixed: {
                        viewModel.handleVerifyNotFixed()
                    }
                    
                case .fallback(let fallback):
                    FallbackView(fallback: fallback) {
                        viewModel.startOver()
                    }
                    
                case .done:
                    DoneView {
                        viewModel.startOver()
                    }
                    
                case .error(let message):
                    errorView(message)
                }
            }
            .navigationBarHidden(viewModel.state != .idle)
            .navigationTitle("Mobile Troubleshooter")
            .navigationBarTitleDisplayMode(.large)
            #if DEBUG
            .toolbar {
                if case .idle = viewModel.state {
//                    ToolbarItem(placement: .topBarLeading) {
//                        Button {
//                            showingEval = true
//                        } label: {
//                            Image(systemName: "checklist")
//                        }
//                        .accessibilityLabel("API Evaluation")
//                    }
                }
            }
            .sheet(isPresented: $showingEval) {
//                EvaluationView()
            }
            .onAppear {
                if ProcessInfo.processInfo.arguments.contains("-uiSeedFlow") {
                    viewModel.seedForUITesting()
                }
            }
            #endif
        }
    }

    // MARK: - Private Views

    private var idleView: some View {
        VStack(spacing: AppTheme.largePadding) {

            // Header
            VStack(spacing: AppTheme.standardPadding) {
                Image(systemName: "wrench.and.screwdriver.fill")
                    .font(.system(size: 38, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 84, height: 84)
                    .background(Circle().fill(AppTheme.accentGradient))
                    .shadow(color: AppTheme.primaryAction.opacity(0.35), radius: 12, x: 0, y: 6)

                Text("What's wrong with your phone?")
                    .font(AppTheme.headingFont)
                    .foregroundColor(AppTheme.primaryText)
                    .multilineTextAlignment(.center)

                Text("Describe the problem and I'll guide you through fixing it, one step at a time")
                    .font(AppTheme.captionFont)
                    .foregroundColor(AppTheme.secondaryText)
                    .multilineTextAlignment(.center)

                backendStatusBadge
            }
            .frame(maxWidth: .infinity)
            .cardStyle()
            
            // Enhanced input with text field and microphone
            EnhancedInputView(
                text: $viewModel.problemText,
                placeholder: "Describe your phone problem…",
                onSubmit: {
                    if !viewModel.problemText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        viewModel.processProblem(viewModel.problemText)
                    }
                },
                onClear: {
                    viewModel.problemText = ""
                }
            )
            
            Spacer()
        }
        .padding(AppTheme.standardPadding)
        .background(Color(.systemGroupedBackground))
        .task { await viewModel.refreshBackendStatus() }
    }

    private var backendStatusBadge: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(viewModel.backendOnline ? Color.green : Color.orange)
                .frame(width: 8, height: 8)
            Text(viewModel.backendOnline
                 ? "Service ready"
                 : "Service may take ~30s to wake up")
                .font(AppTheme.captionFont)
                .foregroundColor(AppTheme.secondaryText)
        }
    }

    private var loadingView: some View {
        VStack(spacing: AppTheme.largePadding) {
            
            Spacer()
            
            VStack(spacing: AppTheme.standardPadding) {
                ProgressView()
                    .scaleEffect(2.0)
                    .tint(AppTheme.primaryAction)
                
                Text("Finding a solution...")
                    .font(AppTheme.headingFont)
                    .foregroundColor(AppTheme.primaryText)
                
                Text("This may take a moment")
                    .font(AppTheme.bodyFont)
                    .foregroundColor(AppTheme.secondaryText)
            }
            
            Spacer()
        }
        .padding(AppTheme.standardPadding)
        .background(Color(.systemGroupedBackground))
    }
    
    private func errorView(_ message: String) -> some View {
        VStack(spacing: AppTheme.largePadding) {
            
            Spacer()
            
            VStack(spacing: AppTheme.standardPadding) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 60))
                    .foregroundColor(AppTheme.errorColor)
                
                Text("Something Went Wrong")
                    .font(AppTheme.headingFont)
                    .foregroundColor(AppTheme.primaryText)
                
                Text(message)
                    .font(AppTheme.bodyFont)
                    .foregroundColor(AppTheme.secondaryText)
                    .multilineTextAlignment(.center)
            }
            .cardStyle()
            
            Button("Try Again") {
                viewModel.startOver()
            }
            .primaryButtonStyle()
            
            Spacer()
        }
        .padding(AppTheme.standardPadding)
        .background(Color(.systemGroupedBackground))
    }
}

// MARK: - Flow State

enum FlowState: Equatable {
    case idle
    case loading
    case checkQuestion(cause: Cause, causeIndex: Int)
    case steps(cause: Cause, stepIndex: Int)
    case verify(cause: Cause)
    case fallback(Fallback)
    case done
    case error(String)

    static func == (lhs: FlowState, rhs: FlowState) -> Bool {
        switch (lhs, rhs) {
        case (.idle, .idle), (.loading, .loading), (.done, .done):
            return true
        case (.checkQuestion(_, let lIndex), .checkQuestion(_, let rIndex)):
            return lIndex == rIndex
        case (.steps(_, let lIndex), .steps(_, let rIndex)):
            return lIndex == rIndex
        case (.verify(let lCause), .verify(let rCause)):
            return lCause.cause == rCause.cause
        case (.fallback(let lFallback), .fallback(let rFallback)):
            return lFallback.message == rFallback.message
        case (.error(let lMessage), .error(let rMessage)):
            return lMessage == rMessage
        default:
            return false
        }
    }
}

// MARK: - Flow View Model

@MainActor
final class TroubleshootFlowViewModel: ObservableObject {
    @Published var state: FlowState = .idle
    @Published var problemText: String = ""
    @Published var backendOnline: Bool = false

    private var diagnoseResponse: DiagnoseResponse?
    private var currentCauseIndex = 0
    private var currentStepIndex = 0
    private var currentSessionId: String = ""
    private let database = QueryHistoryDatabase.shared

    init() {
        Task { await refreshBackendStatus() }
    }

    /// Pings the backend so the idle screen can warn about the free-tier cold start.
    func refreshBackendStatus() async {
        backendOnline = await DiagnoseService.shared.checkHealth()
    }

    var totalCauses: Int {
        return diagnoseResponse?.symptom?.causes.filter(\.appliesToiOS).count ?? 0
    }
    
    private var filteredCauses: [Cause] {
        return diagnoseResponse?.symptom?.causes.filter(\.appliesToiOS) ?? []
    }
    
    func processProblem(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        state = .loading
        currentSessionId = UUID().uuidString

        Task {
            do {
                let response = try await DiagnoseService.shared.diagnose(text: trimmed)

                // Log the query (intent/confidence) so History & Analytics have data.
                await database.saveQuery(
                    trimmed,
                    response: response,
                    wasSuccessful: false,
                    sessionId: currentSessionId
                )

                self.startFlow(with: response)
            } catch {
                self.state = .error(error.localizedDescription)
            }
        }
    }

    /// Drives the state machine from a diagnosis result. Separated from `processProblem`
    /// so the flow logic is testable without hitting the network.
    func startFlow(with response: DiagnoseResponse) {
        diagnoseResponse = response
        currentCauseIndex = 0
        currentStepIndex = 0

        if response.needsClarification {
            // Low confidence — go straight to the escalation fallback.
            if let fallback = response.symptom?.fallback {
                state = .fallback(fallback)
            } else {
                state = .error("Could not understand your problem. Please try describing it differently.")
            }
        } else {
            showNextCause()
        }
    }
    
    func handleCheckAnswer(_ answer: Bool) {
        guard let causes = diagnoseResponse?.symptom?.causes.filter(\.appliesToiOS),
              currentCauseIndex < causes.count else {
            state = .error("Invalid state")
            return
        }
        
        let currentCause = causes[currentCauseIndex]
        
        if answer {
            // User confirmed this cause applies.
            // Prefer guided steps whenever this cause actually has any; otherwise escalate.
            if currentCause.actionType == "guide" && !currentCause.iosSteps.isEmpty {
                currentStepIndex = 0
                state = .steps(cause: currentCause, stepIndex: 0)
            } else {
                // "escalate", or a guide with no usable steps — show the escalation message.
                let fallback = Fallback(
                    actionType: "escalate",
                    message: currentCause.message
                        ?? diagnoseResponse?.symptom?.fallback.message
                        ?? "Please contact support for further assistance.",
                    linkLookup: diagnoseResponse?.symptom?.fallback.linkLookup
                )
                state = .fallback(fallback)
            }
        } else {
            // User said this cause doesn't apply, try next cause
            currentCauseIndex += 1
            showNextCause()
        }
    }
    
    func nextStep() {
        guard case .steps(let cause, _) = state else { return }
        
        currentStepIndex += 1
        
        if currentStepIndex < cause.iosSteps.count {
            state = .steps(cause: cause, stepIndex: currentStepIndex)
        } else {
            // All steps completed, verify
            state = .verify(cause: cause)
        }
    }
    
    func completeSteps() {
        guard case .steps(let cause, _) = state else { return }
        state = .verify(cause: cause)
    }
    
    func handleVerifyFixed() {
        state = .done
        let sessionId = currentSessionId
        Task { await database.updateQuerySuccess(sessionId: sessionId, wasSuccessful: true) }
    }
    
    func handleVerifyNotFixed() {
        // Try next cause
        currentCauseIndex += 1
        showNextCause()
    }
    
    private func showNextCause() {
        let causes = filteredCauses
        
        if currentCauseIndex < causes.count {
            let nextCause = causes[currentCauseIndex]
            state = .checkQuestion(cause: nextCause, causeIndex: currentCauseIndex)
        } else {
            // All causes exhausted, show fallback
            if let fallback = diagnoseResponse?.symptom?.fallback {
                state = .fallback(fallback)
            } else {
                state = .error("Unable to find a solution. Please try describing your problem differently.")
            }
        }
    }
    
    func startOver() {
        state = .idle
        problemText = ""
        diagnoseResponse = nil
        currentCauseIndex = 0
        currentStepIndex = 0
    }

    #if DEBUG
    /// Seeds a deterministic diagnosis so UI tests can walk the flow without the network.
    func seedForUITesting() {
        guard state == .idle else { return }
        let cause = Cause(
            cause: "airplane_mode", actionType: "guide", buildPhase: 1,
            check: "Is airplane mode on?",
            steps: ["ios": ["Open Control Center", "Turn off airplane mode"]],
            verify: "Does a page load now?", message: nil, os: ["ios"])
        startFlow(with: DiagnoseResponse(
            predictedIntent: "no_internet", confidence: 0.9, needsClarification: false,
            symptom: Symptom(id: "no_internet", classifierIntent: "NO_INTERNET",
                             causes: [cause],
                             fallback: Fallback(actionType: "escalate",
                                                message: "Contact your carrier.", linkLookup: nil)),
            alternatives: []))
    }
    #endif
}

#Preview {
    TroubleshootFlowView()
}
