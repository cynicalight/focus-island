import FocusIslandCore
import AppKit
import SwiftUI

struct IslandView: View {
    let state: AppState
    let onToggle: () -> Void
    let onHover: (Bool) -> Void

    var body: some View {
        let layout = state.layout
        let expanded = state.isExpanded
        VStack(spacing: 0) {
            CollapsedBar(state: state)
                .frame(height: layout.barHeight)
                .contentShape(Rectangle())
                .onTapGesture(perform: onToggle)

            if expanded {
                ExpandedContent(state: state)
                    .transition(.blurFade.combined(with: .move(edge: .top)))
            }
        }
        .frame(width: expanded ? layout.expandedWidth : layout.collapsedWidth)
        .clipped()
        .background(
            NotchPanelShape(
                topExtension: expanded ? 14 : 4,
                bottomRadius: expanded ? 24 : (layout.hasNotch ? 12 : 9),
                minHeight: layout.barHeight
            )
            .fill(.black)
        )
        .onHover(perform: onHover)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .animation(expanded ? IslandAnimation.open : IslandAnimation.close, value: expanded)
        .environment(\.colorScheme, .dark)
    }
}

// MARK: - Collapsed bar

private struct CollapsedBar: View {
    let state: AppState

    var body: some View {
        let layout = state.layout
        HStack(spacing: 0) {
            leading
                .padding(.leading, 14)
                .frame(width: layout.hasNotch ? IslandLayout.wingWidth : nil, alignment: .leading)
                .layoutPriority(1)
            if layout.hasNotch {
                Spacer(minLength: layout.notchWidth)
            } else {
                Spacer(minLength: 10)
            }
            trailing
                .padding(.trailing, 14)
                .frame(width: layout.hasNotch ? IslandLayout.wingWidth : nil, alignment: .trailing)
        }
    }

    @ViewBuilder private var leading: some View {
        if state.isExpanded {
            Label {
                Text("待办 \(state.reminders.items.count)")
            } icon: {
                Image(systemName: "checklist")
            }
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(.white)
        } else if let focus = state.focusItem {
            HStack(spacing: 5) {
                Image(systemName: state.pinnedItem != nil ? "scope" : "sparkle.magnifyingglass")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.orange)
                MorphText(focus.title)
            }
        } else {
            HStack(spacing: 5) {
                AppIcon(path: state.activity.bundlePath, size: 15)
                MorphText(state.activity.isEmpty ? "FocusIsland" : state.activity.appName)
            }
        }
    }

    @ViewBuilder private var trailing: some View {
        if state.isExpanded {
            HStack(spacing: 10) {
                Text(state.shortcut.display)
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .foregroundStyle(.white.opacity(0.5))
                Button(action: state.openSettings) {
                    Image(systemName: "gearshape")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.7))
                }
                .buttonStyle(.plain)
                .help("设置")
                .accessibilityLabel("设置")
            }
        } else if state.focusItem != nil {
            HStack(spacing: 5) {
                MorphText(state.activity.appName, font: .system(size: 11), color: .white.opacity(0.6))
                AppIcon(path: state.activity.bundlePath, size: 14)
            }
        } else {
            MorphText(state.activity.detail, font: .system(size: 11), color: .white.opacity(0.6))
        }
    }
}

// MARK: - Expanded content

private struct ExpandedContent: View {
    let state: AppState

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ActivityHeader(state: state)
            DashedLine()
            PermissionHints(state: state)
            TodoList(state: state)
            AddReminderField(state: state)
        }
        .padding(.horizontal, 16)
        .padding(.top, 10)
        .padding(.bottom, 14)
    }
}

private struct ActivityHeader: View {
    let state: AppState

    var body: some View {
        let activity = state.activity
        HStack(alignment: .top, spacing: 10) {
            AppIcon(path: activity.bundlePath, size: 28)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(activity.isEmpty ? "正在识别…" : activity.appName)
                        .font(.system(size: 13, weight: .semibold))
                    Text(state.mode == .ocr ? "OCR" : "窗口")
                        .font(.system(size: 9, weight: .bold))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(.white.opacity(0.12), in: Capsule())
                }
                if !activity.detail.isEmpty {
                    Text(activity.detail)
                        .font(.system(size: 11))
                        .foregroundStyle(.white.opacity(0.6))
                        .lineLimit(2)
                }
                if let matched = state.matchedItem {
                    Label("看起来在做：\(matched.title)", systemImage: "sparkle.magnifyingglass")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.orange)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 0)
        }
        .foregroundStyle(.white)
    }
}

