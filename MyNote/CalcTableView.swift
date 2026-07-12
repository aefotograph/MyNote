import SwiftUI
import Charts

// MARK: - Formula Engine
// The tiny calculator brain. It understands:
//   plain numbers:   42
//   math:            =A1+B2*3   =(A1+A2)/2
//   sums:            =SUM(A1:A5)
// Bad formulas show #ERR instead of crashing.

nonisolated enum FormulaEngine {

    static let columns = ["A", "B", "C", "D", "E"]

    /// What a cell should SHOW: plain text stays as-is, "=..." gets calculated.
    static func displayValue(_ raw: String, cells: [String: String]) -> String {
        guard raw.hasPrefix("=") else { return raw }
        guard let v = value(ofFormula: raw, cells: cells, depth: 0) else { return "#ERR" }
        return format(v)
    }

    /// The number inside a cell (formulas get calculated, words count as 0/none).
    static func value(ofCell key: String, cells: [String: String], depth: Int) -> Double? {
        let raw = cells[key] ?? ""
        if raw.hasPrefix("=") {
            return value(ofFormula: raw, cells: cells, depth: depth + 1)
        }
        return Double(raw.trimmingCharacters(in: .whitespaces))
    }

    /// Calculate a "=..." formula.
    static func value(ofFormula formula: String, cells: [String: String], depth: Int) -> Double? {
        guard depth < 16 else { return nil } // stops A1=B1, B1=A1 loops
        var expr = String(formula.dropFirst()).uppercased()

        // 1. Replace SUM(A1:B3) with its total
        while let range = expr.range(of: #"SUM\([A-E][0-9]+:[A-E][0-9]+\)"#,
                                     options: .regularExpression) {
            let inside = expr[range].dropFirst(4).dropLast() // "A1:B3"
            let parts = inside.split(separator: ":")
            guard parts.count == 2,
                  let (c1, r1) = splitRef(String(parts[0])),
                  let (c2, r2) = splitRef(String(parts[1])) else { return nil }
            var total = 0.0
            for c in min(c1, c2)...max(c1, c2) {
                for r in min(r1, r2)...max(r1, r2) {
                    total += value(ofCell: "\(columns[c])\(r)", cells: cells, depth: depth + 1) ?? 0
                }
            }
            expr.replaceSubrange(range, with: "(\(String(format: "%.10f", total)))")
        }

        // 2. Replace cell names (A1) with their numbers
        while let range = expr.range(of: #"[A-E][0-9]+"#, options: .regularExpression) {
            let key = String(expr[range])
            let v = value(ofCell: key, cells: cells, depth: depth + 1) ?? 0
            expr.replaceSubrange(range, with: "(\(String(format: "%.10f", v)))")
        }

        // 3. Do the math
        var parser = MathParser(expr)
        return parser.parse()
    }

    /// "A3" -> (column 0, row 3)
    private static func splitRef(_ ref: String) -> (Int, Int)? {
        guard let first = ref.first,
              let col = columns.firstIndex(of: String(first)),
              let row = Int(ref.dropFirst()) else { return nil }
        return (col, row)
    }

    /// Show whole numbers without ".0"
    static func format(_ v: Double) -> String {
        if v == v.rounded() && abs(v) < 1e15 {
            return String(Int(v))
        }
        return String((v * 10_000).rounded() / 10_000)
    }
}

// MARK: - Math Parser
// Reads "2+(3*4)" one character at a time. Safe: bad input returns nil.

