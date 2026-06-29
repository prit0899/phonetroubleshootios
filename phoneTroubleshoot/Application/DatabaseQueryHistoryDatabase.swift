//
//  QueryHistoryDatabase.swift
//  MobileTroubleshooter
//
//  Created on June 04, 2026.
//

import Foundation
import SQLite3

// MARK: - Query History Model

struct QueryHistory {
    let id: Int
    let queryText: String
    let predictedIntent: String?
    let confidence: Double?
    let wasSuccessful: Bool
    let timestamp: Date
    let sessionId: String
    
    init(id: Int = 0, queryText: String, predictedIntent: String? = nil, confidence: Double? = nil, wasSuccessful: Bool = false, timestamp: Date = Date(), sessionId: String) {
        self.id = id
        self.queryText = queryText
        self.predictedIntent = predictedIntent
        self.confidence = confidence
        self.wasSuccessful = wasSuccessful
        self.timestamp = timestamp
        self.sessionId = sessionId
    }
}

// MARK: - Database Manager

final class QueryHistoryDatabase: @unchecked Sendable {
    static let shared = QueryHistoryDatabase()
    
    private var db: OpaquePointer?
    private let dbQueue = DispatchQueue(label: "com.mobiletroubleshooter.database", qos: .background)
    private let dbLock = NSLock()
    
    private init() {
        self.dbLock.withLock {
            guard let dbPath = getDatabasePath() else { return }
            let openResult = sqlite3_open(dbPath.path, &self.db)
            if openResult == SQLITE_OK {
                self.createTables()
            }
        }
    }
    
    deinit {
        dbLock.withLock {
            if let db = db {
                sqlite3_close(db)
                self.db = nil
            }
        }
    }
    
    /// Tells SQLite to copy bound strings. Required because Swift `String`s bridged to
    /// `const char *` are only valid for the duration of the bind call, not until `step()`.
    private static let SQLITE_TRANSIENT = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
    
    /// Debug-only logging; compiled out of release builds.
    private static func dbLog(_ message: @autoclosure () -> String) {
#if DEBUG
        print(message())
#endif
    }
    
    
    // MARK: - Database Setup
    
    private func setupDatabase() async {
        guard let dbPath = getDatabasePath() else {
            Self.dbLog("❌ Failed to get database path")
            return
        }
        
        Self.dbLog("📁 Database path: \(dbPath.path)")
        
        await withCheckedContinuation { continuation in
            dbQueue.async { [weak self] in
                guard let self = self else { 
                    Self.dbLog("❌ Self is nil in setupDatabase")
                    continuation.resume()
                    return 
                }
                
                self.dbLock.withLock {
                    let openResult = sqlite3_open(dbPath.path, &self.db)
                    if openResult != SQLITE_OK {
                        let errorMessage = String(cString: sqlite3_errmsg(self.db))
                        Self.dbLog("❌ Unable to open database (code: \(openResult)): \(errorMessage)")
                        continuation.resume()
                        return
                    }
                    
                    Self.dbLog("✅ Database opened successfully")
                    self.createTables()
                }
                continuation.resume()
            }
        }
    }
    
    private func getDatabasePath() -> URL? {
        let documentsPath = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
        return documentsPath?.appendingPathComponent("query_history.sqlite")
    }
    
    /// On-disk path of the SQLite file, for pulling it off the device/simulator.
    var databaseFilePath: String? { getDatabasePath()?.path }
    
