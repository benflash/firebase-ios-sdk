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

/// Errors thrown by `GeminiAPIClient`.
@available(macOS 13.0, iOS 16.0, tvOS 16.0, watchOS 9.0, *)
package enum GeminiAPIError: Error, Sendable, Equatable {
  /// An API error returned by the Gemini service, optionally containing retry-after duration.
  case apiError(code: Int, message: String, status: String, retryAfter: Duration? = nil)

  /// An HTTP failure status code with a raw response body and optional retry duration.
  case httpError(statusCode: Int, body: String, retryAfter: Duration? = nil)

  /// Missing API key or authentication headers.
  case missingAPIKey
}
