//
//  EvaluationView.swift
//  phoneTroubleshoot
//
//  A lightweight QA harness for grading the /diagnose API against a fixed dataset.
//  Loads `eval_queries.json` from the bundle, runs each query through the backend,
//  and records a graded row into the `eval_results` SQLite table.
//

import SwiftUI

// MARK: - Models

/// How the backend produced an answer, derived from confidence.
enum DiagnoseRoute {
    /// The backend returns confidence of exactly 1.0 for an exact keyword hit;
    /// anything else means the ML classifier ran.
    static func classify(confidence: Double?) -> String {
        confidence == 1.0 ? "keyword" : "classifier"
    }
}

/// One row of the evaluation dataset (bundled `eval_queries.json`).
struct EvalQuery: Decodable, Identifiable {
    let id: Int
    let queryText: String
    let trueIntent: String?

    enum CodingKeys: String, CodingKey {
        case id
        case queryText = "query_text"
        case trueIntent = "true_intent"
    }
}

/// A graded evaluation result, mirroring the `eval_results` table columns.
struct EvalResult {
    let id: Int
    var queryText: String
    var trueIntent: String?
    var predictedIntent: String?
    var confidence: Double?
    var detectOk: Bool?
    var correctIntent: String?
    var suggestionOk: Bool?
    var needsClarification: Bool?
    var route: String?
    var notes: String?
}

/// Loads the bundled evaluation dataset.
enum EvalDataset {
    static func load() -> [EvalQuery] {
        guard let url = Bundle.main.url(forResource: "eval_queries", withExtension: "json"),
              let data = try? Data(contentsOf: url) else {
            return []
        }
        return (try? JSONDecoder().decode([EvalQuery].self, from: data)) ?? []
    }
}

// MARK: - List screen