    private func createTables() {
        let createTableSQL = """
            CREATE TABLE IF NOT EXISTS query_history (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                query_text TEXT NOT NULL,
                predicted_intent TEXT,
                confidence REAL,
                was_successful INTEGER NOT NULL DEFAULT 0,
                timestamp REAL NOT NULL,
                session_id TEXT NOT NULL
            );
        """
        
        let execResult = sqlite3_exec(db, createTableSQL, nil, nil, nil)
        if execResult != SQLITE_OK {
            let errorMessage = String(cString: sqlite3_errmsg(db))
            Self.dbLog("❌ Error creating table (code: \(execResult)): \(errorMessage)")
        } else {
            Self.dbLog("✅ Query history table created successfully at: \(getDatabasePath()?.path ?? "unknown path")")
        }
        
        // Create index for better query performance
        let createIndexSQL = "CREATE INDEX IF NOT EXISTS idx_timestamp ON query_history(timestamp DESC);"
        let indexResult = sqlite3_exec(db, createIndexSQL, nil, nil, nil)
        if indexResult != SQLITE_OK {
            let errorMessage = String(cString: sqlite3_errmsg(db))
            Self.dbLog("⚠️ Warning: Could not create index (code: \(indexResult)): \(errorMessage)")
        } else {
            Self.dbLog("✅ Index created successfully")
        }
        
        // Evaluation harness table: one graded row per dataset query (id 1..N).
        let createEvalSQL = """
            CREATE TABLE IF NOT EXISTS eval_results (
                id                  INTEGER PRIMARY KEY,
                query_text          TEXT NOT NULL,
                true_intent         TEXT,
                predicted_intent    TEXT,
                confidence          REAL,
                detect_ok           INTEGER,
                correct_intent      TEXT,
                suggestion_ok       INTEGER,
                needs_clarification INTEGER,
                route               TEXT,
                notes               TEXT,
                updated_at          REAL
            );
        """
        if sqlite3_exec(db, createEvalSQL, nil, nil, nil) != SQLITE_OK {
            Self.dbLog("❌ Error creating eval_results table: \(String(cString: sqlite3_errmsg(db)))")
        }
    }
    
    // MARK: - Query Operations
    
    func saveQuery(_ queryText: String, response: DiagnoseResponse? = nil, wasSuccessful: Bool = false, sessionId: String) async {
        Self.dbLog("📝 Attempting to save query: '\(queryText)' with sessionId: '\(sessionId)'")
        
        await withCheckedContinuation { continuation in
            dbQueue.async { [weak self] in
                guard let self = self else { 
                    Self.dbLog("❌ Self is nil in saveQuery")
                    continuation.resume()
                    return 
                }
                
                guard let db = self.db else {
                    Self.dbLog("❌ Database is nil in saveQuery")
                    continuation.resume()
                    return
                }
                
                self.dbLock.withLock {
                    let insertSQL = """
                        INSERT INTO query_history (query_text, predicted_intent, confidence, was_successful, timestamp, session_id)
                        VALUES (?, ?, ?, ?, ?, ?);
                    """
                    
                    var statement: OpaquePointer?
                    
                    let prepareResult = sqlite3_prepare_v2(db, insertSQL, -1, &statement, nil)
                    if prepareResult == SQLITE_OK {
                        Self.dbLog("✅ SQL statement prepared successfully")
                        
                        sqlite3_bind_text(statement, 1, queryText, -1, Self.SQLITE_TRANSIENT)
                        
                        if let predictedIntent = response?.predictedIntent {
                            sqlite3_bind_text(statement, 2, predictedIntent, -1, Self.SQLITE_TRANSIENT)
                            Self.dbLog("🔍 Binding predicted intent: \(predictedIntent)")
                        } else {
                            sqlite3_bind_null(statement, 2)
                            Self.dbLog("🔍 Binding null for predicted intent")
                        }
                        
                        if let confidence = response?.confidence {
                            sqlite3_bind_double(statement, 3, confidence)
                            Self.dbLog("📊 Binding confidence: \(confidence)")
                        } else {
                            sqlite3_bind_null(statement, 3)
                            Self.dbLog("📊 Binding null for confidence")
                        }
                        
                        sqlite3_bind_int(statement, 4, wasSuccessful ? 1 : 0)
                        sqlite3_bind_double(statement, 5, Date().timeIntervalSince1970)
                        sqlite3_bind_text(statement, 6, sessionId, -1, Self.SQLITE_TRANSIENT)
                        
                        let stepResult = sqlite3_step(statement)
                        if stepResult == SQLITE_DONE {
                            let rowId = sqlite3_last_insert_rowid(db)
                            Self.dbLog("✅ Query saved successfully with ID: \(rowId)")
                        } else {
                            let errorMessage = String(cString: sqlite3_errmsg(db))
                            Self.dbLog("❌ Error saving query (step result: \(stepResult)): \(errorMessage)")
                        }
                    } else {
                        let errorMessage = String(cString: sqlite3_errmsg(db))
                        Self.dbLog("❌ Error preparing statement (prepare result: \(prepareResult)): \(errorMessage)")
                    }
                    
                    sqlite3_finalize(statement)
                }
                continuation.resume()
            }
        }
    }
    
