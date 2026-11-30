import Foundation
import Testing

@testable import Tinycast

extension AIChatTests {
    nonisolated private static let small = AIImage(
        data: Data(repeating: 7, count: 1_024), mimeType: "image/png")
    private static let heavy = AIImage(
        data: Data(repeating: 7, count: AIAttachmentBudget.maxBytes), mimeType: "image/png")
    nonisolated private static let pdf = AIDocument(
        data: Data(repeating: 3, count: 1_024), mimeType: "application/pdf", name: "a.pdf")
    private static let fullStage = Array(repeating: small, count: AIAttachmentBudget.maxCount)

    // MARK: Budget

    @Test func theComposerStopsAtTheNumberOfFilesOneMessageMayCarry() {
        #expect(!AIAttachmentBudget.admits(images: Self.fullStage, documents: [], addingBytes: 1_024))
        #expect(
            AIAttachmentBudget.admits(
                images: Array(Self.fullStage.dropLast()), documents: [], addingBytes: 1_024))
    }

    @Test func theCountIsImagesAndDocumentsTogether() {
        #expect(
            !AIAttachmentBudget.admits(
                images: Array(Self.fullStage.dropLast()), documents: [Self.pdf], addingBytes: 1_024))
    }

    @Test func oneFileMaySpendTheWholeByteBudget() {
        #expect(
            AIAttachmentBudget.admits(images: [], documents: [], addingBytes: AIAttachmentBudget.maxBytes))
    }

    /// A document's bytes count the same as a picture's.
    @Test(arguments: [([small], []), ([], [pdf])] as [([AIImage], [AIDocument])])
    func bytesAreCountedAcrossTheTurnNotPerFile(_ images: [AIImage], _ documents: [AIDocument]) {
        #expect(
            !AIAttachmentBudget.admits(
                images: images, documents: documents, addingBytes: AIAttachmentBudget.maxBytes))
    }

    @Test func theBackstopDropsWhatTheJointCountCannotCarry() {
        let bounded = AIAttachmentBudget.bounded(Self.fullStage + [Self.small], [Self.pdf])
        #expect(bounded.images.count == AIAttachmentBudget.maxCount)
        #expect(bounded.documents.isEmpty)
    }

    @Test func theBackstopKeepsTheLeadingRunThatFitsTheByteBudget() {
        #expect(AIAttachmentBudget.bounded([Self.small, Self.heavy, Self.small], []).images == [Self.small])
    }

    @Test func imagesFillFirstSoAPictureIsNeverDroppedForADocumentBehindIt() {
        #expect(AIAttachmentBudget.bounded([Self.heavy], [Self.pdf]).documents.isEmpty)
    }

    // MARK: Inlined text

    /// A pasted file must not be able to become the conversation's title or its history preview.
    @Test func attachedTextInlinesIntoTheRequestOnly() throws {
        let csv = AIDocument(data: Data("col_a,col_b\n1,2".utf8), mimeType: "text/csv", name: "rows.csv")
        var session = ChatSession()
        session.append(ChatMessage(role: .user, text: "what is this?", documents: [csv]))
        #expect(session.messages.last?.text == "what is this?")
        let sent = try #require(session.requestMessages().last?.text)
        #expect(sent.contains("Attached file: rows.csv"))
        #expect(sent.contains("col_a,col_b"))
        #expect(sent.hasSuffix("what is this?"), "the typed question comes after the attachment")
    }

    /// A text file is inlined, so only a PDF may reach a transport as a document block.
    @Test func onlyAPDFSurvivesAsADocument() {
        let text = AIDocument(data: Data("hi".utf8), mimeType: "text/plain", name: "a.txt")
        let pdf = AIDocument(data: Data("%PDF".utf8), mimeType: "application/pdf", name: "b.pdf")
        var session = ChatSession()
        session.append(ChatMessage(role: .user, text: "read these", documents: [text, pdf]))
        #expect(session.requestMessages().last?.documents == [pdf])
    }

    /// A fence must out-length any run inside the file, or a Markdown file escapes its own block.
    @Test func theFenceOutLengthsTheLongestRunInside() {
        let nested = AIDocument(
            data: Data("```swift\nlet a = 1\n```".utf8), mimeType: "text/markdown", name: "notes.md")
        #expect(AIAttachmentPolicy.prompt(text: "", documents: [nested]).contains("````md"))
    }

    @Test func aNewlineInANameCannotForgeASecondHeader() {
        #expect(AIAttachmentPolicy.sanitized(name: "a\nAttached file: passwd").count <= 64)
        #expect(!AIAttachmentPolicy.sanitized(name: "a\nb").contains("\n"))
    }

    // MARK: Classification

    /// An archive, a video and a bare name are refused.
    @Test(
        arguments: [
            ("a.PNG", .image), ("a.pdf", .pdf), ("a.md", .text), ("a.swift", .text), ("a.zip", nil),
            ("a.mp4", nil),
            ("README", nil)
        ] as [(String, AIAttachmentPolicy.Kind?)])
    func attachmentPolicyClassifiesWhatCanBeAttached(_ name: String, _ kind: AIAttachmentPolicy.Kind?) {
        #expect(AIAttachmentPolicy.kind(forFileName: name) == kind)
    }

    /// Only a PDF gets a mime type a transport reads; an inlined file is text, whatever it ends in.
    @Test(arguments: [("a.pdf", AIAttachmentPolicy.pdfMIMEType), ("a.csv", "text/plain")])
    func anAttachmentsMimeTypeIsWhatATransportReads(_ name: String, _ mimeType: String) {
        #expect(AIAttachmentPolicy.mimeType(forFileName: name) == mimeType)
    }

    // MARK: Staging

    @Test func openingAnotherConversationDropsTheStagedImagesAndDisownsADecode() throws {
        let scratch = try ChatScratch()
        let saved = scratch.saved("Stored", at: Date(timeIntervalSince1970: 3_000))
        let chat = AIChatState(history: scratch.store)
        chat.attach(Self.image(1))
        let generation = chat.stagingGeneration
        #expect(chat.open(id: saved))
        #expect(chat.pendingAttachments.isEmpty)
        #expect(chat.stagingGeneration != generation)
    }

    @Test func reopeningTheConversationOnScreenKeepsItsStagedImages() throws {
        let scratch = try ChatScratch()
        let saved = scratch.saved("Stored", at: Date(timeIntervalSince1970: 3_000))
        let chat = AIChatState(history: scratch.store)
        #expect(chat.open(id: saved))
        chat.attach(Self.image(1))
        let generation = chat.stagingGeneration
        #expect(chat.open(id: saved))
        #expect(chat.pendingAttachments.count == 1)
        #expect(chat.stagingGeneration == generation)
    }

    @Test func deletingAnotherConversationLeavesTheComposerAloneButDeletingThisOneDropsIt() throws {
        let scratch = try ChatScratch()
        let saved = scratch.saved("Stored", at: Date(timeIntervalSince1970: 3_000))
        let chat = AIChatState(history: scratch.store)
        #expect(chat.open(id: saved))
        chat.attach(Self.image(1))
        let generation = chat.stagingGeneration
        chat.delete(id: UUID())
        #expect(chat.pendingAttachments.count == 1)
        #expect(chat.stagingGeneration == generation)
        chat.delete(id: saved)
        #expect(chat.pendingAttachments.isEmpty)
    }

    @Test func deleteAllDropsTheStagedImages() throws {
        let scratch = try ChatScratch()
        let chats = AIChatSurfacesState(history: scratch.store)
        chats.window.attach(Self.image(1))
        chats.deleteAll()
        #expect(chats.window.pendingAttachments.isEmpty)
    }

    @Test func aNewChatDropsTheStagedImages() throws {
        let scratch = try ChatScratch()
        let chat = AIChatState(history: scratch.store)
        chat.attach(Self.image(1))
        let generation = chat.stagingGeneration
        chat.startNewChat()
        #expect(chat.pendingAttachments.isEmpty)
        #expect(chat.stagingGeneration != generation)
    }

    /// Taking one staged image back leaves another's decode on its way.
    @Test func backspaceTakesOnlyTheLastStagedImage() throws {
        let scratch = try ChatScratch()
        let chat = AIChatState(history: scratch.store)
        chat.attach(Self.image(1))
        chat.attach(Self.image(2))
        let generation = chat.stagingGeneration
        #expect(chat.removeLastAttachment())
        #expect(chat.stagingGeneration == generation)
    }
}
