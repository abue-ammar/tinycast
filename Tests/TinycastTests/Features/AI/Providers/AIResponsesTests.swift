import Foundation
import Synchronization
import Testing

@testable import Tinycast

extension AISuite {
    @Suite("Responses")
    struct AIResponsesTests {
        private let tool = AITool(
            name: "files__read", description: "Read a file",
            parameters: .object([
                "type": .string("object"),
                "properties": .object(["path": .object(["type": .string("string")])])
            ]), origin: "Files")

        @Test(arguments: ["/v1", "/v1/", "/v1/chat/completions", "/v1/responses", "/v1/responses/"])
        func officialOpenAIURLsResolveToResponses(_ path: String) throws {
            let base = "https://api.openai.com" + path
            let url = try #require(URL(string: base))
            let configuration = AIHTTPConfiguration(provider: .openAI, baseURL: url, model: "any-model")
            #expect(configuration.shape == .openAIResponses)
            #expect(configuration.endpointURL.path == "/v1/responses")
            #expect(!AIConnection(provider: .openAI, baseURL: base).takesThinkingField)
        }

        @Test(arguments: [
            (AIProviderKind.openAI, "https://gateway.example/v1"),
            (.openAI, "https://api.openai.com.example/v1"),
            (.openAICompatible, "https://api.openai.com/v1"),
            (.gemini, AIProviderKind.gemini.defaultBaseURL),
            (.openRouter, AIProviderKind.openRouter.defaultBaseURL)
        ])
        func compatibleProvidersKeepTheirWireFormat(_ provider: AIProviderKind, _ base: String) throws {
            let url = try #require(URL(string: base))
            let configuration = AIHTTPConfiguration(provider: provider, baseURL: url, model: "gpt-6.1-terra")
            #expect(configuration.shape == .openAICompatible)
            #expect(configuration.endpointURL.path.hasSuffix("/chat/completions"))
        }

        @Test func modelDiscoveryAcceptsAFullResponsesURL() throws {
            let configuration = try openAIConfiguration()
            let query = try AIModelDiscovery.query(
                provider: .openAI, baseURL: configuration.endpointURL, apiKey: "", appTitle: "Tests")
            let url = try #require(query.request.url)
            #expect(url.path == "/v1/models")
        }

        @Test func requestKeepsInstructionsAndUsesNativeAttachmentParts() throws {
            let configuration = try openAIConfiguration()
            let image = AIImage(data: Data([1, 2]), mimeType: "image/png")
            let pdf = AIDocument(data: Data("%PDF".utf8), mimeType: "application/pdf", name: "notes.pdf")
            let request = AIRequest(
                instructions: "Answer briefly",
                messages: [
                    AIMessage(role: .user, text: "read", images: [image], documents: [pdf]),
                    AIMessage(role: .assistant, text: "Earlier answer")
                ], tools: [tool])
            let body = AIRequestBody.make(request, configuration: configuration)
            #expect(body["store"] as? Bool == false)
            #expect(body["stream"] as? Bool == true)
            #expect(body["instructions"] as? String == "Answer briefly")
            #expect(body["messages"] == nil)
            #expect(body["reasoning_effort"] == nil)
            #expect(body["reasoning"] == nil)

            let input = try #require(body["input"] as? [[String: Any]])
            let user = try #require(input.first)
            let parts = try #require(user["content"] as? [[String: Any]])
            #expect(parts.compactMap { $0["type"] as? String } == ["input_text", "input_image", "input_file"])
            let imagePart = try #require(parts.dropFirst().first)
            #expect(imagePart["image_url"] as? String == image.dataURL)
            let document = try #require(parts.last)
            #expect(document["filename"] as? String == pdf.name)
            #expect(document["file_data"] as? String == pdf.dataURL)
            let assistant = try #require(input.last)
            #expect(assistant["content"] as? String == "Earlier answer")

            let functions = try #require(body["tools"] as? [[String: Any]])
            let function = try #require(functions.first)
            #expect(function["name"] as? String == tool.name)
            #expect(function["strict"] as? Bool == false)
            #expect(function["parameters"].map(JSONValue.init) == tool.parameters)
        }

        @Test func disabledCapabilitiesOmitInstructionsAndTools() throws {
            let request = AIRequest(messages: [])
            let body = AIRequestBody.make(request, configuration: try openAIConfiguration())
            #expect(body["instructions"] == nil)
            #expect(body["tools"] == nil)
        }

