import AppKit
import CoreText
import SwiftUI

/// Where preview text gets its font from: an installed font by PostScript name,
/// or a font file read straight from disk (no installation needed).
enum PreviewFontSource {
    case named(String)
    case file(CTFontDescriptor)

    func nsFont(size: CGFloat) -> NSFont {
        switch self {
        case .named(let name):
            return NSFont(name: name, size: size) ?? NSFont.systemFont(ofSize: size)
        case .file(let descriptor):
            let ctFont = CTFontCreateWithFontDescriptor(descriptor, size, nil)
            return unsafeBitCast(ctFont, to: NSFont.self)
        }
    }

    func swiftUIFont(size: CGFloat) -> Font {
        switch self {
        case .named(let name):
            return .custom(name, size: size)
        case .file(let descriptor):
            return Font(CTFontCreateWithFontDescriptor(descriptor, size, nil))
        }
    }
}

/// An editable preview box that shows typed text in the chosen font.
/// It wraps an NSTextView so spell checking, autocorrect and smart quotes
/// stay off while you try out a typeface.
struct FontPreviewEditor: NSViewRepresentable {
    @Binding var text: String
    let fontSource: PreviewFontSource
    let fontSize: CGFloat

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSTextView.scrollableTextView()
        scrollView.drawsBackground = false
        scrollView.borderType = .noBorder
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true

        guard let textView = scrollView.documentView as? NSTextView else { return scrollView }
        configure(textView)
        textView.delegate = context.coordinator
        textView.string = text
        applyFont(to: textView)
        context.coordinator.observe(textStorage: textView.textStorage)
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        guard let textView = scrollView.documentView as? NSTextView else { return }
        context.coordinator.parent = self

        if textView.string != text {
            let selected = textView.selectedRange()
            textView.string = text
            let length = (text as NSString).length
            textView.setSelectedRange(NSRange(location: min(selected.location, length), length: 0))
            applyFont(to: textView)
            return
        }

        let desired = previewFont(size: fontSize)
        let current = textView.font
        if current?.fontName != desired.fontName || current?.pointSize != desired.pointSize {
            applyFont(to: textView)
        }
    }

    func dismantleNSView(_ nsView: NSScrollView, coordinator: Coordinator) {
        coordinator.stopObserving()
    }

    private func configure(_ textView: NSTextView) {
        textView.isEditable = true
        textView.isSelectable = true
        textView.isRichText = false
        textView.importsGraphics = false
        textView.allowsUndo = true
        textView.drawsBackground = false
        textView.backgroundColor = .clear
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.isAutomaticSpellingCorrectionEnabled = false
        textView.isContinuousSpellCheckingEnabled = false
        textView.isGrammarCheckingEnabled = false
        textView.isAutomaticLinkDetectionEnabled = false
        textView.isAutomaticDataDetectionEnabled = false
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.minSize = NSSize(width: 0, height: 0)
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.textContainer?.widthTracksTextView = true
        textView.textContainer?.lineFragmentPadding = 0
        textView.textContainerInset = NSSize(width: 18, height: 16)
    }

    private func previewFont(size: CGFloat) -> NSFont {
        fontSource.nsFont(size: size)
    }

    private func applyFont(to textView: NSTextView) {
        let font = previewFont(size: fontSize)
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = max(2, fontSize * 0.12)
        let attributes: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: NSColor.labelColor,
            .paragraphStyle: paragraph
        ]

        textView.font = font
        textView.typingAttributes = attributes
        textView.insertionPointColor = .controlAccentColor

        if let storage = textView.textStorage, storage.length > 0 {
            storage.beginEditing()
            storage.setAttributes(attributes, range: NSRange(location: 0, length: storage.length))
            storage.endEditing()
        }
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: FontPreviewEditor
        private var storageObserver: NSObjectProtocol?

        init(_ parent: FontPreviewEditor) {
            self.parent = parent
        }

        deinit {
            stopObserving()
        }

        /// Undo and redo change the text storage without sending a text-change
        /// notification, so watch the storage as well to keep the shared text
        /// and the other window in sync.
        func observe(textStorage: NSTextStorage?) {
            stopObserving()
            guard let textStorage else { return }
            storageObserver = NotificationCenter.default.addObserver(
                forName: NSTextStorage.didProcessEditingNotification,
                object: textStorage,
                queue: .main
            ) { [weak self, weak textStorage] _ in
                guard let self, let textStorage else { return }
                self.sync(text: textStorage.string)
            }
        }

        func stopObserving() {
            if let storageObserver {
                NotificationCenter.default.removeObserver(storageObserver)
                self.storageObserver = nil
            }
        }

        private func sync(text: String) {
            if parent.text != text {
                parent.text = text
            }
        }

        func textDidChange(_ notification: Notification) {
            guard let textView = notification.object as? NSTextView else { return }
            sync(text: textView.string)
        }
    }
}

/// The large editable preview box with a placeholder. Used in the main window
/// and in the separate preview window.
struct FontPreviewBox: View {
    @Binding var text: String
    let fontSource: PreviewFontSource
    let fontSize: CGFloat
    let placeholder: String

    var body: some View {
        ZStack(alignment: .topLeading) {
            if text.isEmpty {
                Text(placeholder)
                    .font(.system(size: 15))
                    .foregroundStyle(.tertiary)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 16)
                    .allowsHitTesting(false)
            }
            FontPreviewEditor(text: $text, fontSource: fontSource, fontSize: fontSize)
                .accessibilityLabel("Preview text")
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color(nsColor: .controlBackgroundColor)))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(.quaternary))
    }
}

/// Sample-text button, size slider and size read-out, shared by the detail
/// pane and the separate preview window.
struct PreviewControls: View {
    @EnvironmentObject private var preview: PreviewModel
    var sampleTitle: String = "Sample"
    var sliderWidth: CGFloat = 110

    var body: some View {
        Button {
            preview.useSampleText()
        } label: {
            Label(sampleTitle, systemImage: "arrow.counterclockwise")
        }
        .controlSize(.small)
        .fixedSize()
        .disabled(preview.text == PreviewModel.sampleText)
        .help("Put back the sample sentence")
        Image(systemName: "textformat.size")
            .foregroundStyle(.secondary)
            .help("Preview size")
        Slider(value: $preview.size, in: PreviewModel.minSize...PreviewModel.maxSize)
            .frame(width: sliderWidth)
            .help("Preview size")
        Text("\(Int(preview.size)) pt")
            .font(.caption.monospacedDigit())
            .foregroundStyle(.secondary)
            .frame(width: 40, alignment: .trailing)
    }
}

/// Small capsule that shows where a font comes from.
struct SourceBadge: View {
    let label: String
    let icon: String

    init(label: String, icon: String) {
        self.label = label
        self.icon = icon
    }

    init(source: FontSource) {
        self.label = source.label
        self.icon = source.iconName
    }

    var body: some View {
        Label(label, systemImage: icon)
            .font(.caption.weight(.medium))
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(Capsule().fill(Color.accentColor.opacity(0.14)))
            .foregroundStyle(Color.accentColor)
            .fixedSize()
    }
}
