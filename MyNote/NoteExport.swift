import SwiftUI
import UniformTypeIdentifiers

// MARK: - Export formats

enum ExportFormat: String, CaseIterable, Identifiable {
    case pdf = "PDF"
    case png = "PNG"
    case jpeg = "JPEG"
    case illustrator = "Illustrator (.ai)"

    var id: String { rawValue }

    var utType: UTType {
        switch self {
        case .pdf: .pdf
        case .png: .png
        case .jpeg: .jpeg
        // Fun fact: .ai files are PDF-compatible inside — Illustrator opens these happily.
        case .illustrator: UTType(filenameExtension: "ai") ?? .pdf
        }
    }
}

// MARK: - Note Exporter
// Draws the note on white "paper", then packs it into the file type you want.

@MainActor
enum NoteExporter {

    /// How the exported note looks: title, date, then the rich text.
    private static func paper(for note: Note) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(note.title.isEmpty ? "Untitled" : note.title)
                .font(.system(size: 24, weight: .bold))
            Text(note.dateModified.formatted(date: .long, time: .shortened))
                .font(.system(size: 10))
                .foregroundColor(.gray)
            Divider()
            Text(note.content)
                .font(.system(size: 13))
        }
        .padding(32)
        .frame(width: 612, alignment: .leading) // as wide as a sheet of Letter paper
        .background(Color.white)
        .environment(\.colorScheme, .light)     // exports always look like paper
    }

    static func data(for note: Note, format: ExportFormat) -> Data? {
        switch format {
        case .pdf, .illustrator:
            return pdfData(for: note)
        case .png, .jpeg:
            return imageData(for: note, format: format)
        }
    }

    private static func pdfData(for note: Note) -> Data? {
        let renderer = ImageRenderer(content: paper(for: note))
        let data = NSMutableData()
        renderer.render { size, renderInContext in
            var mediaBox = CGRect(origin: .zero, size: size)
            guard let consumer = CGDataConsumer(data: data as CFMutableData),
                  let context = CGContext(consumer: consumer, mediaBox: &mediaBox, nil) else { return }
            context.beginPDFPage(nil)
            renderInContext(context)
            context.endPDFPage()
            context.closePDF()
        }
        return data.length > 0 ? data as Data : nil
    }

    private static func imageData(for note: Note, format: ExportFormat) -> Data? {
        let renderer = ImageRenderer(content: paper(for: note))
        renderer.scale = 2 // crisp, retina-quality
        guard let cgImage = renderer.cgImage else { return nil }
        let rep = NSBitmapImageRep(cgImage: cgImage)
        switch format {
        case .jpeg:
            return rep.representation(using: .jpeg, properties: [.compressionFactor: 0.9])
        default:
            return rep.representation(using: .png, properties: [:])
        }
    }
}
