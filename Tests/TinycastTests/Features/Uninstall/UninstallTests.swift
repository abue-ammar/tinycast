import Foundation
import Testing

@testable import Tinycast

extension UninstallSuite {
    @Suite("Removal")
    struct UninstallTests {
        static let home = "/Users/tester"
        static let ownBundleID = "com.abueammar.tinycast"
        static let ownBundleURL = URL(fileURLWithPath: "/Applications/Tinycast.app")
        static let recentDocuments =
            "Application Support/com.apple.sharedfilelist/com.apple.LSSharedFileList.ApplicationRecentDocuments"

        enum App: Sendable {
            case books, safari, stableChannel, devChannel, vendor, bar, barista, cleaner, booksReader
            case sharedMail, mail, go, zed, zedBesidePreview, reserved, code

            static let channels = ["com.example.app", "com.example.app.beta", "com.example.app.dev"]

            func identity() throws -> UninstallIdentity {
                try UninstallTests.identity(
                    bundleID: bundleID, name: name, bundleName: bundleName, otherAppNames: otherAppNames,
                    otherBundleIDs: otherBundleIDs)
            }

            private var bundleID: String {
                switch self {
                case .books: "com.apple.iBooksX"
                case .safari: "com.apple.Safari"
                case .stableChannel: "com.example.app"
                case .devChannel: "com.example.app.dev"
                case .vendor: "com.adobe"
                case .bar, .barista: "com.foo.Bar"
                case .cleaner: "net.freemacsoft.AppCleaner"
                case .booksReader: "com.other.BooksReader"
                case .sharedMail, .mail: "com.third.Mailer"
                case .go: "com.foo.Go"
                case .zed, .zedBesidePreview: "dev.zed.Zed"
                case .reserved: "com.foo.Prefs"
                case .code: "com.microsoft.VSCode"
                }
            }

            private var name: String {
                switch self {
                case .books: "Books"
                case .safari: "Safari"
                case .stableChannel: "Example"
                case .devChannel: "Example Dev"
                case .vendor: "Vendor App"
                case .bar: "Test App"
                case .barista: "Barista"
                case .cleaner: "AppCleaner"
                case .booksReader: "Books Reader"
                case .sharedMail, .mail: "Mail"
                case .go: "Go"
                case .zed, .zedBesidePreview: "Zed"
                case .reserved: "Preferences"
                case .code: "Visual Studio Code"
                }
            }

            private var bundleName: String? { self == .code ? "Code" : nil }

            private var otherAppNames: [String] { self == .sharedMail ? ["Mail", "Notes"] : [] }

            private var otherBundleIDs: [String] {
                switch self {
                case .stableChannel, .devChannel: Self.channels
                case .zedBesidePreview: ["dev.zed.Zed", "dev.zed.Zed-Preview"]
                default: []
                }
            }
        }

        // MARK: - Bundle ID matching

        @Test(arguments: [
            (App.books, "com.apple.iBooksX", true),
            (.books, "com.apple.iBooksX.CacheDelete", true),
            (.books, "com.apple.iBooks", false),
            (.books, "com.apple.iBooksXtra", false),
            (.books, "COM.Apple.IBOOKSX", true),
            (.safari, "com.apple.SafariTechnologyPreview", false),
            (.safari, "com.apple.Safari2", false),
            (.stableChannel, "com.example.app", true),
            (.stableChannel, "com.example.app.dev", false),
            (.stableChannel, "com.example.app.beta.plist", false),
            (.stableChannel, "com.example.app.helper", true),
            (.devChannel, "com.example.app.dev", true),
            (.devChannel, "com.example.app", false),
            (.vendor, "com.adobe", true),
            (.vendor, "com.adobe.Photoshop", false)
        ])
        func aBundleIDClaimsOnlyItselfAndItsDottedChildren(
            _ app: App, _ component: String, _ matches: Bool
        )
            throws
        {
            #expect(UninstallRules.matchesBundleID(component, identity: try app.identity()) == matches)
        }

