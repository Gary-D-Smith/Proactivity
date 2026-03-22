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
                    "description": "Your response text. Do NOT begin with a title, heading, or introductory sentence (e.g. 'Based on your location…' or 'Here are…'). Do NOT end with a closing remark, summary, or suggestion to visit websites. Start immediately with the first piece of substantive content. Use **bold** for key terms and *italic* for emphasis throughout — formatting is always expected."
                ],
                "latitude": [
                    "type": "number",
                    "description": "Decimal latitude of the recommended location. Only include for map-type responses when asked to return a specific place."
                ],
                "longitude": [
                    "type": "number",
                    "description": "Decimal longitude of the recommended location. Only include for map-type responses when asked to return a specific place."
                ],
                "placeName": [
                    "type": "string",
                    "description": "Name of the place shown on the map pin. Only include for map-type responses."
                ],
                "tagline": [
                    "type": "string",
                    "description": "For map-type responses only: a short 5–10 word plain-text phrase that motivates the user to visit this location. No markdown, no asterisks. Example: 'History you can walk through today' or 'Your next adventure is right here'."
                ],
                "imageUrl": [
                    "type": "string",
                    "description": "Direct URL to a single relevant image (must end in .jpg, .jpeg, .png, or .webp). Only include for photo-type responses when explicitly asked."
                ]
            ],
            "required": ["emoji", "message"]
        ] as [String: Any]
    ]

    func createChatCompletion(
        prompt: String,
        model: String = "claude-sonnet-4-5-20250929",
        systemPrompt: String? = nil,
        useWebSearch: Bool = false,
        outputLength: String? = nil
    ) async throws -> String {
        guard !apiKey.isEmpty else {
            throw AnthropicError.missingAPIKey
        }

        var tools: [[String: Any]] = [AnthropicService.outputTool]
        var toolChoice: [String: Any] = ["type": "tool", "name": "format_response"]

        if useWebSearch {
            let webSearchTool: [String: Any] = [
                "type": "web_search_20250305",
                "name": "web_search",
                "max_uses": 3
            ]
            tools.insert(webSearchTool, at: 0)
            // Must use auto when mixing tools — model will call format_response at the end
            toolChoice = ["type": "auto"]
        }

        var requestBody: [String: Any] = [
            "model": model,
            "max_tokens": useWebSearch ? 4096 : 1024,
            "messages": [
                [
                    "role": "user",
                    "content": [["type": "text", "text": prompt]]
                ]
            ],
            "tools": tools,
            "tool_choice": toolChoice
        ]

        // Always append formatting guardrails to the system prompt
        let lengthInstruction: String
        switch outputLength {
        case "short": lengthInstruction = "Keep your response to 1-2 sentences maximum."
        case "long":  lengthInstruction = "Provide a detailed, well-structured response of several paragraphs."
        default:      lengthInstruction = "Keep your response concise — around 3-5 sentences."
        }
        let formattingGuardrails = "Do NOT start your response with a title, subject line, or introductory sentence. Do NOT end with a closing remark or suggestion to visit websites. Begin immediately with the first item of content. Use **bold** for key terms and *italic* for emphasis. \(lengthInstruction)"
        let effectiveSystem = systemPrompt.map { $0 + "\n" + formattingGuardrails } ?? formattingGuardrails
        requestBody["system"] = effectiveSystem

        guard let url = URL(string: baseURL) else {
            throw AnthropicError.invalidURL
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
        request.setValue(apiKey, forHTTPHeaderField: "x-api-key")
        if useWebSearch {
            request.setValue("web-search-2025-03-05", forHTTPHeaderField: "anthropic-beta")
        }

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

        // Extract the tool_use input dict, plus any web search source URLs
        if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let content = json["content"] as? [[String: Any]],
           let toolUse = content.first(where: { $0["type"] as? String == "tool_use" }),
           let input = toolUse["input"] as? [String: Any] {

            // Collect unique sources from web_search_tool_result blocks
            var sources: [[String: String]] = []
            var seenURLs = Set<String>()
            for block in content {
                guard block["type"] as? String == "web_search_tool_result",
                      let results = block["content"] as? [[String: Any]] else { continue }
                for result in results {
                    guard result["type"] as? String == "web_search_result",
                          let url = result["url"] as? String,
                          let title = result["title"] as? String,
                          seenURLs.insert(url).inserted else { continue }
                    sources.append(["title": title, "url": url])
                }
            }

            var outputDict = input
            if !sources.isEmpty { outputDict["sources"] = Array(sources.prefix(8)) }

            // Convert <cite index="X">text</cite> tags to [[N]] numbered markers.
            // Numbers are assigned sequentially by first appearance order in the text.
            if let message = outputDict["message"] as? String {
                let citePattern = #"<cite\s+index="([^"]+)"[^>]*>(.*?)</cite>"#
                if let regex = try? NSRegularExpression(pattern: citePattern, options: [.dotMatchesLineSeparators]) {
                    let nsOrig = message as NSString
                    let fullRange = NSRange(location: 0, length: nsOrig.length)
                    let matches = regex.matches(in: message, range: fullRange)
                    if !matches.isEmpty {
                        var citeCounter = 0
                        var citeIndexToNumber: [String: Int] = [:]
                        for match in matches {
                            guard match.range(at: 1).location != NSNotFound else { continue }
                            let indexStr = nsOrig.substring(with: match.range(at: 1))
                            let primary = (indexStr.split(separator: ",").first.map(String.init) ?? indexStr)
                                .trimmingCharacters(in: .whitespaces)
                            if citeIndexToNumber[primary] == nil {
                                citeCounter += 1
                                for idx in indexStr.split(separator: ",") {
                                    citeIndexToNumber[idx.trimmingCharacters(in: .whitespaces)] = citeCounter
                                }
                            }
                        }
                        let mutable = NSMutableString(string: message)
                        for match in matches.reversed() {
                            guard match.range(at: 1).location != NSNotFound,
                                  match.range(at: 2).location != NSNotFound else { continue }
                            let indexStr = nsOrig.substring(with: match.range(at: 1))
                            let citedText = nsOrig.substring(with: match.range(at: 2))
                            let primary = (indexStr.split(separator: ",").first.map(String.init) ?? indexStr)
                                .trimmingCharacters(in: .whitespaces)
                            let num = citeIndexToNumber[primary] ?? 0
                            mutable.replaceCharacters(in: match.range, with: num > 0 ? "\(citedText)[[\(num)]]" : citedText)
                        }
                        outputDict["message"] = mutable as String
                    }
                }
            }

            if let outputData = try? JSONSerialization.data(withJSONObject: outputDict),
               let outputString = String(data: outputData, encoding: .utf8) {
                return outputString
            }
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

