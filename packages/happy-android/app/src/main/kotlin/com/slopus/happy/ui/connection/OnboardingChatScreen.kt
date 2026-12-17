package com.slopus.happy.ui.connection

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.IntrinsicSize
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBars
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.LifecycleResumeEffect
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.viewmodel.compose.viewModel
import com.slopus.happy.R
import com.slopus.happy.chat.markdown.MarkdownBlock
import com.slopus.happy.chat.markdown.MarkdownSpan
import com.slopus.happy.connection.ChatInput
import com.slopus.happy.connection.ChatOption
import com.slopus.happy.connection.ChatRole
import com.slopus.happy.connection.ChatSetup
import com.slopus.happy.connection.ChatStatus
import com.slopus.happy.connection.CloudServer
import com.slopus.happy.connection.OnboardingChatApi
import com.slopus.happy.conversation.ConversationRow
import com.slopus.happy.conversation.Delivery
import com.slopus.happy.ui.chat.MessageCallbacks
import com.slopus.happy.ui.chat.OwnPeerBubble
import com.slopus.happy.ui.chat.PeerSpec
import com.slopus.happy.ui.components.GlassBarLayout
import com.slopus.happy.ui.components.Header
import com.slopus.happy.ui.components.PortraitOnPhone
import com.slopus.happy.ui.components.RoundButton
import com.slopus.happy.ui.components.StackHeader
import com.slopus.happy.ui.components.glassFade
import com.slopus.happy.ui.components.rememberGlassBlur
import com.slopus.happy.ui.components.rememberGlassSource
import com.slopus.happy.ui.conversation.ConversationComposer
import com.slopus.happy.ui.conversation.ConversationRowActions
import com.slopus.happy.ui.conversation.ConversationTranscript
import com.slopus.happy.ui.conversation.FoldHold
import com.slopus.happy.ui.conversation.ProsePalette
import com.slopus.happy.ui.conversation.SendFlight
import com.slopus.happy.ui.conversation.SendFlightOverlay
import com.slopus.happy.ui.conversation.aboveKeyboard
import com.slopus.happy.ui.conversation.keyboardPadding
import com.slopus.happy.ui.conversation.rememberKeyboardLift
import com.slopus.happy.ui.conversation.riding
import com.slopus.happy.ui.layout.LocalWindowLayout
import com.slopus.happy.ui.layout.contentMaxWidth
import com.slopus.happy.ui.theme.HappyTheme
import com.slopus.happy.ui.theme.OnFillColors
import java.time.Instant

/** Poll only while this server’s page is resumed. A rotation keeps its answer and model. */
@Composable
internal fun OnboardingChatPage(api: OnboardingChatApi, server: CloudServer, onCompleted: (CloudServer, ChatSetup?) -> Unit, onBack: () -> Unit, canGoBack: Boolean) {
    val context = LocalContext.current.applicationContext
    val model = viewModel(key = "onboarding-chat-${server.id}") {
        OnboardingChatModel(api, server.id, PrefsPendingAnswers(context.getSharedPreferences(PrefsPendingAnswers.PREFS, android.content.Context.MODE_PRIVATE)))
    }
    LifecycleResumeEffect(model) {
        model.show()
        onPauseOrDispose { model.hide() }
    }
    val state by model.state.collectAsStateWithLifecycle()
    OnboardingChatScreen(
        state = state,
        onSend = model::send,
        onPick = { model.pick(it.id, it.label) },
        onComplete = { model.complete(it, onCompleted) },
        onRetry = { model.retry(onCompleted) },
        onBack = onBack,
        canGoBack = canGoBack,
    )
}

/** External text is literal. No link, command, mention or Markdown in a message is an action. */
internal fun OnboardingChatState.rows(): List<ConversationRow> = buildList {
    fun words(text: String) = listOf(MarkdownBlock.Text(listOf(MarkdownSpan(emptySet(), text))))
    pending?.let { answer ->
        add(ConversationRow.User("pending:${answer.replyTo}", answer.replyTo, answer.label, words(answer.label), emptyList(), Delivery.Sending, opened = true))
    }
    for (item in items.asReversed()) {
        val key = "chat:${item.id}"
        when (item.role) {
            ChatRole.Agent -> add(ConversationRow.Text(key, item.text, words(item.text), copies = false))
            ChatRole.User -> add(ConversationRow.User(key, item.id, item.text, words(item.text), emptyList(), Delivery.Sent,
                createdAt = runCatching { Instant.parse(item.createdAt).toEpochMilli() }.getOrDefault(0L), opened = true))
        }
    }
}

/**
 * The agent chat’s glass bar, transcript, send flight and composer. Options and the final
 * suggestions scroll with the last message, 16 dp in, above the ordinary Complete button.
 * A completed conversation from External has only the transcript and back navigation.
 */
