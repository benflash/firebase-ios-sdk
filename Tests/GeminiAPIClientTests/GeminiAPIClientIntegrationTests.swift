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

// MARK: - Live Gemini API Integration Tests

@Suite("GeminiAPIClient Integration Tests")
struct GeminiAPIClientIntegrationTests {
  private static var hasAPIKey: Bool {
    let env = ProcessInfo.processInfo.environment
    let googleKey = env["GOOGLE_API_KEY"] ?? ""
    let geminiKey = env["GEMINI_API_KEY"] ?? ""
    return !googleKey.isEmpty || !geminiKey.isEmpty
  }

  @Test(
    .enabled(
      if: GeminiAPIClientIntegrationTests.hasAPIKey,
      "Requires GOOGLE_API_KEY or GEMINI_API_KEY environment variable"
    )
  )
  func liveStreamGenerateContentSimplePrompt() async throws {
    let client = GeminiAPIClient(model: "gemini-3.5-flash-lite")
    let request = GenerateContentRequest(prompt: "Reply with the single word 'HELLO'.")

    let stream = try await client.generateContentStream(request: request)
    var accumulatedText = ""
    var chunkCount = 0
    for try await chunk in stream {
      chunkCount += 1
      if let text = chunk.text {
        accumulatedText += text
      }
    }

    #expect(chunkCount > 0)
    #expect(!accumulatedText.isEmpty)
    #expect(accumulatedText.localizedCaseInsensitiveContains("HELLO"))
  }

  @Test(
    .enabled(
      if: GeminiAPIClientIntegrationTests.hasAPIKey,
      "Requires GOOGLE_API_KEY or GEMINI_API_KEY environment variable"
    )
  )
  func liveStreamGenerateContentMultiTurn() async throws {
    let client = GeminiAPIClient(model: "gemini-3.5-flash-lite")
    let contents = [
      Content(role: "user", text: "My favorite color is teal."),
      Content(role: "model", text: "Got it! Your favorite color is teal."),
      Content(role: "user", text: "What is my favorite color? Answer in one word."),
    ]
    let request = GenerateContentRequest(contents: contents)

    let stream = try await client.generateContentStream(request: request)
    var accumulatedText = ""
    var chunkCount = 0
    for try await chunk in stream {
      chunkCount += 1
      if let text = chunk.text {
        accumulatedText += text
      }
    }

    #expect(chunkCount > 0)
    #expect(!accumulatedText.isEmpty)
    #expect(accumulatedText.localizedCaseInsensitiveContains("teal"))
  }

  @Test(
    .enabled(
      if: GeminiAPIClientIntegrationTests.hasAPIKey,
      "Requires GOOGLE_API_KEY or GEMINI_API_KEY environment variable"
    )
  )
  func liveStreamGenerateContentWithSystemInstruction() async throws {
    let client = GeminiAPIClient(model: "gemini-3.5-flash-lite")
    let systemInstruction = Content(parts: [Part(text: "Always speak like a 17th-century pirate.")])
    let request = GenerateContentRequest(
      contents: [Content(role: "user", text: "How is the weather today?")],
      systemInstruction: systemInstruction
    )

    let stream = try await client.generateContentStream(request: request)
    var accumulatedText = ""
    var chunkCount = 0
    for try await chunk in stream {
      chunkCount += 1
      if let text = chunk.text {
        accumulatedText += text
      }
    }

    #expect(chunkCount > 0)
    #expect(!accumulatedText.isEmpty)
  }

  @Test(
    .enabled(
      if: GeminiAPIClientIntegrationTests.hasAPIKey,
      "Requires GOOGLE_API_KEY or GEMINI_API_KEY environment variable"
    )
  )
  func liveStreamGenerateContentInvalidModelNameThrows() async throws {
    let client = GeminiAPIClient(model: "invalid-nonexistent-model-name")
    let request = GenerateContentRequest(prompt: "Hello")

    do {
      _ = try await client.generateContentStream(request: request)
      Issue.record("Expected GeminiAPIError to be thrown for invalid model name")
    } catch let GeminiAPIError.apiError(code, message, status, _) {
      #expect(code == 404)
      #expect(status == "NOT_FOUND")
      #expect(!message.isEmpty)
    } catch {
      Issue.record("Unexpected error thrown: \(error)")
    }
  }

  @Test(
    .enabled(
      if: GeminiAPIClientIntegrationTests.hasAPIKey,
      "Requires GOOGLE_API_KEY or GEMINI_API_KEY environment variable"
    )
  )
  func liveStreamGenerateContentRateLimitThrows() async throws {
    let client = GeminiAPIClient(model: "gemini-3.1-pro-preview")
    let request = GenerateContentRequest(prompt: "Hello")

    do {
      _ = try await client.generateContentStream(request: request)
      Issue.record("Expected rate limit / quota error to be thrown")
    } catch let GeminiAPIError.apiError(code, message, status, retryAfter) {
      #expect(code == 429)
      #expect(status == "RESOURCE_EXHAUSTED")
      #expect(!message.isEmpty)
      _ = retryAfter
    } catch {
      Issue.record("Unexpected error thrown: \(error)")
    }
  }

  @Test(
    .enabled(
      if: GeminiAPIClientIntegrationTests.hasAPIKey,
      "Requires GOOGLE_API_KEY or GEMINI_API_KEY environment variable"
    )
  )
  func liveStreamGenerateContentTimeoutThrows() async throws {
    let configuration = URLSessionConfiguration.ephemeral
    configuration.timeoutIntervalForRequest = 0.001
    let httpClient = HTTPStreamingClient(configuration: configuration)
    let client = GeminiAPIClient(model: "gemini-3.5-flash-lite", httpClient: httpClient)
    let request = GenerateContentRequest(prompt: "Write a detailed history of computer science.")

    do {
      let stream = try await client.generateContentStream(request: request)
      for try await _ in stream {}
      Issue.record("Expected timeout error to be thrown")
    } catch let error as URLError {
      #expect(error.code == .timedOut)
    } catch {
      Issue.record("Unexpected error thrown: \(error)")
    }
  }
}
