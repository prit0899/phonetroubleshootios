//
//  ScamAnalyzerView.swift
//  phoneTroubleshoot
//
//  "Is this a scam?" — the user pastes a suspicious message, email, or link and gets a
//  plain-language verdict. The engine is a deterministic, on-device rule set (no network),
//  tuned for the scams that actually target the 45+ audience: fake virus pop-ups, prize
//  notifications, support impersonation, and credential phishing.
//

import SwiftUI

// MARK: - Rule engine (pure, testable)

nonisolated enum ScamAnalyzer {

    enum Verdict: Equatable {
        case likelyScam
        case suspicious
        case looksOK
    }

    struct Result: Equatable {
        let verdict: Verdict
        let reasons: [String]
        let advice: String
    }

    /// One weighted signal: if any keyword appears, `reason` is reported and `weight` added.
    private struct Signal {
        let weight: Int
        let reason: String
        let keywords: [String]
    }

    private static let signals: [Signal] = [
        Signal(weight: 3, reason: "Asks for a password, code, or PIN — real companies never do this",
               keywords: ["password", "passcode", "verification code", "one-time code", "otp",
                          "pin number", "security code", "login code"]),
        Signal(weight: 3, reason: "Asks for payment by gift card, crypto, or wire — a classic scam sign",
               keywords: ["gift card", "itunes card", "google play card", "steam card",
                          "bitcoin", "crypto", "wire transfer", "western union", "moneygram"]),
        Signal(weight: 3, reason: "Claims your phone has a virus — pop-ups can't actually scan your phone",
               keywords: ["virus", "infected", "malware detected", "has been hacked", "trojan detected"]),
        Signal(weight: 3, reason: "Says you won a prize or lottery you never entered",
               keywords: ["you won", "you've won", "you have won", "winner", "prize", "lottery",
                          "claim your reward", "congratulations you"]),
        Signal(weight: 2, reason: "Asks for money or a fee to receive something",
               keywords: ["pay to claim", "pay a fee", "processing fee", "shipping fee",
                          "small fee", "advance payment"]),
        Signal(weight: 2, reason: "Pretends to be support, a company, or the government",
               keywords: ["apple support", "microsoft support", "amazon security", "your bank",
                          "tech support", "irs", "social security", "customs", "from support"]),
        Signal(weight: 2, reason: "Pressures you to act right now — urgency is how scams work",
               keywords: ["act now", "immediately", "urgent", "within 24 hours", "right away",
                          "account will be closed", "suspended", "final notice", "last warning"]),
        Signal(weight: 2, reason: "Tells you to call a number from the message itself",
               keywords: ["call this number", "call now", "call immediately", "call us at"]),
        Signal(weight: 2, reason: "Asks you to tap a link to 'verify' or 'update' your account",
               keywords: ["click here", "click the link", "verify your account", "confirm your identity",
                          "update your payment", "re-activate", "unlock your account"]),
    ]

    static func analyze(_ text: String) -> Result {
        let lower = text.lowercased()
        var score = 0
        var reasons: [String] = []

        for signal in signals where signal.keywords.contains(where: { lower.contains($0) }) {
            score += signal.weight
            reasons.append(signal.reason)
        }

        if let linkReason = suspiciousLinkReason(in: lower) {
            score += 2
            reasons.append(linkReason)
        }

        let verdict: Verdict = score >= 5 ? .likelyScam : (score >= 2 ? .suspicious : .looksOK)
        return Result(verdict: verdict, reasons: reasons, advice: advice(for: verdict))
    }

    /// Flags link patterns scammers favor: raw IP addresses, link shorteners,
    /// and brand names with digits swapped in (app1e, paypa1, amaz0n…).
    static func suspiciousLinkReason(in lowercasedText: String) -> String? {
        // http://12.34.56.78/… — a numeric address instead of a real site name
        if lowercasedText.range(of: #"https?://\d{1,3}\.\d{1,3}\.\d{1,3}\.\d{1,3}"#,
                                options: .regularExpression) != nil {
            return "Contains a link that goes to a numeric address instead of a real website"
        }

        let shorteners = ["bit.ly/", "tinyurl.com/", "t.co/", "goo.gl/", "is.gd/", "cutt.ly/"]
        if shorteners.contains(where: { lowercasedText.contains($0) }) {
            return "Uses a shortened link that hides where it really goes"
        }

        let lookalikes = ["app1e", "appie", "paypa1", "amaz0n", "g00gle", "micros0ft",
                          "faceb00k", "netfl1x", "wa1mart", "1cloud"]
        if lookalikes.contains(where: { lowercasedText.contains($0) }) {
            return "Contains a fake look-alike of a well-known company name"
        }

        return nil
    }

    private static func advice(for verdict: Verdict) -> String {
        switch verdict {
        case .likelyScam:
            return "This looks like a scam. Don't reply, don't tap any links, and never share " +
                   "passwords or codes. Delete it — and if money or accounts are involved, " +
                   "contact the real company using the number on their official website."
        case .suspicious:
            return "Be careful with this one. Don't tap links or share information. If it claims " +
                   "to be from a company you use, contact them directly through their official " +
                   "app or website instead."
        case .looksOK:
            return "Nothing obviously suspicious was found. Still, never share passwords or " +
                   "codes, and when in doubt, ask someone you trust before acting."
        }
    }
}

