//
//  AnthropicService.swift
//  proactivity
//
//  Created by Gary Smith on 11/01/25.
//

import Foundation

@Observable
@MainActor
final class AnthropicService {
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
    
    // Tool definition — forces the model to return structured JSON via tool use,
    // which guarantees no code fences, no preamble, and valid schema every time.
    private static let outputTool: [String: Any] = [
        "name": "format_response",
        "description": "Always use this tool to format your response.",
        "input_schema": [
            "type": "object",
            "properties": [
                "emoji": [
                    "type": "string",
                    "description": "A single emoji that best represents the response"
                ],
                "message": [
                    "type": "string",
                    "description": "Your response text. May use **bold** and *italic* markdown."
                ]
            ],
            "required": ["emoji", "message"]
        ] as [String: Any]
    ]

    func createChatCompletion(
        prompt: String,
        model: String = "claude-sonnet-4-5-20250929",
        systemPrompt: String? = nil
    ) async throws -> String {
        guard !apiKey.isEmpty else {
            throw AnthropicError.missingAPIKey
        }

        var requestBody: [String: Any] = [
            "model": model,
            "max_tokens": 1024,
            "messages": [
                [
                    "role": "user",
                    "content": [["type": "text", "text": prompt]]
                ]
            ],
            "tools": [AnthropicService.outputTool],
            "tool_choice": ["type": "tool", "name": "format_response"]
        ]

        if let systemPrompt {
            requestBody["system"] = systemPrompt
        }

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
            if let errorResponse = try? JSONDecoder().decode(AnthropicErrorResponse.self, from: data) {
                print("Anthropic API Error: \(errorResponse.error.message)")
                throw AnthropicError.apiError(message: errorResponse.error.message, statusCode: httpResponse.statusCode)
            }
            throw AnthropicError.httpError(statusCode: httpResponse.statusCode)
        }

        // Extract the tool_use input dict and re-encode as JSON string
        if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let content = json["content"] as? [[String: Any]],
           let toolUse = content.first(where: { $0["type"] as? String == "tool_use" }),
           let input = toolUse["input"] as? [String: Any],
           let inputData = try? JSONSerialization.data(withJSONObject: input),
           let inputString = String(data: inputData, encoding: .utf8) {
            return inputString
        }

        // Fallback: return plain text content if tool use block is missing
        let completionResponse = try JSONDecoder().decode(AnthropicResponse.self, from: data)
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