        // MARK: - Evidence

        @Test(
            arguments: [
                ("com.foo.Bar.plist", "Preferences", UninstallEvidence.bundleID),
                ("com.foo.Bar.plist.lockfile", "Preferences", .bundleID),
                ("com.foo.Bar.savedState", "Saved Application State", .bundleID),
                ("com.foo.Bar.binarycookies", "Cookies", .bundleID),
                ("com.foo.bar.sfl3", recentDocuments, .bundleID),
                ("com.foo.Bar.8A1F2C3D-1111-2222-3333-444455556666.plist", "Preferences/ByHost", .bundleID),
                ("com.foo.BarHelper.plist", "Preferences", nil)
            ] as [(String, String, UninstallEvidence?)])
        func extensionsStripBeforeTheBundleIDMatches(
            _ name: String, _ root: String, _ expected: UninstallEvidence?
        )
            throws
        {
            #expect(try Self.evidence(name, in: root, for: .bar) == expected)
        }

        @Test func anAppBundleIsNotAStrippedExtension() {
            #expect(UninstallRules.matchableForms("com.foo.Bar.app") == ["com.foo.Bar.app"])
        }

        @Test(
            arguments: [
                ("group.com.foo.Bar", "Group Containers", UninstallEvidence.groupContainer),
                ("ABCDE12345.com.foo.Bar", "Group Containers", .groupContainer),
                ("ABCDE12345.group.com.foo.Bar", "Group Containers", .groupContainer),
                ("group.com.foo.BarExtra", "Group Containers", nil),
                ("notateamid.com.foo.Bar", "Group Containers", nil),
                ("group.com.foo.Bar", "Preferences", nil)
            ] as [(String, String, UninstallEvidence?)])
        func groupAndTeamPrefixesStripOnlyInGroupRoots(
            _ name: String, _ root: String, _ expected: UninstallEvidence?
        )
            throws
        {
            #expect(try Self.evidence(name, in: root, for: .bar) == expected)
        }

        @Test(arguments: [("ABCDE12345", true), ("abcde12345", false), ("ABCDE1234", false)])
        func aTeamIDIsTenUppercaseAlphanumerics(_ value: String, _ isTeamID: Bool) {
            #expect(UninstallRules.isTeamID(value) == isTeamID)
        }

        @Test(
            arguments: [
                (App.cleaner, "AppCleaner", "Application Support", UninstallEvidence.displayName),
                (.cleaner, "AppCleaner", "Preferences", nil),
                (.books, "Books Reader", "Application Support", nil),
                (.booksReader, "Books", "Application Support", nil),
                (.sharedMail, "Mail", "Application Support", nil),
                (.mail, "Mail", "Application Support", .displayName),
                (.go, "Go", "Application Support", nil),
                (.zed, "Zed", "Application Support", .displayName),
                (.zed, "Zed", "Logs", .displayName),
                (.zed, "dev.zed.Zed-Preview.plist", "Preferences", .bundleID),
                (.zedBesidePreview, "dev.zed.Zed-Preview.plist", "Preferences", nil),
                (.reserved, "Preferences", "Application Support", nil)
            ] as [(App, String, String, UninstallEvidence?)])
        func aDisplayNameMatchesOnlyExactlySafelyAndWhereEnabled(
            _ app: App, _ name: String, _ root: String, _ expected: UninstallEvidence?
        ) throws {
            #expect(try Self.evidence(name, in: root, for: app) == expected)
        }

        @Test func aBundleNameEqualToTheDisplayNameIsDeduped() {
            #expect(
                UninstallIdentity.safeNames(
                    displayName: "AppCleaner", bundleName: "AppCleaner", otherAppNames: [])
                    == ["appcleaner"])
        }