        @Test func hostedWebSearchCoexistsWithFunctionTools() throws {
            let request = AIRequest(messages: [], webSearch: true, tools: [tool])
            let body = AIRequestBody.make(request, configuration: try openAIConfiguration())
            let tools = try #require(body["tools"] as? [[String: Any]])
            #expect(tools.compactMap { $0["type"] as? String } == ["function", "web_search"])
        }

        @Test func webSearchReportsTheQueryAndLinksOnlyNewCitations() throws {
            let cited = "https://example.com/report"
            let linked = "https://news.example/story"
            let frames = try sse([
                ["type": "response.output_item.added", "item": ["type": "web_search_call"]],
                [
                    "type": "response.output_item.done",
                    "item": ["type": "web_search_call", "action": ["type": "search", "queries": ["rates"]]]
                ],
                ["type": "response.output_text.delta", "delta": "Rates rose ([news](\(linked)))."],
                [
                    "type": "response.output_text.annotation.added",
                    "annotation": ["type": "url_citation", "url": linked, "title": "News"]
                ],
                [
                    "type": "response.output_text.annotation.added",
                    "annotation": ["type": "url_citation", "url": cited, "title": "Report"]
                ],
                completion([])
            ])
            var decoder = AIStreamDecoder(shape: .openAIResponses)
            let events = try receive(frames, chunkSize: 9, with: &decoder)
            #expect(
                events == [
                    .searching(nil), .searched("rates"), .text("Rates rose ([news](\(linked)))."),
                    .text(" ([example.com](\(cited)))"), .usage(AIUsage()), .finished
                ])
        }

