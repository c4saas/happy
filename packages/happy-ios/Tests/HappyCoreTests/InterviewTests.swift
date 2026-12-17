import XCTest
import HappyWire
@testable import HappyCore

final class InterviewTests: XCTestCase {
    private func read(_ status: String, role: String = "agent") throws -> OnboardingChatRead {
        let url = try XCTUnwrap(Bundle.module.url(forResource: "21-connections.render", withExtension: "json", subdirectory: "Fixtures/GenUI"))
        let document = try String(contentsOf: url, encoding: .utf8)
        let body = #"""
        {"status":"\#(status)","items":[{"role":"\#(role)","id":"turn","text":"[open](happy://settings)","created_at":"2026-01-01T00:00:00Z"}],
         "input":{"kind":"none"},"server":{"id":"server","name":"acme","role":"owner","url":""},"cursor":"next",
         "setup_ui":\#(document)}
        """#
        return try JSONDecoder().decode(OnboardingChatRead.self, from: Data(body.utf8))
    }

    func testOnlyFinalAgentTurnCanSuggestSetup() throws {
        var state = OnboardingChatState()
        state.apply(try read("waiting"))
        XCTAssertNil(state.setupUI)
        state.apply(try read("completable"))
        XCTAssertEqual(state.setupUI?.connections, ["connection": .github, "connection-2": .inference])
        XCTAssertEqual(state.items.count, 1)
        state.apply(try read("completed"))
        XCTAssertTrue(state.completable)
        XCTAssertNil(state.setupUI)
        var user = OnboardingChatState()
        user.apply(try read("completable", role: "user"))
        XCTAssertNil(user.setupUI)
    }

    func testOnlyTypedConnectionPairsSurvive() throws {
        let url = try XCTUnwrap(Bundle.module.url(forResource: "21-connections.render", withExtension: "json", subdirectory: "Fixtures/GenUI"))
        let document = try String(contentsOf: url, encoding: .utf8)
        func stack(_ text: String) throws -> ConnectionStack? { try ConnectionStack(JSONDecoder().decode(JSONValue.self, from: Data(text.utf8))) }
        let cards = try XCTUnwrap(stack(document))
        XCTAssertEqual(cards.document.elements.count, 3)
        XCTAssertNil(try stack(document.replacingOccurrences(of: "connect_github", with: "connect_inference")))
        XCTAssertNil(try stack(document.replacingOccurrences(of: "happy://settings/providers/add", with: "https://example.com")))
        XCTAssertNil(try stack(document.replacingOccurrences(of: #""id": "github""#, with: #""id": "github", "extra": true"#)))
        XCTAssertNil(try stack(document.replacingOccurrences(of: #""type": "open""#, with: #""type": "open", "extra": true"#)))
        XCTAssertEqual(try stack(document.replacingOccurrences(of: "Connect GitHub", with: "Untrusted text")), cards)
        XCTAssertNil(try stack(document.replacingOccurrences(of: "press", with: "submit")))
    }

    func testOnlyCreatorFlagShowsHistory() throws {
        func available(_ value: String) throws -> Bool {
            let body = #"{"finished":true,"gates":[],"interview":\#(value)}"#
            return try JSONDecoder().decode(Onboarding.self, from: Data(body.utf8)).hasInterview
        }
        XCTAssertTrue(try available(#"{"completed":true}"#))
        XCTAssertFalse(try available(#"{"completed":false}"#))
        XCTAssertFalse(try available("null"))
        XCTAssertFalse(try available("{}"))
    }

    func testSuggestionWaitsForProfileThenLeavesTheOtherGatesRequired() {
        let profile = OnboardingGate(id: "profile", requirement: .required, kind: .profile)
        let ai = OnboardingGate(id: "inference", requirement: .required, kind: .inference(.init()))
        let github = OnboardingGate(id: "plugins", kind: .plugins(.init()))
        func open(_ gates: [OnboardingGate]) -> OnboardingFlow {
            var flow = OnboardingFlow(onboarding: Onboarding(finished: false, gates: gates))
            flow.step(.opened(joined: true, setup: .github))
            flow.step(.shown(.home))
            return flow
        }
        var flow = open([profile, ai, github])
        XCTAssertEqual(flow.pinned, "profile")
        flow.step(.leave("profile"))
        XCTAssertEqual(flow.pinned, "plugins")
        flow.step(.leave("plugins"))
        XCTAssertEqual(flow.pinned, "inference")
        XCTAssertEqual(flow.plan?.blocked, true)
        var done = github
        done.status = .done
        XCTAssertEqual(open([ai, done]).pinned, "inference")
        XCTAssertEqual(open([ai]).pinned, "inference")
    }
}
