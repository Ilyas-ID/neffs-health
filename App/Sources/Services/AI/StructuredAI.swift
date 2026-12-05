import Foundation

/// A request holds a snapshot so the disclosure and the eventual send use identical input.
nonisolated struct StructuredPrompt: Sendable, Identifiable {
    let id = UUID()
    let instructions: String
    let text: String
    var jpeg: Data?
    let name: String
    let schema: Data
    /// Plain-language lines saying what the request contains, shown above the raw data.
    let summary: [String]

    init(instructions: String, text: String, jpeg: Data? = nil, name: String, summary: [String] = [], schema: [String: Any]) throws {
        self.summary = summary
        self.instructions = instructions
        self.text = text
        self.jpeg = jpeg
        self.name = name
        self.schema = try JSONSerialization.data(withJSONObject: schema)
    }

    var disclosure: String {
        guard let object = try? JSONSerialization.jsonObject(with: Data(text.utf8)),
              let bytes = try? JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys]) else {
            return text
        }
        return String(decoding: bytes, as: UTF8.self)
    }
}

nonisolated struct StructuredAI: Sendable {
    private typealias Object = [String: Any]
    let provider: AIProvider
    let key: String
    let model: String

    @MainActor static func configured(for provider: AIProvider) throws -> Self {
        let preference = AppStore.defaults.string(forKey: provider.modelPreference)?.trimmingCharacters(in: .whitespacesAndNewlines)
        return try Self(provider: provider, key: KeychainStore.read(provider),
                        model: preference.flatMap { $0.isEmpty ? nil : $0 } ?? provider.defaultModel)
    }

    @concurrent func send(_ prompt: StructuredPrompt) async throws -> Data {
        let response = try await EstimatorTransport.send(makeRequest(prompt))
        return try Self.decode(response, provider: provider, name: prompt.name)
    }

    func makeRequest(_ prompt: StructuredPrompt) throws -> URLRequest {
        let schema = try JSONSerialization.jsonObject(with: prompt.schema)
        switch provider {
        case .openAI:
            var content: [Object] = [["type": "input_text", "text": prompt.text]]
            if let jpeg = prompt.jpeg {
                content.append(["type": "input_image", "image_url": "data:image/jpeg;base64,\(jpeg.base64EncodedString())", "detail": "auto"])
            }
            let format: Object = ["type": "json_schema", "name": prompt.name, "strict": true, "schema": schema]
            var body: Object = ["model": model, "instructions": prompt.instructions, "store": false,
                                "input": [["role": "user", "content": content]], "text": ["format": format]]
            if model == OpenAIMealEstimator.defaultModel { body["reasoning"] = ["effort": "low"] }
            var request = try EstimatorTransport.post(to: URL(string: "https://api.openai.com/v1/responses")!, body: body)
            request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
            return request
        case .anthropic:
            var content: [Object] = []
            if let jpeg = prompt.jpeg {
                content.append(["type": "image", "source": ["type": "base64", "media_type": "image/jpeg", "data": jpeg.base64EncodedString()]])
            }
            content.append(["type": "text", "text": prompt.text])
            let tool: Object = ["name": prompt.name, "description": "Return the requested structured result.", "input_schema": schema]
            let body: Object = ["model": model, "system": prompt.instructions, "max_tokens": 4096,
                                "messages": [["role": "user", "content": content]], "tools": [tool],
                                "tool_choice": ["type": "tool", "name": prompt.name, "disable_parallel_tool_use": true]]
            var request = try EstimatorTransport.post(to: URL(string: "https://api.anthropic.com/v1/messages")!, body: body)
            request.setValue(key, forHTTPHeaderField: "x-api-key")
            request.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
            return request
        }
    }

    static func decode(_ data: Data, provider: AIProvider, name: String) throws -> Data {
        let invalid = MealEstimateError.unreadableResponse
        guard let envelope = (try? JSONSerialization.jsonObject(with: data)) as? Object else { throw invalid }
        switch provider {
        case .openAI:
            guard envelope["status"] as? String == "completed", let output = envelope["output"] as? [Object] else { throw invalid }
            let messages = output.filter { $0["type"] as? String == "message" }
            guard messages.count == 1, let content = messages.first?["content"] as? [Object], content.count == 1,
                  content.first?["type"] as? String == "output_text", let text = content.first?["text"] as? String else { throw invalid }
            let bytes = Data(text.utf8)
            guard (try? JSONSerialization.jsonObject(with: bytes)) is Object else { throw invalid }
            return bytes
        case .anthropic:
            guard envelope["stop_reason"] as? String == "tool_use", let content = envelope["content"] as? [Object] else { throw invalid }
            let calls = content.filter { $0["type"] as? String == "tool_use" }
            guard calls.count == 1, calls.first?["name"] as? String == name,
                  let input = calls.first?["input"] as? Object else { throw invalid }
            return try JSONSerialization.data(withJSONObject: input)
        }
    }
}