    func updateQuerySuccess(sessionId: String, wasSuccessful: Bool) async {
        await withCheckedContinuation { continuation in
            dbQueue.async { [weak self] in
                guard let self = self else { 
                    continuation.resume()
                    return 
                }
                
                self.dbLock.withLock {
                    let updateSQL = "UPDATE query_history SET was_successful = ? WHERE session_id = ?;"
                    
                    var statement: OpaquePointer?
                    
                    if sqlite3_prepare_v2(self.db, updateSQL, -1, &statement, nil) == SQLITE_OK {
                        sqlite3_bind_int(statement, 1, wasSuccessful ? 1 : 0)
                        sqlite3_bind_text(statement, 2, sessionId, -1, Self.SQLITE_TRANSIENT)
                        
                        if sqlite3_step(statement) == SQLITE_DONE {
                            Self.dbLog("Query success updated")
                        } else {
                            let errorMessage = String(cString: sqlite3_errmsg(self.db))
                            Self.dbLog("Error updating query success: \(errorMessage)")
                        }
                    }
                    
                    sqlite3_finalize(statement)
                }
                continuation.resume()
            }
        }
    }
    
    func getRecentQueries(limit: Int = 50) async -> [QueryHistory] {
        return await withCheckedContinuation { continuation in
            dbQueue.async { [weak self] in
                guard let self = self else { 
                    continuation.resume(returning: [])
                    return 
                }
                
                var queries: [QueryHistory] = []
                
                self.dbLock.withLock {
                    let selectSQL = """
                        SELECT id, query_text, predicted_intent, confidence, was_successful, timestamp, session_id
                        FROM query_history
                        ORDER BY timestamp DESC
                        LIMIT ?;
                    """
                    
                    var statement: OpaquePointer?
                    
                    if sqlite3_prepare_v2(self.db, selectSQL, -1, &statement, nil) == SQLITE_OK {
                        sqlite3_bind_int(statement, 1, Int32(limit))
                        
                        while sqlite3_step(statement) == SQLITE_ROW {
                            let id = Int(sqlite3_column_int(statement, 0))
                            let queryText = String(cString: sqlite3_column_text(statement, 1))
                            
                            let predictedIntent: String?
                            if sqlite3_column_type(statement, 2) != SQLITE_NULL {
                                predictedIntent = String(cString: sqlite3_column_text(statement, 2))
                            } else {
                                predictedIntent = nil
                            }
                            
                            let confidence: Double?
                            if sqlite3_column_type(statement, 3) != SQLITE_NULL {
                                confidence = sqlite3_column_double(statement, 3)
                            } else {
                                confidence = nil
                            }
                            
                            let wasSuccessful = sqlite3_column_int(statement, 4) == 1
                            let timestamp = Date(timeIntervalSince1970: sqlite3_column_double(statement, 5))
                            let sessionId = String(cString: sqlite3_column_text(statement, 6))
                            
                            let query = QueryHistory(
                                id: id,
                                queryText: queryText,
                                predictedIntent: predictedIntent,
                                confidence: confidence,
                                wasSuccessful: wasSuccessful,
                                timestamp: timestamp,
                                sessionId: sessionId
                            )
                            
                            queries.append(query)
                        }
                    }
                    
                    sqlite3_finalize(statement)
                }
                
                continuation.resume(returning: queries)
            }
        }
    }
    
    func getQueryStats() async -> QueryStats {
        return await withCheckedContinuation { continuation in
            dbQueue.async { [weak self] in
                guard let self = self else { 
                    let emptyStats = QueryStats(totalQueries: 0, successfulQueries: 0, averageConfidence: nil, successRate: 0.0)
                    continuation.resume(returning: emptyStats)
                    return 
                }
                
                var totalQueries = 0
                var successfulQueries = 0
                var averageConfidence: Double = 0.0
                var confidenceCount = 0
                
                self.dbLock.withLock {
                    // Get total and successful queries
                    let countSQL = """
                        SELECT 
                            COUNT(*) as total,
                            SUM(CASE WHEN was_successful = 1 THEN 1 ELSE 0 END) as successful
                        FROM query_history;
                    """
                    
                    var statement: OpaquePointer?
                    
                    if sqlite3_prepare_v2(self.db, countSQL, -1, &statement, nil) == SQLITE_OK {
                        if sqlite3_step(statement) == SQLITE_ROW {
                            totalQueries = Int(sqlite3_column_int(statement, 0))
                            successfulQueries = Int(sqlite3_column_int(statement, 1))
                        }
                    }
                    sqlite3_finalize(statement)
                    
                    // Get average confidence (only for queries with confidence scores)
                    let confidenceSQL = """
                        SELECT AVG(confidence), COUNT(confidence)
                        FROM query_history 
                        WHERE confidence IS NOT NULL;
                    """
                    
                    if sqlite3_prepare_v2(self.db, confidenceSQL, -1, &statement, nil) == SQLITE_OK {
                        if sqlite3_step(statement) == SQLITE_ROW {
                            averageConfidence = sqlite3_column_double(statement, 0)
                            confidenceCount = Int(sqlite3_column_int(statement, 1))
                        }
                    }
                    sqlite3_finalize(statement)
                }
                
                let stats = QueryStats(
                    totalQueries: totalQueries,
                    successfulQueries: successfulQueries,
                    averageConfidence: confidenceCount > 0 ? averageConfidence : nil,
                    successRate: totalQueries > 0 ? Double(successfulQueries) / Double(totalQueries) : 0.0
                )
                
                continuation.resume(returning: stats)
            }
        }
    }
    
