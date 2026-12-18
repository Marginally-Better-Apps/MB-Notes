import NoteEngine
import PencilKit
import SwiftUI

/// Page thumbnails: jump, reorder, duplicate, and delete.
struct PageNavigator: View {
    let model: EditorModel
    @Environment(\.dismiss) private var dismiss
    @State private var thumbnails: [UUID: UIImage] = [:]
    @State private var editMode = EditMode.inactive
    @State private var outlinePage: PageSpec?

    var body: some View {
        NavigationStack {
            List {
                if !bookmarks.isEmpty {
                    Section("Bookmarks") {
                        ForEach(bookmarks, id: \.element.id) { index, _ in
                            Button { jump(to: index) } label: { Label("Page \(index + 1)", systemImage: "bookmark.fill") }
                                .accessibilityIdentifier("pages-bookmark-\(index + 1)")
                        }
                    }
                }
                if !outline.isEmpty {
                    Section("Outline") {
                        ForEach(outline) { entry in
                            Button { jump(to: entry.pageIndex) } label: {
                                HStack {
                                    Text(entry.title).padding(.leading, CGFloat(entry.depth) * 16)
                                    Spacer()
                                    Text("\(entry.pageIndex + 1)").foregroundStyle(.secondary)
                                }
                            }
                            .accessibilityValue("Level \(entry.depth + 1), Page \(entry.pageIndex + 1)")
                            .accessibilityIdentifier("pages-outline-\(entry.pageIndex + 1)")
                        }
                    }
                }
                Section("All Pages") {
                    ForEach(Array(model.manifest.pages.enumerated()), id: \.element.id) { index, page in
                        row(index: index, page: page)
                    }
                    .onMove { model.movePage(from: $0, to: $1) }
                    .onDelete { offsets in
                        for index in offsets.sorted(by: >) { model.deletePage(index) }
                    }
                }
            }
            .environment(\.editMode, $editMode)
            .navigationTitle("Pages")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(editMode == .active ? "Finish Reordering" : "Reorder") { withAnimation { editMode = editMode == .active ? .inactive : .active } }
                        .accessibilityIdentifier("pages-reorder")
                }
                ToolbarItem(placement: .confirmationAction) { Button("Done", role: .confirm) { dismiss() }.accessibilityIdentifier("pages-done") }
                ToolbarItem(placement: .primaryAction) {
                    Button { model.addPage(after: model.pageCount - 1) } label: { Label("Add Page", systemImage: "plus") }
                        .accessibilityIdentifier("pages-add")
                }
            }
        }
        .sheet(item: $outlinePage) { page in PageOutlineEditor(model: model, page: page) }
    }

    private var bookmarks: [(offset: Int, element: PageSpec)] {
        Array(model.manifest.pages.enumerated()).filter { $0.element.navigation.isBookmarked }
    }

    private var outline: [NoteOutlineEntry] { NoteDocumentNavigation.outline(in: model.manifest.pages) }

    private func jump(to index: Int) { model.currentPageIndex = index; model.canvas?.scroll(toPage: index); dismiss() }

    private func row(index: Int, page: PageSpec) -> some View {
        let current = index == model.currentPageIndex
        return HStack(spacing: 8) {
            Button { jump(to: index) } label: {
                HStack(spacing: 16) {
                thumbnail(page)
                    .frame(height: 96)
                    .clipShape(.rect(cornerRadius: Radius.thumb))
                    .overlay(RoundedRectangle(cornerRadius: Radius.thumb).strokeBorder(.separator, lineWidth: 0.5))
                    .overlay(RoundedRectangle(cornerRadius: Radius.thumb + 3).stroke(.tint, lineWidth: current ? 2.5 : 0).padding(-3))
                VStack(alignment: .leading, spacing: 3) {
                    Text("Page \(index + 1)")
                    if let title = page.navigation.outlineTitle { Text(title).font(.subheadline).lineLimit(2) }
                    Text(model.catalog.resolvePaper(page.paper.template, embedded: model.manifest.embedded).name)
                        .font(.subheadline).foregroundStyle(.secondary)
                    if current { Text("Current").font(.caption).foregroundStyle(.tint) }
                }
                Spacer()
                if page.navigation.isBookmarked { Image(systemName: "bookmark.fill").foregroundStyle(.tint) }
                }
                .frame(maxWidth: .infinity, minHeight: 96)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("pages-row-\(index + 1)")
            Menu { pageActions(index: index, page: page) } label: {
                Label("Page \(index + 1) Options", systemImage: "ellipsis")
                    .labelStyle(.iconOnly).frame(width: 44, height: 44).contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("pages-options-\(index + 1)")
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
            Button(role: .destructive) { model.deletePage(index) } label: { Label("Delete", systemImage: "trash") }
                .disabled(model.pageCount <= 1)
        }
        .swipeActions(edge: .leading) {
            Button { model.duplicatePage(index) } label: { Label("Duplicate", systemImage: "plus.square.on.square") }
                .tint(.accentColor)
        }
        .contextMenu {
            pageActions(index: index, page: page)
        } preview: {
            thumbnail(page).frame(width: 240)
        }
        .task(id: model.pageRevision(page.id)) {
            let renderer = model.renderer
            let ink = model.drawing(for: page.id)
            thumbnails[page.id] = await Task.detached { renderer.image(for: page, width: 240, ink: ink) }.value
        }
    }

    @ViewBuilder private func pageActions(index: Int, page: PageSpec) -> some View {
        Button { model.togglePageBookmark(page.id) } label: { Label(page.navigation.isBookmarked ? "Remove Bookmark" : "Bookmark Page", systemImage: page.navigation.isBookmarked ? "bookmark.slash" : "bookmark") }
        Button { outlinePage = page } label: { Label("Outline…", systemImage: "list.bullet.indent") }
        Button { model.rotatePageClockwise(page.id) } label: { Label("Rotate Clockwise", systemImage: "rotate.right") }
        Divider()
        Button { model.duplicatePage(index) } label: { Label("Duplicate", systemImage: "plus.square.on.square") }
        Button { model.addPage(after: index - 1) } label: { Label("Insert Page Before", systemImage: "arrow.up.doc") }
        Button { model.addPage(after: index) } label: { Label("Insert Page After", systemImage: "arrow.down.doc") }
        Button { model.movePage(from: [index], to: 0) } label: { Label("Move to Start", systemImage: "arrow.up.to.line") }
        Button { model.movePage(from: [index], to: model.pageCount) } label: { Label("Move to End", systemImage: "arrow.down.to.line") }
        Divider()
        Button(role: .destructive) { model.deletePage(index) } label: { Label("Delete", systemImage: "trash") }.disabled(model.pageCount <= 1)
    }

    @ViewBuilder private func thumbnail(_ page: PageSpec) -> some View {
        if let image = thumbnails[page.id] {
            Image(uiImage: image).resizable().aspectRatio(contentMode: .fit)
        } else {
            Rectangle().fill(.quaternary).aspectRatio(page.size.width / page.size.height, contentMode: .fit)
        }
    }
}
