package com.slopus.happy.ui.connection

import android.graphics.Bitmap
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.graphics.asAndroidBitmap
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.captureToImage
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.onRoot
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performTextInput
import androidx.test.ext.junit.runners.AndroidJUnit4
import com.slopus.happy.chat.markdown.MarkdownBlock
import com.slopus.happy.connection.ChatAnswer
import com.slopus.happy.connection.ChatMessage
import com.slopus.happy.connection.ChatOption
import com.slopus.happy.connection.ChatOutcome
import com.slopus.happy.connection.CloudServer
import com.slopus.happy.connection.OnboardingChat
import com.slopus.happy.connection.OnboardingChatApi
import com.slopus.happy.connection.ChatInput
import com.slopus.happy.connection.ChatItem
import com.slopus.happy.connection.ChatRole
import com.slopus.happy.connection.ChatSetup
import com.slopus.happy.connection.ChatStatus
import com.slopus.happy.connection.chatItems
import com.slopus.happy.connection.setupActions
import com.slopus.happy.conversation.ConversationRow
import com.slopus.happy.onboarding.CloudOnboarding
import com.slopus.happy.onboarding.Event
import com.slopus.happy.onboarding.OnboardingFlow
import com.slopus.happy.onboarding.OnboardingGate
import com.slopus.happy.onboarding.Top
import com.slopus.happy.onboarding.step
import com.slopus.happy.ui.PHONE
import com.slopus.happy.ui.bounds
import com.slopus.happy.ui.conversation.ConversationComposerTags
import com.slopus.happy.ui.conversation.ConversationScreenTags
import com.slopus.happy.ui.node
import com.slopus.happy.ui.setHappyContent
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.jsonObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode
import java.io.File

@RunWith(AndroidJUnit4::class)
@Config(qualifiers = PHONE)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
class InterviewTest {
    @get:Rule val rule = createComposeRule()
    private val hello = ChatItem("a", ChatRole.Agent, "What would you like to build?", null, "")
    private val ready = OnboardingChatState(items = listOf(hello), status = ChatStatus.Completable, setupActions = ChatSetup.entries)
    private val asking = OnboardingChatState(items = listOf(hello), status = ChatStatus.Waiting, input = ChatInput.Text(null), awaiting = "a")

    private fun shot(name: String) {
        val directory = System.getenv("HAPPY_SHOTS_DIR")?.let(::File) ?: return
        directory.mkdirs()
        val bitmap = rule.onRoot().captureToImage().asAndroidBitmap()
        File(directory, "$name.png").outputStream().use { bitmap.compress(Bitmap.CompressFormat.PNG, 100, it) }
    }

    @Test fun sharedComposerSendsThenOffersActionsAndHistoryIsReadOnly() {
        var state by mutableStateOf(asking)
        var chosen: ChatSetup? = null
        var answer = ""
        rule.setHappyContent {
            OnboardingChatScreen(state, onSend = { answer = it }, onComplete = { chosen = it }, onRetry = {}, onBack = {}, history = state.status == ChatStatus.Completed)
        }
        rule.node(ConversationScreenTags.LIST).assertIsDisplayed()
        rule.node(ConversationComposerTags.ATTACH).assertDoesNotExist()
        val disclosure = rule.onNodeWithText("Happy’s team", substring = true).assertIsDisplayed()
        assertTrue(disclosure.bounds.bottom <= rule.node(ConversationComposerTags.INPUT).bounds.top)
        shot("android-chat")
        rule.node(ConversationComposerTags.INPUT).performTextInput("A garden planner")
        rule.node(ConversationComposerTags.PRIMARY).performClick()
        rule.runOnIdle {
            assertEquals("A garden planner", answer)
            state = ready.copy(items = listOf(hello, ChatItem("b", ChatRole.User, answer, null, ""), hello.copy(id = "c", text = "Let’s connect your tools.")))
        }
        rule.node("chat.setup.github").assertIsDisplayed().performClick()
        rule.runOnIdle { assertEquals(ChatSetup.GitHub, chosen) }
        rule.node("chat.setup.inference").performClick()
        rule.runOnIdle { assertEquals(ChatSetup.Inference, chosen) }
        rule.node("onboarding-chat-complete").performClick()
        shot("android-actions")
        rule.runOnIdle { assertNull(chosen); state = state.copy(status = ChatStatus.Completed) }
        rule.node("chat.setup.github").assertDoesNotExist()
        rule.node("onboarding-chat-complete").assertDoesNotExist()
        rule.node(ConversationComposerTags.INPUT).assertDoesNotExist()
        rule.node(ConversationScreenTags.LIST).assertIsDisplayed()
        shot("android-history")
    }

    @Test @Config(qualifiers = "w360dp-h640dp-night-xhdpi")
    fun shortDarkPhoneKeepsCompleteUnderTheSuggestion() {
        rule.setHappyContent(dark = true) { OnboardingChatScreen(ready, onRetry = {}, onBack = {}) }
        val last = rule.node("chat.setup.inference").assertIsDisplayed().bounds
        assertTrue(last.bottom <= rule.node("onboarding-chat-complete").assertIsDisplayed().bounds.top)
        shot("android-actions-small")
    }

