//
//  QueryHistoryView.swift
//  MobileTroubleshooter
//
//  Created on June 04, 2026.
//

import SwiftUI
import Combine

struct QueryHistoryView: View {
    private var database = QueryHistoryDatabase.shared
    @Environment(\.dismiss) private var dismiss
    @State private var queries: [QueryHistory] = []
    @State private var stats: QueryStats?
    @State private var isLoading = true
    @State private var showingDeleteConfirmation = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                // Statistics Card
                if let stats = stats {
                    statisticsCard(stats)
                        .padding(.horizontal)
                        .padding(.top)
                }
                
                // Query List
                if queries.isEmpty && !isLoading {
                    emptyStateView
                } else {
                    queryList
                }
            }
            .navigationTitle("Query History")
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("Done") { dismiss() }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    NavigationLink {
                        QueryAnalyticsView()
                    } label: {
                        Image(systemName: "chart.bar.xaxis")
                    }
                    .accessibilityLabel("Analytics")
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Clear Old") {
                        showingDeleteConfirmation = true
                    }
                    .disabled(queries.isEmpty)
                }
            }
            .alert("Clear Old Queries", isPresented: $showingDeleteConfirmation) {
                Button("Cancel", role: .cancel) { }
                Button("Clear (30+ days)", role: .destructive) {
                    deleteOldQueries()
                }
            } message: {
                Text("This will delete queries older than 30 days. This action cannot be undone.")
            }
        }
        .task {
            await loadData()
        }
        .refreshable {
            await loadData()
        }
    }
    
    // MARK: - Statistics Card
    
    private func statisticsCard(_ stats: QueryStats) -> some View {
        VStack(spacing: AppTheme.standardPadding) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Total Queries")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    Text("\(stats.totalQueries)")
                        .font(.title2)
                        .fontWeight(.semibold)
                }
                
                Spacer()
                
                VStack(alignment: .trailing, spacing: 4) {
                    Text("Success Rate")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    Text(stats.formattedSuccessRate)
                        .font(.title2)
                        .fontWeight(.semibold)
                        .foregroundColor(stats.successRate > 0.7 ? .green : stats.successRate > 0.4 ? .orange : .red)
                }
            }
            
            if stats.averageConfidence != nil {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Avg Confidence")
                            .font(.caption)
                            .foregroundColor(.secondary)
                        Text(stats.formattedAverageConfidence)
                            .font(.title2)
                            .fontWeight(.semibold)
                    }
                    
                    Spacer()
                    
                    VStack(alignment: .trailing, spacing: 4) {
                        Text("Successful")
                            .font(.caption)
                            .foregroundColor(.secondary)
                        Text("\(stats.successfulQueries)")
                            .font(.title2)
                            .fontWeight(.semibold)
                            .foregroundColor(.green)
                    }
                }
            }
        }
        .padding()
        .background(Color(.systemBackground))
        .cornerRadius(12)
        .shadow(color: .black.opacity(0.1), radius: 2, x: 0, y: 1)
    }
    
    // MARK: - Query List
    
    private var queryList: some View {
        List(queries, id: \.id) { query in
            QueryRowView(query: query)
                .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
        }
        .listStyle(.plain)
        .overlay {
            if isLoading {
                ProgressView()
                    .scaleEffect(1.5)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color(.systemGroupedBackground))
            }
        }
    }
    
    private var emptyStateView: some View {
        VStack(spacing: AppTheme.standardPadding) {
            Image(systemName: "clock.badge.questionmark")
                .font(.system(size: 60))
                .foregroundColor(.secondary)
            
            Text("No Query History")
                .font(.title2)
                .fontWeight(.semibold)
            
            Text("Your troubleshooting queries will appear here")
                .font(.body)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(.systemGroupedBackground))
    }
    
    // MARK: - Data Loading
    
    private func loadData() async {
        isLoading = true

        async let queriesTask = database.getRecentQueries(limit: 100)
        async let statsTask = database.getQueryStats()
        let (loadedQueries, loadedStats) = await (queriesTask, statsTask)

        self.queries = loadedQueries
        self.stats = loadedStats
        self.isLoading = false
    }
    
    private func deleteOldQueries() {
        Task {
            await database.deleteOldQueries(olderThanDays: 30)
            await loadData()
        }
    }
}

// MARK: - Query Row View

struct QueryRowView: View {
    let query: QueryHistory
    
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            // Query text
            Text(query.queryText)
                .font(.body)
                .foregroundColor(.primary)
                .lineLimit(3)
            
            // Metadata
            HStack {
                // Timestamp
                Text(RelativeDateTimeFormatter().localizedString(for: query.timestamp, relativeTo: Date()))
                    .font(.caption)
                    .foregroundColor(.secondary)
                
                Spacer()
                
                // Success indicator
                HStack(spacing: 4) {
                    Image(systemName: query.wasSuccessful ? "checkmark.circle.fill" : "xmark.circle.fill")
                        .foregroundColor(query.wasSuccessful ? .green : .red)
                        .font(.caption)
                    
                    Text(query.wasSuccessful ? "Resolved" : "Unresolved")
                        .font(.caption)
                        .foregroundColor(query.wasSuccessful ? .green : .red)
                }
            }
            
            // Intent and confidence (if available)
            if let intent = query.predictedIntent {
                HStack {
                    Text("Intent:")
                        .font(.caption2)
                        .foregroundColor(.secondary)
                    
                    Text(intent.replacingOccurrences(of: "_", with: " ").capitalized)
                        .font(.caption2)
                        .fontWeight(.medium)
                        .foregroundColor(.primary)
                    
                    if let confidence = query.confidence {
                        Spacer()
                        
                        Text("Confidence: \(String(format: "%.1f%%", confidence * 100))")
                            .font(.caption2)
                            .foregroundColor(.secondary)
                    }
                }
            }
        }
        .padding(.vertical, 4)
    }
}

#Preview {
    QueryHistoryView()
}