        @Test(arguments: [1, 7, nil] as [Int?])
        func toolCallsWaitForCompletionAcrossTransportChunks(_ chunkSize: Int?) throws {
            let output = assistantOutput(callID: "call_1")
            let deltas = try sse([
                ["type": "response.output_item.added", "item": ["type": "reasoning"]],
                ["type": "response.output_text.delta", "delta": "Checking…"],
                ["type": "response.function_call_arguments.delta", "delta": "{\"pa"]
            ])
            let completed = try sse([
                completion(
                    output,
                    usage: [
                        "input_tokens": 12, "output_tokens": 8,
                        "input_tokens_details": ["cached_tokens": 4],
                        "output_tokens_details": ["reasoning_tokens": 5]
                    ])
            ])
            let size = chunkSize ?? deltas.count + completed.count
            var decoder = AIStreamDecoder(shape: .openAIResponses)
            let partial = try receive(deltas, chunkSize: size, with: &decoder)
            #expect(!decoder.isTerminal)
            #expect(!partial.contains { if case .toolCallRequested = $0 { true } else { false } })

            let events = partial + (try receive(completed, chunkSize: size, with: &decoder))
            #expect(decoder.isTerminal)
            #expect(events.last == .finished)
            #expect(events.compactMap { if case .text(let text) = $0 { text } else { nil } } == ["Checking…"])
            #expect(events.contains(.thinking))
            #expect(
                events.contains(
                    .toolCallRequested(AIToolCall(id: "call_1", name: tool.name, arguments: "{}"))))
            #expect(events.contains(.responseOutput(output.map(JSONValue.init))))
            let usage = AIUsage(inputTokens: 12, outputTokens: 8, reasoningTokens: 5)
            #expect(events.contains(.usage(usage)))
            #expect(usage.contextTokens == 20)
            let duplicate = try decoder.feed(completed)
            #expect(duplicate.isEmpty)
        }

        @Test func refusalsStreamAsAnswerText() throws {
            var decoder = AIStreamDecoder(shape: .openAIResponses)
            let events = try decoder.feed(sse([["type": "response.refusal.delta", "delta": "Cannot help"]]))
            #expect(events == [.text("Cannot help")])
        }

        @Test(arguments: ["response.failed", "response.incomplete", "error"])
        func failedResponsesTerminateAndRedactSecrets(_ type: String) throws {
            let secret = "fixture-secret"
            let message = "Failed with \(secret)"
            let frame: [String: Any] =
                type == "error"
                ? ["type": type, "message": message]
                : [
                    "type": type,
                    "response": [
                        "error": ["message": message],
                        "output": assistantOutput(callID: "must-not-run")
                    ]
                ]
            let bytes = try sse([frame])
            var decoder = AIStreamDecoder(shape: .openAIResponses, secrets: [secret])
            let failure = try #require(
                #expect(throws: AIProviderError.self) {
                    _ = try decoder.feed(bytes)
                })
            #expect(decoder.isTerminal)
            #expect(!failure.localizedDescription.contains(secret))
            #expect(failure.localizedDescription.contains("[redacted]"))
        }

        @Test func anIncompleteResponseIncludesTheLimitReason() throws {
            let bytes = try sse([
                [
                    "type": "response.incomplete",
                    "response": ["error": NSNull(), "incomplete_details": ["reason": "max_output_tokens"]]
                ]
            ])
            var decoder = AIStreamDecoder(shape: .openAIResponses)
            let failure = try #require(
                #expect(throws: AIProviderError.self) {
                    _ = try decoder.feed(bytes)
                })
            #expect(failure.localizedDescription.contains("max_output_tokens"))
        }

        @Test func EOFLeavesATruncatedResponseIncomplete() throws {
            var decoder = AIStreamDecoder(shape: .openAIResponses)
            _ = try decoder.feed(sse([["type": "response.output_text.delta", "delta": "partial"]]))
            _ = try decoder.finish()
            #expect(!decoder.isTerminal)
        }

        @Test func chatCompletionsSentinelIsMalformedInAResponsesStream() {
            var decoder = AIStreamDecoder(shape: .openAIResponses)
            #expect(throws: AIProviderError.malformedResponse) {
                _ = try decoder.feed(Data("data: [DONE]\n\n".utf8))
            }
        }

        @Test(.timeLimit(.minutes(1)))
        func anotherToolRoundReplaysOpaqueOutputInOrder() async throws {
            let first = assistantOutput(callID: "call_1")
            let second = assistantOutput(callID: "call_2")
            let base = ResponseScript(replies: [
                try sse([completion(first)]), try sse([completion(second)]),
                try sse([["type": "response.output_text.delta", "delta": "done"], completion([])])
            ])
            let provider = AIToolLoopProvider(base: base, tools: [tool], maxRounds: 3) { call in
                AIToolResult(callID: call.id, content: "file contents", isError: false)
            }
            let request = AIRequest(instructions: "Brief", messages: [AIMessage(role: .user, text: "read")])
            var events: [AIStreamEvent] = []
            for try await event in provider.stream(request) { events.append(event) }
            let rounds = base.requests
            #expect(rounds.count == 3)
            #expect(events.last == .finished)
            #expect(events.contains(.text("done")))
            #expect(!events.contains { if case .responseOutput = $0 { true } else { false } })

            let last = try #require(rounds.last)
            let body = AIRequestBody.make(last, configuration: try openAIConfiguration())
            let input = try #require(body["input"] as? [[String: Any]])
            try #require(input.count == 9)
            #expect(
                input.compactMap { $0["type"] as? String } == [
                    "reasoning", "message", "function_call", "function_call_output",
                    "reasoning", "message", "function_call", "function_call_output"
                ])
            #expect(JSONValue(input[1]) == JSONValue(first[0]))
            #expect(JSONValue(input[2]) == JSONValue(first[1]))
            #expect(input[4]["call_id"] as? String == "call_1")
            #expect(body["instructions"] as? String == "Brief")
            #expect(request.messages.count == 1)
        }

        @Test(.timeLimit(.minutes(1)), arguments: [nil, 25] as [Int?])
        func replayedReasoningCountsAgainstTheTurnBudget(_ limit: Int?) async throws {
            var output = assistantOutput(callID: "large")
            output[0]["encrypted_content"] = String(
                repeating: "x", count: AIToolLoopProvider.maxTurnHistoryBytes)
            let base = ResponseScript(replies: [try sse([completion(output)]), try sse([completion([])])])
            let provider = AIToolLoopProvider(base: base, tools: [tool], maxRounds: limit) { call in
                AIToolResult(callID: call.id, content: "ok", isError: false)
            }
            await #expect(
                throws: AIProviderError.responseFailed(
                    String(localized: "Stopped because this turn's tool history is too large.")
                )
            ) {
                for try await _ in provider.stream(AIRequest(messages: [])) {}
            }
            #expect(base.requests.count == 1)
        }

        @Test(.timeLimit(.minutes(1)))
        func cancellingTheConsumerCancelsTheRunningTool() async throws {
            let base = try twoCalls()
            let started = AsyncStream<String>.makeStream()
            let cancelled = AsyncStream<Bool>.makeStream()
            let gate = AsyncStream<Void>.makeStream()
            let invocations = Mutex<[String]>([])
            let provider = AIToolLoopProvider(base: base, tools: [tool], maxRounds: 3) { call in
                invocations.withLock { $0.append(call.id) }
                started.continuation.yield(call.id)
                var release = gate.stream.makeAsyncIterator()
                _ = await release.next()
                cancelled.continuation.yield(Task.isCancelled)
                return AIToolResult(callID: call.id, content: "cancelled", isError: false)
            }
            let consumer = Task {
                for try await _ in provider.stream(AIRequest(messages: [])) {}
            }
            defer {
                consumer.cancel()
                gate.continuation.finish()
                started.continuation.finish()
                cancelled.continuation.finish()
            }
            var calls = started.stream.makeAsyncIterator()
            let first = try #require(await calls.next())
            #expect(first == "first")
            consumer.cancel()
            try await consumer.value
            var cancellations = cancelled.stream.makeAsyncIterator()
            #expect(await cancellations.next() == true)
            #expect(invocations.withLock { $0 } == ["first"])
        }

        @Test(.timeLimit(.minutes(1)))
        func aCancelledToolCannotStartTheNextCall() async throws {
            let base = try twoCalls()
            let invocations = Mutex<[String]>([])
            let provider = AIToolLoopProvider(base: base, tools: [tool], maxRounds: 3) { call in
                invocations.withLock { $0.append(call.id) }
                withUnsafeCurrentTask { $0?.cancel() }
                return AIToolResult(callID: call.id, content: "cancelled", isError: false)
            }
            for try await _ in provider.stream(AIRequest(messages: [])) {}
            #expect(invocations.withLock { $0 } == ["first"])
        }

        private func openAIConfiguration() throws -> AIHTTPConfiguration {
            let url = try #require(URL(string: "https://api.openai.com/v1"))
            return AIHTTPConfiguration(provider: .openAI, baseURL: url, model: "gpt-6.1-terra")
        }

        private func twoCalls() throws -> ResponseScript {
            let output = assistantOutput(callID: "first") + assistantOutput(callID: "second")
            return ResponseScript(replies: [try sse([completion(output)])])
        }

        private func assistantOutput(callID: String) -> [[String: Any]] {
            [
                ["type": "reasoning", "id": "reason_" + callID, "summary": [], "encrypted_content": "opaque"],
                [
                    "type": "message", "role": "assistant", "id": "msg_" + callID, "phase": "commentary",
                    "status": "completed",
                    "content": [["type": "output_text", "text": "Checking", "annotations": []]]
                ],
                [
                    "type": "function_call", "id": "item_" + callID,
                    "call_id": callID, "name": tool.name, "arguments": "{}"
                ]
            ]
        }

        private func completion(_ output: [[String: Any]], usage: [String: Any] = [:]) -> [String: Any] {
            ["type": "response.completed", "response": ["output": output, "usage": usage]]
        }

        private func sse(_ frames: [[String: Any]]) throws -> Data {
            var stream = Data()
            for frame in frames {
                stream.append(contentsOf: "data: ".utf8)
                stream.append(try JSONSerialization.data(withJSONObject: frame, options: .sortedKeys))
                stream.append(contentsOf: "\n\n".utf8)
            }
            return stream
        }

        private func receive(
            _ bytes: Data, chunkSize: Int, with decoder: inout AIStreamDecoder
        ) throws -> [AIStreamEvent] {
            try stride(from: 0, to: bytes.count, by: chunkSize).flatMap { start in
                try decoder.feed(bytes.subdata(in: start..<min(start + chunkSize, bytes.count)))
            }
        }

        private final class ResponseScript: AIProvider {
            private let replies: [Data]
            private let recorded = Mutex<[AIRequest]>([])
            var requests: [AIRequest] { recorded.withLock { $0 } }

            init(replies: [Data]) {
                self.replies = replies
            }

            func stream(_ request: AIRequest) -> AIProviderStream {
                let index = recorded.withLock { requests in
                    requests.append(request)
                    return requests.count - 1
                }
                return AIProviderStream { continuation in
                    do {
                        guard replies.indices.contains(index) else { throw AIProviderError.malformedResponse }
                        var decoder = AIStreamDecoder(shape: .openAIResponses)
                        for event in try decoder.feed(replies[index]) { continuation.yield(event) }
                        guard decoder.isTerminal else { throw AIProviderError.malformedResponse }
                        continuation.finish()
                    } catch {
                        continuation.finish(throwing: error)
                    }
                }
            }
        }
    }
}
