package com.slopus.happy.genui

import kotlinx.serialization.json.JsonObject

/** Only a matching role and action select native chrome. A label never names a destination. */
enum class GenUiConnection(val role: String, val action: Action, val gate: String) {
    GitHub("connect_github", Action.Plugin("github"), "plugins"),
    Inference("connect_inference", Action.Open("happy://settings/providers/add"), "inference"),
}

/** An account chat has no workspace or general Gen UI host. Keep only canonical connections
 * in a single stack. Discard every child, viewer, action group and fallback before rendering. */
fun connectionStack(raw: JsonObject): RenderDocument? {
    val document = GenUi.document(raw)
    val root = document.root ?: return null
    val stack = document.elements[root] as? Element.Box ?: return null
    if (stack.direction != Direction.Column || stack.children.size !in 1..2) return null
    val seen = mutableSetOf<GenUiConnection>()
    val cards = mutableMapOf<String, Element>()
    for (id in stack.children) {
        val press = document.elements[id] as? Element.Press ?: return null
        val connection = press.connection ?: return null
        if (!seen.add(connection)) return null
        cards[id] = press.copy(group = null, children = emptyList())
    }
    cards[root] = Element.Box(gap = Gap.Blocks, children = stack.children)
    return RenderDocument(null, root, cards, emptyMap())
}

fun RenderDocument.connection(key: String, action: Action): GenUiConnection? =
    (elements[key] as? Element.Press)?.connection?.takeIf { it.action == action }
