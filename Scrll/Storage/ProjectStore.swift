import Foundation
import UIKit

/// Saves projects as `Projects/<id>/project.json` with imported photos and a thumbnail
/// next to it, in the app's private Application Support folder.
@MainActor
final class ProjectStore: ObservableObject {
    @Published private(set) var projects: [Project] = []
    /// Project folders whose document couldn't be read. Kept visible so work isn't silently lost.
    @Published private(set) var unreadable: [UnreadableProject] = []
    /// The last failure to show the user (save, delete, duplicate); cleared once shown.
    @Published var errorMessage: String?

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
        let folders = (try? fileManager.contentsOfDirectory(
            at: rootURL, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles]
        )) ?? []
        let decoder = JSONDecoder()
        var loaded: [Project] = []
        var failed: [UnreadableProject] = []
        for folder in folders {
            let document = folder.appendingPathComponent("project.json")
            guard fileManager.fileExists(atPath: document.path) else { continue }
            do {
                let data = try Data(contentsOf: document)
                loaded.append(try decoder.decode(Project.self, from: data))
            } catch {
                failed.append(UnreadableProject(folder: folder, reason: Self.describe(error)))
            }
        }
        projects = loaded.sorted { $0.updatedAt > $1.updatedAt }
        unreadable = failed.sorted { $0.name < $1.name }
    }

    /// A short, readable reason for a failed decode.
    nonisolated static func describe(_ error: Error) -> String {
        switch error {
        case DecodingError.dataCorrupted:
            return "The project file is damaged."
        case let DecodingError.keyNotFound(key, _):
            return "The project file is missing “\(key.stringValue)”. It may be from a newer version of Panelo."
        case DecodingError.typeMismatch, DecodingError.valueNotFound:
            return "The project file has data this version of Panelo doesn't understand."
        default:
            return error.localizedDescription
        }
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
        saveReportingErrors(project)
        return project
    }

    /// Writes the project to disk and updates the list. The list is updated even if writing
    /// fails, so the open editor keeps working; the error is thrown for the caller to show.
    func save(_ project: Project) throws {
        defer { updateList(with: project) }
        do {
            try fileManager.createDirectory(at: folder(for: project.id), withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys]
            try encoder.encode(project).write(to: documentURL(for: project.id), options: .atomic)
        } catch {
            throw SaveError(title: project.title, underlying: error)
        }
    }

    struct SaveError: LocalizedError {
        let title: String
        let underlying: Error

        var errorDescription: String? {
            "“\(title)” couldn't be saved: \(underlying.localizedDescription)"
        }
    }

    private func saveReportingErrors(_ project: Project) {
        do {
            try save(project)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func updateList(with project: Project) {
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
        saveReportingErrors(project)
    }

    func delete(_ id: UUID) {
        deleteFolder(folder(for: id))
    }

    /// Deletes a project folder, including one that couldn't be read.
    func deleteFolder(_ folder: URL) {
        do {
            if fileManager.fileExists(atPath: folder.path) {
                try fileManager.removeItem(at: folder)
            }
        } catch {
            errorMessage = "The project couldn't be deleted: \(error.localizedDescription)"
            return
        }
        // Project folders sit directly in the root, so the name identifies them (paths may differ
        // only by symlinks such as /var → /private/var).
        let name = folder.lastPathComponent
        projects.removeAll { $0.id.uuidString == name }
        unreadable.removeAll { $0.name == name }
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
            try? fileManager.removeItem(at: folder(for: copy.id))
            errorMessage = "“\(original.title)” couldn't be duplicated: \(error.localizedDescription)"
            return nil
        }
        do {
            try save(copy)
        } catch {
            try? fileManager.removeItem(at: folder(for: copy.id))
            projects.removeAll { $0.id == copy.id }
            errorMessage = error.localizedDescription
            return nil
        }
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

/// A project folder whose `project.json` couldn't be read.
struct UnreadableProject: Identifiable, Hashable {
    let folder: URL
    let reason: String

    var id: URL { folder }
    var name: String { folder.lastPathComponent }
}
