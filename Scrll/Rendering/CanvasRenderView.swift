import SwiftUI
import UIKit

extension RGBAColor {
    var color: Color {
        Color(.sRGB, red: red, green: green, blue: blue, opacity: alpha)
    }

    init(_ color: Color) {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(color).getRed(&r, green: &g, blue: &b, alpha: &a)
        self.init(red: Double(r), green: Double(g), blue: Double(b), alpha: Double(a))
    }
}

extension FontChoice {
    func font(size: CGFloat, bold: Bool) -> Font {
        let weight: Font.Weight = bold ? .bold : .regular
        switch self {
        case .system: return .system(size: size, weight: weight, design: .default)
        case .rounded: return .system(size: size, weight: weight, design: .rounded)
        case .serif: return .system(size: size, weight: weight, design: .serif)
        case .mono: return .system(size: size, weight: weight, design: .monospaced)
        default:
            // fixedSize keeps exports identical regardless of the Dynamic Type setting.
            return .custom(postScriptName ?? "", fixedSize: size)
        }
    }
}

extension TextAlign {
    var textAlignment: TextAlignment {
        switch self {
        case .leading: return .leading
        case .center: return .center
        case .trailing: return .trailing
        }
    }

    var frameAlignment: Alignment {
        switch self {
        case .leading: return .leading
        case .center: return .center
        case .trailing: return .trailing
        }
    }
}

struct FillView: View {
    let fill: Fill

    var body: some View {
        switch fill {
        case let .solid(color):
            Rectangle().fill(color.color)
        case let .linear(from, to, angle):
            let radians = angle * .pi / 180
            let dx = cos(radians) / 2
            let dy = sin(radians) / 2
            Rectangle().fill(
                LinearGradient(
                    colors: [from.color, to.color],
                    startPoint: UnitPoint(x: 0.5 - dx, y: 0.5 - dy),
                    endPoint: UnitPoint(x: 0.5 + dx, y: 0.5 + dy)
                )
            )
        }
    }
}

/// Draws a whole project strip. `unit` is points per canvas unit (one slide width).
/// The same view is used on screen and for export, so exports match the editor exactly.
struct CanvasRenderView: View {
    let project: Project
    let unit: CGFloat
    /// Loads an imported photo by its id.
    let imageProvider: (String) -> UIImage?
    /// Placeholders are drawn while editing and left out of exports.
    var showsPlaceholders = true

    var body: some View {
        ZStack(alignment: .topLeading) {
            FillView(fill: project.background)
            ForEach(project.elements) { element in
                ElementRenderView(
                    element: element,
                    unit: unit,
                    imageProvider: imageProvider,
                    showsPlaceholders: showsPlaceholders
                )
                .frame(width: element.size.width * unit, height: element.size.height * unit)
                .rotationEffect(.radians(element.rotation))
                .opacity(element.opacity)
                .position(x: element.center.x * unit, y: element.center.y * unit)
            }
        }
        .frame(width: project.canvasSize.width * unit, height: project.canvasSize.height * unit)
        .clipped()
    }
}

struct ElementRenderView: View {
    let element: CanvasElement
    let unit: CGFloat
    let imageProvider: (String) -> UIImage?
    let showsPlaceholders: Bool

    var body: some View {
        switch element.content {
        case let .photo(photo):
            photoView(photo)
        case let .text(text):
            textView(text)
        case let .shape(shape):
            shapeView(shape)
        }
    }

    @ViewBuilder
    private func photoView(_ photo: PhotoContent) -> some View {
        let hasImage = photo.imageID.flatMap(imageProvider) != nil
        if hasImage || showsPlaceholders {
            styledPhoto(photo)
        } else {
            // Empty frames are left out of exports entirely, border and shadow included.
            Color.clear
        }
    }

    private func styledPhoto(_ photo: PhotoContent) -> some View {
        let width = element.size.width * unit
        let height = element.size.height * unit
        let shorter = min(width, height)
        let inset = shorter * photo.border
        let outerRadius = shorter * photo.cornerFraction
        let innerRadius = max(outerRadius - inset, 0)
        return photoFill(photo, radius: innerRadius)
            .frame(width: max(width - 2 * inset, 1), height: max(height - 2 * inset, 1))
            .frame(width: width, height: height)
            .background {
                if photo.border > 0 {
                    RoundedRectangle(cornerRadius: outerRadius, style: .continuous).fill(Color.white)
                }
            }
            .compositingGroup()
            .shadow(
                color: .black.opacity(photo.shadow > 0 ? 0.18 + 0.22 * photo.shadow : 0),
                radius: shorter * 0.06 * photo.shadow,
                x: 0,
                y: shorter * 0.03 * photo.shadow
            )
    }

    @ViewBuilder
    private func photoFill(_ photo: PhotoContent, radius: CGFloat) -> some View {
        if let imageID = photo.imageID, let image = imageProvider(imageID) {
            Image(uiImage: image)
                .resizable()
                .scaledToFill()
                .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
                .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
        } else if showsPlaceholders {
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .fill(Color(white: 0.9))
                .overlay {
                    RoundedRectangle(cornerRadius: radius, style: .continuous)
                        .strokeBorder(Color.gray.opacity(0.5), style: StrokeStyle(lineWidth: 1.5, dash: [6, 4]))
                }
                .overlay {
                    Image(systemName: "photo.badge.plus")
                        .font(.system(size: max(12, min(element.size.width, element.size.height) * unit * 0.18)))
                        .foregroundStyle(Color.gray)
                }
        } else {
            Color.clear
        }
    }

    private func textView(_ text: TextContent) -> some View {
        Text(text.text)
            .font(text.font.font(size: text.fontSize * unit, bold: text.bold))
            .foregroundStyle(text.color.color)
            .multilineTextAlignment(text.alignment.textAlignment)
            .minimumScaleFactor(0.05)
            .padding(.horizontal, text.background == nil ? 0 : text.fontSize * unit * 0.4)
            .frame(width: element.size.width * unit, height: element.size.height * unit,
                   alignment: text.alignment.frameAlignment)
            .background {
                if let background = text.background {
                    RoundedRectangle(cornerRadius: text.fontSize * unit * 0.35, style: .continuous)
                        .fill(background.color)
                }
            }
    }

    @ViewBuilder
    private func shapeView(_ shape: ShapeContent) -> some View {
        switch shape.kind {
        case .rectangle:
            Rectangle().fill(shape.color.color)
        case .rounded:
            RoundedRectangle(cornerRadius: min(element.size.width, element.size.height) * 0.2 * unit, style: .continuous)
                .fill(shape.color.color)
        case .ellipse:
            Ellipse().fill(shape.color.color)
        }
    }
}
