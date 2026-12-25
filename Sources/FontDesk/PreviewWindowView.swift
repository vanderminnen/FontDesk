import AppKit
import SwiftUI

/// Content of the separate "Font Preview" window. It follows the font, style
/// and preview text chosen in the main window, including fonts found in
/// scanned folders.
struct PreviewWindowView: View {
    @EnvironmentObject private var library: FontLibrary
    @EnvironmentObject private var folders: FontFolderStore
    @EnvironmentObject private var preview: PreviewModel

    var body: some View {
        Group {
            if let resolved = SelectionResolver.resolve(preview.selection, library: library, folders: folders),
               let face = resolved.face(id: preview.faceID) {
                previewContent(resolved: resolved, face: face)
            } else {
                ContentUnavailableView(
                    "No Font Selected",
                    systemImage: "character.cursor.ibeam",
                    description: Text("Select a font in FontDesk to preview it here.")
                )
            }
        }
        .frame(minWidth: 520, minHeight: 400)
        .background(Color(nsColor: .textBackgroundColor))
    }

    private func previewContent(resolved: ResolvedSelection, face: ResolvedFace) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(resolved.familyName)
                    .font(.system(size: 22, weight: .bold))
                    .lineLimit(1)
                Text(face.style)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer(minLength: 8)
                SourceBadge(label: resolved.sourceLabel, icon: resolved.sourceIcon)
            }

            HStack(spacing: 10) {
                Menu {
                    ForEach(resolved.faces) { option in
                        Button {
                            preview.faceID = option.id
                        } label: {
                            if option.id == face.id {
                                Label(option.style, systemImage: "checkmark")
                            } else {
                                Text(option.style)
                            }
                        }
                    }
                } label: {
                    Label("Style: \(face.style)", systemImage: "textformat")
                }
                .help("Choose a style of \(resolved.familyName)")
                .fixedSize()

                Spacer(minLength: 8)

                PreviewControls(sampleTitle: "Sample Text", sliderWidth: 140)
            }

            FontPreviewBox(
                text: $preview.text,
                fontSource: face.source,
                fontSize: CGFloat(preview.size),
                placeholder: "Type here to try \(resolved.familyName)…"
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .padding(22)
    }
}
