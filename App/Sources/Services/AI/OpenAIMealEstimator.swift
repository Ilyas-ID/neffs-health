import Foundation

nonisolated struct OpenAIMealEstimator: MealEstimating {
    static let defaultModel = "gpt-6-luna"
    let key: String
    var model = defaultModel

    @concurrent func estimate(_ request: MealEstimateRequest) async throws -> MealEstimate {
        let data = try await EstimatorTransport.send(makeRequest(request))
        return try Self.decode(data)
    }

    func makeRequest(_ meal: MealEstimateRequest) throws -> URLRequest {
        var content: [[String: Any]] = [["type": "input_text", "text": try meal.inputText()]]
        if let jpeg = meal.jpeg {
            content.append(["type": "input_image", "image_url": "data:image/jpeg;base64,\(jpeg.base64EncodedString())",
                            "detail": "auto"])
        }
        let format: [String: Any] = ["type": "json_schema", "name": EstimateSchema.name,
                                     "strict": true, "schema": EstimateSchema.json]
        var body: [String: Any] = [
            "model": model, "instructions": EstimateSchema.instructions, "store": false,
            "input": [["role": "user", "content": content]], "text": ["format": format]
        ]
        if model == Self.defaultModel { body["reasoning"] = ["effort": "low"] }
        var request = try EstimatorTransport.post(to: URL(string: "https://api.openai.com/v1/responses")!, body: body)
        request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        return request
    }

    static func decode(_ data: Data) throws -> MealEstimate {
        struct Envelope: Decodable {
            struct Output: Decodable {
                struct Content: Decodable { let type: String; let text: String? }
                let type: String
                let content: [Content]?
            }
            let status: String
            let output: [Output]
        }
        let decoder = JSONDecoder()
        guard let envelope = try? decoder.decode(Envelope.self, from: data), envelope.status == "completed" else {
            throw MealEstimateError.unreadableResponse
        }
        let content = envelope.output.filter { $0.type == "message" }.flatMap { $0.content ?? [] }
        guard content.count == 1, content.first?.type == "output_text", let text = content.first?.text,
              let meal = try? decoder.decode(MealEstimate.self, from: Data(text.utf8)) else {
            throw MealEstimateError.unreadableResponse
        }
        return try meal.validated()
    }
}
