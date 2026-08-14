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
import HTTPStreamingClient
import Testing

#if canImport(FoundationNetworking)
  import FoundationNetworking
#endif

// MARK: - Mock URL Protocol

final class MockStreamURLProtocol: URLProtocol, @unchecked Sendable {
  typealias Handler = @Sendable (URLRequest, MockStreamURLProtocol) throws -> Void

  private static let lock = NSLock()
  nonisolated(unsafe) private static var handlers: [String: Handler] = [:]

  static func setHandler(for url: URL, _ handler: @escaping Handler) {
    lock.lock()
    defer { lock.unlock() }
    handlers[url.absoluteString] = handler
  }

  static func reset() {
    lock.lock()
    defer { lock.unlock() }
    handlers.removeAll()
  }

  override class func canInit(with request: URLRequest) -> Bool {
    true
  }

  override class func canonicalRequest(for request: URLRequest) -> URLRequest {
    request
  }

  override func startLoading() {
    MockStreamURLProtocol.lock.lock()
    let handler: Handler?
    if let urlString = request.url?.absoluteString {
      handler = MockStreamURLProtocol.handlers[urlString]
    } else {
      handler = nil
    }
    MockStreamURLProtocol.lock.unlock()

    guard let handler else {
      client?.urlProtocol(self, didFailWithError: URLError(.badURL))
      return
    }

    do {
      try handler(request, self)
    } catch {
      client?.urlProtocol(self, didFailWithError: error)
    }
  }

  override func stopLoading() {}
}

// MARK: - Line Decoder Unit Tests

@Suite("HTTPLineDecoder Tests")
struct HTTPLineDecoderTests {
  @Test
  func singleChunkWithMultipleLines() {
    var decoder = HTTPLineDecoder()
    let data = Data("line1\nline2\nline3\n".utf8)

    let lines = decoder.feed(data)
    let remainder = decoder.flush()

    #expect(lines == ["line1", "line2", "line3"])
    #expect(remainder == nil)
  }

  @Test
  func linesSplitAcrossMultipleChunks() {
    var decoder = HTTPLineDecoder()
    let chunk1 = Data("hello ".utf8)
    let chunk2 = Data("world\nsecond ".utf8)
    let chunk3 = Data("line\n".utf8)

    let lines1 = decoder.feed(chunk1)
    let lines2 = decoder.feed(chunk2)
    let lines3 = decoder.feed(chunk3)
    let remainder = decoder.flush()

    #expect(lines1.isEmpty)
    #expect(lines2 == ["hello world"])
    #expect(lines3 == ["second line"])
    #expect(remainder == nil)
  }

  @Test
  func splitCRLFBoundary() {
    var decoder = HTTPLineDecoder()
    let chunk1 = Data("first\r".utf8)
    let chunk2 = Data("\nsecond\r\n".utf8)

    let lines1 = decoder.feed(chunk1)
    let lines2 = decoder.feed(chunk2)
    let remainder = decoder.flush()

    #expect(lines1 == ["first"])
    #expect(lines2 == ["second"])
    #expect(remainder == nil)
  }

  @Test
  func standaloneCarriageReturn() {
    var decoder = HTTPLineDecoder()
    let chunk1 = Data("first\r".utf8)
    let chunk2 = Data("second\r".utf8)
    let chunk3 = Data("third".utf8)

    let lines1 = decoder.feed(chunk1)
    let lines2 = decoder.feed(chunk2)
    let lines3 = decoder.feed(chunk3)
    let remainder = decoder.flush()

    #expect(lines1 == ["first"])
    #expect(lines2 == ["second"])
    #expect(lines3.isEmpty)
    #expect(remainder == "third")
  }

  @Test
  func splitMultiByteUTF8Character() {
    var decoder = HTTPLineDecoder()
    // "🎉" is 4 bytes: 0xF0, 0x9F, 0x8E, 0x89
    let emojiBytes: [UInt8] = [0xF0, 0x9F, 0x8E, 0x89]
    let chunk1 = Data("Start ".utf8) + Data(emojiBytes[0..<2])
    let chunk2 = Data(emojiBytes[2..<4]) + Data(" End\n".utf8)

    let lines1 = decoder.feed(chunk1)
    let lines2 = decoder.feed(chunk2)
    let remainder = decoder.flush()

    #expect(lines1.isEmpty)
    #expect(lines2 == ["Start 🎉 End"])
    #expect(remainder == nil)
  }

