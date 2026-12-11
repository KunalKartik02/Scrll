import Foundation
import UIKit

/// Saves projects as `Projects/<id>/project.json` with imported photos and a thumbnail
/// next to it, in the app's private Application Support folder.
@MainActor
final class ProjectStore: ObservableObject {
    @Published private(set) var projects: [Project] = []

    let rootURL: URL
    private let fileManager = FileManager.default

    init(rootURL: URL? = nil) {
        self.rootURL = rootURL ?? ProjectStore.defaultRootURL()
        if ProcessInfo.processInfo.arguments.contains("-uitest-reset") {
            try? FileManager.default.removeItem(at: self.rootURL)
        }
        try? fileManager.createDirectory(at: self.rootURL, withIntermediateDirectories: true)
        reload()
    }

    nonisolated static func defaultRootURL() -> URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Projects", isDirectory: true)
    }

    func folder(for id: UUID) -> URL {
        rootURL.appendingPathComponent(id.uuidString, isDirectory: true)
    }

    func imageURL(projectID: UUID, imageID: String) -> URL {
        folder(for: projectID).appendingPathComponent(imageID)
    }

    func thumbnailURL(for id: UUID) -> URL {
        folder(for: id).appendingPathComponent("thumbnail.jpg")
    }

    private func documentURL(for id: UUID) -> URL {
        folder(for: id).appendingPathComponent("project.json")
    }

    func reload() {
        let folders = (try? fileManager.contentsOfDirectory(at: rootURL, includingPropertiesForKeys: nil)) ?? []
        let decoder = JSONDecoder()
        projects = folders
            .compactMap { folder -> Project? in
                guard let data = try? Data(contentsOf: folder.appendingPathComponent("project.json")) else { return nil }
                return try? decoder.decode(Project.self, from: data)
            }
            .sorted { $0.updatedAt > $1.updatedAt }
    }

    func project(withID id: UUID) -> Project? {
        projects.first { $0.id == id }
    }

    @discardableResult
    func create(format: CanvasFormat, slideCount: Int, layout: LayoutTemplate? = .seamless) -> Project {
        var project = Project(title: nextTitle(), format: format, slideCount: slideCount)
        if let layout {
            project.elements = layout.apply(to: project)
        }
        save(project)
        return project
    }

    func save(_ project: Project) {
        do {
            try fileManager.createDirectory(at: folder(for: project.id), withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys]
            try encoder.encode(project).write(to: documentURL(for: project.id), options: .atomic)
        } catch {
            #if DEBUG
            print("ProjectStore: save failed – \(error)")
            #endif
        }
        if let index = projects.firstIndex(where: { $0.id == project.id }) {
            projects[index] = project
        } else {
            projects.append(project)
        }
        projects.sort { $0.updatedAt > $1.updatedAt }
    }

    func rename(_ id: UUID, to title: String) {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, var project = project(withID: id) else { return }
        project.title = trimmed
        project.updatedAt = Date()
        save(project)
    }

    func delete(_ id: UUID) {
        try? fileManager.removeItem(at: folder(for: id))
        projects.removeAll { $0.id == id }
    }

    @discardableResult
    func duplicate(_ id: UUID) -> Project? {
        guard let original = project(withID: id) else { return nil }
        var copy = original
        copy.id = UUID()
        copy.title = original.title + " Copy"
        copy.createdAt = Date()
        copy.updatedAt = Date()
        do {
            try fileManager.copyItem(at: folder(for: id), to: folder(for: copy.id))
        } catch {
            try? fileManager.createDirectory(at: folder(for: copy.id), withIntermediateDirectories: true)
        }
        save(copy)
        return copy
    }

    /// Deletes imported photos that no element uses any more.
    func removeUnusedImages(in project: Project) {
        let folder = folder(for: project.id)
        let used = project.referencedImageIDs
        let files = (try? fileManager.contentsOfDirectory(atPath: folder.path)) ?? []
        for file in files where file.hasPrefix("img-") && !used.contains(file) {
            try? fileManager.removeItem(at: folder.appendingPathComponent(file))
        }
    }

    func saveThumbnail(_ image: UIImage, for id: UUID) {
        guard let data = image.jpegData(compressionQuality: 0.8) else { return }
        try? data.write(to: thumbnailURL(for: id), options: .atomic)
        objectWillChange.send()
    }

    private func nextTitle() -> String {
        let existing = Set(projects.map(\.title))
        var number = projects.count + 1
        while existing.contains("Carousel \(number)") {
            number += 1
        }
        return "Carousel \(number)"
    }
}
