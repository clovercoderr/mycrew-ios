import CrewKit
import SwiftUI

/// The files the agent edited in this chat, and all files of its project.
struct FilesTab: View {
    @ObservedObject var files: FilesModel
    let project: String?
    @EnvironmentObject private var app: AppModel
    @Environment(\.theme) private var theme

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                choice("Edited", "file-pen", count: files.edited?.count, browses: false)
                choice("Browse", "folder-tree", browses: true)
            }
            .zoomPadding(3)
            .background(theme.card, in: .rect(cornerRadius: Radius.option))
            .overlay { RoundedRectangle(cornerRadius: Radius.option).strokeBorder(theme.border).allowsHitTesting(false) }
            .zoomPadding(EdgeInsets(top: 10, leading: 12, bottom: 6, trailing: 12))
            Group { if files.browses { browse } else { edited } }.zoomFrame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .task { await files.watch() }
    }

    private func choice(_ title: LocalizedStringKey, _ icon: String, count: Int? = nil, browses: Bool) -> some View {
        let isOn = files.browses == browses
        return Button { withAnimation(Motion.tab) { files.browses = browses } } label: {
            HStack(spacing: 6) {
                Icon(icon, 14)
                Text(title).style(.segment)
                if let count, count > 0 { Text(verbatim: "\(count)").style(.segment) }
            }
            .lineLimit(1)
            .foregroundStyle(isOn ? theme.textStrong : theme.muted)
            .zoomPadding(.horizontal, 6)
            .zoomFrame(maxWidth: .infinity, minHeight: 34)
            .background(isOn ? theme.accentSubtle : .clear, in: .rect(cornerRadius: 9 * theme.zoom))
            // The drawing is 40 high, a finger gets a little more.
            .zoomPadding(.vertical, 5).contentShape(.rect).zoomPadding(.vertical, -5)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    // MARK: Edited

    @ViewBuilder private var edited: some View {
        if let list = files.edited {
            if list.isEmpty {
                PanelHint(icon: "file-pen", title: "No files edited in this chat yet", text: Text("Files the agent creates or changes in this chat show up here, newest first."),
                          action: "Browse the project folder") { files.browses = true }
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(list) { file in
                            Button { app.openInPanel(FilePath(path: file.path)) } label: {
                                FileRow(path: file.path, project: project, icon: FilePath(path: file.path).icon, isGone: !file.exists) {
                                    Group {
                                        if !file.exists { Text("Deleted") } else if let date = file.date {
                                            TimelineView(.periodic(from: .now, by: 30)) { _ in Text(date, format: .relative(presentation: .numeric, unitsStyle: .narrow)) }
                                        }
                                    }
                                    .style(.row).foregroundStyle(theme.muted).fixedSize()
                                }
                            }
                            .buttonStyle(RowButton(radius: 0))
                            .disabled(!file.exists)
                            .accessibilityIdentifier("edited file")
                        }
                    }
                }
            }
        } else { PanelWait(hasFailed: files.editedFailed) { Task { await files.readEdited() } } }
    }

    // MARK: Browse

    @ViewBuilder private var browse: some View {
        if let project {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: 6) {
                        Icon("folder-open", 14)
                        Text(verbatim: (project as NSString).lastPathComponent).style(.note).lineLimit(1)
                    }
                    .foregroundStyle(theme.muted)
                    .zoomPadding(.horizontal, 14).zoomPadding(.vertical, 4)
                    .accessibilityElement(children: .combine)
                    .accessibilityAddTraits(.isHeader)
                    ForEach(files.rows(in: project)) { row($0, project) }
                }
            }
            .refreshable { await files.browse(project) }
            .task(id: "\(project) \(app.isConnected)") { if app.canAct { await files.browse(project) } }
        } else { PanelHint(icon: "file-text", title: "No project directory is set for this chat") }
    }

    @ViewBuilder private func row(_ row: FilesModel.Row, _ project: String) -> some View {
        switch row.kind {
        case .loading: ProgressView().controlSize(.small).zoomFrame(maxWidth: .infinity, minHeight: Size.tap)
        case .failed:
            HStack {
                Text("Couldn't load this").style(.note).foregroundStyle(theme.muted)
                Button("Try again") { Task { await files.browse(project) } }.buttonStyle(CrewButton(.text))
            }
            .zoomFrame(maxWidth: .infinity)
        case .folder(let isOpen):
            Button { withAnimation(Motion.fold) { files.toggle(folder: row.id, of: project) } } label: { line(row, chevron: isOpen ? "chevron-down" : "chevron-right", "folder") }
                .buttonStyle(RowButton(radius: 0))
                .accessibilityValue(isOpen ? Text("Expanded") : Text("Collapsed"))
        case .file:
            Button { app.openInPanel(FilePath(path: project + "/" + row.id)) } label: { line(row, chevron: nil, FilePath(path: row.name).icon) }
                .buttonStyle(RowButton(radius: 0))
        }
    }

    private func line(_ row: FilesModel.Row, chevron: String?, _ icon: String) -> some View {
        HStack(spacing: 8) {
            Group { if let chevron { Icon(chevron, 14) } else { Color.clear } }.foregroundStyle(theme.mutedStrong).zoomFrame(width: 14, height: 14)
            Icon(icon, 16).foregroundStyle(theme.muted)
            Text(verbatim: row.name).style(.fileName).foregroundStyle(theme.text).lineLimit(1).truncationMode(.middle)
            Spacer(minLength: 0)
        }
        .zoomPadding(.leading, 14 + 18 * CGFloat(min(row.level, 8))).zoomPadding(.trailing, 14)
        .zoomFrame(minHeight: Size.tap)
        .overlay(alignment: .bottom) { theme.border.zoomFrame(height: 1) }
        .contentShape(.rect)
    }
}