  @Test
  func preserveBlankLines() {
    var decoder = HTTPLineDecoder()
    let data = Data("line1\n\nline2\r\n\r\nline3\n".utf8)

    let lines = decoder.feed(data)
    let remainder = decoder.flush()

    #expect(lines == ["line1", "", "line2", "", "line3"])
    #expect(remainder == nil)
  }

  @Test
  func flushRemainderWithoutTrailingNewline() {
    var decoder = HTTPLineDecoder()
    let data = Data("no newline at end".utf8)

    let lines = decoder.feed(data)
    let remainder = decoder.flush()

    #expect(lines.isEmpty)
    #expect(remainder == "no newline at end")
  }
}

// MARK: - HTTPStreamingClient Integration Tests

@Suite("HTTPStreamingClient Integration Tests", .serialized)
struct HTTPStreamingClientTests {
  private func makeClient() -> HTTPStreamingClient {
    let configuration = URLSessionConfiguration.ephemeral
    configuration.protocolClasses = [MockStreamURLProtocol.self]
    return HTTPStreamingClient(configuration: configuration)
  }

  @Test
  func bytesMethodStreamsRawBytesAndLines() async throws {
    let client = makeClient()
    let testURL = try #require(URL(string: "https://example.com/bytes-api"))
    let testResponse = try #require(
      HTTPURLResponse(
        url: testURL,
        statusCode: 200,
        httpVersion: "HTTP/1.1",
        headerFields: nil
      )
    )

    MockStreamURLProtocol.setHandler(for: testURL) { _, proto in
      proto.client?.urlProtocol(proto, didReceive: testResponse, cacheStoragePolicy: .notAllowed)
      proto.client?.urlProtocol(proto, didLoad: Data("ABC\nDEF\n".utf8))
      proto.client?.urlProtocolDidFinishLoading(proto)
    }

    let (bytes, response) = try await client.bytes(for: URLRequest(url: testURL))
    var lines: [String] = []
    for try await line in bytes.lines {
      lines.append(line)
    }

