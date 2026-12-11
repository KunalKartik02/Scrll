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
        let content = CanvasRenderView(
            project: project,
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