private struct PermissionHints: View {
    let state: AppState

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if state.reminders.access == .denied {
                hint("未获得“提醒事项”完全访问权限", pane: .reminders)
            }
            if !state.accessibilityTrusted {
                hint("授予“辅助功能”权限以读取窗口标题", pane: .accessibility)
            }
            if state.mode == .ocr && !state.screenCaptureGranted {
                hint("OCR 需要“屏幕录制”权限", pane: .screenCapture)
            }
            if state.reminders.tagsUnavailable {
                Button(action: Permissions.requestFullDiskAccess) {
                    Label("读不到标签：把 FocusIsland 拖进“完全磁盘访问权限”列表并打开，再重启 FocusIsland", systemImage: "exclamationmark.triangle.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(.yellow)
                }
                .buttonStyle(.plain)
            }
            if !state.shortcutRegistered {
                Text("快捷键 \(state.shortcut.display) 被其他应用占用，请在设置中重新录制")
                    .font(.system(size: 11))
                    .foregroundStyle(.yellow)
            }
            if let error = state.reminders.lastError {
                Text(error).font(.system(size: 11)).foregroundStyle(.red)
            }
        }
    }

    private func hint(_ text: String, pane: Permissions.Pane) -> some View {
        Button {
            Permissions.open(pane)
        } label: {
            Label(text, systemImage: "exclamationmark.triangle.fill")
                .font(.system(size: 11))
                .foregroundStyle(.yellow)
        }
        .buttonStyle(.plain)
    }
}

private struct TodoList: View {
    let state: AppState
    private static let rowHeight: CGFloat = 42
    /// The row being edited also holds a notes field of up to three lines.
    private static let editRowHeight: CGFloat = 78
    private static let headerHeight: CGFloat = 24
    private static let emptyHeight: CGFloat = 32
    private static let maxListHeight: CGFloat = 330

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var drag: (id: String, offset: CGFloat)?

    /// Where a dragged row would land: `position` among section `section`'s items after the move.
    private struct Drop: Equatable {
        let section: Int
        let position: Int
    }

    /// Content y of each row top and each insertion boundary, for hit-testing a drag.
    private struct Layout {
        struct Slot {
            let drop: Drop
            let y: CGFloat
        }
        var rowTop: [Int: CGFloat] = [:]
        var slots: [Slot] = []
        var height: CGFloat = 0
    }

