#if !canImport(AppKit) && canImport(UIKit)
  import CoreGraphics
  import Foundation
  import UIKit

  // The iPad build of the Rendering module. Cell drawing was written against AppKit; these
  // names let the same code draw with UIKit, so the Mac and iPad draw cells the same way
  // (iPad version, started Nov 21). Only what Rendering uses is here.

  public typealias NSColor = UIColor
  public typealias NSFont = UIFont
  public typealias NSAppearance = UITraitCollection
  public typealias NSPoint = CGPoint
  public typealias NSRect = CGRect
  public typealias NSSize = CGSize
  public typealias NSBezierPath = UIBezierPath

  /// The color spaces Rendering converts to. On iPad every color is already sRGB.
  nonisolated public enum ColorSpaceCompatibility {
    case sRGB
    case deviceRGB
  }

  nonisolated extension UIColor {
    public typealias Name = String

    public convenience init(
      name: Name?, dynamicProvider: @escaping @Sendable (UITraitCollection) -> UIColor
    ) {
      self.init(dynamicProvider: dynamicProvider)
    }

    public convenience init(srgbRed red: CGFloat, green: CGFloat, blue: CGFloat, alpha: CGFloat) {
      self.init(red: red, green: green, blue: blue, alpha: alpha)
    }

    public func usingColorSpace(_ space: ColorSpaceCompatibility) -> UIColor? {
      var r: CGFloat = 0
      var g: CGFloat = 0
      var b: CGFloat = 0
      var a: CGFloat = 0
      guard getRed(&r, green: &g, blue: &b, alpha: &a) else { return nil }
      return UIColor(red: r, green: g, blue: b, alpha: a)
    }

    private var rgba: (CGFloat, CGFloat, CGFloat, CGFloat) {
      var r: CGFloat = 0
      var g: CGFloat = 0
      var b: CGFloat = 0
      var a: CGFloat = 0
      getRed(&r, green: &g, blue: &b, alpha: &a)
      return (r, g, b, a)
    }

    public var redComponent: CGFloat { rgba.0 }
    public var greenComponent: CGFloat { rgba.1 }
    public var blueComponent: CGFloat { rgba.2 }
    public var alphaComponent: CGFloat { rgba.3 }

    /// `fraction` of the way from this color to `other`, as AppKit's `blended` does.
    public func blended(withFraction fraction: CGFloat, of other: UIColor) -> UIColor? {
      let a = rgba
      let b = other.rgba
      func mix(_ x: CGFloat, _ y: CGFloat) -> CGFloat { x + (y - x) * fraction }
      return UIColor(
        red: mix(a.0, b.0), green: mix(a.1, b.1), blue: mix(a.2, b.2), alpha: mix(a.3, b.3))
    }

    public static var windowBackgroundColor: UIColor { .systemBackground }
    public static var controlBackgroundColor: UIColor { .systemBackground }
    public static var textBackgroundColor: UIColor { .systemBackground }
    public static var selectedContentBackgroundColor: UIColor { .tintColor }
    public static var controlAccentColor: UIColor { .tintColor }
    public static var labelColor: UIColor { .label }
    public static var secondaryLabelColor: UIColor { .secondaryLabel }
    public static var tertiaryLabelColor: UIColor { .tertiaryLabel }
    public static var separatorColor: UIColor { .separator }
  }

  nonisolated extension UITraitCollection {
    public var isDarkCompatibility: Bool { userInterfaceStyle == .dark }

    public func performAsCurrentDrawingAppearance(_ block: () -> Void) {
      performAsCurrent(block)
    }
  }

  nonisolated extension UIFontDescriptor.SymbolicTraits {
    public static let bold = UIFontDescriptor.SymbolicTraits.traitBold
    public static let italic = UIFontDescriptor.SymbolicTraits.traitItalic
  }

  nonisolated extension UIBezierPath {
    public func line(to point: CGPoint) { addLine(to: point) }
  }

  nonisolated extension NSString {
    public func draw(
      with rect: CGRect, options: NSStringDrawingOptions,
      attributes: [NSAttributedString.Key: Any]?
    ) {
      draw(with: rect, options: options, attributes: attributes, context: nil)
    }

    public func boundingRect(
      with size: CGSize, options: NSStringDrawingOptions,
      attributes: [NSAttributedString.Key: Any]?
    ) -> CGRect {
      boundingRect(with: size, options: options, attributes: attributes, context: nil)
    }
  }

  /// The current UIKit drawing context, under AppKit's name. UIKit contexts are flipped.
  nonisolated public final class NSGraphicsContext {
    public let cgContext: CGContext
    public let isFlipped = true

    private init(_ context: CGContext) { cgContext = context }

    public static var current: NSGraphicsContext? {
      UIGraphicsGetCurrentContext().map(NSGraphicsContext.init)
    }

    public static func saveGraphicsState() { UIGraphicsGetCurrentContext()?.saveGState() }
    public static func restoreGraphicsState() { UIGraphicsGetCurrentContext()?.restoreGState() }
  }

  /// The part of AppKit's transform that rotated cell text uses.
  nonisolated public final class NSAffineTransform {
    private var transform = CGAffineTransform.identity

    public init() {}

    public func translateX(by x: CGFloat, yBy y: CGFloat) {
      transform = transform.translatedBy(x: x, y: y)
    }

    public func rotate(byDegrees degrees: CGFloat) {
      transform = transform.rotated(by: degrees * .pi / 180)
    }

    public func concat() { UIGraphicsGetCurrentContext()?.concatenate(transform) }
  }
#endif