struct EvaluationView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var queries: [EvalQuery] = []
    @State private var graded: [Int: EvalResult] = [:]
    @State private var isRunningAll = false
    @State private var runDone = 0
    @State private var runFailed = 0
    private let database = QueryHistoryDatabase.shared

    var body: some View {
        NavigationStack {
            Group {
                if queries.isEmpty {
                    emptyState
                } else {
                    List {
                        Section {
                            ForEach(queries) { query in
                                NavigationLink {
                                    EvaluationDetailView(query: query, existing: graded[query.id]) { saved in
                                        graded[saved.id] = saved
                                    }
                                } label: {
                                    row(for: query)
                                }
                            }
                        } header: {
                            if isRunningAll {
                                Text("Running… \(runDone)/\(queries.count)")
                            } else if runFailed > 0 {
                                Text("\(graded.count) of \(queries.count) run · \(runFailed) failed (tap Run all to retry)")
                            } else {
                                Text("\(graded.count) of \(queries.count) graded")
                            }
                        } footer: {
                            if let path = database.databaseFilePath {
                                Text("DB: \(path)")
                                    .font(.caption2)
                                    .textSelection(.enabled)
                            }
                        }
                    }
                }
            }
            .navigationTitle("API Evaluation")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("Done") { dismiss() }
                        .disabled(isRunningAll)
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    if isRunningAll {
                        ProgressView()
                    } else {
                        Button {
                            Task { await runAll() }
                        } label: {
                            Label("Run all", systemImage: "play.fill")
                        }
                        .disabled(queries.isEmpty)
                    }
                }
            }
            .task { await load() }
        }
    }

    private func row(for query: EvalQuery) -> some View {
        let result = graded[query.id]
        return VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("#\(query.id)")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                Text(query.queryText)
                    .font(.subheadline)
                    .lineLimit(2)
            }
            if let result, result.predictedIntent != nil {
                HStack(spacing: 8) {
                    Text(result.predictedIntent ?? "—")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    gradeChip("detect", result.detectOk)
                    gradeChip("fix", result.suggestionOk)
                    if let route = result.route {
                        Text(route)
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    }
                }
            } else {
                Text("Not run yet")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(.vertical, 2)
    }

    @ViewBuilder
    private func gradeChip(_ label: String, _ value: Bool?) -> some View {
        if let value {
            Label(label, systemImage: value ? "checkmark.circle.fill" : "xmark.circle.fill")
                .labelStyle(.titleAndIcon)
                .font(.caption2)
                .foregroundStyle(value ? .green : .red)
        }
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            Image(systemName: "tray")
                .font(.system(size: 50))
                .foregroundStyle(.secondary)
            Text("No evaluation dataset")
                .font(.headline)
            Text("Add an `eval_queries.json` file to the app bundle.\nFormat: an array of { id, query_text, true_intent }.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(32)
    }

    private func load() async {
        queries = EvalDataset.load()
        let saved = await database.getEvalResults()
        graded = Dictionary(uniqueKeysWithValues: saved.map { ($0.id, $0) })
    }

    /// Fires every query through /diagnose in sequence, auto-filling the API-derived
    /// fields (predicted_intent, confidence, route, needs_clarification) while preserving
    /// any manual grades already entered. Failed calls are counted so you can re-run.
    private func runAll() async {
        isRunningAll = true
        runDone = 0
        runFailed = 0

        for query in queries {
            // Start from the existing graded row so manual fields survive a re-run.
            var result = graded[query.id] ?? EvalResult(
                id: query.id, queryText: query.queryText, trueIntent: query.trueIntent,
                predictedIntent: nil, confidence: nil, detectOk: nil, correctIntent: nil,
                suggestionOk: nil, needsClarification: nil, route: nil, notes: nil
            )

            do {
                let resp = try await DiagnoseService.shared.diagnose(text: query.queryText)
                result.predictedIntent = resp.predictedIntent
                result.confidence = resp.confidence
                result.needsClarification = resp.needsClarification
                result.route = DiagnoseRoute.classify(confidence: resp.confidence)
                // Default the auto-gradeable field only if it hasn't been graded yet.
                if result.detectOk == nil { result.detectOk = !resp.needsClarification }

                await database.upsertEvalResult(result)
                graded[query.id] = result
            } catch {
                runFailed += 1
            }
            runDone += 1
        }

        isRunningAll = false
    }
}

// MARK: - Detail / grading screen

struct EvaluationDetailView: View {
    let query: EvalQuery
    let existing: EvalResult?
    let onSaved: (EvalResult) -> Void

    @Environment(\.dismiss) private var dismiss
    private let database = QueryHistoryDatabase.shared

    @State private var isRunning = false
    @State private var response: DiagnoseResponse?
    @State private var errorText: String?

    // Captured from the API response
    @State private var predictedIntent: String?
    @State private var confidence: Double?
    @State private var needsClarification: Bool?
    @State private var route: String?

    // Manual grades
    @State private var detectOk: Bool?
    @State private var suggestionOk: Bool?
    @State private var correctIntent: String = ""
    @State private var notes: String = ""