nonisolated struct MathParser {
    private let chars: [Character]
    private var pos = 0

    init(_ s: String) {
        chars = Array(s.replacingOccurrences(of: " ", with: ""))
    }

    mutating func parse() -> Double? {
        let v = addSubtract()
        return pos == chars.count ? v : nil
    }

    private mutating func addSubtract() -> Double? {
        guard var v = multiplyDivide() else { return nil }
        while pos < chars.count, chars[pos] == "+" || chars[pos] == "-" {
            let op = chars[pos]; pos += 1
            guard let r = multiplyDivide() else { return nil }
            v = op == "+" ? v + r : v - r
        }
        return v
    }

    private mutating func multiplyDivide() -> Double? {
        guard var v = factor() else { return nil }
        while pos < chars.count, chars[pos] == "*" || chars[pos] == "/" {
            let op = chars[pos]; pos += 1
            guard let r = factor() else { return nil }
            if op == "/" {
                guard r != 0 else { return nil }
                v /= r
            } else {
                v *= r
            }
        }
        return v
    }

    private mutating func factor() -> Double? {
        guard pos < chars.count else { return nil }
        if chars[pos] == "-" {          // negative numbers like -5
            pos += 1
            return factor().map { -$0 }
        }
        if chars[pos] == "(" {          // parentheses
            pos += 1
            guard let v = addSubtract(), pos < chars.count, chars[pos] == ")" else { return nil }
            pos += 1
            return v
        }
        // a plain number
        var numberText = ""
        while pos < chars.count, chars[pos].isNumber || chars[pos] == "." {
            numberText.append(chars[pos]); pos += 1
        }
        return Double(numberText)
    }
}

// MARK: - The table on screen

struct CalcTableView: View {
    @Binding var sheet: CalcSheet
    @FocusState private var focusedCell: String?
    @State private var showChart = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("Calc Table", systemImage: "tablecells")
                    .font(.headline)
                Text("Try =A1+B1 or =SUM(A1:A5)")
                    .font(.caption)
                    .foregroundColor(.gray)
                Spacer()
                Toggle("Chart", isOn: $showChart)
                    .toggleStyle(.button)
            }

            Grid(horizontalSpacing: 4, verticalSpacing: 4) {
                // Header row: A B C D E
                GridRow {
                    Text("").frame(width: 24)
                    ForEach(FormulaEngine.columns, id: \.self) { col in
                        Text(col).bold().frame(width: 80)
                    }
                }

                // The cells
                ForEach(1...sheet.rows, id: \.self) { row in
                    GridRow {
                        Text("\(row)")
                            .foregroundColor(.gray)
                            .frame(width: 24)
                        ForEach(FormulaEngine.columns, id: \.self) { col in
                            cellField(key: "\(col)\(row)")
                        }
                    }
                }

                // Totals row
                GridRow {
                    Text("Σ").bold().frame(width: 24)
                    ForEach(FormulaEngine.columns, id: \.self) { col in
                        Text(FormulaEngine.format(columnSum(col)))
                            .bold()
                            .frame(width: 80)
                    }
                }
            }

            // The bar chart: one bar per column's total
            if showChart {
                Chart {
                    ForEach(FormulaEngine.columns, id: \.self) { col in
                        BarMark(
                            x: .value("Column", col),
                            y: .value("Total", columnSum(col))
                        )
                        .foregroundStyle(by: .value("Column", col))
                    }
                }
                .frame(height: 160)
                .padding(.top, 4)
            }
        }
        .padding()
    }

    // A cell: shows the ANSWER normally, shows the FORMULA while you're typing in it.
    private func cellField(key: String) -> some View {
        TextField("", text: Binding(
            get: {
                if focusedCell == key {
                    return sheet.cells[key] ?? ""
                }
                return FormulaEngine.displayValue(sheet.cells[key] ?? "", cells: sheet.cells)
            },
            set: { sheet.cells[key] = $0 }
        ))
        .textFieldStyle(.roundedBorder)
        .frame(width: 80)
        .focused($focusedCell, equals: key)
    }

    private func columnSum(_ col: String) -> Double {
        (1...sheet.rows).reduce(0) { total, row in
            total + (FormulaEngine.value(ofCell: "\(col)\(row)", cells: sheet.cells, depth: 0) ?? 0)
        }
    }
}
