#if canImport(UIKit)
import HappyCore
import HappyLayout
import UIKit

/// One transcript for the live account chat and the creator’s read-only workspace copy.
/// Messages use the agent chat’s list, planner and people bubbles. Only the typed
/// responses below the newest row can cause actions. The composer only sends text.
final class CloudOnboardingChatViewController: CloudFullscreenViewController, CloudFlowScreen, AgentInputCardDelegate {
    private typealias Words = Strings.CloudOnboardingChat
    let context: AppContext
    private let api: (any OnboardingChatAPI)?
    private let store: OnboardingChatPendingStore
    private let history: AgentClient?
    private var reading: Task<Void, Never>?
    private(set) var server: CloudServer?
    private var chat: OnboardingChat?
    private(set) var state = OnboardingChatState()
    private var handedOff = false
    private(set) var offersBack = false
    private var choice: ChatSetup?
    private let transcript = AgentChatUltraList()
    private let planner = ChatPlanner(syntax: CodeSyntaxService())
    private let header = HeaderScrimView()
    private let scrim = HeaderScrimView(edge: .bottom)
    private let controls = UIView()
    private var buttons: [UIView] = []
    private var plans: [ChatRowPlan] = []
    private var planning: Task<Void, Never>?
    private var planned: ChatPlanner.Key?
    private var keyboard: ChatUltraKeyboard?
    private var motion: ChatUltraKeyboard.Change?
    let card = AgentInputCardView(configuration: .init(placeholder: Words.placeholder, returnKey: .send))

    init(context: AppContext, api: any OnboardingChatAPI, store: OnboardingChatPendingStore = .standard) {
        self.context = context
        self.api = api
        self.store = store
        history = nil
        super.init(nibName: nil, bundle: nil)
    }

    init(context: AppContext, history: AgentClient) {
        self.context = context
        self.history = history
        api = nil
        store = .memory()
        super.init(nibName: nil, bundle: nil)
        offersBack = true
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }
    deinit { planning?.cancel(); reading?.cancel() }

