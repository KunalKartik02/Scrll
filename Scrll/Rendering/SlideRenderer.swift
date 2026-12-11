import SwiftUI
import UIKit

/// Turns a project into one image per slide.
@MainActor
enum SlideRenderer {
    /// Renders every slide. `widthMultiplier` 1 gives Instagram's 1080 px width, 2 gives 2160 px.
    static func renderSlides(
        _ project: Project,
        widthMultiplier: CGFloat = 1,
        imageProvider: @escaping (String) -> UIImage?
    ) -> [UIImage] {
        (0..<project.slideCount).compactMap { index in
            renderSlide(index, of: project, widthMultiplier: widthMultiplier, imageProvider: imageProvider)
        }
    }

    static func renderSlide(
        _ index: Int,
        of project: Project,
        widthMultiplier: CGFloat = 1,
        imageProvider: @escaping (String) -> UIImage?
    ) -> UIImage? {
        let slideSize = CGSize(
            width: project.format.pixelSize.width * widthMultiplier,
            height: project.format.pixelSize.height * widthMultiplier
        )
        let unit = slideSize.width
        // Only what reaches into this slide is drawn: the rest would be clipped away anyway, and
        // drawing it would decode every photo on the canvas for every slide.
        var visible = project
        visible.elements = elements(touching: index, of: project)
        let content = CanvasRenderView(
            project: visible,
            unit: unit,
            imageProvider: imageProvider,
            showsPlaceholders: false
        )
        .offset(x: -CGFloat(index) * unit)
        .frame(width: slideSize.width, height: slideSize.height, alignment: .topLeading)
        .clipped()

        let renderer = ImageRenderer(content: content)
        renderer.scale = 1
        renderer.isOpaque = true
        renderer.proposedSize = ProposedViewSize(slideSize)
        return renderer.uiImage
    }

    /// Elements whose drawn area, with a margin for borders and shadows, reaches into `slide`,
    /// in drawing order.
    nonisolated static func elements(touching slide: Int, of project: Project) -> [CanvasElement] {
        let rect = project.slideRect(slide)
        return project.elements.filter { element in
            let bounds = element.rotatedBoundingSize
            // A photo shadow reaches at most 0.09 × its shorter side past its frame.
            let margin = 0.1 * min(element.size.width, element.size.height) + 0.01
            return CGRect(x: element.center.x - bounds.width / 2, y: element.center.y - bounds.height / 2,
                          width: bounds.width, height: bounds.height)
                .insetBy(dx: -margin, dy: -margin)
                .intersects(rect)
        }
    }

    /// A small preview of the first slides for the project list.
    static func thumbnail(
        _ project: Project,
        height: CGFloat = 240,
        imageProvider: @escaping (String) -> UIImage?
    ) -> UIImage? {
        let unit = height / CGFloat(project.heightRatio)
        let visibleSlides = CGFloat(min(project.slideCount, 3))
        let size = CGSize(width: unit * visibleSlides, height: height)
        let content = CanvasRenderView(
            project: project,
            unit: unit,
            imageProvider: imageProvider,
            showsPlaceholders: true
        )
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .clipped()

        let renderer = ImageRenderer(content: content)
        renderer.scale = 2
        renderer.proposedSize = ProposedViewSize(size)
        return renderer.uiImage
    }
}
