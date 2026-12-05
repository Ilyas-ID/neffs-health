import Foundation
import ImageIO
import SwiftData
import Testing
import CoreGraphics
import UniformTypeIdentifiers
@testable import NeffsHealth

@MainActor
@Suite struct CaptureTests {
    private typealias Object = [String: Any]
    private let fixture = #"""
    {"title":"Rice and peas","confidence":"medium","notes":["Butter is estimated."],"items":[
      {"name":"Rice","grams":100,"kcal":130,"protein":3,"carbs":28,"fat":1,"fibre":0.5},
      {"name":"Peas","grams":50,"kcal":40,"protein":3,"carbs":6,"fat":0.5,"fibre":2}
    ]}
    """#

    private func json(_ data: Data?) throws -> Object {
        let bytes = try #require(data)
        return try #require(JSONSerialization.jsonObject(with: bytes) as? Object)
    }

    private func estimate() throws -> MealEstimate {
        try JSONDecoder().decode(MealEstimate.self, from: Data(fixture.utf8))
    }

    private var request: MealEstimateRequest {
        .init(jpeg: Data([1, 2, 3]), description: "Rice with peas", slot: .dinner)
    }

    @Test func openAIRequestUsesResponsesVisionAndStrictSchema() throws {
        let request = try OpenAIMealEstimator(key: "fixture").makeRequest(request)
        #expect(request.url?.absoluteString == "https://api.openai.com/v1/responses")
        #expect(request.httpMethod == "POST")
        #expect(request.timeoutInterval == 60)
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer fixture")
        let body = try json(request.httpBody)
        #expect(body["model"] as? String == OpenAIMealEstimator.defaultModel)
        #expect(body["store"] as? Bool == false)
        #expect(body["instructions"] as? String == EstimateSchema.instructions)
        let message = try #require((body["input"] as? [Object])?.first)
        #expect(message["role"] as? String == "user")
        let content = try #require(message["content"] as? [Object])
        #expect(content.first?["type"] as? String == "input_text")
        #expect(content.last?["type"] as? String == "input_image")
        #expect(content.last?["image_url"] as? String == "data:image/jpeg;base64,AQID")
        let format = try #require((body["text"] as? Object)?["format"] as? Object)
        #expect(format["type"] as? String == "json_schema")
        #expect(format["strict"] as? Bool == true)
        try checkSchema(format["schema"])
    }

    @Test func anthropicRequestForcesOneNamedTool() throws {
        let request = try AnthropicMealEstimator(key: "fixture").makeRequest(request)
        #expect(request.url?.absoluteString == "https://api.anthropic.com/v1/messages")
        #expect(request.httpMethod == "POST")
        #expect(request.timeoutInterval == 60)
        #expect(request.value(forHTTPHeaderField: "x-api-key") == "fixture")
        #expect(request.value(forHTTPHeaderField: "anthropic-version") == "2023-06-01")
        #expect(request.value(forHTTPHeaderField: "Content-Type") == "application/json")
        let body = try json(request.httpBody)
        #expect(body["system"] as? String == EstimateSchema.instructions)
        #expect(body["model"] as? String == "claude-haiku-5-5")
        let tool = try #require((body["tools"] as? [Object])?.only)
        try checkSchema(tool["input_schema"])
        let choice = try #require(body["tool_choice"] as? Object)
        #expect(choice["type"] as? String == "tool")
        #expect(choice["name"] as? String == tool["name"] as? String)
        #expect(choice["disable_parallel_tool_use"] as? Bool == true)
        let message = try #require((body["messages"] as? [Object])?.only)
        let content = try #require(message["content"] as? [Object])
        #expect(content.first?["type"] as? String == "image")
        let source = try #require(content.first?["source"] as? [String: String])
        #expect(source == ["type": "base64", "media_type": "image/jpeg", "data": "AQID"])
        #expect((content.last?["text"] as? String)?.contains("Dinner") == true)
    }

    private func checkSchema(_ value: Any?) throws {
        let schema = try #require(value as? Object)
        #expect(schema["additionalProperties"] as? Bool == false)
        #expect(Set(schema["required"] as? [String] ?? []) == ["title", "items", "confidence", "notes"])
        let fields = try #require(schema["properties"] as? Object)
        let items = try #require((fields["items"] as? Object)?["items"] as? Object)
        #expect(items["additionalProperties"] as? Bool == false)
        #expect(Set(items["required"] as? [String] ?? []) == ["name", "grams", "kcal", "protein", "carbs", "fat", "fibre"])
    }

    @Test func refinementIncludesLocalEditsWithoutAnImage() throws {
        var previous = try estimate()
        previous.items[0].setGrams(200)
        let meal = MealEstimateRequest(description: "Rice with peas", slot: .dinner, previous: previous,
                                       correction: "Add a spoon of butter")
        let client = OpenAIMealEstimator(key: "fixture", model: "custom-model")
        let body = try json(client.makeRequest(meal).httpBody)
        #expect(body["model"] as? String == "custom-model")
        let message = try #require((body["input"] as? [Object])?.only)
        let text = try #require((message["content"] as? [Object])?.only?["text"] as? String)
        #expect(text.contains("Rice with peas"))
        #expect(text.contains(#""grams":200"#))
        #expect(text.contains("Add a spoon of butter"))
        #expect(!text.contains(#""id":"#))
    }

    @Test func parsesEachProviderEnvelope() throws {
        let message: Object = ["type": "message", "content": [["type": "output_text", "text": fixture]]]
        let response: Object = ["status": "completed", "output": [["type": "reasoning"], message]]
        let openAI = try OpenAIMealEstimator.decode(JSONSerialization.data(withJSONObject: response))
        let input = try json(Data(fixture.utf8))
        let tool: Object = ["type": "tool_use", "name": "meal_estimate", "input": input]
        let anthropic = try AnthropicMealEstimator.decode(JSONSerialization.data(withJSONObject: [
            "stop_reason": "tool_use", "content": [tool]
        ]))
        for meal in [openAI, anthropic] {
            #expect(meal.title == "Rice and peas")
            #expect(meal.confidence == .medium)
            #expect(meal.notes == ["Butter is estimated."])
            #expect(meal.totals == Nutrition(kcal: 170, protein: 6, carbs: 34, fat: 1.5, fibre: 2.5))
        }
    }

    @Test func refusesMalformedRefusedOrTruncatedOutputs() throws {
        for text in [
            "invalid", #"{"status":"completed","output":[{"type":"message","content":[{"type":"refusal","refusal":"No"}]}]}"#,
            #"{"status":"completed","output":[{"type":"message","content":[{"type":"output_text","text":"{}"}]}]}"#,
            #"{"status":"incomplete","output":[]}"#
        ] {
            #expect(throws: MealEstimateError.unreadableResponse) { try OpenAIMealEstimator.decode(Data(text.utf8)) }
        }
        for text in [
            "invalid", #"{"stop_reason":"refusal","content":[{"type":"text","text":"No"}]}"#,
            #"{"stop_reason":"tool_use","content":[{"type":"tool_use","name":"meal_estimate","input":{}}]}"#,
            #"{"stop_reason":"max_tokens","content":[]}"#,
            #"{"stop_reason":"tool_use","content":[{"type":"tool_use","name":"other","input":\#(fixture)}]}"#
        ] {
            #expect(throws: MealEstimateError.unreadableResponse) { try AnthropicMealEstimator.decode(Data(text.utf8)) }
        }
    }

    @Test func nonFoodIsAnEmptyEstimateAndInvalidPortionsAreRejected() throws {
        let nonFood = #"{"title":"No meal found","confidence":"high","notes":["The photo shows a book."],"items":[]}"#
        let result = try AnthropicMealEstimator.decode(Data(
            #"{"stop_reason":"tool_use","content":[{"type":"tool_use","name":"meal_estimate","input":\#(nonFood)}]}"#.utf8))
        #expect(result.items.isEmpty)
        #expect(result.totals == .zero)
        var meal = try estimate()
        meal.items[0].grams = 0
        #expect(throws: MealEstimateError.unreadableResponse) { try meal.validated() }
    }

    @Test func changingGramsRescalesEveryNutrientAndKeepsIdentity() throws {
        var meal = try estimate()
        let original = meal.items[0]
        meal.items[0].setGrams(150)
        #expect(meal.items[0].id == original.id)
        #expect(meal.items[0].nutrition == original.nutrition.scaled(by: 1.5))
        #expect(meal.totals == meal.items[0].nutrition + meal.items[1].nutrition)
        meal.items[0].setGrams(0)
        #expect(meal.items[0].grams == 150)
    }

    @Test func photoDownsamplingPreservesAspectAndSmallImages() async throws {
        for (width, height, expectedWidth, expectedHeight) in [(1800, 900, 1024, 512), (900, 1800, 512, 1024), (90, 45, 90, 45)] {
            let bitmap = try #require(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                                bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
            let image = try #require(bitmap.makeImage())
            let original = NSMutableData()
            let destination = try #require(CGImageDestinationCreateWithData(original, UTType.png.identifier as CFString, 1, nil))
            CGImageDestinationAddImage(destination, image, nil)
            try #require(CGImageDestinationFinalize(destination))
            let jpeg = try await MealPhoto.jpeg(from: original as Data)
            let source = try #require(CGImageSourceCreateWithData(jpeg as CFData, nil))
            #expect(CGImageSourceGetType(source) == UTType.jpeg.identifier as CFString)
            let props = try #require(CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any])
            #expect(props[kCGImagePropertyPixelWidth] as? Int == expectedWidth)
            #expect(props[kCGImagePropertyPixelHeight] as? Int == expectedHeight)
        }
    }

    @Test func retriesTemporaryErrorsButNotCreditOrCredentialFailures() throws {
        func response(_ code: Int, wait: String? = nil) throws -> HTTPURLResponse {
            try #require(HTTPURLResponse(url: URL(filePath: "/fixture"), statusCode: code, httpVersion: "HTTP/1.1",
                                         headerFields: wait.map { ["Retry-After": $0] }))
        }
        #expect(EstimatorTransport.retryDelay(for: try response(503), data: Data()) == 1)
        #expect(EstimatorTransport.retryDelay(for: try response(429, wait: "2"),
            data: Data(#"{"error":{"code":"rate_limit_exceeded"}}"#.utf8)) == 2)
        #expect(EstimatorTransport.retryDelay(for: try response(429),
            data: Data(#"{"error":{"code":"insufficient_quota"}}"#.utf8)) == nil)
        for code in [400, 401, 402, 403] {
            #expect(EstimatorTransport.retryDelay(for: try response(code), data: Data()) == nil)
        }
    }

    @Test func logsReviewedComponentsAndPhotoAsSnapshots() throws {
        let container = AppStore.makeContainer(inMemory: true)
        let day = Date.now.addingDays(-1)
        var meal = try estimate()
        meal.items[1].setGrams(75)
        try meal.log(in: container.mainContext, slot: .lunch, day: day, photo: Data([1, 2]))
        let fresh = ModelContext(container)
        let entry = try #require(fresh.foodLogs(on: day).only)
        #expect(entry.nutrition == meal.totals)
        #expect(entry.source == .photoAI)
        #expect(entry.photo == Data([1, 2]))
        #expect(entry.slot == .lunch)
        #expect(entry.sortedItems.map(\.grams) == [100, 75])
        #expect(entry.items.allSatisfy { $0.log?.id == entry.id })
        #expect(entry.note.contains("Butter"))
    }
}

private extension Array {
    var only: Element? { count == 1 ? first : nil }
}
