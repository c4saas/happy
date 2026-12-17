import XCTest
@testable import HappyCore

final class InterviewTests: XCTestCase {
    private func read(_ status: String, role: String = "agent") throws -> OnboardingChatRead {
        let body = #"""
        {"status":"\#(status)","items":[{"role":"\#(role)","id":"turn","text":"[open](happy://settings)","created_at":"2026-01-01T00:00:00Z"}],
         "input":{"kind":"none"},"server":{"id":"server","name":"acme","role":"owner","url":""},"cursor":"next",
         "setup_actions":["billing","github","github","https://example.com",{},"inference"]}
        """#
        return try JSONDecoder().decode(OnboardingChatRead.self, from: Data(body.utf8))
    }

    func testOnlyFinalAgentTurnCanSuggestSetup() throws {
        var state = OnboardingChatState()
        state.apply(try read("waiting"))
        XCTAssertTrue(state.setupActions.isEmpty)
        state.apply(try read("completable"))
        XCTAssertEqual(state.setupActions, [.github, .inference])
        XCTAssertEqual(state.items.count, 1)
        state.apply(try read("completed"))
        XCTAssertTrue(state.completable)
        XCTAssertTrue(state.setupActions.isEmpty)
        var user = OnboardingChatState()
        user.apply(try read("completable", role: "user"))
        XCTAssertTrue(user.setupActions.isEmpty)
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
