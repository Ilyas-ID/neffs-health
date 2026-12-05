import Foundation

nonisolated struct AnthropicMealEstimator: MealEstimating {
    static let defaultModel = "claude-haiku-5-5"
    let key: String
    var model = defaultModel

    @concurrent func estimate(_ request: MealEstimateRequest) async throws -> MealEstimate {
        let data = try await EstimatorTransport.send(makeRequest(request))
        return try Self.decode(data)
    }

    func makeRequest(_ meal: MealEstimateRequest) throws -> URLRequest {
        var content: [[String: Any]] = []
        if let jpeg = meal.jpeg {
            content.append(["type": "image", "source": ["type": "base64", "media_type": "image/jpeg",
                                                        "data": jpeg.base64EncodedString()]])
        }
        content.append(["type": "text", "text": try meal.inputText()])
        let tool: [String: Any] = ["name": EstimateSchema.name, "description": "Return the itemised meal estimate.",
                                   "input_schema": EstimateSchema.json]
        let body: [String: Any] = [
            "model": model, "system": EstimateSchema.instructions, "max_tokens": 4096,
            "messages": [["role": "user", "content": content]], "tools": [tool],
            "tool_choice": ["type": "tool", "name": EstimateSchema.name, "disable_parallel_tool_use": true]
        ]
        var request = try EstimatorTransport.post(to: URL(string: "https://api.anthropic.com/v1/messages")!, body: body)
        request.setValue(key, forHTTPHeaderField: "x-api-key")
        request.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
        return request
    }

    static func decode(_ data: Data) throws -> MealEstimate {
        struct Envelope: Decodable {
            struct Content: Decodable {
                let type: String
                let name: String?
                let input: MealEstimate?
            }
            let content: [Content]
            let stop_reason: String
        }
        guard let envelope = try? JSONDecoder().decode(Envelope.self, from: data),
              envelope.stop_reason == "tool_use" else { throw MealEstimateError.unreadableResponse }
        let calls = envelope.content.filter { $0.type == "tool_use" }
        guard calls.count == 1, calls.first?.name == EstimateSchema.name,
              let meal = calls.first?.input else { throw MealEstimateError.unreadableResponse }
        return try meal.validated()
    }
}
