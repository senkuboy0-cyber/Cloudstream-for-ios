import SwiftUI
import WebKit

/// Renders an extension screen the engine published (`ui` event): the tree
/// the extension built with Android views, drawn here with native SwiftUI
/// controls — same text, same controls, same structure (the protocol's
/// "only text, controls, structure", like SkyStream's sheet). Every tap,
/// toggle, edit or slide goes back to the engine as a `uiAction`.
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
                            .padding(16)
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
        let disabled = !node.enabled
        switch node.kind {
        case "column":
            return AnyView(
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(node.children) { render($0) }
                })
        case "row":
            return AnyView(
                HStack(alignment: .center, spacing: 10) {
                    ForEach(node.children) { child in
                        if child.weight != nil {
                            render(child).frame(maxWidth: .infinity, alignment: .leading)
                        } else {
                            render(child)
                        }
                    }
                })
        case "list":
            return AnyView(
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(node.children) { render($0) }
                })
        case "text":
            return AnyView(textNode(node))
        case "button":
            return AnyView(
                Button {
                    send(node: node, action: "click")
                } label: {
                    Text(node.words ?? "Button")
                        .font(.system(size: 16, weight: .semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(theme.scheme.accent.opacity(0.16))
                        .foregroundColor(theme.scheme.accent)
                        .cornerRadius(12)
                }
                .disabled(disabled))
        case "field":
            return AnyView(fieldNode(node))
        case "switch":
            return AnyView(
                Toggle(isOn: Binding(
                    get: { node.checked ?? false },
                    set: { newValue in send(node: node, action: "check", value: newValue) }
                )) {
                    if let words = node.words {
                        Text(words).foregroundColor(theme.scheme.textColor)
                    }
                }
                .disabled(disabled))
        case "checkbox":
            return AnyView(toggleNode(node, onIcon: "checkmark.square.fill", offIcon: "square"))
        case "radio":
            return AnyView(toggleNode(node, onIcon: "record.circle.fill", offIcon: "circle"))
        case "dropdown":
            return AnyView(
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
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.system(size: 11))
                    }
                    .foregroundColor(theme.scheme.textColor)
                }
                .disabled(disabled))
        case "slider":
            return AnyView(
                Slider(
                    value: Binding(
                        get: { Double(node.value ?? 0) },
                        set: { newValue in send(node: node, action: "slide", value: Int(newValue.rounded())) }
                    ),
                    in: 0...Double(max(node.max ?? 100, 1))
                )
                .disabled(disabled))
        case "progress":
            return AnyView(
                Group {
                    if node.max != nil, node.max != 0, node.value != nil {
                        ProgressView(value: Double(node.value ?? 0), total: Double(node.max ?? 1))
                    } else {
                        ProgressView()
                    }
                })
        case "iconButton":
            return AnyView(
                Button {
                    send(node: node, action: "click")
                } label: {
                    Image(systemName: iconName(for: node))
                        .foregroundColor(theme.scheme.textColor)
                        .padding(8)
                }
                .disabled(disabled))
        case "image":
            return AnyView(
                ZStack {
                    RoundedRectangle(cornerRadius: 8)
                        .fill(theme.scheme.grayTextColor.opacity(0.15))
                    if let words = node.words {
                        Text(words)
                            .font(.system(size: 11))
                            .foregroundColor(theme.scheme.grayTextColor)
                            .multilineTextAlignment(.center)
                            .padding(4)
                    }
                }
                .frame(width: 56, height: 56))
        case "page":
            return AnyView(pageNode(node))
        default:
            // A bare view: keep nothing for it, like the engine's own read.
            return AnyView(
                Group {
                    if node.tappable {
                        Button { send(node: node, action: "click") } label: {
                            if let words = node.words {
                                Text(words).foregroundColor(theme.scheme.textColor)
                            }
                        }
                        .disabled(disabled)
                    } else if let words = node.words {
                        Text(words).foregroundColor(theme.scheme.textColor)
                    }
                })
        }
    }

    private func textNode(_ node: ExtensionUiNode) -> some View {
        Group {
            if node.heading {
                Text(node.words ?? "")
                    .font(.system(size: 20, weight: .bold))
            } else {
                Text(node.words ?? "")
                    .font(.system(size: 15))
            }
        }
        .foregroundColor(theme.scheme.textColor)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func toggleNode(_ node: ExtensionUiNode, onIcon: String, offIcon: String) -> some View {
        Button {
            send(node: node, action: "check", value: !(node.checked ?? false))
        } label: {
            HStack(spacing: 10) {
                Image(systemName: (node.checked ?? false) ? onIcon : offIcon)
                    .foregroundColor(theme.scheme.accent)
                if let words = node.words {
                    Text(words).foregroundColor(theme.scheme.textColor)
                }
            }
        }
        .disabled(!node.enabled)
    }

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
        .keyboardType(keyboard(for: node.input))
        .autocapitalization(.none)
        .disableAutocorrection(true)
        .padding(10)
        .background(theme.scheme.grayTextColor.opacity(0.12))
        .cornerRadius(8)
        .disabled(!node.enabled)
    }

    /// The extension's own web view: the page coordinator's browser.
    @ViewBuilder
    private func pageNode(_ node: ExtensionUiNode) -> some View {
        if let page = pageCoordinator.page(in: screen.id, at: node.id) {
            RemotePageView(page: page)
        } else {
            VStack(spacing: 8) {
                ProgressView()
                Text("Loading page…")
                    .font(.system(size: 13))
                    .foregroundColor(theme.scheme.grayTextColor)
            }
            .frame(maxWidth: .infinity, minHeight: 160)
        }
    }

    private func iconName(for node: ExtensionUiNode) -> String {
        let words = (node.label ?? node.text ?? "").lowercased()
        if words.contains("back") || words.contains("arrow") { return "chevron.left" }
        if words.contains("menu") || words.contains("more") || words.contains("dots") { return "ellipsis" }
        if words.contains("close") || words.contains("cancel") { return "xmark" }
        if words.contains("search") { return "magnifyingglass" }
        return "circle.fill"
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
