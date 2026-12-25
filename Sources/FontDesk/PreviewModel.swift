import Foundation

/// Which font is selected. A font is either an installed family from the main
/// library or a family found inside one of the scanned folders.
enum FontReference: Hashable {
    case library(String)
    case folder(UUID, String)
}

/// Shared preview state. The main window and the separate preview window both
/// read and write it, so selecting a font, changing its style or typing sample
/// text stays in sync in both places.
@MainActor
final class PreviewModel: ObservableObject {
    static let sampleText = "The quick brown fox jumps over the lazy dog."
    static let defaultSize: Double = 56
    static let minSize: Double = 18
    static let maxSize: Double = 144

    @Published var selection: FontReference?
    @Published var faceID: String?
    @Published var text: String = PreviewModel.sampleText
    @Published var size: Double = PreviewModel.defaultSize

    func useSampleText() {
        text = PreviewModel.sampleText
    }
}