// MARK: - Screen

struct ScamAnalyzerView: View {
    @State private var inputText = ""
    @State private var result: ScamAnalyzer.Result?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: AppTheme.largePadding) {
                inputCard
                if let result {
                    resultCard(result)
                }
            }
            .padding(AppTheme.standardPadding)
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle("Is this a scam?")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var inputCard: some View {
        VStack(alignment: .leading, spacing: AppTheme.standardPadding) {
            Text("Paste the suspicious message, email, or link here:")
                .font(AppTheme.bodyFont)
                .foregroundStyle(.primary)

            TextEditor(text: $inputText)
                .font(AppTheme.bodyFont)
                .frame(minHeight: 130)
                .padding(8)
                .scrollContentBackground(.hidden)
                .background(
                    RoundedRectangle(cornerRadius: AppTheme.cornerRadius)
                        .fill(Color(.systemGray6))
                )
                .accessibilityLabel("Suspicious message")

            HStack(spacing: AppTheme.smallPadding) {
                Button {
                    if let pasted = UIPasteboard.general.string {
                        inputText = pasted
                    }
                } label: {
                    Label("Paste", systemImage: "doc.on.clipboard")
                }
                .secondaryButtonStyle()

                Button {
                    result = ScamAnalyzer.analyze(inputText)
                } label: {
                    Label("Check it", systemImage: "magnifyingglass")
                }
                .primaryButtonStyle(isEnabled: !trimmedInput.isEmpty)
                .disabled(trimmedInput.isEmpty)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardStyle()
    }

    private var trimmedInput: String {
        inputText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func resultCard(_ result: ScamAnalyzer.Result) -> some View {
        VStack(alignment: .leading, spacing: AppTheme.standardPadding) {
            HStack(spacing: 12) {
                Image(systemName: icon(for: result.verdict))
                    .font(.system(size: 44))
                    .foregroundStyle(color(for: result.verdict))
                Text(title(for: result.verdict))
                    .font(AppTheme.headingFont)
                    .foregroundStyle(color(for: result.verdict))
            }

            if !result.reasons.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Why:")
                        .font(AppTheme.bodyFont.weight(.semibold))
                    ForEach(result.reasons, id: \.self) { reason in
                        HStack(alignment: .top, spacing: 8) {
                            Image(systemName: "exclamationmark.circle.fill")
                                .foregroundStyle(color(for: result.verdict))
                                .padding(.top, 3)
                            Text(reason)
                                .font(AppTheme.captionFont)
                                .foregroundStyle(.primary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }

            Divider()

            Text(result.advice)
                .font(AppTheme.bodyFont)
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardStyle()
    }

    private func icon(for verdict: ScamAnalyzer.Verdict) -> String {
        switch verdict {
        case .likelyScam: return "xmark.octagon.fill"
        case .suspicious: return "exclamationmark.triangle.fill"
        case .looksOK: return "checkmark.shield.fill"
        }
    }

    private func color(for verdict: ScamAnalyzer.Verdict) -> Color {
        switch verdict {
        case .likelyScam: return .red
        case .suspicious: return .orange
        case .looksOK: return .green
        }
    }

    private func title(for verdict: ScamAnalyzer.Verdict) -> String {
        switch verdict {
        case .likelyScam: return "Likely a scam"
        case .suspicious: return "Be careful"
        case .looksOK: return "Looks okay"
        }
    }
}

#Preview {
    NavigationStack {
        ScamAnalyzerView()
    }
}
