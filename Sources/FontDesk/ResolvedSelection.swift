import Foundation

/// One style of the selected font, ready to preview in either window.
struct ResolvedFace: Identifiable {
    let id: String
    let style: String
    let postScriptName: String
    let source: PreviewFontSource
}

/// Everything both windows need to show the selected font, whether it is an
/// installed family or a font found in a scanned folder.
struct ResolvedSelection {
    let familyName: String
    let faces: [ResolvedFace]
    let sourceLabel: String
    let sourceIcon: String

    func face(id: String?) -> ResolvedFace? {
        if let id, let match = faces.first(where: { $0.id == id }) { return match }
        if let regular = faces.first(where: { $0.style.caseInsensitiveCompare("Regular") == .orderedSame }) { return regular }
        if let book = faces.first(where: { $0.style.caseInsensitiveCompare("Book") == .orderedSame }) { return book }
        return faces.first
    }
}

@MainActor
enum SelectionResolver {
    static func resolve(_ reference: FontReference?, library: FontLibrary, folders: FontFolderStore) -> ResolvedSelection? {
        guard let reference else { return nil }
        switch reference {
        case .library(let familyName):
            guard let family = library.families.first(where: { $0.id == familyName }) else { return nil }
            return ResolvedSelection(
                familyName: family.name,
                faces: family.faces.map {
                    ResolvedFace(id: $0.id, style: $0.style, postScriptName: $0.postScriptName, source: .named($0.postScriptName))
                },
                sourceLabel: family.source.label,
                sourceIcon: family.source.iconName
            )

        case .folder(let folderID, let familyName):
            guard let font = folders.font(folderID: folderID, family: familyName) else { return nil }
            let location = folders.result(for: folderID)?.location ?? .unknown
            let faces = font.faces.map {
                ResolvedFace(id: $0.id, style: $0.style, postScriptName: $0.postScriptName, source: .file($0.descriptor))
            }
            if font.isAdobeManaged {
                return ResolvedSelection(
                    familyName: font.family,
                    faces: faces,
                    sourceLabel: FontSource.adobe.label,
                    sourceIcon: FontSource.adobe.iconName
                )
            }
            return ResolvedSelection(
                familyName: font.family,
                faces: faces,
                sourceLabel: location.label,
                sourceIcon: location.iconName
            )
        }
    }
}
