//
//  QueryAnalyticsView.swift
//  MobileTroubleshooter
//
//  Created on June 04, 2026.
//

import SwiftUI
import Charts

struct QueryAnalyticsView: View {
    private var database = QueryHistoryDatabase.shared
    @State private var analyticsData: AnalyticsData?
    @State private var isLoading = true
    @State private var selectedTimeFrame: TimeFrame = .lastWeek
    
    enum TimeFrame: String, CaseIterable {
        case lastWeek = "Last 7 Days"
        case lastMonth = "Last 30 Days"
        case lastThreeMonths = "Last 90 Days"
        
        var days: Int {
            switch self {
            case .lastWeek: return 7
            case .lastMonth: return 30
            case .lastThreeMonths: return 90
            }
        }
    }
    
    var body: some View {
        ScrollView {
            LazyVStack(spacing: 20) {
                if let data = analyticsData {
                    timeFramePicker
                    successRateChart(data)
                    queryFrequencyChart(data)
                    topIntentsView(data)
                    queryInsightsView(data)
                } else if !isLoading {
                    emptyState
                }
            }
            .padding()
        }
        .navigationTitle("Analytics")
        .navigationBarTitleDisplayMode(.large)
        .overlay {
            if isLoading {
                ProgressView()
                    .scaleEffect(1.5)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color(.systemGroupedBackground))
            }
        }
        .task {
            await loadAnalytics()
        }
        .onChange(of: selectedTimeFrame) { _ in
            Task {
                await loadAnalytics()
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: AppTheme.standardPadding) {
            Image(systemName: "chart.bar.xaxis")
                .font(.system(size: 60))
                .foregroundColor(.secondary)
            Text("No Analytics Yet")
                .font(.title2)
                .fontWeight(.semibold)
            Text("Solve a few problems and your trends will appear here.")
                .font(.body)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(.top, 80)
    }
    
    // MARK: - UI Components
    
    private var timeFramePicker: some View {
        Picker("Time Frame", selection: $selectedTimeFrame) {
            ForEach(TimeFrame.allCases, id: \.self) { frame in
                Text(frame.rawValue).tag(frame)
            }
        }
        .pickerStyle(.segmented)
    }
    
    private func successRateChart(_ data: AnalyticsData) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Success Rate Over Time")
                .font(.headline)
                .fontWeight(.semibold)
            
            if !data.dailyStats.isEmpty {
                Chart(data.dailyStats, id: \.date) { stat in
                    LineMark(
                        x: .value("Date", stat.date),
                        y: .value("Success Rate", stat.successRate * 100)
                    )
                    .foregroundStyle(.green)
                    .lineStyle(StrokeStyle(lineWidth: 2))
                    
                    PointMark(
                        x: .value("Date", stat.date),
                        y: .value("Success Rate", stat.successRate * 100)
                    )
                    .foregroundStyle(.green)
                }
                .frame(height: 200)
                .chartYAxis {
                    AxisMarks(position: .leading) { value in
                        AxisValueLabel {
                            if let intValue = value.as(Double.self) {
                                Text("\(Int(intValue))%")
                            }
                        }
                    }
                }
            } else {
                Text("No data available for selected time frame")
                    .foregroundColor(.secondary)
                    .frame(height: 100)
            }
        }
        .cardStyle()
    }
    
    private func queryFrequencyChart(_ data: AnalyticsData) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Query Frequency")
                .font(.headline)
                .fontWeight(.semibold)
            
            if !data.dailyStats.isEmpty {
                Chart(data.dailyStats, id: \.date) { stat in
                    BarMark(
                        x: .value("Date", stat.date),
                        y: .value("Queries", stat.totalQueries)
                    )
                    .foregroundStyle(.blue)
                }
                .frame(height: 200)
            } else {
                Text("No data available for selected time frame")
                    .foregroundColor(.secondary)
                    .frame(height: 100)
            }
        }
        .cardStyle()
    }
    
    private func topIntentsView(_ data: AnalyticsData) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Most Common Issues")
                .font(.headline)
                .fontWeight(.semibold)
            
            if !data.topIntents.isEmpty {
                ForEach(Array(data.topIntents.enumerated()), id: \.offset) { index, intent in
                    HStack {
                        Text("\(index + 1).")
                            .fontWeight(.semibold)
                            .frame(width: 20)
                        
                        Text(intent.intent.replacingOccurrences(of: "_", with: " ").capitalized)
                            .font(.body)
                        
                        Spacer()
                        
                        Text("\(intent.count)")
                            .fontWeight(.semibold)
                            .foregroundColor(.secondary)
                    }
                    .padding(.vertical, 4)
                    
                    if index < data.topIntents.count - 1 {
                        Divider()
                    }
                }
            } else {
                Text("No intent data available")
                    .foregroundColor(.secondary)
            }
        }
        .cardStyle()
    }
    
    private func queryInsightsView(_ data: AnalyticsData) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Insights")
                .font(.headline)
                .fontWeight(.semibold)
            
            LazyVGrid(columns: [
                GridItem(.flexible()),
                GridItem(.flexible())
            ], spacing: 16) {
                insightCard(
                    title: "Total Queries",
                    value: "\(data.totalQueries)",
                    color: .blue
                )
                
                insightCard(
                    title: "Avg Success Rate",
                    value: String(format: "%.1f%%", data.averageSuccessRate * 100),
                    color: data.averageSuccessRate > 0.7 ? .green : .orange
                )
                
                insightCard(
                    title: "Most Active Day",
                    value: data.mostActiveDay,
                    color: .purple
                )
                
                insightCard(
                    title: "Avg Confidence",
                    value: data.averageConfidence != nil ? String(format: "%.1f%%", data.averageConfidence! * 100) : "N/A",
                    color: .teal
                )
            }
        }
        .cardStyle()
    }
    
    private func insightCard(title: String, value: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.caption)
                .foregroundColor(.secondary)
            
            Text(value)
                .font(.title2)
                .fontWeight(.semibold)
                .foregroundColor(color)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(Color(.secondarySystemBackground))
        .cornerRadius(8)
    }
    
    // MARK: - Data Loading
    
    private func loadAnalytics() async {
        isLoading = true
        
        let queries = await database.getRecentQueries(limit: 1000)
        let cutoffDate = Date().addingTimeInterval(-Double(selectedTimeFrame.days * 24 * 60 * 60))
        let filteredQueries = queries.filter { $0.timestamp >= cutoffDate }
        
        let analytics = generateAnalytics(from: filteredQueries)
        
        await MainActor.run {
            self.analyticsData = analytics
            self.isLoading = false
        }
    }
    
    private func generateAnalytics(from queries: [QueryHistory]) -> AnalyticsData {
        let calendar = Calendar.current
        
        // Group queries by day
        let groupedByDay = Dictionary(grouping: queries) { query in
            calendar.startOfDay(for: query.timestamp)
        }
        
        // Generate daily stats
        let dailyStats = groupedByDay.map { date, dayQueries in
            let successfulCount = dayQueries.filter(\.wasSuccessful).count
            let successRate = dayQueries.isEmpty ? 0.0 : Double(successfulCount) / Double(dayQueries.count)
            
            return DailyStat(
                date: date,
                totalQueries: dayQueries.count,
                successfulQueries: successfulCount,
                successRate: successRate
            )
        }.sorted { $0.date < $1.date }
        
        // Top intents
        let intentCounts = Dictionary(grouping: queries.compactMap(\.predictedIntent)) { $0 }
            .mapValues { $0.count }
            .sorted { $0.value > $1.value }
            .prefix(5)
            .map { IntentCount(intent: $0.key, count: $0.value) }
        
        // Overall stats
        let totalQueries = queries.count
        let successfulQueries = queries.filter(\.wasSuccessful).count
        let averageSuccessRate = totalQueries == 0 ? 0.0 : Double(successfulQueries) / Double(totalQueries)
        
        let averageConfidence: Double? = {
            let confidenceScores = queries.compactMap(\.confidence)
            return confidenceScores.isEmpty ? nil : confidenceScores.reduce(0, +) / Double(confidenceScores.count)
        }()
        
        let mostActiveDay: String = {
            guard let maxDay = dailyStats.max(by: { $0.totalQueries < $1.totalQueries }) else {
                return "N/A"
            }
            let formatter = DateFormatter()
            formatter.dateFormat = "MMM d"
            return formatter.string(from: maxDay.date)
        }()
        
        return AnalyticsData(
            dailyStats: dailyStats,
            topIntents: intentCounts,
            totalQueries: totalQueries,
            averageSuccessRate: averageSuccessRate,
            averageConfidence: averageConfidence,
            mostActiveDay: mostActiveDay
        )
    }
}

// MARK: - Analytics Data Models

struct AnalyticsData {
    let dailyStats: [DailyStat]
    let topIntents: [IntentCount]
    let totalQueries: Int
    let averageSuccessRate: Double
    let averageConfidence: Double?
    let mostActiveDay: String
}

struct DailyStat {
    let date: Date
    let totalQueries: Int
    let successfulQueries: Int
    let successRate: Double
}

struct IntentCount {
    let intent: String
    let count: Int
}

#Preview {
    NavigationStack {
        QueryAnalyticsView()
    }
}
