import SwiftUI
import WebKit

/// Renders an extension screen the engine published (`ui` event): the tree
/// the extension built with Android views, drawn here with native SwiftUI
/// controls — same text, same controls, same structure (the protocol's
/// "only text, controls and structure", like SkyStream's sheet). Every tap,
/// toggle, edit or slide goes back to the engine as a `uiAction`.
///
/// The tree carries no sizes or colours, so the look is the app's own,
/// modelled on CloudStream's dark Material screens: card rows, icon circles,
/// filled buttons, pill tabs. What a node does (tappable, disabled, checked,
/// heading, label) decides both the control and its affordance.
struct ExtensionScreenView: View {
    @EnvironmentObject var theme: ThemeManager
    @ObservedObject private var store = ExtensionStore.shared
    @ObservedObject private var pageCoordinator = ExtensionPageCoordinator.shared

    /// The screen presented (sheet(item:) drives it from RootView).
    let screen: ExtensionUiScreen

    /// Local text of every field, keyed by node id; commits are debounced.
    @State private var fieldTexts: [Int: String] = [:]
    @State private var fieldTasks: [Int: Task<Void, Never>] = [:]

    var body: some View {
        let window = screen.topWindow
        NavigationStack {
            Group {
                if let root = window?.root {
                    ScrollView {
                        render(root)
                            .padding(window?.fullScreen == true ? 0 : 16)
                    }
                } else {
                    Text("The extension shows an empty screen.")
                        .foregroundColor(theme.scheme.grayTextColor)
                }
            }
            .background(theme.scheme.blackBackground)
            .navigationTitle(title(for: window))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if window?.cancelable ?? true {
                    ToolbarItem(placement: .navigationBarTrailing) {
                        Button {
                            Task { await store.closeTopWindow() }
                        } label: {
                            Image(systemName: "xmark")
                                .foregroundColor(theme.scheme.textColor)
                        }
                    }
                }
            }
        }
        .interactiveDismissDisabled(!(window?.cancelable ?? true))
        .environment(\.colorScheme, .dark)
    }

    private func title(for window: ExtensionUiWindow?) -> String {
        if let title = window?.title, !title.isEmpty { return title }
        let path = screen.pluginPath
        let name = store.installed.first { $0.path == path }?.name
        return name ?? URL(fileURLWithPath: path).deletingPathExtension().lastPathComponent
    }

    // MARK: Tree renderer

    /// One node as a native control. Containers recurse; leaves map by kind,
    /// exactly the set the engine's `UiTree` writes. Returns AnyView: the
    /// recursion would otherwise make the opaque type refer to itself.
    private func render(_ node: ExtensionUiNode) -> AnyView {
        switch node.kind {
        case "column":
            return AnyView(columnNode(node))
        case "row":
            return AnyView(rowNode(node))
        case "list":
            return AnyView(listNode(node))
        case "text":
            return AnyView(textNode(node))
        case "button":
            return AnyView(buttonNode(node))
        case "field":
            return AnyView(fieldNode(node))
        case "switch":
            return AnyView(switchNode(node))
        case "checkbox":
            return AnyView(checkNode(node, onIcon: "checkmark.circle.fill", offIcon: "circle"))
        case "radio":
            return AnyView(checkNode(node, onIcon: "record.circle.fill", offIcon: "circle"))
        case "dropdown":
            return AnyView(dropdownNode(node))
        case "slider":
            return AnyView(sliderNode(node))
        case "progress":
            return AnyView(progressNode(node))
        case "iconButton":
            return AnyView(iconButtonNode(node))
        case "image":
            return AnyView(imageNode(node))
        case "page":
            return AnyView(pageNode(node))
        default:
            return AnyView(otherNode(node))
        }
    }

    /// A container the extension can tap (a settings row, a card): the whole
    /// block sends `click`, with a card look when it carries content.
    private func tappableContainer(_ node: ExtensionUiNode, content: some View) -> AnyView {
        let body = content
            .contentShape(Rectangle())
            .padding(node.kind == "row" ? 12 : 10)
            .background(
                RoundedRectangle(cornerRadius: 14)
                    .fill(theme.scheme.grayTextColor.opacity(0.10))
            )
        if node.tappable {
            return AnyView(
                Button {
                    send(node: node, action: "click")
                } label: {
                    body
                }
                .buttonStyle(.plain)
                .opacity(node.enabled ? 1 : 0.4))
        }
        return AnyView(body.opacity(node.enabled ? 1 : 0.4))
    }

    private func columnNode(_ node: ExtensionUiNode) -> AnyView {
        let children = node.children
        // A column holding one heading above plain texts reads as a card's
        // text block: title, then its subtitles in the smaller grey style.
        var styled: [(ExtensionUiNode, Bool)] = []
        var afterHeading = false
        for child in children {
            let isSubtitle = child.kind == "text" && !child.heading && afterHeading
            styled.append((child, isSubtitle))
            afterHeading = child.kind == "text" && child.heading
        }
        let stack = VStack(alignment: .leading, spacing: 8) {
            ForEach(styled, id: \.0.id) { child, subtitle in
                subtitleNode(child, subtitle: subtitle)
            }
        }
        if node.tappable {
            return tappableContainer(node, content: stack)
        }
        return AnyView(stack.opacity(node.enabled ? 1 : 0.4))
    }

    private func rowNode(_ node: ExtensionUiNode) -> AnyView {
        let children = node.children
        // A row of tappable texts (three or more) reads as the tab/chip strip
        // extensions build their filters with: equal chips, no wrapping.
        let chipStrip = children.count >= 3 && children.allSatisfy { $0.kind == "text" && $0.tappable }
        let stack: AnyView
        if chipStrip {
            stack = AnyView(
                HStack(alignment: .center, spacing: 8) {
                    ForEach(children) { chip in chipNode(chip) }
                })
        } else {
            stack = AnyView(
                HStack(alignment: .center, spacing: 12) {
                    ForEach(children) { child in
                        if child.weight != nil {
                            render(child).frame(maxWidth: .infinity, alignment: .leading)
                        } else {
                            render(child)
                        }
                    }
                })
        }
        if node.tappable {
            return tappableContainer(node, content: stack)
        }
        return AnyView(stack.opacity(node.enabled ? 1 : 0.4))
    }

    /// One chip of a tab strip: centered words on a tinted pill.
    private func chipNode(_ node: ExtensionUiNode) -> AnyView {
        AnyView(
            Button {
                send(node: node, action: "click")
            } label: {
                Text(node.words ?? node.label ?? "")
                    .font(.system(size: 14, weight: .semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 9)
                    .padding(.horizontal, 8)
                    .background(
                        RoundedRectangle(cornerRadius: 12)
                            .fill(theme.scheme.accent.opacity(0.16))
                    )
                    .foregroundColor(theme.scheme.accent)
            }
            .buttonStyle(.plain)
            .disabled(!node.enabled)
            .opacity(node.enabled ? 1 : 0.4))
    }

    /// A list (a dialog's single-choice items, a RecyclerView): the tree's
    /// items carry no click of their own — on Android the list's item click
    /// answers for them (`UiActions` routes a tap on a list's item to
    /// `performItemClick`), so every item here taps as one.
    private func listNode(_ node: ExtensionUiNode) -> AnyView {
        AnyView(
            VStack(alignment: .leading, spacing: 8) {
                ForEach(node.children) { item in
                    Button {
                        send(node: item, action: "click")
                    } label: {
                        HStack(spacing: 10) {
                            render(item)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            Image(systemName: "chevron.right")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundColor(theme.scheme.grayTextColor)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(!node.enabled)
                }
            })
    }

    /// Texts: a tap (the extensions build their buttons from TextViews), a
    /// title, a section label, or a subtitle under a heading.
    private func textNode(_ node: ExtensionUiNode) -> AnyView {
        if node.tappable {
            return AnyView(actionText(node))
        }
        return AnyView(plainText(node, subtitle: false))
    }

    private func subtitleNode(_ node: ExtensionUiNode, subtitle: Bool) -> AnyView {
        if node.kind == "text" && !node.tappable {
            return AnyView(plainText(node, subtitle: subtitle))
        }
        return AnyView(render(node))
    }

    /// The words of a tappable text, styled as the extension's button.
    private func actionText(_ node: ExtensionUiNode) -> AnyView {
        AnyView(
            Button {
                send(node: node, action: "click")
            } label: {
                Text(node.words ?? node.label ?? "")
                    .font(.system(size: 15, weight: .semibold))
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .padding(.horizontal, 16)
                    .background(
                        RoundedRectangle(cornerRadius: 14)
                            .fill(theme.scheme.accent.opacity(0.18))
                    )
                    .foregroundColor(theme.scheme.accent)
            }
            .buttonStyle(.plain)
            .disabled(!node.enabled)
            .opacity(node.enabled ? 1 : 0.4))
    }

    private func plainText(_ node: ExtensionUiNode, subtitle: Bool) -> some View {
        let words = node.words ?? ""
        let sectionLabel = isSectionLabel(words)
        let color: Color = (subtitle || sectionLabel) ? theme.scheme.grayTextColor : theme.scheme.textColor
        return Group {
            if node.heading {
                Text(words)
                    .font(.system(size: words.count > 24 ? 20 : 22, weight: .bold))
                    .foregroundColor(theme.scheme.textColor)
            } else if sectionLabel {
                Text(words)
                    .font(.system(size: 12, weight: .semibold))
                    .tracking(1.2)
                    .textCase(.uppercase)
                    .foregroundColor(theme.scheme.grayTextColor)
            } else if subtitle {
                Text(words)
                    .font(.system(size: 13))
                    .foregroundColor(theme.scheme.grayTextColor)
            } else {
                Text(words)
                    .font(.system(size: 15))
                    .foregroundColor(theme.scheme.textColor)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .opacity(node.enabled ? 1 : 0.4)
    }

    /// Short all-caps words the extension used as a section label ("WOW",
    /// "SERVER & API"), not as body text.
    private func isSectionLabel(_ words: String) -> Bool {
        let trimmed = words.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= 26 else { return false }
        let letters = trimmed.unicodeScalars.filter { CharacterSet.letters.contains($0) }
        guard !letters.isEmpty else { return false }
        return letters.allSatisfy { CharacterSet.uppercaseLetters.contains($0) }
    }

    /// A real android Button: the app's filled primary action.
    private func buttonNode(_ node: ExtensionUiNode) -> AnyView {
        AnyView(
            Button {
                send(node: node, action: "click")
            } label: {
                HStack(spacing: 8) {
                    if let label = node.label, node.words == nil || node.words?.isEmpty == true {
                        Image(systemName: iconName(for: label))
                    }
                    Text(node.words ?? node.label ?? "Button")
                        .font(.system(size: 16, weight: .semibold))
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .background(
                    RoundedRectangle(cornerRadius: 14)
                        .fill(theme.scheme.accent.opacity(node.enabled ? 0.85 : 0.35))
                )
                .foregroundColor(.white)
            }
            .buttonStyle(.plain)
            .disabled(!node.enabled))
    }

    /// An EditText, the app's filled field look.
    private func fieldNode(_ node: ExtensionUiNode) -> some View {
        let binding = Binding(
            get: { fieldTexts[node.id] ?? node.text ?? "" },
            set: { newValue in
                fieldTexts[node.id] = newValue
                commitText(node: node, text: newValue)
            }
        )
        return Group {
            if node.input == "password" {
                SecureField(node.hint ?? "", text: binding)
            } else if node.input == "multiline" {
                TextField(node.hint ?? "", text: binding, axis: .vertical)
            } else {
                TextField(node.hint ?? "", text: binding)
                    .onSubmit { send(node: node, action: "submit") }
            }
        }
        .font(.system(size: 15))
        .foregroundColor(theme.scheme.textColor)
        .keyboardType(keyboard(for: node.input))
        .autocapitalization(.none)
        .disableAutocorrection(true)
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 12)
                .fill(theme.scheme.grayTextColor.opacity(0.14))
        )
        .disabled(!node.enabled)
        .opacity(node.enabled ? 1 : 0.4)
    }

    private func switchNode(_ node: ExtensionUiNode) -> AnyView {
        AnyView(
            Toggle(isOn: Binding(
                get: { node.checked ?? false },
                set: { newValue in send(node: node, action: "check", value: newValue) }
            )) {
                if let words = node.words, !words.isEmpty {
                    Text(words).foregroundColor(theme.scheme.textColor)
                }
            }
            .toggleStyle(SwitchToggleStyle(tint: theme.scheme.accent))
            .disabled(!node.enabled)
            .opacity(node.enabled ? 1 : 0.4))
    }

    /// A checkbox or radio: the blue check circle of CloudStream's lists.
    private func checkNode(_ node: ExtensionUiNode, onIcon: String, offIcon: String) -> AnyView {
        let checked = node.checked ?? false
        return AnyView(
            Button {
                send(node: node, action: "check", value: !checked)
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: checked ? onIcon : offIcon)
                        .font(.system(size: 24))
                        .foregroundColor(checked ? theme.scheme.accent : theme.scheme.grayTextColor)
                    if let words = node.words, !words.isEmpty {
                        Text(words)
                            .font(.system(size: 15))
                            .foregroundColor(theme.scheme.textColor)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!node.enabled)
            .opacity(node.enabled ? 1 : 0.4))
    }

    private func dropdownNode(_ node: ExtensionUiNode) -> AnyView {
        AnyView(
            Menu {
                ForEach(Array(node.options.enumerated()), id: \.offset) { index, option in
                    Button(option) {
                        send(node: node, action: "select", value: index)
                    }
                }
            } label: {
                HStack {
                    Text(node.options.indices.contains(node.selected ?? -1)
                         ? node.options[node.selected ?? 0]
                         : (node.words ?? "Choose"))
                        .font(.system(size: 15, weight: .medium))
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.system(size: 11))
                }
                .foregroundColor(theme.scheme.accent)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(
                    RoundedRectangle(cornerRadius: 12)
                        .fill(theme.scheme.accent.opacity(0.14))
                )
            }
            .disabled(!node.enabled)
            .opacity(node.enabled ? 1 : 0.4))
    }

    private func sliderNode(_ node: ExtensionUiNode) -> AnyView {
        AnyView(
            Slider(
                value: Binding(
                    get: { Double(node.value ?? 0) },
                    set: { newValue in send(node: node, action: "slide", value: Int(newValue.rounded())) }
                ),
                in: 0...Double(max(node.max ?? 100, 1))
            )
            .accentColor(theme.scheme.accent)
            .disabled(!node.enabled))
    }

    private func progressNode(_ node: ExtensionUiNode) -> AnyView {
        AnyView(
            Group {
                if node.max != nil, node.max != 0, node.value != nil {
                    ProgressView(value: Double(node.value ?? 0), total: Double(node.max ?? 1))
                        .progressViewStyle(LinearProgressViewStyle(tint: theme.scheme.accent))
                } else {
                    ProgressView()
                        .tint(theme.scheme.accent)
                }
            })
    }

    /// An ImageButton: its label names the icon ("Back", "Search", "Rename",
    /// "Move up"), drawn with the app's tinted circle look.
    private func iconButtonNode(_ node: ExtensionUiNode) -> AnyView {
        AnyView(
            Button {
                send(node: node, action: "click")
            } label: {
                Image(systemName: iconName(for: node.label ?? node.words ?? ""))
                    .font(.system(size: 18, weight: .medium))
                    .foregroundColor(theme.scheme.accent)
                    .padding(10)
                    .background(
                        Circle()
                            .fill(theme.scheme.accent.opacity(0.14))
                    )
            }
            .buttonStyle(.plain)
            .disabled(!node.enabled)
            .opacity(node.enabled ? 1 : 0.4))
    }

    /// An ImageView: the protocol can't carry its drawing, so the app draws a
    /// placeholder — an SF Symbol when the view's content description names
    /// one, else a tinted square. A tappable image (extensions build icon
    /// buttons from ImageViews) clicks.
    private func imageNode(_ node: ExtensionUiNode) -> AnyView {
        let placeholder = iconPlaceholder(node)
        if node.tappable {
            return AnyView(
                Button {
                    send(node: node, action: "click")
                } label: { placeholder }
                .buttonStyle(.plain)
                .disabled(!node.enabled)
                .opacity(node.enabled ? 1 : 0.4))
        }
        return AnyView(placeholder.opacity(node.enabled ? 1 : 0.4))
    }

    private func iconPlaceholder(_ node: ExtensionUiNode) -> some View {
        let name = iconName(for: node.label ?? node.words ?? "")
        let labelled = !(node.label ?? node.words ?? "").isEmpty
        return Group {
            if labelled {
                Image(systemName: name)
                    .font(.system(size: 17, weight: .medium))
                    .foregroundColor(theme.scheme.accent)
                    .padding(11)
                    .background(
                        Circle()
                            .fill(theme.scheme.accent.opacity(0.14))
                    )
            } else {
                Image(systemName: "app.glyph")
                    .font(.system(size: 16))
                    .foregroundColor(theme.scheme.grayTextColor)
                    .frame(width: 40, height: 40)
                    .background(
                        RoundedRectangle(cornerRadius: 10)
                            .fill(theme.scheme.grayTextColor.opacity(0.16))
                    )
            }
        }
    }

    /// The extension's own web view: the page coordinator's browser.
    @ViewBuilder
    private func pageNode(_ node: ExtensionUiNode) -> some View {
        if let page = pageCoordinator.page(in: screen.id, at: node.id) {
            RemotePageView(page: page)
                .frame(minHeight: 320)
                .clipped()
        } else {
            VStack(spacing: 8) {
                ProgressView()
                Text("Loading page…")
                    .font(.system(size: 13))
                    .foregroundColor(theme.scheme.grayTextColor)
            }
            .frame(maxWidth: .infinity, minHeight: 220)
        }
    }

    /// A bare view (a divider, a spacer): keep its tap when it has one, as
    /// the engine's own read does.
    private func otherNode(_ node: ExtensionUiNode) -> AnyView {
        if node.tappable {
            return AnyView(
                Button {
                    send(node: node, action: "click")
                } label: {
                    if let words = node.words, !words.isEmpty {
                        Text(words).foregroundColor(theme.scheme.textColor)
                    } else {
                        Color.clear.frame(width: 40, height: 40)
                    }
                }
                .buttonStyle(.plain)
                .disabled(!node.enabled))
        }
        return AnyView(
            Group {
                if let words = node.words, !words.isEmpty {
                    Text(words).foregroundColor(theme.scheme.textColor)
                }
            })
    }

    /// An SF Symbol for an extension icon, from the words it carries
    /// (content descriptions, button labels).
    private func iconName(for words: String) -> String {
        let text = words.lowercased()
        if text.contains("back") || text.contains("arrow left") || text.contains("up level") { return "chevron.left" }
        if text.contains("move up") || text.contains("arrow up") { return "chevron.up" }
        if text.contains("move down") || text.contains("arrow down") { return "chevron.down" }
        if text.contains("forward") || text.contains("next") { return "chevron.right" }
        if text.contains("rename") || text.contains("pencil") || text.contains("edit") { return "pencil" }
        if text.contains("search") || text.contains("find") { return "magnifyingglass" }
        if text.contains("reload") || text.contains("refresh") || text.contains("retry") { return "arrow.clockwise" }
        if text.contains("close") || text.contains("cancel") || text.contains("dismiss") { return "xmark" }
        if text.contains("reset") { return "arrow.uturn.backward" }
        if text.contains("shown") || text.contains("visible") { return "eye" }
        if text.contains("hidden") || text.contains("hide") { return "eye.slash" }
        if text.contains("save") { return "checkmark" }
        if text.contains("menu") || text.contains("more") || text.contains("dots") { return "ellipsis" }
        if text.contains("delete") || text.contains("trash") || text.contains("remove") { return "trash" }
        if text.contains("add") || text.contains("plus") { return "plus" }
        if text.contains("setting") || text.contains("gear") || text.contains("config") { return "gearshape.fill" }
        if text.contains("web") || text.contains("browser") || text.contains("globe") || text.contains("link") || text.contains("url") || text.contains("host") || text.contains("site") { return "globe" }
        if text.contains("cookie") || text.contains("shield") || text.contains("lock") { return "shield.lefthalf.filled" }
        if text.contains("copy") { return "doc.on.doc" }
        if text.contains("share") || text.contains("external") || text.contains("open in") { return "arrow.up.right.square" }
        if text.contains("home") { return "house" }
        if text.contains("download") { return "arrow.down.circle" }
        if text.contains("play") { return "play.fill" }
        if text.contains("star") || text.contains("favorite") { return "star" }
        if text.contains("info") || text.contains("about") { return "info.circle" }
        if text.contains("help") || text.contains("support") { return "questionmark.circle" }
        if text.contains("filter") { return "line.3.horizontal.decrease" }
        if text.contains("user") || text.contains("account") || text.contains("profile") { return "person" }
        if text.contains("time") || text.contains("schedule") || text.contains("clock") { return "clock" }
        if text.contains("calendar") { return "calendar" }
        if text.contains("check") || text.contains("done") { return "checkmark" }
        return "square.on.square"
    }

    private func keyboard(for input: String?) -> UIKeyboardType {
        switch input {
        case "number": return .numberPad
        case "email": return .emailAddress
        case "url": return .URL
        case "password": return .default
        default: return .default
        }
    }

    /// Text edits go back with a short debounce, as fast typing would flood
    /// the engine with one action per keystroke.
    private func commitText(node: ExtensionUiNode, text: String) {
        fieldTasks[node.id]?.cancel()
        fieldTasks[node.id] = Task {
            try? await Task.sleep(nanoseconds: 350_000_000)
            guard !Task.isCancelled else { return }
            await store.act(node: node.id, action: "text", value: text)
        }
    }

    private func send(node: ExtensionUiNode, action: String, value: Any? = nil) {
        Task { await store.act(node: node.id, action: action, value: value) }
    }
}

/// The coordinator's WKWebView for one extension page, wrapped for SwiftUI.
struct RemotePageView: UIViewRepresentable {
    let page: RemotePage

    func makeUIView(context: Context) -> WKWebView {
        page.webView ?? WKWebView(frame: .zero)
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}
}
