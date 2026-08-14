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
  /// Safety rating evaluation for generated candidate content.
  package struct SafetyRating: Codable, Sendable, Equatable {
    /// The safety harm category (e.g. `"HARM_CATEGORY_DANGEROUS_CONTENT"`).
    package var category: String?

    /// The probability of harm (e.g. `"LOW"`, `"NEGLIGIBLE"`).
    package var probability: String?

    /// Initializes a safety rating.
    ///
    /// - Parameters:
    ///   - category: The harm category.
    ///   - probability: The harm probability.
    package init(category: String? = nil, probability: String? = nil) {
      self.category = category
      self.probability = probability
    }
  }
}