    var body: some View {
        let reminders = state.reminders
        let items = reminders.items
        if items.isEmpty && (reminders.sectionTags.isEmpty || reminders.access != .granted) {
            Text(reminders.access == .granted ? "没有未完成的提醒事项" : "等待提醒事项授权…")
                .font(.system(size: 12))
                .foregroundStyle(.white.opacity(0.5))
                .frame(maxWidth: .infinity, minHeight: 60)
        } else {
            // Empty sections stay visible so rows can be dragged into them.
            let sections = reminders.sections
            let editing = state.editingID.flatMap { id in items.firstIndex { $0.id == id } }
            let layout = Self.layout(sections, editing: editing)
            let source = drag.flatMap { drag in items.firstIndex { $0.id == drag.id } }
            let from = source.flatMap { source in sections.firstIndex { $0.range.contains(source) } }
            let drop = source.flatMap { dropTarget(from: $0, in: sections, layout: layout) }
            // Inside its own section the other rows slide to make room; across sections a line marks the slot.
            let target = drop.flatMap { $0.section == from ? sections[$0.section].range.lowerBound + $0.position : nil }
            let crossDrop = drop.flatMap { $0.section == from ? nil : $0 }
            let lineY = crossDrop.flatMap { drop in
                sections[drop.section].range.isEmpty ? nil : layout.slots.first { $0.drop == drop }?.y
            }
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(Array(sections.enumerated()), id: \.offset) { sectionIndex, section in
                        let isTarget = crossDrop?.section == sectionIndex
                        if let title = section.title {
                            SectionHeader(title: title, count: section.range.count, isTarget: isTarget)
                                .frame(height: Self.headerHeight)
                        }
                        if section.range.isEmpty {
                            Text("拖到这里")
                                .font(.system(size: 11))
                                .foregroundStyle(.white.opacity(isTarget ? 0.8 : 0.3))
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                                .background(
                                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                                        .strokeBorder(isTarget ? Color.orange : .white.opacity(0.15), style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
                                )
                                .frame(height: Self.emptyHeight)
                        }
                        ForEach(section.range.map { ($0, items[$0]) }, id: \.1.id) { index, item in
                            row(item, index: index, source: source, target: target)
                        }
                    }
                }
                .overlay(alignment: .topLeading) {
                    if let lineY {
                        Capsule()
                            .fill(Color.orange)
                            .frame(height: 2)
                            .padding(.horizontal, 8)
                            .offset(y: lineY - 1)
                    }
                }
            }
            .scrollIndicators(.never)
            .frame(height: min(layout.height, Self.maxListHeight))
            .animation(reduceMotion ? nil : IslandAnimation.reorder, value: drop)
        }
    }

    private func row(_ item: TodoItem, index: Int, source: Int?, target: Int?) -> some View {
        let isDragged = index == source
        return TodoRow(
            item: item,
            // The section markers the island writes are shown as sections, not as notes.
            notes: NoteTags.removing(state.reminders.sectionTags, from: item.notes),
            isPinned: state.pinnedID == item.id,
            isMatched: state.matchedID == item.id,
            isDragged: isDragged,
            isEditing: state.editingID == item.id,
            text: Binding(get: { state.editingText }, set: { state.editingText = $0 }),
            notesText: Binding(get: { state.editingNotes }, set: { state.editingNotes = $0 }),
            onComplete: { state.complete(item) },
            onPin: { state.togglePin(item) },
            onBeginEdit: { state.beginEditing(item) },
            onCommitEdit: { state.commitEditing() }
        )
        .frame(height: state.editingID == item.id ? Self.editRowHeight : Self.rowHeight)
        .offset(y: isDragged ? drag?.offset ?? 0 : shift(index, source: source, target: target))
        .zIndex(isDragged ? 1 : 0)
        // Dragging inside the title field selects text, so an editing row doesn't reorder.
        .gesture(reorderGesture(item.id), including: state.editingID == nil ? .all : .subviews)
    }

    /// `editing`: index of the row being edited, which is taller to fit the notes field.
    private static func layout(_ sections: [TodoSection], editing: Int?) -> Layout {
        var layout = Layout()
        var y: CGFloat = 0
        for (sectionIndex, section) in sections.enumerated() {
            if section.title != nil { y += headerHeight }
            if section.range.isEmpty {
                layout.slots.append(.init(drop: Drop(section: sectionIndex, position: 0), y: y + emptyHeight / 2))
                y += emptyHeight
                continue
            }
            for (position, index) in section.range.enumerated() {
                layout.slots.append(.init(drop: Drop(section: sectionIndex, position: position), y: y))
                layout.rowTop[index] = y
                y += index == editing ? editRowHeight : rowHeight
            }
            layout.slots.append(.init(drop: Drop(section: sectionIndex, position: section.range.count), y: y))
        }
        layout.height = y
        return layout
    }

    /// The insertion boundary nearest the dragged row's leading edge, so a row moves once it has
    /// travelled half a row.
    private func dropTarget(from source: Int, in sections: [TodoSection], layout: Layout) -> Drop? {
        guard let from = sections.firstIndex(where: { $0.range.contains(source) }),
              let top = layout.rowTop[source] else { return nil }
        let offset = drag?.offset ?? 0
        let edge = top + offset + (offset > 0 ? Self.rowHeight : 0)
        guard let nearest = layout.slots.min(by: { abs($0.y - edge) < abs($1.y - edge) })?.drop else { return nil }
        // Boundaries below the dragged row in its own section still count it; it leaves that slot.
        if nearest.section == from, nearest.position > source - sections[from].range.lowerBound {
            return Drop(section: from, position: nearest.position - 1)
        }
        return nearest
    }

    /// Rows between the dragged row and its target slide one slot to make room.
    private func shift(_ index: Int, source: Int?, target: Int?) -> CGFloat {
        guard let source, let target else { return 0 }
        if source < target, index > source, index <= target { return -Self.rowHeight }
        if source > target, index < source, index >= target { return Self.rowHeight }
        return 0
    }

    private func reorderGesture(_ id: String) -> some Gesture {
        DragGesture(minimumDistance: 4)
            .onChanged { value in
                drag = (id, value.translation.height)
            }
            .onEnded { _ in
                let reminders = state.reminders
                let sections = reminders.sections
                guard let source = reminders.items.firstIndex(where: { $0.id == id }),
                      let from = sections.firstIndex(where: { $0.range.contains(source) }),
                      // Rows can't be dragged while one is being edited, so no row is taller.
                      let drop = dropTarget(from: source, in: sections, layout: Self.layout(sections, editing: nil))
                else {
                    drag = nil
                    return
                }
                if drop.section == from {
                    // Rows already sit at their final slots via offsets; swapping data and clearing
                    // offsets in one non-animated transaction keeps them visually still.
                    var transaction = Transaction()
                    transaction.disablesAnimations = true
                    withTransaction(transaction) {
                        reminders.move(id, toSection: drop.section, position: drop.position)
                        drag = nil
                    }
                } else {
                    withAnimation(reduceMotion ? nil : IslandAnimation.reorder) {
                        reminders.move(id, toSection: drop.section, position: drop.position)
                        drag = nil
                    }
                }
            }
    }
}