// MARK: Changes

/// The same files with the lines that changed. One stands open at a time.
struct ChangesTab: View {
    @ObservedObject var files: FilesModel
    let project: String?
    @Environment(\.theme) private var theme

    var body: some View {
        Group {
            if let list = files.edited {
                if list.isEmpty { PanelHint(icon: "file-diff", title: "No changes yet", text: Text("Changes to files in this chat show up here.")) } else {
                    ScrollView { LazyVStack(spacing: 0) { ForEach(list) { row($0) } } }
                }
            } else { PanelWait(hasFailed: files.editedFailed) { Task { await files.readEdited() } } }
        }
        .zoomFrame(maxWidth: .infinity, maxHeight: .infinity)
        .task { await files.watch() }
    }

    private func row(_ file: EditedFile) -> some View {
        let isOpen = files.openChange == file.path, change = files.changes[file]
        return VStack(spacing: 0) {
            Button { withAnimation(Motion.fold) { files.toggle(file) } } label: {
                FileRow(path: file.path, project: project, icon: "file-diff", isGone: !file.exists, saysName: !hasLines(change)) {
                    HStack(spacing: 8) {
                        if case .lines(let change) = change { counts(change) }
                        Icon(isOpen ? "chevron-up" : "chevron-down", 14).foregroundStyle(theme.mutedStrong)
                    }
                }
            }
            .buttonStyle(RowButton(radius: 0))
            .accessibilityValue(isOpen ? Text("Expanded") : Text("Collapsed"))
            .accessibilityIdentifier("changed file")
            if isOpen {
                VStack(spacing: 0) {
                    switch change {
                    case .lines(let change): DiffLines(lines: change.lines).background(theme.card)
                    case .hidden: Text("This change can't be shown").style(.note).foregroundStyle(theme.muted).zoomPadding(12)
                    case .loading, nil: ProgressView().controlSize(.small).zoomPadding(12)
                    }
                    theme.border.zoomFrame(height: 1)
                }
                .transition(.opacity)
            }
        }
        .task(id: file) { await files.read(file) }
    }

    private func hasLines(_ change: FilesModel.Change?) -> Bool { if case .lines = change { true } else { false } }

    private func counts(_ change: FileChange) -> some View {
        HStack(spacing: 6) {
            if change.removed > 0 { Text(verbatim: "-\(change.removed)").foregroundStyle(theme.dangerText) }
            if change.added > 0 { Text(verbatim: "+\(change.added)").foregroundStyle(theme.diffAddText) }
        }
        .style(.code)
        .fixedSize()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("\(change.name), \(change.removed) lines removed, \(change.added) added"))
    }
}

// MARK: Parts

private struct FileRow<End: View>: View {
    let path: String
    let project: String?
    let icon: String
    let isGone: Bool
    /// False when the numbers at the end already say it.
    var saysName = true
    @ViewBuilder let end: End
    @Environment(\.theme) private var theme

    /// Below the project, as short as it goes.
    private var folder: String {
        let folder = (path as NSString).deletingLastPathComponent
        guard let project else { return folder }
        return folder == project ? "" : folder.hasPrefix(project + "/") ? String(folder.dropFirst(project.count + 1)) : folder
    }

    var body: some View {
        HStack(spacing: 10) {
            Icon(icon, 16).foregroundStyle(theme.muted)
            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: (path as NSString).lastPathComponent).style(.fileName).strikethrough(isGone).foregroundStyle(isGone ? theme.muted : theme.text).truncationMode(.middle).accessibilityHidden(!saysName)
                if !folder.isEmpty { Text(verbatim: folder).style(.fileFolder).foregroundStyle(theme.muted).truncationMode(.head) }
            }
            .lineLimit(1)
            Spacer(minLength: 0)
            end
        }
        .zoomPadding(.horizontal, 14).zoomPadding(.vertical, 8)
        .zoomFrame(minHeight: 52)
        .overlay(alignment: .bottom) { theme.border.zoomFrame(height: 1) }
        .contentShape(.rect)
    }
}

/// Three rows without words after a moment, or that it failed.
private struct PanelWait: View {
    let hasFailed: Bool
    let again: () -> Void

    var body: some View {
        if hasFailed { PanelHint(icon: "circle-alert", title: "Couldn't load this", action: "Try again", act: again) } else {
            LoadingRows(height: 52, count: 3)
        }
    }
}

extension FilePath {
    /// Code has its own icon.
    var icon: String {
        let words: Set<String> = ["txt", "log", "csv", "rtf", ""]
        return kind == .text && !words.contains((path as NSString).pathExtension.lowercased()) ? "file-code" : "file-text"
    }
}