    override func viewDidLoad() {
        super.viewDidLoad()
        followsTextSize()
        title = Words.team
        navigationItem.largeTitleDisplayMode = .never
        navigationItem.hidesBackButton = !offersBack
        view.accessibilityIdentifier = "cloud-onboarding-chat"
        gradient.isHidden = true
        view.backgroundColor = UIColor(Palette.surface)
        transcript.accessibilityIdentifier = "cloud-chat-transcript"
        transcript.host = self
        view.addSubview(transcript)
        view.addSubview(header)
        view.addSubview(scrim)
        view.addSubview(card)
        card.textView.accessibilityIdentifier = "cloud-chat-text"
        card.delegate = self
        card.primaryControl.accessibilityIdentifier = "cloud-chat-send"
        keyboard = ChatUltraKeyboard(list: transcript.list, view: view,
            accessoryHeight: { [weak self] in
                guard let self, !card.isHidden else { return 0 }
                return max(0, view.bounds.maxY - (keyboard?.height ?? 0) - card.frame.minY)
            }, hasInput: { [weak self] in self?.card.textView.isFirstResponder == true },
            changed: { [weak self] change in self?.followKeyboard(change) })
        NotificationCenter.default.addObserver(self, selector: #selector(foregrounded), name: UIApplication.willEnterForegroundNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(backgrounded), name: UIApplication.didEnterBackgroundNotification, object: nil)
        redraw()
        if history != nil { readHistory() }
    }

    private func readHistory() {
        guard let history else { return }
        reading?.cancel()
        state = OnboardingChatState()
        redraw()
        reading = Task { [weak self] in
            do {
                let items = try await history.interview()
                guard let self, !Task.isCancelled else { return }
                state.items = items
                state.status = .completed
            } catch {
                guard let self, !Task.isCancelled else { return }
                state.problem = .read(.refused(nil))
            }
            self?.redraw()
        }
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        placeBack()
        keyboard?.activate()
        resume()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        if keyboard?.isDriving == true { keyboard?.dismissImmediately() }
        if history == nil { navigationController?.interactivePopGestureRecognizer?.isEnabled = true }
        pause()
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        keyboard?.deactivate()
    }

    @objc private func foregrounded() { resume() }
    @objc private func backgrounded() { pause() }

    /// Back, and the edge swipe with it, only where there is somewhere to go.
    private func placeBack() {
        navigationItem.setHidesBackButton(!offersBack, animated: false)
        guard navigationController?.topViewController === self else { return }
        navigationController?.interactivePopGestureRecognizer?.isEnabled = offersBack
    }

    /// Read while on screen and in front: never under another screen.
    private func resume() {
        guard let chat, viewIfLoaded?.window != nil, navigationController?.topViewController === self else { return }
        Task { await chat.resume() }
    }

    private func pause() {
        guard let chat else { return }
        Task { await chat.pause() }
    }

    // MARK: What the flow says

    /// The chat of `server`, or nil while the flow makes it. A screen's
    /// chat is one server's for its life. `offersBack`: the account has
    /// other servers.
    func show(server: CloudServer?, offersBack: Bool) {
        handedOff = false
        self.offersBack = offersBack
        if isViewLoaded { placeBack() }
        guard let server, chat == nil, let api else { return redraw() }
        self.server = server
        let chat = OnboardingChat(server: server.id, api: api, store: store) { [weak self] state in
            Task { @MainActor in self?.changed(state) }
        }
        self.chat = chat
        Task { [weak self] in
            await chat.onCompleted { named in
                Task { @MainActor in self?.completed(named) }
            }
        }
        resume()
        redraw()
    }

    /// The flow connects to the named server: the button spins until its next screen.
    func connecting() {
        handedOff = true
        offersBack = false
        if isViewLoaded { placeBack() }
        redraw()
    }

    private func changed(_ state: OnboardingChatState) {
        let old = self.state
        self.state = state
        if state != old { redraw() }
        if state.signedOut, !old.signedOut { driver?.send(.sessionEnded) }
    }

    private func completed(_ named: CloudServer) {
        guard navigationController?.topViewController === self else { return }
        handedOff = true
        redraw()
        driver?.suggested = choice.map { (named.id, $0) }
        driver?.send(.chatCompleted(CloudFlowServer(named)))
    }

    private func finish(_ action: ChatSetup?) {
        guard let chat, !handedOff, !state.completing, state.completable else { return }
        if let action, !state.setupActions.contains(action) { return }
        choice = action
        controls.isUserInteractionEnabled = false
        Task { await chat.complete() }
    }

    func agentInputCardDidChangeText(_ card: AgentInputCardView) {
        card.configuration.primaryAction = card.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? .idle : .send
    }
    func agentInputCardDidInvalidateHeight(_ card: AgentInputCardView) { view.setNeedsLayout() }
    func agentInputCardDidPressPrimary(_ card: AgentInputCardView) { agentInputCardDidPressSend(card) }
    func agentInputCardShouldInsertNewline(_ card: AgentInputCardView) -> Bool {
        agentInputCardDidPressSend(card)
        return false
    }
    func agentInputCardDidPressSend(_ card: AgentInputCardView) {
        let words = card.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !words.isEmpty, case .text = state.shownInput, let chat else { return }
        card.text = ""
        Task { await chat.send(.text(words)) }
    }

    private func note(_ text: String, id: String) {
        let label = UILabel()
        label.accessibilityIdentifier = id
        label.text = text
        label.textColor = UIColor(Palette.textSecondary)
        label.font = .preferredFont(forTextStyle: .footnote)
        label.adjustsFontForContentSizeCategory = true
        label.textAlignment = .center
        label.numberOfLines = 0
        buttons.append(label)
    }

    private func button(_ title: String, id: String, primary: Bool = false, tap: @escaping @MainActor () -> Void) {
        let button = RoundButton(title: title, size: .normal, display: primary ? .filled : .inverted)
        button.isOutlined = !primary
        button.accessibilityIdentifier = id
        button.onTap = tap
        if primary { button.isLoading = state.completing || handedOff }
        buttons.append(button)
    }

    private func redraw() {
        guard isViewLoaded else { return }
        buttons.forEach { $0.removeFromSuperview() }
        buttons = []
        controls.isUserInteractionEnabled = !handedOff && !state.completing
        if let problem = state.problem {
            note(Words.problem(problem), id: "cloud-chat-problem")
            if case .read = problem {
                button(Words.tryAgain, id: "cloud-chat-retry") { [weak self] in
                    if let chat = self?.chat { Task { await chat.retry() } } else { self?.readHistory() }
                }
            }
        } else if state.reconnecting { note(Words.reconnecting, id: "cloud-chat-reconnecting") }
        else if state.typing { note(Words.typing, id: "cloud-chat-typing") }
        if case .text(let placeholder) = state.shownInput, history == nil {
            card.isHidden = false
            card.configuration.placeholder = placeholder ?? Words.placeholder
            if let text = state.returned, card.text.isEmpty { card.text = text }
            agentInputCardDidChangeText(card)
            note(Words.disclosure, id: "cloud-chat-disclosure")
        } else {
            if !card.isHidden { card.textView.resignFirstResponder() }
            card.isHidden = true
        }
        scrim.isHidden = card.isHidden
        if case .options(let list) = state.shownInput, let chat {
            note(Words.disclosure, id: "cloud-chat-disclosure")
            for (index, option) in list.enumerated() {
                button(option.label, id: "cloud-chat-option-\(index)") { Task { await chat.send(.option(option)) } }
            }
        }
        if state.completable && history == nil {
            for action in state.setupActions {
                button(action == .github ? Words.github : Strings.CloudOnboarding.inferenceTitle, id: "cloud-chat-\(action.rawValue)") { [weak self] in self?.finish(action) }
            }
            button(Words.complete, id: "cloud-chat-complete", primary: true) { [weak self] in self?.finish(nil) }
        }
        buttons.forEach { controls.addSubview($0) }
        planned = nil
        view.setNeedsLayout()
    }

    private func followKeyboard(_ change: ChatUltraKeyboard.Change) {
        guard viewIfLoaded?.window != nil else { return }
        ChatComposerMotion.follow(list: transcript.list, riders: [card, scrim], scrim: scrim, finishes: change.finishes) {
            motion = change
            defer { motion = nil }
            view.setNeedsLayout()
            view.layoutIfNeeded()
        }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let size = view.bounds.size
        let safe = LayoutInsets(view.safeAreaInsets)
        let maxWidth = ContentWidth.maxWidth
        let guide = view.keyboardLayoutGuide.layoutFrame.minY
        keyboard?.prepareLayout(guideTop: guide)
        let top = keyboard.flatMap { $0.isActive ? $0.keyboardTop(guideTop: guide) : nil } ?? guide
        let compact = ChatScreenLayout.compacts(size: size, safeArea: safe, keyboardTop: top, maxContentWidth: maxWidth, restingCardHeight: card.restingHeight(fitting:))
        if card.configuration.compact != compact { card.configuration.compact = compact }
        let layout = ChatScreenLayout(size: size, safeArea: safe, keyboardTop: top, maxContentWidth: maxWidth) { card.isHidden ? 0 : card.height(fitting: $0) }
        card.setLayoutFrame(layout.card)
        scrim.setLayoutFrame(ChatFootLayout(size: size, card: layout.card).scrim)
        header.setLayoutFrame(layout.headerScrim)
        if transcript.frame != view.bounds { transcript.frame = view.bounds }
        transcript.setViewport(frame: layout.list, insets: UIEdgeInsets(top: layout.listTop, left: 0, bottom: layout.listBottom, right: 0), keyboard: motion)
        keyboard?.refresh()
        let width = layout.list.width
        let limit = OnboardingChatLayout.measure(width: width, maxContentWidth: maxWidth)
        let sizes = buttons.map { item in
            if let button = item as? RoundButton { return button.sizeThatFits(CGSize(width: min(limit, 280), height: .greatestFiniteMagnitude)) }
            return item.sizeThatFits(CGSize(width: limit, height: .greatestFiniteMagnitude))
        }
        let footer = OnboardingChatLayout(width: width, maxContentWidth: maxWidth, sizes: sizes)
        for (button, frame) in zip(buttons, footer.frames) { button.setLayoutFrame(frame) }
        transcript.footer = buttons.isEmpty ? nil : (controls, footer.height)
        var key = ChatPlanner.Key(width: width, maxContentWidth: maxWidth, environment: traitCollection.textEnvironment)
        key.people = ChatPeople(me: "me", showsAuthors: false, messaging: true, literal: true)
        guard width > 0, planned != key else { return }
        planned = key
        planning?.cancel()
        let (state, planner) = (state, planner)
        planning = Task { [weak self] in
            let items = await Task.detached(priority: .userInitiated) { Self.messages(state) }.value
            let plans = await planner.plans(items, key: key, copied: nil, opened: Set(items.map(\.id)))
            guard let self, !Task.isCancelled else { return }
            transcript.apply(plans, animated: !self.plans.isEmpty)
            self.plans = plans
        }
    }

    nonisolated private static func messages(_ state: OnboardingChatState) -> [ChatItem] {
        var items = state.items.map { item in
            ChatItem(id: "chat:" + item.id, role: .user, pieces: [.text(item.text)], delivery: .sent,
                     time: (try? Date(item.createdAt, strategy: .iso8601)).map { $0.timeIntervalSince1970 * 1000 },
                     author: item.role == .user ? "me" : "team")
        }
        if let pending = state.sending {
            items.append(ChatItem(id: "pending:" + pending.replyTo, role: .user, pieces: [.text(pending.reply.text)], delivery: .sending, author: "me"))
        }
        return items
    }
}

extension CloudOnboardingChatViewController: AgentChatTranscriptHost {
    func show(_ plan: ChatRowPlan, in view: ChatPlanView) { view.apply(plan); placedChunks(of: plan, in: view) }
    func placedChunks(of plan: ChatRowPlan, in view: ChatPlanView) { view.accessibilityLabel = plan.accessibilityLabel }
    func transcriptScrolled() {}
    func transcriptWillBeginDragging() {}
    func transcriptDidEndDragging() {}
    func transcriptTapped(_ action: ChatRowAction) {}
    func transcriptOpened(_ url: String) {}
    func transcriptHeld(_ action: ChatRowAction, in view: UIView, frame: CGRect, at point: CGPoint) {}
}
#endif