    #expect(response.statusCode == 200)
    #expect(lines == ["ABC", "DEF"])
    #expect(bytes.task != nil)
  }

  @Test
  func bytesIteratingRawBytes() async throws {
    let client = makeClient()
    let testURL = try #require(URL(string: "https://example.com/raw-bytes"))
    let testResponse = try #require(
      HTTPURLResponse(
        url: testURL,
        statusCode: 200,
        httpVersion: "HTTP/1.1",
        headerFields: nil
      )
    )

    MockStreamURLProtocol.setHandler(for: testURL) { _, proto in
      proto.client?.urlProtocol(proto, didReceive: testResponse, cacheStoragePolicy: .notAllowed)
      proto.client?.urlProtocol(proto, didLoad: Data([0x01, 0x02]))
      proto.client?.urlProtocol(proto, didLoad: Data([0x03, 0x04]))
      proto.client?.urlProtocolDidFinishLoading(proto)
    }

    let (bytes, response) = try await client.bytes(for: URLRequest(url: testURL))
    var receivedBytes: [UInt8] = []
    for try await byte in bytes {
      receivedBytes.append(byte)
    }

    #expect(response.statusCode == 200)
    #expect(receivedBytes == [0x01, 0x02, 0x03, 0x04])
  }

  @Test
  func bytesCollectBuffersEntireData() async throws {
    let client = makeClient()
    let testURL = try #require(URL(string: "https://example.com/collect-bytes"))
    let testResponse = try #require(
      HTTPURLResponse(
        url: testURL,
        statusCode: 200,
        httpVersion: "HTTP/1.1",
        headerFields: nil
      )
    )

    MockStreamURLProtocol.setHandler(for: testURL) { _, proto in
      proto.client?.urlProtocol(proto, didReceive: testResponse, cacheStoragePolicy: .notAllowed)
      proto.client?.urlProtocol(proto, didLoad: Data("Hello, ".utf8))
      proto.client?.urlProtocol(proto, didLoad: Data("World!".utf8))
      proto.client?.urlProtocolDidFinishLoading(proto)
    }

    let (bytes, response) = try await client.bytes(for: URLRequest(url: testURL))
    let data = try await bytes.collect()

    #expect(response.statusCode == 200)
    #expect(String(decoding: data, as: UTF8.self) == "Hello, World!")
  }

  @Test
  func streamSingleChunkMultipleLines() async throws {
    let client = makeClient()
    let testURL = try #require(URL(string: "https://example.com/stream-single-chunk"))
    let testResponse = try #require(
      HTTPURLResponse(
        url: testURL,
        statusCode: 200,
        httpVersion: "HTTP/1.1",
        headerFields: ["Content-Type": "text/plain"]
      )
    )

    MockStreamURLProtocol.setHandler(for: testURL) { _, proto in
      proto.client?.urlProtocol(proto, didReceive: testResponse, cacheStoragePolicy: .notAllowed)
      proto.client?.urlProtocol(proto, didLoad: Data("line1\nline2\nline3\n".utf8))
      proto.client?.urlProtocolDidFinishLoading(proto)
    }

    let (bytes, response) = try await client.bytes(for: URLRequest(url: testURL))
    var collectedLines: [String] = []
    for try await line in bytes.lines {
      collectedLines.append(line)
    }

    #expect(response.statusCode == 200)
    #expect(collectedLines == ["line1", "line2", "line3"])
  }

  @Test
  func linesSplitAcrossMultipleChunks() async throws {
    let client = makeClient()
    let testURL = try #require(URL(string: "https://example.com/stream-split-chunks"))
    let testResponse = try #require(
      HTTPURLResponse(
        url: testURL,
        statusCode: 200,
        httpVersion: "HTTP/1.1",
        headerFields: nil
      )
    )

    MockStreamURLProtocol.setHandler(for: testURL) { _, proto in
      proto.client?.urlProtocol(proto, didReceive: testResponse, cacheStoragePolicy: .notAllowed)
      proto.client?.urlProtocol(proto, didLoad: Data("data: chunk1 ".utf8))
      proto.client?.urlProtocol(proto, didLoad: Data("part2\ndata: ".utf8))
      proto.client?.urlProtocol(proto, didLoad: Data("chunk2\n".utf8))
      proto.client?.urlProtocolDidFinishLoading(proto)
    }

    let (bytes, response) = try await client.bytes(for: URLRequest(url: testURL))
    var collectedLines: [String] = []
    for try await line in bytes.lines {
      collectedLines.append(line)
    }

    #expect(response.statusCode == 200)
    #expect(collectedLines == ["data: chunk1 part2", "data: chunk2"])
  }

  @Test
  func streamSplitCRLFAndUTF8() async throws {
    let client = makeClient()
    let testURL = try #require(URL(string: "https://example.com/stream-crlf-utf8"))
    let testResponse = try #require(
      HTTPURLResponse(
        url: testURL,
        statusCode: 200,
        httpVersion: "HTTP/1.1",
        headerFields: nil
      )
    )

    let emojiBytes: [UInt8] = [0xF0, 0x9F, 0x8E, 0x89]  // 🎉
    MockStreamURLProtocol.setHandler(for: testURL) { _, proto in
      proto.client?.urlProtocol(proto, didReceive: testResponse, cacheStoragePolicy: .notAllowed)
      proto.client?.urlProtocol(proto, didLoad: Data("Greeting\r".utf8))
      proto.client?.urlProtocol(proto, didLoad: Data("\nParty ".utf8) + Data(emojiBytes[0..<2]))
      proto.client?.urlProtocol(proto, didLoad: Data(emojiBytes[2..<4]) + Data(" Time\r\n".utf8))
      proto.client?.urlProtocolDidFinishLoading(proto)
    }

    let (bytes, response) = try await client.bytes(for: URLRequest(url: testURL))
    var collectedLines: [String] = []
    for try await line in bytes.lines {
      collectedLines.append(line)
    }

    #expect(response.statusCode == 200)
    #expect(collectedLines == ["Greeting", "Party 🎉 Time"])
  }

  @Test
  func streamPreservesBlankLines() async throws {
    let client = makeClient()
    let testURL = try #require(URL(string: "https://example.com/stream-blank-lines"))
    let testResponse = try #require(
      HTTPURLResponse(
        url: testURL,
        statusCode: 200,
        httpVersion: "HTTP/1.1",
        headerFields: nil
      )
    )

    MockStreamURLProtocol.setHandler(for: testURL) { _, proto in
      proto.client?.urlProtocol(proto, didReceive: testResponse, cacheStoragePolicy: .notAllowed)
      proto.client?.urlProtocol(
        proto,
        didLoad: Data("event: message\ndata: hello\n\nevent: done\n".utf8)
      )
      proto.client?.urlProtocolDidFinishLoading(proto)
    }

    let (bytes, response) = try await client.bytes(for: URLRequest(url: testURL))
    var collectedLines: [String] = []
    for try await line in bytes.lines {
      collectedLines.append(line)
    }

    #expect(response.statusCode == 200)
    #expect(collectedLines == ["event: message", "data: hello", "", "event: done"])
  }

  @Test
  func streamNon2xxResponseReturnsStatusCodeAndBody() async throws {
    let client = makeClient()
    let testURL = try #require(URL(string: "https://example.com/error-404"))
    let testResponse = try #require(
      HTTPURLResponse(
        url: testURL,
        statusCode: 404,
        httpVersion: "HTTP/1.1",
        headerFields: nil
      )
    )

    MockStreamURLProtocol.setHandler(for: testURL) { _, proto in
      proto.client?.urlProtocol(proto, didReceive: testResponse, cacheStoragePolicy: .notAllowed)
      proto.client?.urlProtocol(proto, didLoad: Data("{\n  \"error\": \"not found\"\n}".utf8))
      proto.client?.urlProtocolDidFinishLoading(proto)
    }

    let (bytes, response) = try await client.bytes(for: URLRequest(url: testURL))
    var collectedLines: [String] = []
    for try await line in bytes.lines {
      collectedLines.append(line)
    }

    #expect(response.statusCode == 404)
    #expect(collectedLines == ["{", "  \"error\": \"not found\"", "}"])
  }

  @Test
  func networkErrorBeforeResponseThrows() async throws {
    let client = makeClient()
    let testURL = try #require(URL(string: "https://example.com/fail-before-response"))

    MockStreamURLProtocol.setHandler(for: testURL) { _, proto in
      proto.client?.urlProtocol(proto, didFailWithError: URLError(.cannotConnectToHost))
    }

    await #expect(throws: URLError.self) {
      _ = try await client.bytes(for: URLRequest(url: testURL))
    }
  }

  @Test
  func networkErrorDuringStreamThrows() async throws {
    let client = makeClient()
    let testURL = try #require(URL(string: "https://example.com/fail-during-stream"))
    let testResponse = try #require(
      HTTPURLResponse(
        url: testURL,
        statusCode: 200,
        httpVersion: "HTTP/1.1",
        headerFields: nil
      )
    )

    MockStreamURLProtocol.setHandler(for: testURL) { _, proto in
      proto.client?.urlProtocol(proto, didReceive: testResponse, cacheStoragePolicy: .notAllowed)
      proto.client?.urlProtocol(proto, didLoad: Data("first line\n".utf8))
      proto.client?.urlProtocol(proto, didFailWithError: URLError(.networkConnectionLost))
    }

    do {
      let (bytes, _) = try await client.bytes(for: URLRequest(url: testURL))
      await #expect(throws: URLError.self) {
        for try await _ in bytes.lines {}
      }
    } catch let error as URLError {
      #expect(error.code == .networkConnectionLost)
    }
  }

  @Test
  func earlyTerminationCancelsStream() async throws {
    let client = makeClient()
    let testURL = try #require(URL(string: "https://example.com/early-termination"))
    let testResponse = try #require(
      HTTPURLResponse(
        url: testURL,
        statusCode: 200,
        httpVersion: "HTTP/1.1",
        headerFields: nil
      )
    )

    MockStreamURLProtocol.setHandler(for: testURL) { _, proto in
      proto.client?.urlProtocol(proto, didReceive: testResponse, cacheStoragePolicy: .notAllowed)
      proto.client?.urlProtocol(proto, didLoad: Data("line1\nline2\nline3\nline4\n".utf8))
      proto.client?.urlProtocolDidFinishLoading(proto)
    }

    let (bytes, _) = try await client.bytes(for: URLRequest(url: testURL))
    var receivedCount = 0
    for try await _ in bytes.lines {
      receivedCount += 1
      if receivedCount == 2 {
        break
      }
    }

    #expect(receivedCount == 2)
  }
}
