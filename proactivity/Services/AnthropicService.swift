//
//  AnthropicService.swift
//  proactivity
//
//  Created by Gary Smith on 11/01/25.
//

import Foundation

@Observable
@MainActor
class AnthropicService {
    private let apiKey: String
    private let baseURL = "https://api.anthropic.com/v1/messages"
    
    init(apiKey: String? = nil) {
        // Get API key from passed parameter, APIKeys file, or environment variable
        if let passedKey = apiKey, !passedKey.isEmpty {
            self.apiKey = passedKey
        } else if !APIKeys.anthropicAPIKey.isEmpty && APIKeys.anthropicAPIKey != "YOUR_ANTHROPIC_API_KEY_HERE" {
            self.apiKey = APIKeys.anthropicAPIKey
        } else {
            self.apiKey = ProcessInfo.processInfo.environment["ANTHROPIC_API_KEY"] ?? ""
        }
    }
    
    func createChatCompletion(
        prompt: String,
        model: String = "claude-sonnet-4-5-20250929"
    ) async throws -> String {
        guard !apiKey.isEmpty else {
            throw AnthropicError.missingAPIKey
        }
        
        // Anthropic API expects content as an array of content blocks
        let requestBody: [String: Any] = [
            "model": model,
            "max_tokens": 1024,
            "messages": [
                [
                    "role": "user",
                    "content": [
                        [
                            "type": "text",
                            "text": prompt
                        ]
                    ]
                ]
            ]
        ]
        
        guard let url = URL(string: baseURL) else {
            throw AnthropicError.invalidURL
        }
        
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
        request.setValue(apiKey, forHTTPHeaderField: "x-api-key")
        
        request.httpBody = try JSONSerialization.data(withJSONObject: requestBody)
        
        let (data, response) = try await URLSession.shared.data(for: request)
        
        guard let httpResponse = response as? HTTPURLResponse else {
            throw AnthropicError.invalidResponse
        }
        
        guard (200...299).contains(httpResponse.statusCode) else {
            // Try to decode error message for better debugging
            if let errorResponse = try? JSONDecoder().decode(AnthropicErrorResponse.self, from: data) {
                print("Anthropic API Error: \(errorResponse.error.message)")
                throw AnthropicError.apiError(message: errorResponse.error.message, statusCode: httpResponse.statusCode)
            }
            throw AnthropicError.httpError(statusCode: httpResponse.statusCode)
        }
        
        let decoder = JSONDecoder()
        let completionResponse = try decoder.decode(AnthropicResponse.self, from: data)
        
        return completionResponse.content.first?.text ?? ""
    }
}

enum AnthropicError: Error {
    case missingAPIKey
    case invalidURL
    case invalidResponse
    case httpError(statusCode: Int)
    case apiError(message: String, statusCode: Int)
    case decodingError
}

struct AnthropicResponse: Codable {
    let content: [ContentBlock]
    
    struct ContentBlock: Codable {
        let text: String
        let type: String
    }
}

struct AnthropicErrorResponse: Codable {
    let error: ErrorDetail
    
    struct ErrorDetail: Codable {
        let type: String
        let message: String
    }
}

