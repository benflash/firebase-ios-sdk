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
  /// A request to generate content using the Gemini Generate Content API.
  package struct GenerateContentRequest: Codable, Sendable, Equatable {
    /// The content turns of the conversation or prompt.
    package var contents: [Content]

    /// Optional developer-provided system instructions to guide model responses.
    package var systemInstruction: Content?

    /// Initializes a new generate content request.
    ///
    /// - Parameters:
    ///   - contents: The content turns for the prompt.
    ///   - systemInstruction: Optional system instructions.
    package init(contents: [Content], systemInstruction: Content? = nil) {
      self.contents = contents
      self.systemInstruction = systemInstruction
    }

    /// Initializes a single-turn text generate content request.
    ///
    /// - Parameter text: The text prompt.
    package init(prompt text: String) {
      self.init(contents: [Content(role: "user", parts: [Part(text: text)])])
    }
  }
}
