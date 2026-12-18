import Foundation
import Testing

@testable import Tinycast

extension ExtensionsSuite.Installation {
    @Suite("Signature")
    struct ExtensionSignatureTests {
        private static let otherApp = URL(filePath: "/System/Applications/Calculator.app")
        private static let configured = ExtensionSignatureService(teamID: "ABCDE12345")

        @Test func noTeamIDRunsNothing() {
            #expect(throws: ExtensionSignatureService.Failure.noTeamID) {
                try ExtensionSignatureService(teamID: nil).verify(Self.otherApp, id: "hello")
            }
        }

        @Test func anIDThatCouldLeaveTheRequirementIsRefused() {
            #expect(throws: ExtensionSignatureService.Failure.invalidID) {
                try Self.configured.verify(Self.otherApp, id: "hello\" or true")
            }
        }

        @Test func anotherSignersBundleIsRefused() {
            #expect(throws: ExtensionSignatureService.Failure.invalidSignature(errSecCSReqFailed)) {
                try Self.configured.verify(Self.otherApp, id: "hello")
            }
        }

        @Test(.enabled(if: HelloBundle.isAvailable, HelloBundle.requirement))
        func anAdHocSignatureIsRefused() throws {
            let hello = try HelloBundle.url()
            #expect(throws: ExtensionSignatureService.Failure.self) {
                try Self.configured.verify(hello, id: "hello")
            }
        }
    }
}
