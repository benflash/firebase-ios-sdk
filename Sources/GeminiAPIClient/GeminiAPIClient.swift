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

import HTTPStreamingClient

#if canImport(FoundationEssentials) && canImport(FoundationNetworking)
  import FoundationEssentials
  package import FoundationNetworking
  import Foundation
#else
  import Foundation
#endif

/// A client for communicating with the Google Gemini API.
@available(macOS 13.0, iOS 16.0, tvOS 16.0, watchOS 9.0, *)
package struct GeminiAPIClient: Sendable {
  let model: String

  private let apiKey: String?
  private let baseURL: URL
  private let httpClient: HTTPStreamingClient
  private let headerProvider: (@Sendable () async throws -> [String: String])?
  private let environment: [String: String]

  /// Initializes a new Gemini API client.
  ///
  /// - Parameters:
  ///   - model: The Gemini model identifier (e.g., `"gemini-3.5-flash-lite"`).
  ///   - apiKey: An explicit API key. If `nil`, the client resolves `GOOGLE_API_KEY` (first) or
  ///     `GEMINI_API_KEY` from the environment.
  ///   - baseURL: The base URL of the Gemini API endpoint. Defaults to
  ///     `https://generativelanguage.googleapis.com`.
  ///   - httpClient: The underlying `HTTPStreamingClient` used to perform network requests.
  ///   - headerProvider: An optional async provider for dynamic headers (such as Bearer tokens).
  ///   - environment: The environment dictionary for API key resolution. Defaults to
  ///     `ProcessInfo.processInfo.environment`.
  package init(
    model: String,
    apiKey: String? = nil,
    baseURL: URL = URL(string: "https://generativelanguage.googleapis.com")!,
    httpClient: HTTPStreamingClient = HTTPStreamingClient(),
    headerProvider: (@Sendable () async throws -> [String: String])? = nil,
    environment: [String: String] = ProcessInfo.processInfo.environment
  ) {
    self.model = model
    self.apiKey = apiKey
    self.baseURL = baseURL
    self.httpClient = httpClient
    self.headerProvider = headerProvider
    self.environment = environment
  }

  /// Sends a streaming text generation request and delivers responses asynchronously as Server-Sent
  /// Events.
  ///
  /// - Parameter request: The structured content generation request.
  /// - Returns: An asynchronous stream of `GenerateContentResponse` chunks.
  /// - Throws: `GeminiAPIError.missingAPIKey` if no key or header provider is available,
  ///   `GeminiAPIError.apiError` on API failures, or standard network errors.
  package func generateContentStream(
    request: GenerateContentAPI.GenerateContentRequest
  ) async throws -> AsyncThrowingStream<GenerateContentAPI.GenerateContentResponse, any Error> {
    let resolvedKey = resolveAPIKey()
    guard resolvedKey != nil || headerProvider != nil else {
      throw GeminiAPIError.missingAPIKey
    }

    let endpointURL = baseURL.appendingPathComponent("v1beta/models/\(model):streamGenerateContent")
    guard var components = URLComponents(url: endpointURL, resolvingAgainstBaseURL: false) else {
      throw URLError(.badURL)
    }
    components.queryItems = [URLQueryItem(name: "alt", value: "sse")]

    guard let requestURL = components.url else {
      throw URLError(.badURL)
    }

    var urlRequest = URLRequest(url: requestURL)
    urlRequest.httpMethod = "POST"
    urlRequest.setValue("application/json", forHTTPHeaderField: "Content-Type")

    if let resolvedKey {
      urlRequest.setValue(resolvedKey, forHTTPHeaderField: "x-goog-api-key")
    }

    if let headerProvider {
      for (key, value) in try await headerProvider() {
        urlRequest.setValue(value, forHTTPHeaderField: key)
      }
    }

    urlRequest.httpBody = try JSONEncoder().encode(request)

    let (bytes, response) = try await httpClient.bytes(for: urlRequest)

    if response.statusCode != 200 {
      let bodyData = try await bytes.collect()
      let errorEnvelope = try? JSONDecoder().decode(GeminiErrorEnvelope.self, from: bodyData)
      let retryAfter = parseRetryAfter(from: response, errorEnvelope: errorEnvelope)

      if let errorEnvelope {
        throw GeminiAPIError.apiError(
          code: errorEnvelope.error.code,
          message: errorEnvelope.error.message,
          status: errorEnvelope.error.status,
          retryAfter: retryAfter
        )
      } else {
        throw GeminiAPIError.httpError(
          statusCode: response.statusCode,
          body: String(decoding: bodyData, as: UTF8.self),
          retryAfter: retryAfter
        )
      }
    }

    return AsyncThrowingStream<GenerateContentAPI.GenerateContentResponse, any Error> {
      continuation in
      let streamTask = Task {
        let decoder = JSONDecoder()
        do {
          for try await line in bytes.lines {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard trimmed.hasPrefix("data: ") else { continue }
            let jsonString = String(trimmed.dropFirst(6))
            guard !jsonString.isEmpty else { continue }
            let data = Data(jsonString.utf8)
            let responseChunk = try decoder.decode(
              GenerateContentAPI.GenerateContentResponse.self, from: data)
            continuation.yield(responseChunk)
          }
          continuation.finish()
        } catch {
          continuation.finish(throwing: error)
        }
      }

      continuation.onTermination = { @Sendable _ in
        streamTask.cancel()
        bytes.task?.cancel()
      }
    }
  }

  private func resolveAPIKey() -> String? {
    if let apiKey, !apiKey.isEmpty {
      return apiKey
    }
    if let googleKey = environment["GOOGLE_API_KEY"], !googleKey.isEmpty {
      return googleKey
    }
    if let geminiKey = environment["GEMINI_API_KEY"], !geminiKey.isEmpty {
      return geminiKey
    }
    return nil
  }

  private func parseRetryAfter(
    from response: HTTPURLResponse,
    errorEnvelope: GeminiErrorEnvelope?
  ) -> Duration? {
    if let headerValue = response.value(forHTTPHeaderField: "Retry-After")?.trimmingCharacters(
      in: .whitespaces
    ) {
      if let seconds = Double(headerValue), seconds >= 0 {
        return .seconds(seconds)
      }
    }

    if let details = errorEnvelope?.error.details {
      for detail in details {
        if let retryDelay = detail.retryDelay?.trimmingCharacters(in: .whitespaces) {
          var delayString = retryDelay
          if delayString.hasSuffix("s") {
            delayString.removeLast()
          }
          if let seconds = Double(delayString), seconds >= 0 {
            return .seconds(seconds)
          }
        }
      }
    }

    return nil
  }
}

// MARK: - Private Error Response Envelope

private struct GeminiErrorEnvelope: Decodable {
  struct Detail: Decodable {
    let type: String?
    let retryDelay: String?

    enum CodingKeys: String, CodingKey {
      case type = "@type"
      case retryDelay
    }
  }

  struct ErrorDetail: Decodable {
    let code: Int
    let message: String
    let status: String
    let details: [Detail]?
  }

  let error: ErrorDetail
}
