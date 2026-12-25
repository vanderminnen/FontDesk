import AppKit
import SwiftUI

/// Sidebar row for a font website.
struct WebsiteSidebarRow: View {
    let site: FontWebsite

    var body: some View {
        HStack(spacing: 6) {
            Label(site.name, systemImage: "safari")
                .lineLimit(1)
            Spacer(minLength: 4)
            if site.canSearch {
                Image(systemName: "magnifyingglass")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .help("Can be searched from FontDesk")
            }
        }
        .help(site.address)
        .contentShape(Rectangle())
    }
}

/// Content-column pane shown when a font website is selected. Searches the
/// website in the browser.
struct WebsiteSearchPane: View {
    let site: FontWebsite
    @Binding var query: String
    let onSearch: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Search This Website")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .textCase(.uppercase)
            Text("Type a font name. FontDesk opens the results on \(site.name) in your browser.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            TextField("Font name", text: $query)
                .textFieldStyle(.roundedBorder)
                .onSubmit(onSearch)
            Button(action: onSearch) {
                Label("Search \(site.name)", systemImage: "magnifyingglass")
            }
            .disabled(!site.canSearch || query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            if !site.canSearch {
                Text("This website has no search address yet. Open the website, or use Edit Website… to add one.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

/// Detail pane shown when a font website is selected.
struct WebsiteDetailView: View {
    let site: FontWebsite
    let onOpen: () -> Void
    let onEdit: () -> Void
    let onRemove: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(site.name)
                        .font(.system(size: 26, weight: .bold))
                        .textSelection(.enabled)
                    HStack(spacing: 8) {
                        Label("Font Website", systemImage: "safari")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text(site.address)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .textSelection(.enabled)
                    }
                }
                VStack(alignment: .leading, spacing: 10) {
                    Text("Website")
                        .font(.headline)
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 10) { buttons }
                        VStack(alignment: .leading, spacing: 8) { buttons }
                    }
                    Text("FontDesk opens this website in your browser. Fonts, previews and licenses stay on the website.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                VStack(alignment: .leading, spacing: 8) {
                    Text("Details")
                        .font(.headline)
                    Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 6) {
                        GridRow {
                            Text("Website").foregroundStyle(.secondary)
                            Text(site.address).textSelection(.enabled)
                        }
                        GridRow {
                            Text("Search address").foregroundStyle(.secondary)
                            Text(site.searchTemplate ?? "Not set. Use Edit Website… to add one.")
                                .textSelection(.enabled)
                        }
                    }
                    .font(.callout)
                }
            }
            .padding(24)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Color(nsColor: .textBackgroundColor))
    }

    @ViewBuilder
    private var buttons: some View {
        Button(action: onOpen) {
            Label("Open Website", systemImage: "safari")
        }
        Button(action: onEdit) {
            Label("Edit Website…", systemImage: "pencil")
        }
        Button(role: .destructive, action: onRemove) {
            Label("Remove Website", systemImage: "trash")
        }
    }
}

/// UI state for the add or edit website sheet. `websiteID` is nil for a new
/// website.
struct WebsiteEditor: Identifiable {
    let id = UUID()
    let websiteID: UUID?
}

/// Sheet for adding or editing a font website.
struct WebsiteEditorSheet: View {
    let isNew: Bool
    @Binding var name: String
    @Binding var address: String
    @Binding var searchAddress: String
    let errorMessage: String?
    let onSave: () -> Void

    @Environment(\.dismiss) private var dismiss
    @FocusState private var focusedField: Field?

    private enum Field {
        case name
        case address
        case search
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(isNew ? "Add Font Website" : "Edit Font Website")
                .font(.headline)
            Text("FontDesk opens this website in your browser. Fonts, previews and licenses stay on the website.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            VStack(alignment: .leading, spacing: 5) {
                Text("Name")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                TextField("Website name", text: $name)
                    .textFieldStyle(.roundedBorder)
                    .focused($focusedField, equals: .name)
            }
            VStack(alignment: .leading, spacing: 5) {
                Text("Website address")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                TextField("https://example.com", text: $address)
                    .textFieldStyle(.roundedBorder)
                    .focused($focusedField, equals: .address)
            }
            VStack(alignment: .leading, spacing: 5) {
                Text("Search address (optional)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                TextField("https://example.com/search?q={query}", text: $searchAddress)
                    .textFieldStyle(.roundedBorder)
                    .focused($focusedField, equals: .search)
                    .onSubmit { onSave() }
                Text("Use {query} where the font name goes. FontDesk then searches this website for a font without opening the site first.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let errorMessage {
                Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button(isNew ? "Add Website" : "Save") { onSave() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        || address.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(20)
        .frame(width: 460)
        .onAppear { focusedField = .name }
    }
}