    func deleteOldQueries(olderThanDays: Int) async {
        await withCheckedContinuation { continuation in
            dbQueue.async { [weak self] in
                guard let self = self else { 
                    continuation.resume()
                    return 
                }
                
                self.dbLock.withLock {
                    let cutoffDate = Date().addingTimeInterval(-Double(olderThanDays * 24 * 60 * 60))
                    let deleteSQL = "DELETE FROM query_history;"

                    var statement: OpaquePointer?
                    
                    if sqlite3_prepare_v2(self.db, deleteSQL, -1, &statement, nil) == SQLITE_OK {
                        //sqlite3_bind_double(statement, 1, cutoffDate.timeIntervalSince1970)
                        
                        if sqlite3_step(statement) == SQLITE_DONE {
                            let deletedRows = sqlite3_changes(self.db)
                            Self.dbLog("Deleted \(deletedRows) old queries")
                        } else {
                            let errorMessage = String(cString: sqlite3_errmsg(self.db))
                            Self.dbLog("Error deleting old queries: \(errorMessage)")
                        }
                    }
                    
                    sqlite3_finalize(statement)
                }
                continuation.resume()
            }
        }
    }
    
    // MARK: - Evaluation harness
    
    /// Insert or update a graded evaluation row, keyed on its dataset `id`.
    func upsertEvalResult(_ r: EvalResult) async {
        await withCheckedContinuation { continuation in
            dbQueue.async { [weak self] in
                guard let self = self, let db = self.db else {
                    continuation.resume()
                    return
                }
                
                self.dbLock.withLock {
                    let sql = """
                        INSERT INTO eval_results
                            (id, query_text, true_intent, predicted_intent, confidence,
                             detect_ok, correct_intent, suggestion_ok, needs_clarification,
                             route, notes, updated_at)
                        VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                        ON CONFLICT(id) DO UPDATE SET
                            query_text          = excluded.query_text,
                            true_intent         = excluded.true_intent,
                            predicted_intent    = excluded.predicted_intent,
                            confidence          = excluded.confidence,
                            detect_ok           = excluded.detect_ok,
                            correct_intent      = excluded.correct_intent,
                            suggestion_ok       = excluded.suggestion_ok,
                            needs_clarification = excluded.needs_clarification,
                            route               = excluded.route,
                            notes               = excluded.notes,
                            updated_at          = excluded.updated_at;
                    """
                    
                    var stmt: OpaquePointer?
                    defer { sqlite3_finalize(stmt) }
                    guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else {
                        Self.dbLog("❌ Eval prepare failed: \(String(cString: sqlite3_errmsg(db)))")
                        continuation.resume()
                        return
                    }
                    
                    sqlite3_bind_int(stmt, 1, Int32(r.id))
                    Self.bindText(stmt, 2, r.queryText)
                    Self.bindOptionalText(stmt, 3, r.trueIntent)
                    Self.bindOptionalText(stmt, 4, r.predictedIntent)
                    Self.bindOptionalDouble(stmt, 5, r.confidence)
                    Self.bindOptionalBool(stmt, 6, r.detectOk)
                    Self.bindOptionalText(stmt, 7, r.correctIntent)
                    Self.bindOptionalBool(stmt, 8, r.suggestionOk)
                    Self.bindOptionalBool(stmt, 9, r.needsClarification)
                    Self.bindOptionalText(stmt, 10, r.route)
                    Self.bindOptionalText(stmt, 11, r.notes)
                    sqlite3_bind_double(stmt, 12, Date().timeIntervalSince1970)
                    
                    if sqlite3_step(stmt) != SQLITE_DONE {
                        Self.dbLog("❌ Eval upsert failed: \(String(cString: sqlite3_errmsg(db)))")
                    }
                }
                continuation.resume()
            }
        }
    }
    
