import AppKit
import PDFKit
import SwiftUI

enum SignatureStore {
    private static let key = "savedSignature"

    static var saved: [[CGPoint]]? {
        guard let data = UserDefaults.standard.data(forKey: key),
              let strokes = try? JSONDecoder().decode([[[Double]]].self, from: data) else { return nil }
        let points = strokes.map { stroke in stroke.compactMap { $0.count == 2 ? CGPoint(x: $0[0], y: $0[1]) : nil } }
        return points.isEmpty ? nil : points
    }

    static var hasSaved: Bool { saved != nil }

    static func save(_ strokes: [[CGPoint]]) {
        let raw = strokes.map { stroke in stroke.map { [Double($0.x), Double($0.y)] } }
        if let data = try? JSONEncoder().encode(raw) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }

    static func clear() {
        UserDefaults.standard.removeObject(forKey: key)
    }
}

final class SignatureModel: ObservableObject {
    @Published var strokes: [[CGPoint]] = []
    @Published var current: [CGPoint] = []
}

struct SignatureCanvas: View {
    @ObservedObject var model: SignatureModel

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Canvas { context, size in
                var baseline = Path()
                baseline.move(to: CGPoint(x: 24, y: size.height - 36))
                baseline.addLine(to: CGPoint(x: size.width - 24, y: size.height - 36))
                context.stroke(baseline, with: .color(Color.secondary.opacity(0.4)), lineWidth: 1)

                for stroke in model.strokes + [model.current] where stroke.count > 1 {
                    var path = Path()
                    path.move(to: stroke[0])
                    stroke.dropFirst().forEach { path.addLine(to: $0) }
                    context.stroke(path, with: .color(Color.primary),
                                   style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                }
            }
            .background(RoundedRectangle(cornerRadius: 8).fill(Color(nsColor: .textBackgroundColor)))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.secondary.opacity(0.3)))
            .overlay(alignment: .bottomLeading) {
                if model.strokes.isEmpty && model.current.isEmpty {
                    Text("Sign here with your trackpad or mouse")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                        .padding(.leading, 24)
                        .padding(.bottom, 14)
                }
            }
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { model.current.append($0.location) }
                    .onEnded { _ in
                        if model.current.count > 1 { model.strokes.append(model.current) }
                        model.current = []
                    }
            )

            Button("Clear") {
                model.strokes = []
                model.current = []
            }
            .controlSize(.small)
            .padding(8)
            .disabled(model.strokes.isEmpty)
        }
        .frame(width: 420, height: 170)
    }
}

enum SignaturePad {
    static func capture() -> [[CGPoint]]? {
        let model = SignatureModel()
        let canvas = NSHostingView(rootView: SignatureCanvas(model: model))
        canvas.frame = NSRect(x: 0, y: 0, width: 420, height: 170)

        let alert = NSAlert()
        alert.messageText = "Add Signature"
        alert.informativeText = "Draw your signature below."
        alert.addButton(withTitle: "Add")
        alert.addButton(withTitle: "Cancel")
        alert.accessoryView = canvas
        alert.showsSuppressionButton = true
        alert.suppressionButton?.title = "Save this signature for next time"
        alert.suppressionButton?.state = .on

        guard alert.runModal() == .alertFirstButtonReturn, !model.strokes.isEmpty else { return nil }
        if alert.suppressionButton?.state == .on {
            SignatureStore.save(model.strokes)
        }
        return model.strokes
    }
}

enum SignatureBuilder {
    static func annotation(from strokes: [[CGPoint]], center: CGPoint, width targetWidth: CGFloat) -> PDFAnnotation? {
        let points = strokes.flatMap { $0 }
        guard let minX = points.map(\.x).min(), let maxX = points.map(\.x).max(),
              let minY = points.map(\.y).min(), let maxY = points.map(\.y).max(),
              maxX - minX > 1 else { return nil }

        let padding: CGFloat = 4
        let scale = targetWidth / (maxX - minX)
        let size = CGSize(width: (maxX - minX) * scale + padding * 2,
                          height: max(maxY - minY, 1) * scale + padding * 2)
        let bounds = CGRect(x: center.x - size.width / 2, y: center.y - size.height / 2,
                            width: size.width, height: size.height)

        let annotation = PDFAnnotation(bounds: bounds, forType: .ink, withProperties: nil)
        for stroke in strokes where stroke.count > 1 {
            let path = NSBezierPath()
            for (index, point) in stroke.enumerated() {
                let mapped = NSPoint(x: (point.x - minX) * scale + padding, y: (maxY - point.y) * scale + padding)
                if index == 0 { path.move(to: mapped) } else { path.line(to: mapped) }
            }
            path.lineCapStyle = .round
            path.lineJoinStyle = .round
            annotation.add(path)
        }

        annotation.color = NSColor(srgbRed: 0.05, green: 0.14, blue: 0.42, alpha: 1)
        let border = PDFBorder()
        border.lineWidth = 2
        annotation.border = border
        annotation.userName = NSFullUserName()
        annotation.modificationDate = Date()
        return annotation
    }
}
