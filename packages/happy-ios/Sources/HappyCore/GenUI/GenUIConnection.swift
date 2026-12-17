import HappyWire
import Foundation

/// A native connection is identified by its role AND the exact destination. Neither
/// the fallback label nor an unrecognized role gives a button special behavior.
public enum GenUIConnection: String, Sendable, CaseIterable {
    case github, inference

    public var role: String { "connect_" + rawValue }
    public var action: GenUIAction {
        switch self {
        case .github: .plugin(id: "github")
        case .inference: .open("happy://settings/providers/add")
        }
    }
    var gate: String { self == .github ? "plugins" : "inference" }
    var props: JSONValue {
        let target: JSONValue = switch self {
        case .github: .object(["type": .string("plugin"), "plugin": .object(["id": .string("github")])])
        case .inference: .object(["type": .string("open"), "url": .string("happy://settings/providers/add")])
        }
        return .object(["role": .string(role), "action": target])
    }

    static func matching(_ props: JSONValue) -> Self? {
        allCases.first { $0.props["role"] == props["role"] && $0.props["action"] == props["action"] }
    }
}

/// Rebuild the permitted stack from its typed presses. No child text, images, form
/// controls, action groups, URLs or additional elements from the server are hosted.
public struct ConnectionStack: Equatable, Sendable {
    public let document: GenUIRenderDocument
    public let connections: [String: GenUIConnection]

    public init?(_ raw: JSONValue) {
        guard let source = GenUIRenderDocument.parse(raw), source.version == 1,
              let root = source.root, let stack = source.elements[root], stack["type"]?.stringValue == "box",
              stack["props"]?["direction"]?.stringValue ?? "column" == "column",
              case .array(let children) = stack["children"], (1...2).contains(children.count) else { return nil }
        var cards: [String: GenUIConnection] = [:]
        var elements: [String: JSONValue] = [root: .object(["type": .string("box"), "props": .object(["gap": .string("blocks")]), "children": .array(children)])]
        for child in children {
            guard let id = child.stringValue, elements[id] == nil, let element = source.elements[id],
                  element["type"]?.stringValue == "press", let props = element["props"],
                  let connection = GenUIConnection.matching(props), !cards.values.contains(connection) else { return nil }
            cards[id] = connection
            elements[id] = .object(["type": .string("press"), "props": connection.props])
        }
        document = GenUIRenderDocument(fallback: "", root: root, elements: elements)
        connections = cards
    }
}