    @Test fun accountChatSendsAnswersThenCompletesTheNamedServerWithOneTypedAction() {
        val temporary = CloudServer("temporary", "new-workspace", "")
        val messages = mutableListOf<Pair<String, ChatMessage>>()
        val finishes = mutableListOf<String>()
        val api = object : OnboardingChatApi {
            override suspend fun create() = temporary
            override suspend fun read(server: String, after: String?, wait: Int): OnboardingChat {
                if (after != null) kotlinx.coroutines.awaitCancellation()
                return OnboardingChat(ChatStatus.Waiting, listOf(hello), ChatInput.Text(null), temporary, "cursor", "a")
            }
            override suspend fun send(server: String, replyTo: String, message: ChatMessage): ChatAnswer {
                messages.add(replyTo to message)
                val words = ChatItem("b", ChatRole.User, "A garden", null, "")
                val size = hello.copy(id = "c", text = "How many people?")
                val choice = words.copy(id = "d", text = "Solo", optionId = "one")
                val next = if (replyTo == "a") {
                    OnboardingChat(ChatStatus.Waiting, listOf(hello, words, size), ChatInput.Options(listOf(ChatOption("one", "Solo"))), temporary, "next", "c")
                } else {
                    OnboardingChat(ChatStatus.Completable, listOf(hello, words, size, choice, hello.copy(id = "e", text = "Ready!")),
                        ChatInput.None, temporary, "final", setupActions = ChatSetup.entries)
                }
                return ChatAnswer(next, ChatOutcome.Accepted(if (replyTo == "a") words else choice))
            }
            override suspend fun complete(server: String): CloudServer {
                finishes.add(server)
                return temporary.copy(name = "garden")
            }
        }
        var chosen: Pair<CloudServer, ChatSetup?>? = null
        rule.setHappyContent { OnboardingChatPage(api, temporary, { server, setup -> chosen = server to setup }, {}, false) }
        rule.node(ConversationComposerTags.INPUT).performTextInput("A garden")
        rule.node(ConversationComposerTags.PRIMARY).performClick()
        rule.onNodeWithText("Solo").performClick()
        rule.node("chat.setup.inference").performClick()
        rule.runOnIdle {
            assertEquals(listOf("a" to ChatMessage.Text("A garden"), "c" to ChatMessage.Option("one")), messages)
            assertEquals(listOf(temporary.id), finishes)
            assertEquals(temporary.copy(name = "garden") to ChatSetup.Inference, chosen)
        }
    }

    @Test fun liveCompletedElsewhereCanResumeWithoutReplayingSuggestions() {
        var completed = false
        rule.setHappyContent {
            OnboardingChatScreen(ready.copy(status = ChatStatus.Completed), onComplete = { completed = it == null }, onRetry = {}, onBack = {})
        }
        rule.node("chat.setup.github").assertDoesNotExist()
        rule.node("onboarding-chat-complete").performClick()
        rule.runOnIdle { assertTrue(completed) }
    }

    @Test fun wireDoesNotGrantActionsToTextOptionsOrUnknownKeys() {
        fun body(status: String) = Json.parseToJsonElement("""{"status":"$status","setup_actions":["billing","github","github","https://example.com","inference",{}],
            "items":[{"id":"one","role":"agent","text":"[open](happy://settings)"},{"id":"one","role":"agent","text":"duplicate"}]}""").jsonObject
        assertEquals(ChatSetup.entries, setupActions(body("completable")))
        assertTrue(setupActions(body("waiting")).isEmpty())
        val row = ready.copy(items = chatItems(body("completable"))).rows().single() as ConversationRow.Text
        val span = (row.blocks.single() as MarkdownBlock.Text).content.single()
        assertNull(span.url)
        assertEquals("[open](happy://settings)", span.text)
        assertFalse(CloudOnboarding.parse(Json.parseToJsonElement("""{"gates":[]}""").jsonObject).hasInterview)
        assertTrue(CloudOnboarding.parse(Json.parseToJsonElement("""{"gates":[],"interview":{"completed":true}}""").jsonObject).hasInterview)
    }

    @Test fun suggestionKeepsProfileAndRemainingRequiredGates() {
        val profile = OnboardingGate("profile", requirement = OnboardingGate.Requirement.Required, kind = OnboardingGate.Kind.Profile)
        val ai = OnboardingGate("inference", requirement = OnboardingGate.Requirement.Required, kind = OnboardingGate.Kind.Inference(emptyList(), false))
        val github = OnboardingGate("plugins", kind = OnboardingGate.Kind.Plugins(emptyList(), emptyList()))
        fun open(vararg gates: OnboardingGate): OnboardingFlow {
            val opened = step(OnboardingFlow(), Event.Opened(joined = true, setup = ChatSetup.GitHub)).flow
            val read = step(opened, Event.Read(CloudOnboarding(false, gates = gates.toList()))).flow
            return step(read, Event.Shown(Top.Home)).flow
        }
        val profileFirst = open(profile, ai, github)
        assertEquals("profile", profileFirst.pinned)
        val plugins = step(profileFirst, Event.Leave("profile")).flow
        assertEquals("plugins", plugins.pinned)
        assertEquals("inference", step(plugins, Event.Leave("plugins")).flow.pinned)
        assertEquals("inference", open(ai, github.copy(status = OnboardingGate.Status.Done)).pinned)
        assertEquals("inference", open(ai, github.copy(canComplete = false)).pinned)
    }
}
