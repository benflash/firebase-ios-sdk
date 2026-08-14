// Copyright 2026 Google LLC
//
// Licensed under the Apache License, Version 2.0 (the "License");
// you may not use this file except in compliance with the License.
// You may obtain a copy of the License at
//
//      http://www.apache.org/licenses/LICENSE-2.0
//
// Unless required by applicable law or agreed to in writing, software
// distributed under the License is distributed on an "AS IS" BASIS,
// WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
// See the License for the specific language governing permissions and
// limitations under the License.

import Foundation
import GeminiAPIClient
import HTTPStreamingClient
import Testing

#if canImport(FoundationNetworking)
  import FoundationNetworking
#endif

private typealias GenerateContentRequest = GenerateContentAPI.GenerateContentRequest
private typealias GenerateContentResponse = GenerateContentAPI.GenerateContentResponse
private typealias Content = GenerateContentAPI.Content
private typealias Part = GenerateContentAPI.Part

// MARK: - GeminiAPIClient Unit Tests

@Suite("GeminiAPIClient Tests", .serialized)
struct GeminiAPIClientTests {
  private func makeClient(
    model: String = "gemini-3.5-flash-lite",
    apiKey: String? = "test-api-key",
    headerProvider: (@Sendable () async throws -> [String: String])? = nil,
    environment: [String: String] = [:]
  ) -> GeminiAPIClient {
    let configuration = URLSessionConfiguration.ephemeral
    configuration.protocolClasses = [MockGeminiURLProtocol.self]
    let httpClient = HTTPStreamingClient(configuration: configuration)
    return GeminiAPIClient(
      model: model,
      apiKey: apiKey,
      httpClient: httpClient,
      headerProvider: headerProvider,
      environment: environment
    )
  }