@Composable
internal fun OnboardingChatScreen(
    state: OnboardingChatState,
    onSend: (String) -> Unit = {},
    onPick: (ChatOption) -> Unit = {},
    onComplete: (ChatSetup?) -> Unit = {},
    onRetry: () -> Unit,
    onBack: () -> Unit,
    canGoBack: Boolean = false,
    history: Boolean = false,
) {
    if (!history) {
        PortraitOnPhone()
        // The Cloud flow has somewhere to go back to only on an account with other servers.
        BackHandler { if (canGoBack) onBack() }
    }
    val ground = HappyTheme.colors.surface
    val title = stringResource(R.string.cloud_chat_team)
    val keyboard = rememberKeyboardLift()
    val glass = rememberGlassSource(ground)
    glass.travel = keyboard.travel
    val blur = rememberGlassBlur()
    val list = rememberLazyListState()
    val folds = remember(list) { FoldHold(list) }
    val flight = remember { SendFlight() }
    val actions = remember { ConversationRowActions(MessageCallbacks(), onRetryFailure = {}, loadMedia = { error("Text only") }) }
    val rows = remember(state.items, state.pending) { state.rows() }
    var dock by remember { mutableIntStateOf(0) }
    val height = with(LocalDensity.current) { dock.toDp() }
    var draft by rememberSaveable { mutableStateOf("") }
    val text = state.shownInput as? ChatInput.Text
    GlassBarLayout(
        bar = { if (history || canGoBack) StackHeader(title, onBack) else Header(title = title) },
        ground = ground,
        source = glass,
        modifier = Modifier.fillMaxSize().background(ground),
    ) { top ->
        Box(Modifier.fillMaxSize()) {
            ConversationTranscript(
                rows, hasMore = false, loadingOlder = false, olderFailed = false, list, OwnPeerBubble, actions, {},
                top, height, glass, keyboard, flight, folds, place = null,
                footer = { InterviewControls(state, history, onPick, onComplete, onRetry) },
            )
            Box(Modifier.align(Alignment.BottomCenter).aboveKeyboard(keyboard).fillMaxWidth().height(height).glassFade(glass, ground, blur))
            Column(Modifier.align(Alignment.BottomCenter).riding(keyboard).fillMaxWidth().keyboardPadding(keyboard)
                .onSizeChanged { dock = it.height }.windowInsetsPadding(WindowInsets.navigationBars)) {
                if (text != null && !history) {
                    Disclosure()
                    ConversationComposer(
                        state = null, text = draft, onTextChange = { draft = it }, onSend = { words, _ -> onSend(words); true }, onSent = { draft = "" },
                        pictures = null, showAttach = false, backdrop = glass, barFoot = top, flight = flight,
                        modifier = Modifier.contentMaxWidth(LocalWindowLayout.current), placeholder = text.placeholder ?: stringResource(R.string.cloud_chat_placeholder),
                    )
                }
            }
            SendFlightOverlay(flight, OwnPeerBubble, remember { ProsePalette.of(OnFillColors) },
                paddingHorizontal = PeerSpec.paddingHorizontal, paddingVertical = PeerSpec.paddingVertical, corner = PeerSpec.radius)
        }
    }
}

@Composable
private fun Disclosure() {
    Text(stringResource(R.string.cloud_chat_disclosure), textAlign = TextAlign.Center, style = MaterialTheme.typography.bodySmall,
        color = HappyTheme.colors.textSecondary, modifier = Modifier.contentMaxWidth(LocalWindowLayout.current).fillMaxWidth().padding(horizontal = 16.dp, vertical = 6.dp))
}

/** The footer is part of the transcript, so long translated options fit even on a small phone. */
@Composable
private fun InterviewControls(state: OnboardingChatState, history: Boolean, onPick: (ChatOption) -> Unit, onComplete: (ChatSetup?) -> Unit, onRetry: () -> Unit) {
    Column(Modifier.contentMaxWidth(LocalWindowLayout.current).fillMaxWidth().padding(horizontal = 16.dp),
        horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(4.dp)) {
        val input = state.shownInput
        if (input is ChatInput.Options) {
            Disclosure()
            for (option in input.options) TextButton(onClick = { onPick(option) }) { Text(option.label) }
        }
        if (!history && (state.status == ChatStatus.Completable || state.status == ChatStatus.Completed) && state.pending == null) {
            if (state.status == ChatStatus.Completable && state.items.lastOrNull()?.role == ChatRole.Agent) for (action in state.setupActions) {
                TextButton(onClick = { onComplete(action) }, enabled = !state.completing, modifier = Modifier.testTag("chat.setup.${action.wire}")) {
                    Text(stringResource(when (action) {
                        ChatSetup.GitHub -> R.string.cloud_chat_github
                        ChatSetup.Inference -> R.string.cloud_onboarding_inference_title
                    }))
                }
            }
            RoundButton(stringResource(R.string.cloud_chat_complete), { onComplete(null) }, Modifier.widthIn(min = 280.dp).width(IntrinsicSize.Max).testTag("onboarding-chat-complete"), loading = state.completing)
        }
        if (state.reconnecting || state.status == ChatStatus.Working && state.problem == null) {
            Text(stringResource(if (state.reconnecting) R.string.cloud_chat_reconnecting else R.string.cloud_chat_typing), color = HappyTheme.colors.textSecondary)
        }
        state.problem?.let { problem ->
            Text(stringResource(when (problem) {
                ChatProblem.Read -> R.string.cloud_chat_read_failed
                ChatProblem.Complete -> R.string.cloud_chat_complete_failed
                ChatProblem.Limited -> R.string.cloud_chat_limited
                ChatProblem.Invalid -> R.string.cloud_chat_invalid
                ChatProblem.Gone -> R.string.cloud_chat_gone
                ChatProblem.TooLong -> R.string.cloud_chat_too_long
            }), color = HappyTheme.colors.textDestructive)
            if (problem == ChatProblem.Read || problem == ChatProblem.Complete) {
                TextButton(onClick = onRetry) { Text(stringResource(R.string.common_retry)) }
            }
        }
    }
}