    var body: some View {
        Form {
            Section("Query #\(query.id)") {
                Text(query.queryText).font(.body)
                LabeledContent("Expected intent", value: query.trueIntent ?? "—")
            }

            Section("API response") {
                Button {
                    Task { await run() }
                } label: {
                    HStack {
                        Image(systemName: "play.circle.fill")
                        Text(response == nil ? "Run /diagnose" : "Re-run /diagnose")
                        Spacer()
                        if isRunning { ProgressView() }
                    }
                }
                .disabled(isRunning)

                if let errorText {
                    Label(errorText, systemImage: "exclamationmark.triangle.fill")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }

                if response != nil {
                    LabeledContent("predicted_intent", value: predictedIntent ?? "—")
                    LabeledContent("confidence", value: confidence.map { String(format: "%.3f", $0) } ?? "—")
                    LabeledContent("route", value: route ?? "—")
                    LabeledContent("needs_clarification", value: (needsClarification ?? false) ? "yes" : "no")
                    if let causes = response?.symptom?.causes, !causes.isEmpty {
                        DisclosureGroup("Suggested causes (\(causes.count))") {
                            ForEach(Array(causes.enumerated()), id: \.offset) { _, cause in
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(cause.cause).font(.caption.weight(.semibold))
                                    if let check = cause.check {
                                        Text(check).font(.caption2).foregroundStyle(.secondary)
                                    }
                                }
                                .padding(.vertical, 2)
                            }
                        }
                    }
                }
            }

            Section("Your grade") {
                gradeRow("Understood the problem?", value: $detectOk)
                if detectOk == false {
                    TextField("Correct intent (it should have been…)", text: $correctIntent)
                        .textInputAutocapitalization(.never)
                }
                gradeRow("Were the steps / fix right?", value: $suggestionOk)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Notes").font(.caption).foregroundStyle(.secondary)
                    TextField("Anything odd…", text: $notes, axis: .vertical)
                        .lineLimit(1...4)
                }
            }

            Section {
                Button {
                    save()
                } label: {
                    Text("Save grade").frame(maxWidth: .infinity)
                }
                .disabled(response == nil)
            }
        }
        .navigationTitle("Evaluate")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear(perform: populateFromExisting)
    }

    private func gradeRow(_ title: String, value: Binding<Bool?>) -> some View {
        HStack {
            Text(title).font(.subheadline)
            Spacer()
            Button("Yes") { value.wrappedValue = true }
                .buttonStyle(.borderless)
                .foregroundStyle(value.wrappedValue == true ? .green : .secondary)
                .fontWeight(value.wrappedValue == true ? .bold : .regular)
            Button("No") { value.wrappedValue = false }
                .buttonStyle(.borderless)
                .foregroundStyle(value.wrappedValue == false ? .red : .secondary)
                .fontWeight(value.wrappedValue == false ? .bold : .regular)
        }
    }

    // MARK: - Actions

    private func populateFromExisting() {
        guard let existing else { return }
        predictedIntent = existing.predictedIntent
        confidence = existing.confidence
        needsClarification = existing.needsClarification
        route = existing.route
        detectOk = existing.detectOk
        suggestionOk = existing.suggestionOk
        correctIntent = existing.correctIntent ?? ""
        notes = existing.notes ?? ""
        // Mark as "already run" so the Save button enables without re-hitting the API.
        if existing.predictedIntent != nil {
            response = DiagnoseResponse(predictedIntent: existing.predictedIntent ?? "",
                                        confidence: existing.confidence,
                                        needsClarification: existing.needsClarification ?? false,
                                        symptom: nil, alternatives: [])
        }
    }

    private func run() async {
        isRunning = true
        errorText = nil
        do {
            let resp = try await DiagnoseService.shared.diagnose(text: query.queryText)
            response = resp
            predictedIntent = resp.predictedIntent
            confidence = resp.confidence
            needsClarification = resp.needsClarification
            route = DiagnoseRoute.classify(confidence: resp.confidence)
            // Pre-fill a sensible default the grader can override.
            if detectOk == nil { detectOk = !resp.needsClarification }
        } catch {
            errorText = error.localizedDescription
        }
        isRunning = false
    }

    private func save() {
        let result = EvalResult(
            id: query.id,
            queryText: query.queryText,
            trueIntent: query.trueIntent,
            predictedIntent: predictedIntent,
            confidence: confidence,
            detectOk: detectOk,
            correctIntent: detectOk == false ? (correctIntent.isEmpty ? nil : correctIntent) : nil,
            suggestionOk: suggestionOk,
            needsClarification: needsClarification,
            route: route,
            notes: notes.isEmpty ? nil : notes
        )
        Task {
            await database.upsertEvalResult(result)
            onSaved(result)
            dismiss()
        }
    }
}
