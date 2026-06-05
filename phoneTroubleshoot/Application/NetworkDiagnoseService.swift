//
//  DiagnoseService.swift
//  MobileTroubleshooter
//
//  Created on June 03, 2026.
//

import Foundation

enum APIError: LocalizedError {
    case invalidURL
    case networkError(String)
    case decodingError
    case serverError(Int)
    case noData
    case coldStart
    
    var errorDescription: String? {
        switch self {
        case .invalidURL:
            return "Invalid server address"
        case .networkError(let message):
            return "Network error: \(message)"
        case .decodingError:
            return "Failed to understand server response"
        case .serverError(let code):
            return "Server error (\(code))"
        case .noData:
            return "No data received from server"
        case .coldStart:
            return "Backend is waking up (free tier). Please wait 30s and try again."
        }
    }
}

final class DiagnoseService {
    static let shared = DiagnoseService()

    private init() {}

    private let baseURL = "https://phonetroubleshootmlmodel.onrender.com"

    private let session = URLSession.shared
    
    /// Diagnose the user's problem
    func diagnose(text: String) async throws -> DiagnoseResponse {
        guard let url = URL(string: "\(baseURL)/diagnose") else {
            throw APIError.invalidURL
        }
        
        let request = DiagnoseRequest(text: text)
        
        var urlRequest = URLRequest(url: url)
        urlRequest.httpMethod = "POST"
        urlRequest.setValue("application/json", forHTTPHeaderField: "Content-Type")
        urlRequest.timeoutInterval = 30
        
        do {
            urlRequest.httpBody = try JSONEncoder().encode(request)
        } catch {
            throw APIError.networkError("Failed to encode request")
        }
        
        do {
            let (data, response) = try await session.data(for: urlRequest)
            
            guard let httpResponse = response as? HTTPURLResponse else {
                throw APIError.networkError("Invalid response")
            }
            
            guard httpResponse.statusCode == 200 else {
                throw APIError.serverError(httpResponse.statusCode)
            }
            
            guard !data.isEmpty else {
                throw APIError.noData
            }
            
            let decoder = JSONDecoder()
            return try decoder.decode(DiagnoseResponse.self, from: data)
            
        } catch let error as APIError {
            throw error
        } catch {
            throw APIError.networkError(error.localizedDescription)
        }
    }
    
    /// Check if the backend is healthy
    func checkHealth() async -> Bool {
        guard let url = URL(string: "\(baseURL)/health") else {
            return false
        }
        
        do {
            let (data, response) = try await session.data(from: url)
            
            guard let httpResponse = response as? HTTPURLResponse,
                  httpResponse.statusCode == 200 else {
                return false
            }
            
            let healthResponse = try JSONDecoder().decode(HealthResponse.self, from: data)
            return healthResponse.status == "ok" && healthResponse.modelLoaded
            
        } catch {
            return false
        }
    }
}