private struct SectionHeader: View {
    let title: String
    let count: Int
    let isTarget: Bool

    var body: some View {
        HStack(spacing: 6) {
            Text("#" + title)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(isTarget ? Color.orange : .white.opacity(0.7))
            Text("\(count)")
                .font(.system(size: 10, weight: .medium, design: .rounded))
                .foregroundStyle(.white.opacity(0.4))
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 8)
        .frame(maxHeight: .infinity, alignment: .bottom)
        .padding(.bottom, 3)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

private struct TodoRow: View {
    let item: TodoItem
    /// Notes to show, with the island's section markers removed.
    let notes: String?
    let isPinned: Bool
    let isMatched: Bool
    let isDragged: Bool
    let isEditing: Bool
    let text: Binding<String>
    let notesText: Binding<String>
    let onComplete: () -> Void
    let onPin: () -> Void
    let onBeginEdit: () -> Void
    let onCommitEdit: () -> Void

    private enum Field { case title, notes }

    @State private var hovering = false
    @State private var checked = false
    @FocusState private var focus: Field?

    var body: some View {
        HStack(spacing: 10) {
            Button {
                withAnimation(IslandAnimation.micro) { checked = true }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: onComplete)
            } label: {
                Image(systemName: checked ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 16))
                    .foregroundStyle(checked ? Color.orange : item.listColor)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("完成 \(item.title)")

            HStack(spacing: 6) {
                VStack(alignment: .leading, spacing: 2) {
                    if isEditing {
                        editor
                    } else {
                        Text(item.title)
                            .font(.system(size: 13, weight: isPinned ? .semibold : .regular))
                            .foregroundStyle(.white.opacity(checked ? 0.4 : 1))
                            .strikethrough(checked)
                            .lineLimit(1)
                        subtitle
                    }
                }
                Spacer(minLength: 0)
                if isPinned {
                    Image(systemName: "scope").foregroundStyle(.orange)
                } else if isMatched {
                    Image(systemName: "sparkle.magnifyingglass").foregroundStyle(.orange.opacity(0.8))
                } else if hovering && !isDragged && !isEditing {
                    Text("设为当前 · 双击编辑").font(.system(size: 10)).foregroundStyle(.white.opacity(0.5))
                }
            }
            .contentShape(Rectangle())
            // A tap gesture (not a Button) so a drag that ends over the row doesn't toggle the pin.
            // The two-click gesture resolves first, so a double-click never also toggles the pin.
            .onTapGesture(count: 2, perform: onBeginEdit)
            .onTapGesture(perform: onPin)
            .accessibilityElement(children: isEditing ? .contain : .combine)
            .accessibilityAddTraits(.isButton)
            .accessibilityAction(named: isPinned ? "取消当前任务" : "设为当前任务", onPin)
            .accessibilityAction(named: "编辑") { onBeginEdit() }
            .help((isPinned ? "取消“当前任务”" : "设为当前任务") + " · 双击编辑标题和备注")
        }
        .padding(.horizontal, 8)
        .frame(maxHeight: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(.white.opacity(isDragged ? 0.16 : (isPinned ? 0.12 : (hovering ? 0.07 : 0))))
        )
        .shadow(color: .black.opacity(isDragged ? 0.5 : 0), radius: 8, y: 3)
        .onHover { hovering = $0 }
        .animation(IslandAnimation.micro, value: hovering)
        .animation(IslandAnimation.micro, value: isDragged)
    }

    /// Title and notes fields. Return saves, Tab switches field, leaving both fields saves too.
    private var editor: some View {
        VStack(alignment: .leading, spacing: 3) {
            TextField("提醒事项", text: text)
                .font(.system(size: 13, weight: .medium))
                .focused($focus, equals: .title)
                .task { focus = .title }
                .accessibilityLabel("提醒事项标题")
            TextField("备注", text: notesText, axis: .vertical)
                .font(.system(size: 11))
                .lineLimit(1...3)
                .focused($focus, equals: .notes)
                .accessibilityLabel("备注")
        }
        .textFieldStyle(.plain)
        .foregroundStyle(.white)
        .onSubmit(onCommitEdit)
        .onChange(of: focus) { old, new in
            guard old != nil, new == nil else { return }
            onCommitEdit()
        }
        .padding(.horizontal, 5)
        .padding(.vertical, 3)
        .background(.white.opacity(0.16), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
    }

    private var subtitle: some View {
        HStack(spacing: 6) {
            Text(item.listTitle)
            if let due = item.due {
                Text(Self.dueText(due, hasTime: item.dueHasTime))
                    .foregroundStyle(item.isOverdue ? .red : (item.isDueToday ? .orange : .white.opacity(0.5)))
            }
            if let line = Self.oneLine(notes) {
                Text(line)
                    .foregroundStyle(.white.opacity(0.55))
                    .truncationMode(.tail)
                    .help(notes ?? "")
            }
        }
        .font(.system(size: 10))
        .foregroundStyle(.white.opacity(0.45))
        .lineLimit(1)
    }

    /// Notes squeezed to one line for the subtitle; nil when blank.
    private static func oneLine(_ notes: String?) -> String? {
        guard let notes else { return nil }
        let line = notes.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .joined(separator: " · ")
        return line.isEmpty ? nil : line
    }

    private static func dueText(_ date: Date, hasTime: Bool) -> String {
        let cal = Calendar.current
        let time = hasTime ? " " + date.formatted(date: .omitted, time: .shortened) : ""
        if cal.isDateInToday(date) { return "今天" + time }
        if cal.isDateInTomorrow(date) { return "明天" + time }
        if cal.isDateInYesterday(date) { return "昨天" + time }
        return date.formatted(.dateTime.month(.defaultDigits).day()) + time
    }
}

private struct AddReminderField: View {
    let state: AppState
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "plus.circle.fill")
                .foregroundStyle(.white.opacity(focused ? 0.9 : 0.4))
            TextField("添加到提醒事项…", text: $text)
                .textFieldStyle(.plain)
                .font(.system(size: 13))
                .foregroundStyle(.white)
                .focused($focused)
                .onSubmit {
                    state.add(title: text)
                    text = ""
                }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .disabled(state.reminders.access != .granted)
    }
}

// MARK: - Small pieces

private struct DashedLine: View {
    var body: some View {
        GeometryReader { geo in
            Path { p in
                p.move(to: .zero)
                p.addLine(to: CGPoint(x: geo.size.width, y: 0))
            }
            .stroke(.white.opacity(0.15), style: StrokeStyle(lineWidth: 0.5, dash: [4, 3]))
        }
        .frame(height: 0.5)
    }
}

struct AppIcon: View {
    let path: String?
    let size: CGFloat

    @MainActor private static var cache: [String: NSImage] = [:]

    var body: some View {
        if let path {
            Image(nsImage: Self.icon(for: path))
                .resizable()
                .frame(width: size, height: size)
        } else {
            Image(systemName: "app.dashed")
                .font(.system(size: size * 0.8))
                .foregroundStyle(.white.opacity(0.6))
                .frame(width: size, height: size)
        }
    }

    @MainActor private static func icon(for path: String) -> NSImage {
        if let cached = cache[path] { return cached }
        let image = NSWorkspace.shared.icon(forFile: path)
        cache[path] = image
        return image
    }
}