  @Test
  func streamGenerateContentSingleChunk() async throws {
    let client = makeClient()
    let expectedURL = try #require(
      URL(
        string:
          "https://generativelanguage.googleapis.com/v1beta/models/gemini-3.5-flash-lite:streamGenerateContent?alt=sse"
      )
    )
    let httpResponse = try #require(
      HTTPURLResponse(
        url: expectedURL,
        statusCode: 200,
        httpVersion: "HTTP/1.1",
        headerFields: ["Content-Type": "text/event-stream"]
      )
    )

    let ssePayload = """
      data: {"candidates": [{"content": {"parts": [{"text": "Hello world!"}], "role": "model"}, "finishReason": "STOP", "index": 0}]}

      """

    MockGeminiURLProtocol.setHandler(for: expectedURL) { request, proto in
      #expect(request.value(forHTTPHeaderField: "x-goog-api-key") == "test-api-key")
      #expect(request.value(forHTTPHeaderField: "Content-Type") == "application/json")
      proto.client?.urlProtocol(proto, didReceive: httpResponse, cacheStoragePolicy: .notAllowed)
      proto.client?.urlProtocol(proto, didLoad: Data(ssePayload.utf8))
      proto.client?.urlProtocolDidFinishLoading(proto)
    }

    let request = GenerateContentRequest(prompt: "Say hello")
    let stream = try await client.generateContentStream(request: request)
    var responses: [GenerateContentResponse] = []
    for try await chunk in stream {
      responses.append(chunk)
    }

    #expect(responses.count == 1)
    #expect(responses.first?.text == "Hello world!")
    #expect(responses.first?.candidates?.first?.finishReason == "STOP")
  }

  @Test
  func streamGenerateContentSafetyBlockResponse() async throws {
    let client = makeClient()
    let expectedURL = try #require(
      URL(
        string:
          "https://generativelanguage.googleapis.com/v1beta/models/gemini-3.5-flash-lite:streamGenerateContent?alt=sse"
      )
    )
    let httpResponse = try #require(
      HTTPURLResponse(
        url: expectedURL,
        statusCode: 200,
        httpVersion: "HTTP/1.1",
        headerFields: ["Content-Type": "text/event-stream"]
      )
    )

    let ssePayload = """
      data: {"candidates": [{"content": {}, "finishReason": "SAFETY", "index": 0, "finishMessage": "The model output could not be generated due to safety policy.", "safetyRatings": [{"category": "HARM_CATEGORY_DANGEROUS_CONTENT", "probability": "HIGH"}]}]}

      """

    MockGeminiURLProtocol.setHandler(for: expectedURL) { _, proto in
      proto.client?.urlProtocol(proto, didReceive: httpResponse, cacheStoragePolicy: .notAllowed)
      proto.client?.urlProtocol(proto, didLoad: Data(ssePayload.utf8))
      proto.client?.urlProtocolDidFinishLoading(proto)
    }

    let request = GenerateContentRequest(prompt: "Safety test")
    let stream = try await client.generateContentStream(request: request)
    var responses: [GenerateContentResponse] = []
    for try await chunk in stream {
      responses.append(chunk)
    }

    #expect(responses.count == 1)
    #expect(responses.first?.candidates?.first?.finishReason == "SAFETY")
    #expect(responses.first?.candidates?.first?.finishMessage?.contains("safety policy") == true)
    #expect(
      responses.first?.candidates?.first?.safetyRatings?.first?.category
        == "HARM_CATEGORY_DANGEROUS_CONTENT")
    #expect(responses.first?.text == nil)
  }

  @Test
  func streamGenerateContentRecitationBlockResponse() async throws {
    let client = makeClient()
    let expectedURL = try #require(
      URL(
        string:
          "https://generativelanguage.googleapis.com/v1beta/models/gemini-3.5-flash-lite:streamGenerateContent?alt=sse"
      )
    )
    let httpResponse = try #require(
      HTTPURLResponse(
        url: expectedURL,
        statusCode: 200,
        httpVersion: "HTTP/1.1",
        headerFields: ["Content-Type": "text/event-stream"]
      )
    )

    let ssePayload = """
      data: {"candidates": [{"finishReason": "RECITATION", "index": 0}]}

      """

    MockGeminiURLProtocol.setHandler(for: expectedURL) { _, proto in
      proto.client?.urlProtocol(proto, didReceive: httpResponse, cacheStoragePolicy: .notAllowed)
      proto.client?.urlProtocol(proto, didLoad: Data(ssePayload.utf8))
      proto.client?.urlProtocolDidFinishLoading(proto)
    }

    let request = GenerateContentRequest(prompt: "Recitation test")
    let stream = try await client.generateContentStream(request: request)
    var responses: [GenerateContentResponse] = []
    for try await chunk in stream {
      responses.append(chunk)
    }

    #expect(responses.count == 1)
    #expect(responses.first?.candidates?.first?.finishReason == "RECITATION")
    #expect(responses.first?.text == nil)
  }

  @Test
  func streamGenerateContentMultipleChunks() async throws {
    let client = makeClient(model: "gemini-3.5-flash-lite")
    let expectedURL = try #require(
      URL(
        string:
          "https://generativelanguage.googleapis.com/v1beta/models/gemini-3.5-flash-lite:streamGenerateContent?alt=sse"
      )
    )
    let httpResponse = try #require(
      HTTPURLResponse(
        url: expectedURL,
        statusCode: 200,
        httpVersion: "HTTP/1.1",
        headerFields: ["Content-Type": "text/event-stream"]
      )
    )

    let ssePayload = """
      data: {"candidates": [{"content": {"parts": [{"text": "Hello"}], "role": "model"}}]}

      data: {"candidates": [{"content": {"parts": [{"text": " world"}], "role": "model"}}]}

      data: {"candidates": [{"content": {"parts": [{"text": "!"}], "role": "model"}, "finishReason": "STOP"}]}

      """

    MockGeminiURLProtocol.setHandler(for: expectedURL) { _, proto in
      proto.client?.urlProtocol(proto, didReceive: httpResponse, cacheStoragePolicy: .notAllowed)
      proto.client?.urlProtocol(proto, didLoad: Data(ssePayload.utf8))
      proto.client?.urlProtocolDidFinishLoading(proto)
    }

    let request = GenerateContentRequest(prompt: "Say hello world")
    let stream = try await client.generateContentStream(request: request)
    var collectedText = ""
    for try await chunk in stream {
      if let text = chunk.text {
        collectedText += text
      }
    }

    #expect(collectedText == "Hello world!")
  }

  @Test
  func streamGenerateContentAPIError() async throws {
    let client = makeClient(model: "gemini-3.5-flash-lite")
    let expectedURL = try #require(
      URL(
        string:
          "https://generativelanguage.googleapis.com/v1beta/models/gemini-3.5-flash-lite:streamGenerateContent?alt=sse"
      )
    )
    let httpResponse = try #require(
      HTTPURLResponse(
        url: expectedURL,
        statusCode: 400,
        httpVersion: "HTTP/1.1",
        headerFields: ["Content-Type": "application/json"]
      )
    )

    let errorJSON = """
      {
        "error": {
          "code": 400,
          "message": "API key not valid. Please pass a valid API key.",
          "status": "INVALID_ARGUMENT"
        }
      }
      """

    MockGeminiURLProtocol.setHandler(for: expectedURL) { _, proto in
      proto.client?.urlProtocol(proto, didReceive: httpResponse, cacheStoragePolicy: .notAllowed)
      proto.client?.urlProtocol(proto, didLoad: Data(errorJSON.utf8))
      proto.client?.urlProtocolDidFinishLoading(proto)
    }

    let request = GenerateContentRequest(prompt: "Invalid key test")

    await #expect(throws: GeminiAPIError.self) {
      try await client.generateContentStream(request: request)
    }
  }

  @Test
  func streamGenerateContentHTTPError() async throws {
    let client = makeClient(model: "gemini-3.5-flash-lite")
    let expectedURL = try #require(
      URL(
        string:
          "https://generativelanguage.googleapis.com/v1beta/models/gemini-3.5-flash-lite:streamGenerateContent?alt=sse"
      )
    )
    let httpResponse = try #require(
      HTTPURLResponse(
        url: expectedURL,
        statusCode: 500,
        httpVersion: "HTTP/1.1",
        headerFields: nil
      )
    )

    MockGeminiURLProtocol.setHandler(for: expectedURL) { _, proto in
      proto.client?.urlProtocol(proto, didReceive: httpResponse, cacheStoragePolicy: .notAllowed)
      proto.client?.urlProtocol(proto, didLoad: Data("Internal Server Error".utf8))
      proto.client?.urlProtocolDidFinishLoading(proto)
    }

    let request = GenerateContentRequest(prompt: "Internal error test")

    do {
      _ = try await client.generateContentStream(request: request)
      Issue.record("Expected GeminiAPIError.httpError to be thrown")
    } catch let GeminiAPIError.httpError(statusCode, body, _) {
      #expect(statusCode == 500)
      #expect(body == "Internal Server Error")
    } catch {
      Issue.record("Unexpected error: \(error)")
    }
  }

  @Test
  func streamGenerateContentRateLimitError() async throws {
    let client = makeClient(model: "gemini-3.5-flash-lite")
    let expectedURL = try #require(
      URL(
        string:
          "https://generativelanguage.googleapis.com/v1beta/models/gemini-3.5-flash-lite:streamGenerateContent?alt=sse"
      )
    )
    let httpResponse = try #require(
      HTTPURLResponse(
        url: expectedURL,
        statusCode: 429,
        httpVersion: "HTTP/1.1",
        headerFields: [
          "Content-Type": "application/json",
          "Retry-After": "60",
        ]
      )
    )

    let errorJSON = """
      {
        "error": {
          "code": 429,
          "message": "Resource has been exhausted (e.g. check quota).",
          "status": "RESOURCE_EXHAUSTED"
        }
      }
      """

    MockGeminiURLProtocol.setHandler(for: expectedURL) { _, proto in
      proto.client?.urlProtocol(proto, didReceive: httpResponse, cacheStoragePolicy: .notAllowed)
      proto.client?.urlProtocol(proto, didLoad: Data(errorJSON.utf8))
      proto.client?.urlProtocolDidFinishLoading(proto)
    }

    let request = GenerateContentRequest(prompt: "Rate limit test")

    do {
      _ = try await client.generateContentStream(request: request)
      Issue.record("Expected GeminiAPIError.apiError to be thrown")
    } catch let GeminiAPIError.apiError(code, message, status, retryAfter) {
      #expect(code == 429)
      #expect(status == "RESOURCE_EXHAUSTED")
      #expect(message.contains("Resource has been exhausted"))
      #expect(retryAfter == .seconds(60))
    } catch {
      Issue.record("Unexpected error thrown: \(error)")
    }
  }

  @Test
  func streamGenerateContentRateLimitWithRetryInfoJSON() async throws {
    let client = makeClient(model: "gemini-3.5-flash-lite")
    let expectedURL = try #require(
      URL(
        string:
          "https://generativelanguage.googleapis.com/v1beta/models/gemini-3.5-flash-lite:streamGenerateContent?alt=sse"
      )
    )
    let httpResponse = try #require(
      HTTPURLResponse(
        url: expectedURL,
        statusCode: 429,
        httpVersion: "HTTP/1.1",
        headerFields: ["Content-Type": "application/json"]
      )
    )

    let errorJSON = """
      {
        "error": {
          "code": 429,
          "message": "Resource has been exhausted (e.g. check quota).",
          "status": "RESOURCE_EXHAUSTED",
          "details": [
            {
              "@type": "type.googleapis.com/google.rpc.RetryInfo",
              "retryDelay": "45.5s"
            }
          ]
        }
      }
      """

    MockGeminiURLProtocol.setHandler(for: expectedURL) { _, proto in
      proto.client?.urlProtocol(proto, didReceive: httpResponse, cacheStoragePolicy: .notAllowed)
      proto.client?.urlProtocol(proto, didLoad: Data(errorJSON.utf8))
      proto.client?.urlProtocolDidFinishLoading(proto)
    }

    let request = GenerateContentRequest(prompt: "Rate limit test")

    do {
      _ = try await client.generateContentStream(request: request)
      Issue.record("Expected GeminiAPIError.apiError to be thrown")
    } catch let GeminiAPIError.apiError(code, _, status, retryAfter) {
      #expect(code == 429)
      #expect(status == "RESOURCE_EXHAUSTED")
      #expect(retryAfter == .seconds(45.5))
    } catch {
      Issue.record("Unexpected error thrown: \(error)")
    }
  }

  @Test
  func missingAPIKeyThrows() async throws {
    let client = makeClient(
      model: "gemini-3.5-flash-lite",
      apiKey: nil,
      environment: [:]
    )

    let request = GenerateContentRequest(prompt: "No key test")

    await #expect(throws: GeminiAPIError.missingAPIKey) {
      try await client.generateContentStream(request: request)
    }
  }

  @Test
  func headerProviderInjectsHeaders() async throws {
    let client = makeClient(
      model: "gemini-3.5-flash-lite",
      apiKey: "custom-key",
      headerProvider: {
        ["X-AppCheck-Token": "app-check-123"]
      }
    )

    let expectedURL = try #require(
      URL(
        string:
          "https://generativelanguage.googleapis.com/v1beta/models/gemini-3.5-flash-lite:streamGenerateContent?alt=sse"
      )
    )
    let httpResponse = try #require(
      HTTPURLResponse(
        url: expectedURL,
        statusCode: 200,
        httpVersion: "HTTP/1.1",
        headerFields: nil
      )
    )

    MockGeminiURLProtocol.setHandler(for: expectedURL) { request, proto in
      #expect(request.value(forHTTPHeaderField: "x-goog-api-key") == "custom-key")
      #expect(request.value(forHTTPHeaderField: "X-AppCheck-Token") == "app-check-123")
      proto.client?.urlProtocol(proto, didReceive: httpResponse, cacheStoragePolicy: .notAllowed)
      proto.client?.urlProtocol(
        proto,
        didLoad: Data(
          "data: {\"candidates\": [{\"content\": {\"parts\": [{\"text\": \"OK\"}]}}]}\n\n".utf8)
      )
      proto.client?.urlProtocolDidFinishLoading(proto)
    }

    let stream = try await client.generateContentStream(
      request: GenerateContentRequest(prompt: "Header test"))
    var count = 0
    for try await chunk in stream {
      count += 1
      #expect(chunk.text == "OK")
    }

    #expect(count == 1)
  }

  @Test
  func apiKeyPrecedenceGoogleOverGemini() async throws {
    let client = makeClient(
      model: "gemini-3.5-flash-lite",
      apiKey: nil,
      environment: [
        "GOOGLE_API_KEY": "google-preferred-key",
        "GEMINI_API_KEY": "gemini-secondary-key",
      ]
    )

    let expectedURL = try #require(
      URL(
        string:
          "https://generativelanguage.googleapis.com/v1beta/models/gemini-3.5-flash-lite:streamGenerateContent?alt=sse"
      )
    )
    let httpResponse = try #require(
      HTTPURLResponse(
        url: expectedURL,
        statusCode: 200,
        httpVersion: "HTTP/1.1",
        headerFields: nil
      )
    )

    MockGeminiURLProtocol.setHandler(for: expectedURL) { request, proto in
      #expect(request.value(forHTTPHeaderField: "x-goog-api-key") == "google-preferred-key")
      proto.client?.urlProtocol(proto, didReceive: httpResponse, cacheStoragePolicy: .notAllowed)
      proto.client?.urlProtocol(
        proto,
        didLoad: Data(
          "data: {\"candidates\": [{\"content\": {\"parts\": [{\"text\": \"OK\"}]}}]}\n\n".utf8)
      )
      proto.client?.urlProtocolDidFinishLoading(proto)
    }

    let stream = try await client.generateContentStream(
      request: GenerateContentRequest(prompt: "Precedence test"))
    for try await _ in stream {}
  }

  @Test
  func apiKeyExplicitOverEnvironment() async throws {
    let client = makeClient(
      model: "gemini-3.5-flash-lite",
      apiKey: "explicit-key",
      environment: [
        "GOOGLE_API_KEY": "google-env-key",
        "GEMINI_API_KEY": "gemini-env-key",
      ]
    )

    let expectedURL = try #require(
      URL(
        string:
          "https://generativelanguage.googleapis.com/v1beta/models/gemini-3.5-flash-lite:streamGenerateContent?alt=sse"
      )
    )
    let httpResponse = try #require(
      HTTPURLResponse(
        url: expectedURL,
        statusCode: 200,
        httpVersion: "HTTP/1.1",
        headerFields: nil
      )
    )

    MockGeminiURLProtocol.setHandler(for: expectedURL) { request, proto in
      #expect(request.value(forHTTPHeaderField: "x-goog-api-key") == "explicit-key")
      proto.client?.urlProtocol(proto, didReceive: httpResponse, cacheStoragePolicy: .notAllowed)
      proto.client?.urlProtocol(
        proto,
        didLoad: Data(
          "data: {\"candidates\": [{\"content\": {\"parts\": [{\"text\": \"OK\"}]}}]}\n\n".utf8)
      )
      proto.client?.urlProtocolDidFinishLoading(proto)
    }

    let stream = try await client.generateContentStream(
      request: GenerateContentRequest(prompt: "Explicit key test"))
    for try await _ in stream {}
  }

  @Test
  func streamGenerateContentClientTimeoutThrows() async throws {
    let client = makeClient()
    let expectedURL = try #require(
      URL(
        string:
          "https://generativelanguage.googleapis.com/v1beta/models/gemini-3.5-flash-lite:streamGenerateContent?alt=sse"
      )
    )

    MockGeminiURLProtocol.setHandler(for: expectedURL) { _, proto in
      proto.client?.urlProtocol(proto, didFailWithError: URLError(.timedOut))
    }

    let request = GenerateContentRequest(prompt: "Timeout test")

    await #expect(throws: URLError.self) {
      try await client.generateContentStream(request: request)
    }
  }

  @Test
  func streamGenerateContentGatewayTimeoutThrows() async throws {
    let client = makeClient()
    let expectedURL = try #require(
      URL(
        string:
          "https://generativelanguage.googleapis.com/v1beta/models/gemini-3.5-flash-lite:streamGenerateContent?alt=sse"
      )
    )
    let httpResponse = try #require(
      HTTPURLResponse(
        url: expectedURL,
        statusCode: 504,
        httpVersion: "HTTP/1.1",
        headerFields: ["Content-Type": "application/json"]
      )
    )

    let errorJSON = """
      {
        "error": {
          "code": 504,
          "message": "Deadline exceeded while waiting for model response.",
          "status": "DEADLINE_EXCEEDED"
        }
      }
      """

    MockGeminiURLProtocol.setHandler(for: expectedURL) { _, proto in
      proto.client?.urlProtocol(proto, didReceive: httpResponse, cacheStoragePolicy: .notAllowed)
      proto.client?.urlProtocol(proto, didLoad: Data(errorJSON.utf8))
      proto.client?.urlProtocolDidFinishLoading(proto)
    }

    let request = GenerateContentRequest(prompt: "Gateway timeout test")

    do {
      _ = try await client.generateContentStream(request: request)
      Issue.record("Expected GeminiAPIError.apiError to be thrown")
    } catch let GeminiAPIError.apiError(code, message, status, _) {
      #expect(code == 504)
      #expect(status == "DEADLINE_EXCEEDED")
      #expect(message.contains("Deadline exceeded"))
    } catch {
      Issue.record("Unexpected error thrown: \(error)")
    }
  }
}
