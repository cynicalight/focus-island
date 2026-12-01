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
    private static let maxListHeight: CGFloat = 330

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var drag: (id: String, offset: CGFloat)?

    var body: some View {
        let items = state.reminders.items
        if items.isEmpty {
            Text(state.reminders.access == .granted ? "没有未完成的提醒事项" : "等待提醒事项授权…")
                .font(.system(size: 12))
                .foregroundStyle(.white.opacity(0.5))
                .frame(maxWidth: .infinity, minHeight: 60)
        } else {
            let source = drag.flatMap { drag in items.firstIndex { $0.id == drag.id } }
            let target = source.map { targetIndex(from: $0, count: items.count) }
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                        let isDragged = index == source
                        TodoRow(
                            item: item,
                            isPinned: state.pinnedID == item.id,
                            isMatched: state.matchedID == item.id,
                            isDragged: isDragged,
                            onComplete: { state.complete(item) },
                            onPin: { state.togglePin(item) }
                        )
                        .frame(height: Self.rowHeight)
                        .offset(y: isDragged ? drag?.offset ?? 0 : shift(index, source: source, target: target))
                        .zIndex(isDragged ? 1 : 0)
                        .gesture(reorderGesture(item.id))
                    }
                }
            }
            .scrollIndicators(.never)
            .frame(height: min(CGFloat(items.count) * Self.rowHeight, Self.maxListHeight))
            .animation(reduceMotion ? nil : IslandAnimation.reorder, value: target)
        }
    }

    /// Slot the dragged row would land in, from how many row heights it has travelled.
    private func targetIndex(from source: Int, count: Int) -> Int {
        let moved = Int(((drag?.offset ?? 0) / Self.rowHeight).rounded())
        return min(max(source + moved, 0), count - 1)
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
                let items = state.reminders.items
                guard let source = items.firstIndex(where: { $0.id == id }) else {
                    drag = nil
                    return
                }
                let target = targetIndex(from: source, count: items.count)
                // Rows already sit at their final slots via offsets; swapping data and clearing
                // offsets in one non-animated transaction keeps them visually still.
                var transaction = Transaction()
                transaction.disablesAnimations = true
                withTransaction(transaction) {
                    state.reminders.move(id, to: target)
                    drag = nil
                }
            }
    }
}

private struct TodoRow: View {
    let item: TodoItem
    let isPinned: Bool
    let isMatched: Bool
    let isDragged: Bool
    let onComplete: () -> Void
    let onPin: () -> Void

    @State private var hovering = false
    @State private var checked = false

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
                    Text(item.title)
                        .font(.system(size: 13, weight: isPinned ? .semibold : .regular))
                        .foregroundStyle(.white.opacity(checked ? 0.4 : 1))
                        .strikethrough(checked)
                        .lineLimit(1)
                    subtitle
                }
                Spacer(minLength: 0)
                if isPinned {
                    Image(systemName: "scope").foregroundStyle(.orange)
                } else if isMatched {
                    Image(systemName: "sparkle.magnifyingglass").foregroundStyle(.orange.opacity(0.8))
                } else if hovering && !isDragged {
                    Text("设为当前").font(.system(size: 10)).foregroundStyle(.white.opacity(0.5))
                }
            }
            .contentShape(Rectangle())
            // A tap gesture (not a Button) so a drag that ends over the row doesn't toggle the pin.
            .onTapGesture(perform: onPin)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isButton)
            .accessibilityAction(named: isPinned ? "取消当前任务" : "设为当前任务", onPin)
            .help(isPinned ? "取消“当前任务”" : "设为当前任务")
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

    private var subtitle: some View {
        HStack(spacing: 6) {
            Text(item.listTitle)
            if let due = item.due {
                Text(Self.dueText(due, hasTime: item.dueHasTime))
                    .foregroundStyle(item.isOverdue ? .red : (item.isDueToday ? .orange : .white.opacity(0.5)))
            }
        }
        .font(.system(size: 10))
        .foregroundStyle(.white.opacity(0.45))
        .lineLimit(1)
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
