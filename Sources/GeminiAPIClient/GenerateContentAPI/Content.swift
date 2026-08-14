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

extension GenerateContentAPI {
  /// A single turn of conversation or structured content in a request or response.
  package struct Content: Codable, Sendable, Equatable {
    /// The producer of the content (e.g. `"user"` or `"model"`).
    package var role: String?

    /// The ordered parts that constitute this content turn.
    package var parts: [Part]?

    /// Initializes a new content turn.
    ///
    /// - Parameters:
    ///   - role: The role of the author.
    ///   - parts: The parts making up the content.
    package init(role: String? = nil, parts: [Part]? = nil) {
      self.role = role
      self.parts = parts
    }

    /// Initializes a single text content turn.
    ///
    /// - Parameters:
    ///   - role: The role of the author. Defaults to `"user"`.
    ///   - text: The text string.
    package init(role: String? = "user", text: String) {
      self.init(role: role, parts: [Part(text: text)])
    }
  }
}
