import SwiftUI

struct ProjectsView: View {
    @EnvironmentObject private var store: ProjectStore

    @State private var showingNewProject = false
    @State private var openProject: Project?
    @State private var renaming: Project?
    @State private var renameText = ""
    @State private var deleting: Project?
    @State private var deletingUnreadable: UnreadableProject?

    private let columns = [GridItem(.adaptive(minimum: 160), spacing: 16)]

    var body: some View {
        NavigationStack {
            Group {
                if store.projects.isEmpty && store.unreadable.isEmpty {
                    emptyState
                } else {
                    ScrollView {
                        LazyVGrid(columns: columns, spacing: 20) {
                            ForEach(store.projects) { project in
                                Button {
                                    openProject = project
                                } label: {
                                    ProjectCard(project: project, thumbnailURL: store.thumbnailURL(for: project.id))
                                }
                                .buttonStyle(.plain)
                                .accessibilityIdentifier("project-\(project.title)")
                                .contextMenu {
                                    Button {
                                        renameText = project.title
                                        renaming = project
                                    } label: { Label("Rename", systemImage: "pencil") }
                                    Button {
                                        store.duplicate(project.id)
                                    } label: { Label("Duplicate", systemImage: "plus.square.on.square") }
                                    Button(role: .destructive) {
                                        deleting = project
                                    } label: { Label("Delete", systemImage: "trash") }
                                }
                            }
                            ForEach(store.unreadable) { item in
                                UnreadableProjectCard(item: item)
                                    .accessibilityIdentifier("unreadableProject")
                                    .contextMenu {
                                        Button(role: .destructive) {
                                            deletingUnreadable = item
                                        } label: { Label("Delete", systemImage: "trash") }
                                    }
                            }
                        }
                        .padding(16)
                    }
                }
            }
            .navigationTitle("Panelo")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showingNewProject = true
                    } label: {
                        Label("New Carousel", systemImage: "plus")
                    }
                    .accessibilityIdentifier("newProjectButton")
                }
            }
            .sheet(isPresented: $showingNewProject) {
                NewProjectSheet { format, slides, layout in
                    let project = store.create(format: format, slideCount: slides, layout: layout)
                    showingNewProject = false
                    // Open after the sheet has gone away.
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                        openProject = project
                    }
                }
                .presentationDetents([.large])
            }
            .fullScreenCover(item: $openProject) { project in
                EditorView(project: store.project(withID: project.id) ?? project, store: store)
            }
            .alert("Rename", isPresented: Binding(
                get: { renaming != nil },
                set: { if !$0 { renaming = nil } }
            )) {
                TextField("Name", text: $renameText)
                Button("Cancel", role: .cancel) { renaming = nil }
                Button("Save") {
                    if let project = renaming { store.rename(project.id, to: renameText) }
                    renaming = nil
                }
            }
            .confirmationDialog(
                "Delete “\(deleting?.title ?? "")”?",
                isPresented: Binding(
                    get: { deleting != nil },
                    set: { if !$0 { deleting = nil } }
                ),
                titleVisibility: .visible
            ) {
                Button("Delete", role: .destructive) {
                    if let project = deleting { store.delete(project.id) }
                    deleting = nil
                }
                Button("Cancel", role: .cancel) { deleting = nil }
            } message: {
                Text("This can't be undone. Photos in your library aren't affected.")
            }
            .confirmationDialog(
                "Delete this unreadable project?",
                isPresented: Binding(
                    get: { deletingUnreadable != nil },
                    set: { if !$0 { deletingUnreadable = nil } }
                ),
                titleVisibility: .visible
            ) {
                Button("Delete", role: .destructive) {
                    if let item = deletingUnreadable { store.deleteFolder(item.folder) }
                    deletingUnreadable = nil
                }
                Button("Cancel", role: .cancel) { deletingUnreadable = nil }
            } message: {
                Text("Its file and photos will be removed. This can't be undone.")
            }
            .alert("Something Went Wrong", isPresented: Binding(
                get: { store.errorMessage != nil && openProject == nil },
                set: { if !$0 { store.errorMessage = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(store.errorMessage ?? "")
            }
        }
    }

    private var emptyState: some View {
        ContentUnavailableView {
            Label("Make Your First Carousel", systemImage: "rectangle.split.3x1")
        } description: {
            Text("Design one long canvas that splits into seamless Instagram slides. Free, with no watermark.")
        } actions: {
            Button("New Carousel") { showingNewProject = true }
                .buttonStyle(.borderedProminent)
                .accessibilityIdentifier("emptyNewProjectButton")
        }
    }
}

struct ProjectCard: View {
    let project: Project
    let thumbnailURL: URL

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Color(.secondarySystemBackground)
                .aspectRatio(1.3, contentMode: .fit)
                .overlay {
                    if let image = UIImage(contentsOfFile: thumbnailURL.path) {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFit()
                            .padding(8)
                    } else {
                        Image(systemName: "rectangle.split.3x1")
                            .font(.largeTitle)
                            .foregroundStyle(.secondary)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 12))
            Text(project.title)
                .font(.subheadline.weight(.semibold))
                .lineLimit(1)
            Text("\(project.slideCount) \(project.slideCount == 1 ? "slide" : "slides") · \(project.format.title)")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }
}

/// A project that couldn't be opened. It stays in the list so the user knows it exists.
struct UnreadableProjectCard: View {
    let item: UnreadableProject

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Color(.secondarySystemBackground)
                .aspectRatio(1.3, contentMode: .fit)
                .overlay {
                    Image(systemName: "exclamationmark.triangle")
                        .font(.largeTitle)
                        .foregroundStyle(.orange)
                }
                .clipShape(RoundedRectangle(cornerRadius: 12))
            Text("Can't Open Project")
                .font(.subheadline.weight(.semibold))
                .lineLimit(1)
            Text(item.reason)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(3)
        }
        .accessibilityElement(children: .combine)
    }
}
