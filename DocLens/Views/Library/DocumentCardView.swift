import SwiftUI

/// Grid card and List row presentations for a `ScanDocument`.
struct DocumentGridCard: View {
    let document: ScanDocument
    var searchSnippet: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ZStack(alignment: .topTrailing) {
                DocumentThumbnailView(page: document.sortedPages.first, isVaulted: document.isVaulted)
                    .frame(height: 170)
                    .frame(maxWidth: .infinity)
                    .background(Color(.tertiarySystemGroupedBackground))
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

                // Page count badge + star
                HStack(spacing: 4) {
                    if document.isFavorite {
                        Image(systemName: "star.fill")
                            .font(.caption2)
                            .foregroundStyle(.yellow)
                            .padding(5)
                            .background(.black.opacity(0.55), in: Circle())
                    }
                    Text("\(document.pages.count)p")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(.black.opacity(0.55), in: Capsule())
                }
                .padding(8)
            }

            VStack(alignment: .leading, spacing: 4) {
                Text(document.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)

                HStack(spacing: 6) {
                    Text(document.updatedAt.formatted(.relative(presentation: .named)))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    if !document.aggregatedOCRText.isEmpty {
                        Image(systemName: "text.viewfinder")
                            .font(.caption2)
                            .foregroundStyle(DocLensTheme.primary)
                    }
                    if document.isVaulted {
                        Image(systemName: "lock.fill")
                            .font(.caption2)
                            .foregroundStyle(DocLensTheme.vaultAccent)
                    }
                }

                if let snippet = searchSnippet {
                    Text(snippet)
                        .font(.caption2)
                        .foregroundStyle(DocLensTheme.primaryDark)
                        .lineLimit(2)
                        .padding(.top, 1)
                } else if !document.tags.isEmpty {
                    HStack(spacing: 4) {
                        ForEach(document.tags.prefix(2)) { tag in
                            Text(tag.name)
                                .font(.system(size: 9, weight: .semibold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Color(hex: tag.colorHex), in: Capsule())
                        }
                    }
                }
            }
            .padding(.horizontal, 4)
            .padding(.bottom, 6)
        }
        .padding(8)
        .docLensCard(cornerRadius: 16)
    }
}

struct DocumentListRow: View {
    let document: ScanDocument
    var searchSnippet: String?

    var body: some View {
        HStack(spacing: 14) {
            DocumentThumbnailView(page: document.sortedPages.first, isVaulted: document.isVaulted)
                .frame(width: 54, height: 70)
                .background(Color(.tertiarySystemGroupedBackground))
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(document.title)
                        .font(.headline)
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    if document.isFavorite {
                        Image(systemName: "star.fill")
                            .font(.caption)
                            .foregroundStyle(.yellow)
                    }
                    if document.isVaulted {
                        Image(systemName: "lock.fill")
                            .font(.caption)
                            .foregroundStyle(DocLensTheme.vaultAccent)
                    }
                }

                HStack(spacing: 8) {
                    Text("\(document.pages.count) page\(document.pages.count == 1 ? "" : "s")")
                    Text("•")
                    Text(document.updatedAt.formatted(date: .abbreviated, time: .shortened))
                    if let folder = document.folder {
                        Text("•")
                        Label(folder.name, systemImage: "folder.fill")
                            .foregroundStyle(Color(hex: folder.colorHex))
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)

                if let snippet = searchSnippet {
                    Text(snippet)
                        .font(.caption)
                        .foregroundStyle(DocLensTheme.primaryDark)
                        .lineLimit(2)
                } else if !document.tags.isEmpty {
                    HStack(spacing: 5) {
                        ForEach(document.tags.prefix(3)) { tag in
                            Text(tag.name)
                                .font(.caption2.weight(.medium))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background(Color(hex: tag.colorHex), in: Capsule())
                        }
                    }
                }
            }

            Spacer(minLength: 4)

            if !document.aggregatedOCRText.isEmpty {
                Image(systemName: "text.viewfinder")
                    .font(.caption)
                    .foregroundStyle(DocLensTheme.primary)
            }
        }
        .padding(.vertical, 4)
    }
}
