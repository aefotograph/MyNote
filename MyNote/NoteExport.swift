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

            // The note's calc table, printed like a real spreadsheet
            if let sheet = note.sheet {
                Divider()
                sheetView(sheet)
            }
        }
        .padding(32)
        .frame(width: 612, alignment: .leading) // as wide as a sheet of Letter paper
        .background(Color.white)
        .environment(\.colorScheme, .light)     // exports always look like paper
    }

    private static func sheetView(_ sheet: CalcSheet) -> some View {
        Grid(horizontalSpacing: 0, verticalSpacing: 0) {
            GridRow {
                sheetCell("", header: true, width: 26)
                ForEach(FormulaEngine.columns, id: \.self) { col in
                    sheetCell(col, header: true)
                }
            }
            ForEach(1...sheet.rows, id: \.self) { row in
                GridRow {
                    sheetCell("\(row)", header: true, width: 26)
                    ForEach(FormulaEngine.columns, id: \.self) { col in
                        sheetCell(FormulaEngine.displayValue(
                            sheet.cells["\(col)\(row)"] ?? "", cells: sheet.cells))
                    }
                }
            }
            GridRow {
                sheetCell("Σ", header: true, width: 26)
                ForEach(FormulaEngine.columns, id: \.self) { col in
                    sheetCell(FormulaEngine.format(columnTotal(col, sheet: sheet)), header: true)
                }
            }
        }
    }

    private static func sheetCell(_ text: String, header: Bool = false,
                                  width: CGFloat = 88) -> some View {
        Text(text)
            .font(.system(size: 10, weight: header ? .semibold : .regular))
            .lineLimit(1)
            .padding(.horizontal, 4)
            .frame(width: width, height: 20, alignment: .leading)
            .background(header ? Color(white: 0.93) : .white)
            .border(Color(white: 0.8), width: 0.5)
            .foregroundColor(.black)
    }

    private static func columnTotal(_ col: String, sheet: CalcSheet) -> Double {
        (1...sheet.rows).reduce(0) { total, row in
            total + (FormulaEngine.value(ofCell: "\(col)\(row)", cells: sheet.cells, depth: 0) ?? 0)
        }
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
