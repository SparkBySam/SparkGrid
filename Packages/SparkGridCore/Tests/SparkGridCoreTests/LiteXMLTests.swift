import XCTest

@testable import FileFormats

/// The small XML tree that edits chart parts on iPad, where Foundation has no `XMLDocument`.
/// The Mac uses `XMLDocument`, so these tests are what checks it on every Mac run (Nov 21).
final class LiteXMLTests: XCTestCase {
  func testChartPartsReadTheSameAfterARoundTrip() throws {
    for xml in [
      ImportedChartReaderTests.prefixedBarChart, ImportedChartReaderTests.columnChart,
    ] {
      let document = try LiteXMLDocument(data: Data(xml.utf8), options: [.nodePreserveAll])
      let written = document.xmlData(options: [.nodeCompactEmptyElement])
      XCTAssertNotNil(ImportedChartReader.read(xml: xml))
      XCTAssertEqual(ImportedChartReader.read(written), ImportedChartReader.read(xml: xml))
    }
  }

  func testTextAndAttributesAreEscaped() throws {
    let xml = #"<r a="x &amp; &quot;y&quot; &lt;z&gt;"><t>1 &lt; 2 &amp; 3</t><e/></r>"#
    let document = try LiteXMLDocument(data: Data(xml.utf8))
    let root = try XCTUnwrap(document.rootElement())
    XCTAssertEqual(root.attribute(forName: "a")?.stringValue, #"x & "y" <z>"#)
    XCTAssertEqual(root.stringValue, "1 < 2 & 3")
    let written = document.xmlData(options: [.nodeCompactEmptyElement])
    let text = String(decoding: written, as: UTF8.self)
    XCTAssertTrue(text.hasPrefix("<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>"))
    XCTAssertTrue(text.contains(#"a="x &amp; &quot;y&quot; &lt;z&gt;""#), text)
    XCTAssertTrue(text.contains("<t>1 &lt; 2 &amp; 3</t><e/>"), text)
  }

  func testEditingTheTree() throws {
    let xml = #"<c:chart xmlns:c="urn:c" xmlns:a="urn:a"><c:one/><c:two/></c:chart>"#
    let root = try XCTUnwrap(LiteXMLDocument(data: Data(xml.utf8)).rootElement())
    XCTAssertEqual(root.prefix, "c")
    XCTAssertEqual(root.localName, "chart")
    XCTAssertEqual(root.resolvePrefix(forNamespaceURI: "urn:a"), "a")
    XCTAssertNil(root.resolvePrefix(forNamespaceURI: "urn:none"))

    let children = try XCTUnwrap(root.children?.compactMap { $0 as? LiteXMLElement })
    XCTAssertEqual(children.map(\.name), ["c:one", "c:two"])

    let three = LiteXMLElement(name: "c:three", uri: "urn:c")
    three.stringValue = "3"
    root.insertChild(three, at: 1)
    XCTAssertEqual(root.children?.map(\.name), ["c:one", "c:three", "c:two"])

    let copy = try XCTUnwrap(three.copy() as? LiteXMLElement)
    root.replaceChild(at: 0, with: copy)
    children[1].detach()
    XCTAssertEqual(root.children?.map(\.name), ["c:three", "c:three"])
    XCTAssertEqual(root.stringValue, "33")
    XCTAssertTrue(copy.parent === root)

    let value = LiteXMLNode(kind: .attribute)
    value.name = "val"
    value.stringValue = "1"
    three.addAttribute(value)
    if let namespace = LiteXMLNode.namespace(withName: "x", stringValue: "urn:x") as? LiteXMLNode {
      root.addNamespace(namespace)
    }
    XCTAssertEqual(three.attribute(forName: "val")?.stringValue, "1")
    XCTAssertEqual(three.resolvePrefix(forNamespaceURI: "urn:x"), "x")
  }
}
