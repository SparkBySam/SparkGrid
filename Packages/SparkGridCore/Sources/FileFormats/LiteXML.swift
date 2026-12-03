import Foundation

/// A small XML tree for editing chart parts where Foundation has no `XMLDocument` (iPad).
/// It offers the part of `XMLDocument`/`XMLElement`/`XMLNode` that `ImportedChartWriter` uses,
/// under the same names on iPad, so the writer is the same code on both (iPad version, Nov 21).
/// Names keep their prefixes (`c:ser`); namespace declarations stay ordinary `xmlns` attributes.
nonisolated class LiteXMLNode {
  enum Kind {
    case element
    case attribute
    case text
    case comment
    case cdata
    case processingInstruction
    case namespace
  }

  struct Options: OptionSet {
    let rawValue: Int
    static let nodePreserveAll = Options(rawValue: 1)
    static let nodeCompactEmptyElement = Options(rawValue: 2)
  }

  let kind: Kind
  var name: String?
  fileprivate var value = ""
  fileprivate(set) weak var parent: LiteXMLElement?

  init(kind: Kind) {
    self.kind = kind
  }

  var stringValue: String? {
    get { value }
    set { value = newValue ?? "" }
  }

  var localName: String? {
    guard let name else { return nil }
    return name.split(separator: ":", maxSplits: 1).last.map(String.init)
  }

  var prefix: String? {
    guard let name else { return nil }
    let parts = name.split(separator: ":", maxSplits: 1)
    return parts.count == 2 ? String(parts[0]) : ""
  }

  var children: [LiteXMLNode]? { nil }

  /// Removes this node from its parent.
  func detach() {
    guard let parent else { return }
    if kind == .attribute || kind == .namespace {
      parent.attributeNodes.removeAll { $0 === self }
    } else {
      parent.childNodes.removeAll { $0 === self }
    }
    self.parent = nil
  }

  /// A deep copy with no parent.
  func copy() -> Any {
    let node = LiteXMLNode(kind: kind)
    node.name = name
    node.value = value
    return node
  }

  static func namespace(withName name: String, stringValue: String) -> Any {
    let node = LiteXMLNode(kind: .namespace)
    node.name = name
    node.value = stringValue
    return node
  }

  fileprivate func write(to out: inout String, compact: Bool) {
    switch kind {
    case .text: out += LiteXMLNode.escape(value, quote: false)
    case .cdata: out += "<![CDATA[\(value)]]>"
    case .comment: out += "<!--\(value)-->"
    case .processingInstruction: out += "<?\(name ?? "")\(value.isEmpty ? "" : " " + value)?>"
    case .attribute, .namespace, .element: break
    }
  }

  static func escape(_ text: String, quote: Bool) -> String {
    var result = ""
    result.reserveCapacity(text.count)
    for char in text {
      switch char {
      case "&": result += "&amp;"
      case "<": result += "&lt;"
      case ">": result += "&gt;"
      case "\"" where quote: result += "&quot;"
      case "\r": result += "&#13;"
      case "\n" where quote: result += "&#10;"
      case "\t" where quote: result += "&#9;"
      default: result.append(char)
      }
    }
    return result
  }
}

nonisolated final class LiteXMLElement: LiteXMLNode {
  fileprivate var childNodes: [LiteXMLNode] = []
  fileprivate var attributeNodes: [LiteXMLNode] = []

  init(name: String, uri: String? = nil) {
    super.init(kind: .element)
    self.name = name
  }

  override var children: [LiteXMLNode]? { childNodes }

  /// The text inside, all of it; setting it replaces every child with that text.
  override var stringValue: String? {
    get { childNodes.map { $0.stringValue ?? "" }.joined() }
    set {
      for node in childNodes { node.parent = nil }
      childNodes = []
      if let newValue, !newValue.isEmpty {
        let text = LiteXMLNode(kind: .text)
        text.value = newValue
        addChild(text)
      }
    }
  }

  func attribute(forName name: String) -> LiteXMLNode? {
    attributeNodes.first { $0.kind == .attribute && $0.name == name }
  }

  func addAttribute(_ attribute: LiteXMLNode) {
    attribute.detach()
    if let name = attribute.name, let existing = self.attribute(forName: name) {
      existing.detach()
    }
    attribute.parent = self
    attributeNodes.append(attribute)
  }

  /// Declares `namespace` on this element as `xmlns:name`.
  func addNamespace(_ namespace: LiteXMLNode) {
    let attribute = LiteXMLNode(kind: .attribute)
    let prefix = namespace.name ?? ""
    attribute.name = prefix.isEmpty ? "xmlns" : "xmlns:\(prefix)"
    attribute.value = namespace.value
    addAttribute(attribute)
  }

  /// The prefix bound to `uri` here or on an element above; "" for a default namespace.
  func resolvePrefix(forNamespaceURI uri: String) -> String? {
    var element: LiteXMLElement? = self
    while let current = element {
      for attribute in current.attributeNodes where attribute.value == uri {
        guard let name = attribute.name else { continue }
        if name == "xmlns" { return "" }
        if name.hasPrefix("xmlns:") { return String(name.dropFirst("xmlns:".count)) }
      }
      element = current.parent
    }
    return nil
  }

  func addChild(_ child: LiteXMLNode) {
    insertChild(child, at: childNodes.count)
  }

  func insertChild(_ child: LiteXMLNode, at index: Int) {
    child.detach()
    child.parent = self
    childNodes.insert(child, at: min(max(index, 0), childNodes.count))
  }

  func replaceChild(at index: Int, with node: LiteXMLNode) {
    guard childNodes.indices.contains(index) else { return }
    childNodes[index].parent = nil
    node.detach()
    node.parent = self
    childNodes[index] = node
  }

  override func copy() -> Any {
    let element = LiteXMLElement(name: name ?? "")
    for attribute in attributeNodes {
      if let copied = attribute.copy() as? LiteXMLNode {
        copied.parent = element
        element.attributeNodes.append(copied)
      }
    }
    for child in childNodes {
      if let copied = child.copy() as? LiteXMLNode {
        copied.parent = element
        element.childNodes.append(copied)
      }
    }
    return element
  }

  fileprivate override func write(to out: inout String, compact: Bool) {
    let tag = name ?? ""
    out += "<\(tag)"
    for attribute in attributeNodes {
      out += " \(attribute.name ?? "")=\"\(LiteXMLNode.escape(attribute.value, quote: true))\""
    }
    if childNodes.isEmpty, compact {
      out += "/>"
      return
    }
    out += ">"
    for child in childNodes { child.write(to: &out, compact: compact) }
    out += "</\(tag)>"
  }
}

