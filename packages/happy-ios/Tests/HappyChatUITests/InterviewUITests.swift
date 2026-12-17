import XCTest

/// Walk the account chat using the real transcript and composer, backed by the account fixture.
@MainActor
final class InterviewUITests: XCTestCase {
    override func setUp() { super.setUp(); continueAfterFailure = false; _ = skipsQuiescence }

    func testTheSameAgentScreenAndConnectionsInAnOrdinaryChat() {
        for (name, captureName) in [("interview-opening", "ios-regular"), ("21-connections", "ios-regular-cards")] {
            let app = XCUIApplication()
            app.launchArguments = ["-screen", "genuiChat", "-genuiExamples", name, "-genuiCount", "1", "-genuiDirect"]
            app.launch()
            let all = app.descendants(matching: .any)
            let greeting = all.matching(NSPredicate(format: "label CONTAINS %@", "I’ll set up your server")).firstMatch
            let target = name == "21-connections" ? all["cloud-chat-github"] : greeting
            let present = target.waitForExistence(timeout: 15)
            capture(captureName)
            XCTAssertTrue(present)
            if name == "21-connections" { XCTAssertTrue(all["cloud-chat-inference"].exists) }
            app.terminate()
        }
    }

    func testGithubSuggestionCompletesConnectsThenOpensPluginsBeforeAI() {
        let app = XCUIApplication()
        app.launchArguments = ["-screen", "waitlistKeep", "-reset", "-letIn", "-interview", "-gates", "profile:done,inference,plugins"]
        app.launch()
        let controls = app.descendants(matching: .any)
        let github = controls["cloud-chat-github"]
        XCTAssertTrue(github.waitForExistence(timeout: 20))
        github.tap()
        let connected = controls["onboarding-plugins"].waitForExistence(timeout: 20)
        capture("ios-plugins")
        XCTAssertTrue(connected)
        app.navigationBars.buttons["onboarding-secondary"].tap()
        XCTAssertTrue(controls["onboarding-inference"].waitForExistence(timeout: 10))
    }

    func testWorkspaceCreatorCanReopenReadOnlyChatInDrawer() {
        let app = XCUIApplication()
        app.launchArguments = ["-screen", "cluster", "-interview"]
        app.launch()
        let controls = app.descendants(matching: .any)
        XCTAssertTrue(app.buttons["account-switcher"].waitForExistence(timeout: 20))
        app.buttons["drawer-menu"].firstMatch.tap()
        let team = controls["row:space:Happy Team"]
        XCTAssertTrue(team.waitForExistence(timeout: 8))
        if !team.isHittable { controls["drawer-list"].swipeUp() }
        capture("ios-drawer")
        team.tap()
        XCTAssertTrue(controls["cloud-chat-transcript"].waitForExistence(timeout: 8))
        let message = controls.matching(NSPredicate(format: "label CONTAINS %@", "A garden planner")).firstMatch
        XCTAssertTrue(message.waitForExistence(timeout: 8))
        XCTAssertFalse(controls["cloud-chat-text"].exists)
        XCTAssertFalse(controls["cloud-chat-complete"].exists)
        capture("ios-history")
    }

    func testTextOptionAndSuggestedSetup() {
        let app = XCUIApplication()
        app.launchArguments = ["-screen", "cloud", "-cloudScreen", "chat"]
        app.launch()
        let controls = app.descendants(matching: .any)
        let text = app.textViews["cloud-chat-text"]
        guard text.waitForExistence(timeout: 20) else { return XCTFail("Missing the text prompt") }
        XCTAssertTrue(controls["cloud-chat-disclosure"].waitForExistence(timeout: 8))
        XCTAssertFalse(controls["cloud-chat-complete"].exists)
        XCTAssertFalse(controls["cloud-chat-github"].exists)
        capture("ios-chat")
        text.tap()
        text.typeText("Acme")
        capture("ios-typing")
        controls["cloud-chat-send"].tap()
        let reply = controls["cloud-chat-option-0"]
        guard reply.waitForExistence(timeout: 12) else { return XCTFail("Missing the option prompt") }
        XCTAssertTrue(controls["cloud-chat-disclosure"].exists)
        XCTAssertFalse(text.exists)
        capture("ios-choices")
        reply.tap()
        let github = controls["cloud-chat-github"]
        guard github.waitForExistence(timeout: 12) else { return XCTFail("Missing the suggested setup") }
        XCTAssertTrue(controls["cloud-chat-inference"].isHittable)
        XCTAssertTrue(controls["cloud-chat-complete"].isHittable)
        XCTAssertFalse(text.exists)
        capture("ios-actions")
        github.tap()
        XCTAssertEqual(controls["cloud-chat-complete"].value as? String, "busy")
    }

    private func capture(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
