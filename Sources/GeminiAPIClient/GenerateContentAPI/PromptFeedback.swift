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
  /// Feedback about the input prompt, such as block reasons.
  package struct PromptFeedback: Codable, Sendable, Equatable {
    /// The reason why the prompt was blocked, if applicable (e.g. `"SAFETY"`).
    package var blockReason: String?

    /// Initializes a prompt feedback structure.
    ///
    /// - Parameter blockReason: The block reason string.
    package init(blockReason: String? = nil) {
      self.blockReason = blockReason
    }
  }
}
