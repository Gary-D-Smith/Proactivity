//
//  ExperienceSpecs.swift
//  proactivity
//

import Foundation
import SwiftData

struct TriggerSpec: Codable {
    let type: String
    let time: String?
    let intervalMinutes: Int?

    init(type: String, time: String? = nil, intervalMinutes: Int? = nil) {
        self.type = type
        self.time = time
        self.intervalMinutes = intervalMinutes
    }
}

struct FlowSpec: Codable {
    let prompt: String
    let contextDependencies: [String]?
    let needsWebSearch: Bool?
    let outputLength: String?

    init(prompt: String, contextDependencies: [String]? = nil, needsWebSearch: Bool? = nil, outputLength: String? = nil) {
        self.prompt = prompt
        self.contextDependencies = contextDependencies
        self.needsWebSearch = needsWebSearch
        self.outputLength = outputLength
    }
}

struct OutputSpec: Codable {
    let theme: String
    let widget: String?
}

struct ExampleSpec: Codable {
    let title: String
    let body: String
    let image: String?
}

extension Data {
    static func from<T: Encodable>(_ value: T) -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return try! encoder.encode(value)
    }
}