nonisolated final class LiteXMLDocument {
  private var root: LiteXMLElement?
  /// Comments and processing instructions before the root element.
  private var prolog: [LiteXMLNode] = []

  init(data: Data, options: LiteXMLNode.Options = []) throws {
    let builder = Builder()
    let parser = XMLParser(data: data)
    parser.shouldProcessNamespaces = false
    parser.shouldReportNamespacePrefixes = false
    parser.delegate = builder
    guard parser.parse(), let root = builder.root else {
      throw parser.parserError ?? CocoaError(.fileReadCorruptFile)
    }
    self.root = root
    prolog = builder.prolog
  }

  func rootElement() -> LiteXMLElement? { root }

  func xmlData(options: LiteXMLNode.Options = []) -> Data {
    var out = "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>"
    let compact = options.contains(.nodeCompactEmptyElement)
    for node in prolog { node.write(to: &out, compact: compact) }
    root?.write(to: &out, compact: compact)
    return Data(out.utf8)
  }

  private final class Builder: NSObject, XMLParserDelegate {
    var root: LiteXMLElement?
    var prolog: [LiteXMLNode] = []
    private var stack: [LiteXMLElement] = []

    private func append(_ node: LiteXMLNode) {
      if let top = stack.last {
        top.addChild(node)
      } else if node.kind != .text {
        prolog.append(node)
      }
    }

    func parser(
      _ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
      qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]
    ) {
      let element = LiteXMLElement(name: elementName)
      // XMLParser hands attributes over unordered; sort so the output is stable.
      for (name, value) in attributeDict.sorted(by: { Self.attributeOrder($0.key, $1.key) }) {
        let attribute = LiteXMLNode(kind: .attribute)
        attribute.name = name
        attribute.value = value
        element.addAttribute(attribute)
      }
      if let top = stack.last {
        top.addChild(element)
      } else if root == nil {
        root = element
      }
      stack.append(element)
    }

    /// Namespace declarations first, then the rest by name.
    static func attributeOrder(_ a: String, _ b: String) -> Bool {
      let aNamespace = a == "xmlns" || a.hasPrefix("xmlns:")
      let bNamespace = b == "xmlns" || b.hasPrefix("xmlns:")
      if aNamespace != bNamespace { return aNamespace }
      return a < b
    }

    func parser(
      _ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?,
      qualifiedName qName: String?
    ) {
      _ = stack.popLast()
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
      guard let top = stack.last else { return }
      if let last = top.childNodes.last, last.kind == .text {
        last.value += string
      } else {
        let text = LiteXMLNode(kind: .text)
        text.value = string
        top.addChild(text)
      }
    }

    func parser(_ parser: XMLParser, foundCDATA cdataBlock: Data) {
      let node = LiteXMLNode(kind: .cdata)
      node.value = String(decoding: cdataBlock, as: UTF8.self)
      append(node)
    }

    func parser(_ parser: XMLParser, foundComment comment: String) {
      let node = LiteXMLNode(kind: .comment)
      node.value = comment
      append(node)
    }

    func parser(
      _ parser: XMLParser, foundProcessingInstructionWithTarget target: String, data: String?
    ) {
      let node = LiteXMLNode(kind: .processingInstruction)
      node.name = target
      node.value = data ?? ""
      append(node)
    }
  }
}

#if !os(macOS)
  typealias XMLNode = LiteXMLNode
  typealias XMLElement = LiteXMLElement
  typealias XMLDocument = LiteXMLDocument
#endif