        @Test(
            arguments: [
                ("com.foo.Bar.qlgenerator", "QuickLook", UninstallEvidence.bundleID),
                ("Barista.saver", "Screen Savers", .displayName),
                ("Barista.prefPane", "PreferencePanes", .displayName),
                ("Unrelated.qlgenerator", "QuickLook", nil)
            ] as [(String, String, UninstallEvidence?)])
        func aPlugInStripsToItsProduct(_ name: String, _ root: String, _ expected: UninstallEvidence?) throws
        {
            #expect(try Self.evidence(name, in: root, for: .barista) == expected)
        }

        // MARK: - Bin links

        @Test(arguments: [
            ("/Applications/Zed.app/Contents/MacOS/cli", true),
            ("/Applications/Zed.app", true),
            ("/Applications/Zed2.app/Contents/MacOS/cli", false),
            ("/opt/homebrew/bin/zed", false)
        ])
        func aBinLinkBelongsToTheAppOnlyByItsTarget(_ target: String, _ belongs: Bool) {
            #expect(
                UninstallRules.isBundleSymlink(target: target, bundlePath: "/Applications/Zed.app") == belongs
            )
        }

        @Test func everyBinDirectoryIsAbsoluteOrHomeRelative() {
            #expect(UninstallSearchRoot.binDirectories.allSatisfy { $0.hasPrefix("/") || $0.hasPrefix("~/") })
        }

        // MARK: - Home stays out of scope

        @Test func theHomeDirectoryIsNeverASearchRoot() {
            #expect(!UninstallSearchRoot.all.contains { $0.path(home: Self.home) == Self.home })
        }

        @Test func everyRootLivesUnderALibraryDirectory() {
            let paths = UninstallSearchRoot.all.map { $0.path(home: Self.home) }
            #expect(paths.allSatisfy { $0.hasPrefix(Self.home + "/Library/") || $0.hasPrefix("/Library/") })
        }

        @Test func onlyTheRootTableKeepsCodeOutOfReach() throws {
            #expect(UninstallRules.matchesDisplayName("Code", identity: try App.code.identity()))
            #expect(
                !UninstallSearchRoot.all.contains {
                    $0.path(home: Self.home) + "/Code" == Self.home + "/Code"
                })
        }

        // MARK: - Identity refusal

        @Test func tinycastRefusesItsOwnUninstallByBundleID() {
            let target = Self.target(
                "/Applications/Somewhere Else.app", bundleID: "com.abueammar.tinycast", name: "Tinycast")
            #expect(Self.make(target) == nil)
        }

        @Test func theDebugBuildRefusesItselfToo() {
            let debugURL = URL(fileURLWithPath: "/Applications/Tinycast (Debug).app")
            #expect(
                Self.make(Self.debugTarget, ownBundleID: "com.abueammar.tinycast.dev", ownBundleURL: debugURL)
                    == nil)
        }

        @Test func aStableBuildCanUninstallADebugBuild() {
            #expect(Self.make(Self.debugTarget) != nil)
        }

        @Test func theRunningBundleURLIsRefusedUnderAnyID() {
            let target = UninstallTarget(
                bundleURL: Self.ownBundleURL, bundleID: "com.impostor.app", displayName: "Impostor",
                bundleName: nil)
            #expect(Self.make(target) == nil)
        }

        @Test func noBundleIDAndNoSafeNameAttributesNothing() {
            #expect(Self.make(Self.target("/Applications/Go.app", bundleID: nil, name: "Go")) == nil)
        }

        // MARK: - Path safety

        static let support = home + "/Library/Application Support"
        static let testBundle = "/Applications/Test App.app"

        @Test(arguments: [
            (support + "/TestApp", support, true),
            (support, support, false),
            (home, support, false),
            ("/", support, false),
            ("/Applications", support, false),
            (support + "/Nested/Deeper", support, false),
            (support + "/../../../etc", support, false),
            (testBundle, "/Applications", false),
            (testBundle + "/Contents", testBundle, false)
        ])
        func onlyAnImmediateChildOfTheRootOutsideTheBundleIsACandidate(
            _ path: String, _ root: String, _ accepted: Bool
        ) {
            #expect(
                UninstallRules.isAcceptableCandidate(
                    path: path, rootPath: root, home: Self.home, bundlePath: Self.testBundle) == accepted)
        }

        @Test(arguments: [(support, "~/Library/Application Support"), ("/Library/Caches", "/Library/Caches")])
        func onlyAHomePathAbbreviatesToTilde(_ path: String, _ expected: String) {
            #expect(UninstallRules.abbreviate(path, home: Self.home) == expected)
        }

        // MARK: - Protection

        @Test(arguments: [
            (PathFacts(path: "/Applications/Test App.app"), UninstallProtection.removable),
            (PathFacts(path: "/Applications/Gone.app", exists: false), .missing),
            (PathFacts(path: "/System/Applications/Books.app", volumeIsReadOnly: true), .systemProtected),
            (PathFacts(path: "/usr/bin/thing", isSystemRestricted: true), .systemProtected),
            (PathFacts(path: "/Applications/Test App.app", isUserImmutable: true), .userLocked),
            (PathFacts(path: "/Library/Caches/com.foo.Bar", isOwnedByCurrentUser: false), .removable),
            (
                PathFacts(path: "/tmp/com.foo.Bar", isOwnedByCurrentUser: false, parentIsSticky: true),
                .notOwned
            ),
            (PathFacts(path: "/tmp/com.foo.Bar", parentIsSticky: true), .removable),
            (
                PathFacts(path: "/usr/local/bin/code", isOwnedByCurrentUser: false, parentIsWritable: false),
                .parentNotWritable
            ),
            (PathFacts(path: "/Library/Caches/com.foo.Bar", parentIsWritable: false), .parentNotWritable),
            (
                PathFacts(
                    path: "/Applications/Store App.app", isDirectory: true, isWritable: false,
                    isOwnedByCurrentUser: false),
                .notWritable
            ),
            (PathFacts(path: "/Library/Caches/com.foo.Bar.plist", isWritable: false), .removable),
            (PathFacts(path: home + "/Library/Containers/com.foo.Bar"), .needsFullDiskAccess),
            (
                PathFacts(
                    path: home + "/Library/Containers/com.foo.Bar", volumeIsReadOnly: true,
                    isSystemRestricted: true, isUserImmutable: true, isDirectory: true, isWritable: false,
                    isOwnedByCurrentUser: false, parentIsWritable: false, parentIsSticky: true),
                .systemProtected
            ),
            (PathFacts(path: home + "/Library/Application Scripts/com.foo.Bar"), .removable)
        ])
        func withoutFullDiskAccessARowIsClassifiedByItsMostUsefulReason(
            _ facts: PathFacts, _ expected: UninstallProtection
        ) {
            let environment = UninstallEnvironment(home: Self.home, hasFullDiskAccess: false)
            #expect(UninstallProtectionRules.classify(facts, environment: environment) == expected)
        }

        @Test func aContainerIsRemovableOnceFullDiskAccessIsGranted() {
            let environment = UninstallEnvironment(home: Self.home, hasFullDiskAccess: true)
            let container = PathFacts(path: Self.home + "/Library/Containers/com.foo.Bar")
            #expect(UninstallProtectionRules.classify(container, environment: environment) == .removable)
        }

        @Test(arguments: UninstallProtection.allCases)
        func everyLockedCaseCarriesAReasonAndRemovableNone(_ protection: UninstallProtection) {
            #expect((protection.lockReason == nil) == protection.isRemovable)
        }

        @Test(arguments: [
            ("/Library/Group Containers/group.com.foo.Bar", true),
            ("/Library/Preferences/com.foo.Bar.plist", false),
            ("/Library/" + recentDocuments + "/com.foo.bar.sfl3", true),
            ("/Library/Application Scripts/com.foo.Bar", false)
        ])
        func onlyMeasuredPrivacyGatedRootsAreTCCProtected(_ suffix: String, _ isProtected: Bool) {
            #expect(
                UninstallProtectionRules.isTCCProtected(path: Self.home + suffix, home: Self.home)
                    == isProtected)
        }

        // MARK: - Plan and selection

        @Test func lockedCandidatesAreNotRemovable() {
            #expect(Self.plan.removableIDs == ["/a", "/c"])
        }

        @Test func aLockedOrOutOfPlanIDNeverEntersTheCheckedSet() {
            #expect(
                UninstallSelection(plan: Self.plan, checked: ["/a", "/b", "/c", "/nope"]).checked == [
                    "/a", "/c"
                ])
        }

        @Test func theDefaultChecksEveryRemovableRowNameMatchesIncluded() {
            let selection = Self.plan.defaultSelection
            #expect(selection.checked == ["/a", "/c"])
            #expect(!selection.checked.contains("/b"))
        }

        @Test func selectedBytesSumOnlyCheckedRows() {
            #expect(Self.plan.defaultSelection.bytes(in: Self.plan) == 50)
        }

        @Test func togglingALockedRowIsANoOp() {
            var selection = Self.plan.defaultSelection
            selection.toggle("/b", in: Self.plan)
            #expect(selection.checked == ["/a", "/c"])
            selection.toggle("/b", in: Self.plan)
            #expect(selection.checked == ["/a", "/c"])
        }

        @Test func togglingACheckedRowUnchecksItAndAgainChecksIt() {
            var selection = Self.plan.defaultSelection
            selection.toggle("/c", in: Self.plan)
            #expect(selection.checked == ["/a"])
            selection.toggle("/c", in: Self.plan)
            #expect(selection.checked == ["/a", "/c"])
        }

        @Test func aRescanDropsARowThatHasSinceBecomeLocked() {
            let relocked = UninstallPlan(
                target: Self.planTarget,
                candidates: [
                    Self.candidate("/a", protection: .notOwned, bytes: 10),
                    Self.candidate("/b", protection: .systemProtected, bytes: 20),
                    Self.candidate("/c", evidence: .displayName, bytes: 40)
                ],
                isTargetRunning: false)
            #expect(UninstallSelection(plan: relocked, checked: ["/a", "/c"]).checked == ["/c"])
        }

        @Test func anEmptySelectionResolvesToNoCandidates() {
            #expect(UninstallSelection(plan: Self.plan).candidates(in: Self.plan).isEmpty)
        }

        // MARK: - Streamed sizes

        @Test func selectionSettlesBeforeAnyWalkLandsAndStartsAtZeroBytes() {
            let selection = Self.pendingPlan.defaultSelection
            #expect(selection.checked == ["/a", "/c"])
            #expect(selection.bytes(in: Self.pendingPlan) == 0)
        }

        @Test func aLandingSizeFillsOnlyItsRowAndNeverReorders() {
            var plan = Self.pendingPlan
            let selection = plan.defaultSelection
            plan.setSize(MeasuredSize(bytes: 500), forPath: "/c")
            #expect(plan.candidates.map(\.path) == ["/a", "/b", "/c"])
            #expect(plan.candidates.map { $0.size?.bytes } == [nil, 20, 500])
            #expect(selection.bytes(in: plan) == 500)
        }

        @Test func aSizeForAPathOutsideThePlanIsANoOp() {
            var plan = Self.pendingPlan
            plan.setSize(MeasuredSize(bytes: 500), forPath: "/c")
            let before = plan
            plan.setSize(MeasuredSize(bytes: 9), forPath: "/nowhere")
            #expect(plan == before)
        }

        @Test func aBudgetCappedWalkKeepsItsLowerBoundAndTheLockedSetHolds() {
            var plan = Self.pendingPlan
            let selection = plan.defaultSelection
            plan.setSize(MeasuredSize(bytes: 500), forPath: "/c")
            plan.setSize(MeasuredSize(bytes: 7, isLowerBound: true), forPath: "/a")
            #expect(plan.candidates[0].size?.isLowerBound == true)
            #expect(UninstallSelection(plan: plan, checked: selection.checked).checked == ["/a", "/c"])
        }

        // MARK: - Cross-identity sweep

        static let sweptApps = [
            ("com.apple.iBooksX", "Books"),
            ("com.apple.Safari", "Safari"),
            ("net.freemacsoft.AppCleaner", "AppCleaner"),
            ("com.google.Chrome", "Google Chrome"),
            ("com.microsoft.VSCode", "Visual Studio Code"),
            ("org.mozilla.firefox", "Firefox"),
            ("com.spotify.client", "Spotify"),
            ("com.tinyspeck.slackmacgap", "Slack")
        ]

        @Test(arguments: sweptApps)
        func noArtifactOfOneAppIsEverAttributedToAnother(_ bundleID: String, _ name: String) throws {
            let others = try Self.sweptApps.filter { $0.0 != bundleID }.map { other in
                (
                    other.1,
                    try Self.identity(bundleID: other.0, name: other.1, path: "/Applications/\(other.1).app")
                )
            }
            let shapes = [
                bundleID, bundleID + ".plist", bundleID + ".savedState", bundleID + ".binarycookies",
                bundleID + ".helper", bundleID + ".Renderer.plist", "group." + bundleID,
                "ABCDE12345." + bundleID,
                bundleID + ".8A1F2C3D-1111-2222-3333-444455556666.plist", bundleID.lowercased() + ".sfl3",
                name, name + ".plist"
            ]
            var leaks: [String] = []
            for artifact in shapes {
                for (otherName, identity) in others {
                    for root in UninstallSearchRoot.all
                    where UninstallRules.evidence(for: artifact, in: root, identity: identity) != nil {
                        leaks.append("\(artifact) matched \(otherName) in \(root.relativePath)")
                    }
                }
            }
            #expect(leaks == [])
        }

        // MARK: - Root table

        @Test func theRootTableIsPopulatedAndListsNoRootTwice() {
            let roots = UninstallSearchRoot.all
            #expect(!roots.isEmpty)
            #expect(Set(roots.map { "\($0.base)/\($0.relativePath)" }).count == roots.count)
        }

        @Test(arguments: UninstallSearchRoot.all)
        func aRootIsAPlainRelativePathWithAMatchStyle(_ root: UninstallSearchRoot) {
            #expect(!root.relativePath.isEmpty)
            #expect(root.relativePath != "." && !root.relativePath.hasPrefix(".."))
            #expect(!root.relativePath.hasPrefix("/") && !root.relativePath.hasSuffix("/"))
            #expect(!root.styles.isEmpty)
        }

        @Test func aUserRootExpandsUnderTheInjectedHome() {
            let root = UninstallSearchRoot.all.first {
                $0.base == .userLibrary && $0.relativePath == "Application Support"
            }
            #expect(root?.path(home: Self.home) == Self.home + "/Library/Application Support")
        }

        @Test func aSystemRootIgnoresTheHomeDirectory() {
            let root = UninstallSearchRoot.all.first {
                $0.base == .systemLibrary && $0.relativePath == "Caches"
            }
            #expect(root?.path(home: Self.home) == "/Library/Caches")
        }

        @Test func displayNamesNeverMatchWhereAChildIsABundleIDByConstruction() {
            let bundleIDOnly: Set<String> = [
                "Preferences", "Preferences/ByHost", "Containers", "Group Containers", "Application Scripts",
                "Saved Application State", "HTTPStorages", "WebKit", "Cookies", "Autosave Information",
                "LaunchAgents", "LaunchDaemons", "PrivilegedHelperTools", Self.recentDocuments
            ]
            let roots = UninstallSearchRoot.all.filter { bundleIDOnly.contains($0.relativePath) }
            #expect(roots.allSatisfy { !$0.styles.contains(.displayName) })
        }

        @Test func displayNamesDoMatchInTheHumanNamedRoots() {
            #expect(
                UninstallSearchRoot.all.contains {
                    $0.relativePath == "Application Support" && $0.styles.contains(.displayName)
                })
        }

        @Test func receiptsAndKeychainsStayOutOfScope() {
            #expect(
                !UninstallSearchRoot.all.contains {
                    $0.relativePath.contains("receipts") || $0.relativePath == "Keychains"
                })
        }

        // MARK: - Fixtures

        private static let debugTarget = target(
            "/Applications/Tinycast (Debug).app", bundleID: "com.abueammar.tinycast.dev",
            name: "Tinycast (Debug)")
        private static let planTarget = target(
            "/Applications/Test App.app", bundleID: "com.foo.Bar", name: "Test App")

        private static let plan = UninstallPlan(
            target: planTarget,
            candidates: [
                candidate("/a", bytes: 10), candidate("/b", protection: .systemProtected, bytes: 20),
                candidate("/c", evidence: .displayName, bytes: 40)
            ],
            isTargetRunning: false)

        /// The list paints before any directory is walked, so two rows start unmeasured.
        private static let pendingPlan = UninstallPlan(
            target: planTarget,
            candidates: [
                candidate("/a", bytes: nil), candidate("/b", protection: .systemProtected, bytes: 20),
                candidate("/c", bytes: nil)
            ],
            isTargetRunning: false)

        private static func identity(
            bundleID: String?, name: String, bundleName: String? = nil, otherAppNames: [String] = [],
            otherBundleIDs: [String] = [], path: String = "/Applications/Test App.app"
        ) throws -> UninstallIdentity {
            let target = UninstallTarget(
                bundleURL: URL(fileURLWithPath: path), bundleID: bundleID, displayName: name,
                bundleName: bundleName)
            return try #require(
                UninstallIdentity.make(
                    target: target, otherAppNames: otherAppNames, otherBundleIDs: otherBundleIDs,
                    ownBundleID: ownBundleID, ownBundleURL: ownBundleURL))
        }

        private static func evidence(
            _ name: String, in relativePath: String, for app: App
        ) throws -> UninstallEvidence? {
            let root = try #require(
                UninstallSearchRoot.all.first { $0.base == .userLibrary && $0.relativePath == relativePath })
            return UninstallRules.evidence(for: name, in: root, identity: try app.identity())
        }

        private static func target(_ path: String, bundleID: String?, name: String) -> UninstallTarget {
            UninstallTarget(
                bundleURL: URL(fileURLWithPath: path), bundleID: bundleID, displayName: name, bundleName: nil)
        }

        private static func make(
            _ target: UninstallTarget, ownBundleID: String = ownBundleID, ownBundleURL: URL = ownBundleURL
        ) -> UninstallIdentity? {
            UninstallIdentity.make(
                target: target, otherAppNames: [], ownBundleID: ownBundleID, ownBundleURL: ownBundleURL)
        }

        @Test func revokingFullDiskAccessAfterDiscoverySkipsProtectedLeftovers() {
            let protected = Self.candidate(Self.home + "/Library/Containers/com.example.app", bytes: 42)
            let ordinary = Self.candidate(Self.home + "/Library/Caches/com.example.app", bytes: 7)
            let environment = UninstallEnvironment(home: Self.home, hasFullDiskAccess: false)
            var attempts: [URL] = []
            let report = UninstallRunner.moveToTrash([protected, ordinary], environment: environment) {
                attempts.append($0)
            }
            #expect(attempts == [ordinary.url])
            #expect(report.trashed == [ordinary])
            #expect(report.failed.map(\.name) == [protected.name])
        }

        /// A nil `bytes` is the unmeasured row a directory shows until its walk lands.
        private static func candidate(
            _ path: String, evidence: UninstallEvidence = .bundleID,
            protection: UninstallProtection = .removable,
            bytes: Int64?
        ) -> UninstallCandidate {
            UninstallCandidate(
                path: path, name: (path as NSString).lastPathComponent, locationLabel: "~/Library",
                evidence: evidence, isDirectory: false, size: bytes.map { MeasuredSize(bytes: $0) },
                protection: protection)
        }
    }
}
