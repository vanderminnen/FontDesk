import AppKit
import SwiftUI

/// Lets the user drag the edges of the sheet that hosts this view to change
/// its size. It also sets the size the sheet opens with.
struct ResizableSheetWindow: NSViewRepresentable {
    let initialSize: NSSize
    let minSize: NSSize

    func makeNSView(context: Context) -> SheetWindowProbe {
        SheetWindowProbe(initialSize: initialSize, minSize: minSize)
    }

    func updateNSView(_ nsView: SheetWindowProbe, context: Context) {}
}

final class SheetWindowProbe: NSView {
    private let initialSize: NSSize
    private let minSize: NSSize
    private var didConfigure = false
    private var didSetInitialSize = false
    private var maskObservation: NSKeyValueObservation?
    private var minSizeObservation: NSKeyValueObservation?
    private var resizeObserver: NSObjectProtocol?

    deinit {
        if let resizeObserver {
            NotificationCenter.default.removeObserver(resizeObserver)
        }
    }

    init(initialSize: NSSize, minSize: NSSize) {
        self.initialSize = initialSize
        self.minSize = minSize
        super.init(frame: .zero)
    }

    required init?(coder: NSCoder) {
        nil
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard let window, !didConfigure else { return }
        didConfigure = true
        DispatchQueue.main.async { [weak self] in
            guard let self, let window = self.window else { return }
            self.configure(window)
            // SwiftUI sets the window back to a fixed size when it updates the
            // sheet. Add the resizable style again each time that happens.
            self.maskObservation = window.observe(\.styleMask, options: [.new]) { [weak self, weak window] _, _ in
                guard let self, let window, !window.styleMask.contains(.resizable) else { return }
                DispatchQueue.main.async { [weak self, weak window] in
                    guard let self, let window else { return }
                    self.configure(window)
                }
            }
            self.minSizeObservation = window.observe(\.minSize, options: [.new]) { [weak self, weak window] _, change in
                guard let self, let window, change.newValue != self.minSize else { return }
                DispatchQueue.main.async { [weak self, weak window] in
                    guard let self, let window else { return }
                    self.configure(window)
                }
            }
            self.resizeObserver = NotificationCenter.default.addObserver(
                forName: NSWindow.didResizeNotification,
                object: window,
                queue: .main
            ) { [weak self, weak window] _ in
                guard let self, let window else { return }
                self.clampToMinSize(window)
            }
        }
    }

    private func configure(_ window: NSWindow) {
        if !window.styleMask.contains(.resizable) {
            window.styleMask.insert(.resizable)
        }
        window.minSize = minSize
        if !didSetInitialSize {
            didSetInitialSize = true
            window.setContentSize(initialSize)
        }
    }

    /// A sheet changes size around its center. If SwiftUI clears the minimum
    /// size, grow the sheet back to the minimum after a resize.
    private func clampToMinSize(_ window: NSWindow) {
        let size = window.frame.size
        guard size.width < minSize.width || size.height < minSize.height else { return }
        let target = NSSize(width: max(size.width, minSize.width), height: max(size.height, minSize.height))
        var frame = window.frame
        frame.origin.x -= (target.width - size.width) / 2
        frame.origin.y -= (target.height - size.height) / 2
        frame.size = target
        window.setFrame(frame, display: true)
    }
}

// MARK: - Subviews

struct FontRow: View {
    let family: FontFamily
    let isInCurrentSet: Bool
    var isGoogleFont: Bool = false

    var body: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(family.name)
                    .font(.custom(family.regularFaceName, size: 15))
                    .lineLimit(1)
                Text("\(family.stylesText) · \(family.source.label)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            if family.source == .adobe {
                Image(systemName: "cloud.fill")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .help("Adobe Fonts")
            }
            if isGoogleFont {
                Image(systemName: "globe")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .help("Google Fonts")
            }
            if isInCurrentSet {
                Image(systemName: "folder.fill")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .help("In this font set")
            }
        }
        .padding(.vertical, 3)
        .contentShape(Rectangle())
        .help(FontLocationText.tooltip(for: family.urls))
        .draggable(FontDropPayload(familyNames: [family.name]))
    }
}

/// Row for a font in a set that is turned off. Its files are kept by FontDesk
/// and come back when the set is activated again.
struct InactiveFontRow: View {
    let name: String

    var body: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(name)
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Text("Inactive · activate the set to use this font")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            Image(systemName: "bolt.slash")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 3)
        .help("This font is turned off. Activate the set to turn it on again.")
        .draggable(FontDropPayload(familyNames: [name]))
    }
}

struct SetEditorSheet: View {
    let title: String
    let confirmLabel: String
    @Binding var name: String
    let onConfirm: () -> Void

    @Environment(\.dismiss) private var dismiss
    @FocusState private var isFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(title)
                .font(.headline)
            TextField("Set name", text: $name)
                .textFieldStyle(.roundedBorder)
                .focused($isFocused)
                .onSubmit { submit() }
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button(confirmLabel) { submit() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(20)
        .frame(width: 340)
        .onAppear { isFocused = true }
    }

    private func submit() {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        onConfirm()
        dismiss()
    }
}

struct FolderFontRow: View {
    let font: FolderFont

    var body: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(font.family)
                    .font(font.regularFace?.fontSource.swiftUIFont(size: 15) ?? .body)
                    .lineLimit(1)
                Text(font.stylesText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            if font.isAdobeManaged {
                Image(systemName: "cloud.fill")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .help("Adobe Fonts file")
            }
        }
        .padding(.vertical, 3)
        .contentShape(Rectangle())
        .help(FontLocationText.tooltip(for: font.fileURLs))
        .draggable(FontDropPayload(familyNames: [font.family], fileURLs: font.isAdobeManaged ? [] : font.fileURLs))
    }
}

struct ServerConnectSheet: View {
    @Binding var address: String
    let waiting: Bool
    let message: String?
    let onCancel: () -> Void
    let onConnect: () -> Void

    @FocusState private var isFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Connect to Server")
                .font(.headline)
            Text("Enter the address of a file server, for example smb://server-name/share-name. If you saved a login for this server on the Dashboard, FontDesk connects with it. Otherwise macOS opens a sign-in window. When the server connects, FontDesk adds its folder and scans it for fonts.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            TextField("smb://server/share", text: $address)
                .textFieldStyle(.roundedBorder)
                .focused($isFocused)
                .disabled(waiting)
                .onSubmit {
                    if !waiting { onConnect() }
                }
            if let message {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    if waiting {
                        ProgressView()
                            .controlSize(.small)
                    }
                    Text(message)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            HStack {
                Spacer()
                Button("Cancel") { onCancel() }
                    .keyboardShortcut(.cancelAction)
                Button("Connect") { onConnect() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(waiting || address.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(20)
        .frame(width: 430)
        .onAppear { isFocused = true }
    }
}

/// Sidebar card at the bottom of the list, used for Adobe Creative Cloud and
/// Google Fonts. It shows a short status, one or two buttons and a note.
struct SidebarServiceSection: View {
    struct Action {
        let title: String
        let help: String
        let run: () -> Void
    }

    let title: String
    let icon: String
    let status: String
    let actions: [Action]
    let caption: String

    var body: some View {
        Section {
            VStack(alignment: .leading, spacing: 7) {
                Text(status)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(actions.indices, id: \.self) { index in
                        Button(actions[index].title) { actions[index].run() }
                            .help(actions[index].help)
                    }
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                Text(caption)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(4)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.vertical, 2)
        } header: {
            Label(title, systemImage: icon)
        }
    }
}