    /// Fetch all graded evaluation rows, ordered by dataset id.
    func getEvalResults() async -> [EvalResult] {
        await withCheckedContinuation { continuation in
            dbQueue.async { [weak self] in
                guard let self = self, let db = self.db else {
                    continuation.resume(returning: [])
                    return
                }
                
                var rows: [EvalResult] = []
                self.dbLock.withLock {
                    let sql = """
                        SELECT id, query_text, true_intent, predicted_intent, confidence,
                               detect_ok, correct_intent, suggestion_ok, needs_clarification, route, notes
                        FROM eval_results ORDER BY id ASC;
                    """
                    var stmt: OpaquePointer?
                    defer { sqlite3_finalize(stmt) }
                    guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return }
                    
                    while sqlite3_step(stmt) == SQLITE_ROW {
                        rows.append(EvalResult(
                            id: Int(sqlite3_column_int(stmt, 0)),
                            queryText: Self.text(stmt, 1) ?? "",
                            trueIntent: Self.text(stmt, 2),
                            predictedIntent: Self.text(stmt, 3),
                            confidence: Self.double(stmt, 4),
                            detectOk: Self.bool(stmt, 5),
                            correctIntent: Self.text(stmt, 6),
                            suggestionOk: Self.bool(stmt, 7),
                            needsClarification: Self.bool(stmt, 8),
                            route: Self.text(stmt, 9),
                            notes: Self.text(stmt, 10)
                        ))
                    }
                }
                continuation.resume(returning: rows)
            }
        }
    }
    
    // MARK: - Bind / read helpers (NULL-aware)
    
    private static func bindText(_ stmt: OpaquePointer?, _ idx: Int32, _ value: String) {
        sqlite3_bind_text(stmt, idx, value, -1, SQLITE_TRANSIENT)
    }
    private static func bindOptionalText(_ stmt: OpaquePointer?, _ idx: Int32, _ value: String?) {
        if let value, !value.isEmpty { sqlite3_bind_text(stmt, idx, value, -1, SQLITE_TRANSIENT) }
        else { sqlite3_bind_null(stmt, idx) }
    }
    private static func bindOptionalDouble(_ stmt: OpaquePointer?, _ idx: Int32, _ value: Double?) {
        if let value { sqlite3_bind_double(stmt, idx, value) } else { sqlite3_bind_null(stmt, idx) }
    }
    private static func bindOptionalBool(_ stmt: OpaquePointer?, _ idx: Int32, _ value: Bool?) {
        if let value { sqlite3_bind_int(stmt, idx, value ? 1 : 0) } else { sqlite3_bind_null(stmt, idx) }
    }
    private static func text(_ stmt: OpaquePointer?, _ idx: Int32) -> String? {
        guard sqlite3_column_type(stmt, idx) != SQLITE_NULL,
              let c = sqlite3_column_text(stmt, idx) else { return nil }
        return String(cString: c)
    }
    private static func double(_ stmt: OpaquePointer?, _ idx: Int32) -> Double? {
        sqlite3_column_type(stmt, idx) == SQLITE_NULL ? nil : sqlite3_column_double(stmt, idx)
    }
    private static func bool(_ stmt: OpaquePointer?, _ idx: Int32) -> Bool? {
        sqlite3_column_type(stmt, idx) == SQLITE_NULL ? nil : (sqlite3_column_int(stmt, idx) == 1)
    }
}

// MARK: - Query Statistics Model

struct QueryStats {
    let totalQueries: Int
    let successfulQueries: Int
    let averageConfidence: Double?
    let successRate: Double
    
    var formattedSuccessRate: String {
        return String(format: "%.1f%%", successRate * 100)
    }
    
    var formattedAverageConfidence: String {
        guard let confidence = averageConfidence else { return "N/A" }
        return String(format: "%.1f%%", confidence * 100)
    }
}
