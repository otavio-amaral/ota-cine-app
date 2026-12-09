import SwiftUI
import Foundation

// MARK: - Parser de path SVG → Path do SwiftUI
//
// Suporta M m L l H h V v C c S s Q q T t A a Z z, comandos repetidos implícitos,
// números colados ("1.5.86" = 1.5 e .86, "-.5", "1e-3") e flags de arco coladas ("a1 1 0 001 1").
// Arcos elípticos viram curvas cúbicas (segmentos de no máximo 90°).

enum SVGPathParser {
    static func parse(_ data: String) -> Path {
        var scanner = ByteScanner(Array(data.utf8))
        var path = Path()

        var current = CGPoint.zero
        var subpathStart = CGPoint.zero
        var lastCubicControl: CGPoint?
        var lastQuadControl: CGPoint?
        var command: UInt8 = 0
        var hasCurrentPoint = false
        var needsMoveAfterClose = false

        func ensureStarted() {
            if !hasCurrentPoint {
                path.move(to: current)
                hasCurrentPoint = true
                subpathStart = current
            } else if needsMoveAfterClose {
                path.move(to: current)
                needsMoveAfterClose = false
            }
        }

        while true {
            scanner.skipSeparators()
            guard let byte = scanner.peek() else { break }

            if ByteScanner.isCommand(byte) {
                command = byte
                scanner.advance()
            } else if command == 0 || command == UInt8(ascii: "Z") || command == UInt8(ascii: "z") {
                // número sem comando antes (ou depois de Z): dado inválido, para aqui
                break
            }
            // senão: repetição implícita do comando anterior

            let isRelative = command >= UInt8(ascii: "a") && command <= UInt8(ascii: "z")
            let base = isRelative ? current : .zero
            var producedCubic = false
            var producedQuad = false

            switch command {
            case UInt8(ascii: "M"), UInt8(ascii: "m"):
                guard let x = scanner.number(), let y = scanner.number() else { return path }
                let p = CGPoint(x: base.x + x, y: base.y + y)
                path.move(to: p)
                current = p
                subpathStart = p
                hasCurrentPoint = true
                needsMoveAfterClose = false
                // pares seguintes depois de M/m são L/l
                command = isRelative ? UInt8(ascii: "l") : UInt8(ascii: "L")

            case UInt8(ascii: "L"), UInt8(ascii: "l"):
                guard let x = scanner.number(), let y = scanner.number() else { return path }
                ensureStarted()
                let p = CGPoint(x: base.x + x, y: base.y + y)
                path.addLine(to: p)
                current = p

            case UInt8(ascii: "H"), UInt8(ascii: "h"):
                guard let x = scanner.number() else { return path }
                ensureStarted()
                let p = CGPoint(x: isRelative ? current.x + x : x, y: current.y)
                path.addLine(to: p)
                current = p

            case UInt8(ascii: "V"), UInt8(ascii: "v"):
                guard let y = scanner.number() else { return path }
                ensureStarted()
                let p = CGPoint(x: current.x, y: isRelative ? current.y + y : y)
                path.addLine(to: p)
                current = p

            case UInt8(ascii: "C"), UInt8(ascii: "c"):
                guard let x1 = scanner.number(), let y1 = scanner.number(),
                      let x2 = scanner.number(), let y2 = scanner.number(),
                      let x = scanner.number(), let y = scanner.number() else { return path }
                ensureStarted()
                let c1 = CGPoint(x: base.x + x1, y: base.y + y1)
                let c2 = CGPoint(x: base.x + x2, y: base.y + y2)
                let p = CGPoint(x: base.x + x, y: base.y + y)
                path.addCurve(to: p, control1: c1, control2: c2)
                lastCubicControl = c2
                producedCubic = true
                current = p

            case UInt8(ascii: "S"), UInt8(ascii: "s"):
                guard let x2 = scanner.number(), let y2 = scanner.number(),
                      let x = scanner.number(), let y = scanner.number() else { return path }
                ensureStarted()
                let c1: CGPoint
                if let last = lastCubicControl {
                    c1 = CGPoint(x: 2 * current.x - last.x, y: 2 * current.y - last.y)
                } else {
                    c1 = current
                }
                let c2 = CGPoint(x: base.x + x2, y: base.y + y2)
                let p = CGPoint(x: base.x + x, y: base.y + y)
                path.addCurve(to: p, control1: c1, control2: c2)
                lastCubicControl = c2
                producedCubic = true
                current = p

            case UInt8(ascii: "Q"), UInt8(ascii: "q"):
                guard let x1 = scanner.number(), let y1 = scanner.number(),
                      let x = scanner.number(), let y = scanner.number() else { return path }
                ensureStarted()
                let c = CGPoint(x: base.x + x1, y: base.y + y1)
                let p = CGPoint(x: base.x + x, y: base.y + y)
                path.addQuadCurve(to: p, control: c)
                lastQuadControl = c
                producedQuad = true
                current = p

            case UInt8(ascii: "T"), UInt8(ascii: "t"):
                guard let x = scanner.number(), let y = scanner.number() else { return path }
                ensureStarted()
                let c: CGPoint
                if let last = lastQuadControl {
                    c = CGPoint(x: 2 * current.x - last.x, y: 2 * current.y - last.y)
                } else {
                    c = current
                }
                let p = CGPoint(x: base.x + x, y: base.y + y)
                path.addQuadCurve(to: p, control: c)
                lastQuadControl = c
                producedQuad = true
                current = p

            case UInt8(ascii: "A"), UInt8(ascii: "a"):
                guard let rx = scanner.number(), let ry = scanner.number(),
                      let rotation = scanner.number(),
                      let largeArc = scanner.flag(), let sweep = scanner.flag(),
                      let x = scanner.number(), let y = scanner.number() else { return path }
                ensureStarted()
                let p = CGPoint(x: base.x + x, y: base.y + y)
                SVGArc.add(to: &path, from: current, to: p, rx: rx, ry: ry,
                           rotationDegrees: rotation, largeArc: largeArc, sweep: sweep)
                current = p

            case UInt8(ascii: "Z"), UInt8(ascii: "z"):
                if hasCurrentPoint {
                    path.closeSubpath()
                }
                current = subpathStart
                needsMoveAfterClose = true

            default:
                return path
            }

            if !producedCubic { lastCubicControl = nil }
            if !producedQuad { lastQuadControl = nil }
        }
        return path
    }

    // MARK: Leitor de bytes

    fileprivate struct ByteScanner {
        let bytes: [UInt8]
        var index = 0

        init(_ bytes: [UInt8]) {
            self.bytes = bytes
        }

        func peek() -> UInt8? {
            index < bytes.count ? bytes[index] : nil
        }

        mutating func advance() {
            index += 1
        }

        static func isCommand(_ b: UInt8) -> Bool {
            switch b {
            case UInt8(ascii: "M"), UInt8(ascii: "m"), UInt8(ascii: "L"), UInt8(ascii: "l"),
                 UInt8(ascii: "H"), UInt8(ascii: "h"), UInt8(ascii: "V"), UInt8(ascii: "v"),
                 UInt8(ascii: "C"), UInt8(ascii: "c"), UInt8(ascii: "S"), UInt8(ascii: "s"),
                 UInt8(ascii: "Q"), UInt8(ascii: "q"), UInt8(ascii: "T"), UInt8(ascii: "t"),
                 UInt8(ascii: "A"), UInt8(ascii: "a"), UInt8(ascii: "Z"), UInt8(ascii: "z"):
                return true
            default:
                return false
            }
        }

        static func isDigit(_ b: UInt8) -> Bool {
            b >= UInt8(ascii: "0") && b <= UInt8(ascii: "9")
        }

        mutating func skipSeparators() {
            while index < bytes.count {
                let b = bytes[index]
                if b == 0x20 || b == 0x09 || b == 0x0A || b == 0x0D || b == 0x0C || b == UInt8(ascii: ",") {
                    index += 1
                } else {
                    break
                }
            }
        }

        /// Lê um número SVG: [+-]? (dígitos)? (. dígitos)? ([eE][+-]?dígitos)?
        mutating func number() -> CGFloat? {
            skipSeparators()
            let start = index
            if index < bytes.count, bytes[index] == UInt8(ascii: "+") || bytes[index] == UInt8(ascii: "-") {
                index += 1
            }
            var digits = 0
            while index < bytes.count, ByteScanner.isDigit(bytes[index]) {
                index += 1
                digits += 1
            }
            if index < bytes.count, bytes[index] == UInt8(ascii: ".") {
                index += 1
                while index < bytes.count, ByteScanner.isDigit(bytes[index]) {
                    index += 1
                    digits += 1
                }
            }
            if digits == 0 {
                index = start
                return nil
            }
            // expoente (só se vier dígito depois do e/E e do sinal opcional)
            if index < bytes.count, bytes[index] == UInt8(ascii: "e") || bytes[index] == UInt8(ascii: "E") {
                var look = index + 1
                if look < bytes.count, bytes[look] == UInt8(ascii: "+") || bytes[look] == UInt8(ascii: "-") {
                    look += 1
                }
                if look < bytes.count, ByteScanner.isDigit(bytes[look]) {
                    index = look
                    while index < bytes.count, ByteScanner.isDigit(bytes[index]) {
                        index += 1
                    }
                }
            }
            guard let text = String(bytes: bytes[start..<index], encoding: .ascii),
                  let value = Double(text) else {
                index = start
                return nil
            }
            return CGFloat(value)
        }

        /// Flag de arco: um único caractere 0 ou 1 (pode vir colado no próximo número).
        mutating func flag() -> Bool? {
            skipSeparators()
            guard index < bytes.count else { return nil }
            let b = bytes[index]
            if b == UInt8(ascii: "0") { index += 1; return false }
            if b == UInt8(ascii: "1") { index += 1; return true }
            return nil
        }
    }
}

// MARK: - Arco elíptico → cúbicas (SVG 1.1, apêndice F.6.5)

enum SVGArc {
    static func add(to path: inout Path, from p0: CGPoint, to p1: CGPoint,
                    rx rxIn: CGFloat, ry ryIn: CGFloat, rotationDegrees: CGFloat,
                    largeArc: Bool, sweep: Bool) {
        if p0 == p1 { return }
        var rx = abs(Double(rxIn))
        var ry = abs(Double(ryIn))
        if rx == 0 || ry == 0 {
            path.addLine(to: p1)
            return
        }

        let phi = Double(rotationDegrees) * .pi / 180
        let cosPhi = cos(phi), sinPhi = sin(phi)
        let x0 = Double(p0.x), y0 = Double(p0.y)
        let x1 = Double(p1.x), y1 = Double(p1.y)

        // passo 1: (x1', y1')
        let dx2 = (x0 - x1) / 2, dy2 = (y0 - y1) / 2
        let x1p = cosPhi * dx2 + sinPhi * dy2
        let y1p = -sinPhi * dx2 + cosPhi * dy2

        // raios pequenos demais: aumenta
        let lambda = (x1p * x1p) / (rx * rx) + (y1p * y1p) / (ry * ry)
        if lambda > 1 {
            let s = lambda.squareRoot()
            rx *= s
            ry *= s
        }

        // passo 2: centro (cx', cy')
        let rx2 = rx * rx, ry2 = ry * ry
        let num = rx2 * ry2 - rx2 * y1p * y1p - ry2 * x1p * x1p
        let den = rx2 * y1p * y1p + ry2 * x1p * x1p
        var coef = den == 0 ? 0 : (max(0, num / den)).squareRoot()
        if largeArc == sweep { coef = -coef }
        let cxp = coef * (rx * y1p / ry)
        let cyp = coef * (-ry * x1p / rx)

        // passo 3: centro (cx, cy)
        let cx = cosPhi * cxp - sinPhi * cyp + (x0 + x1) / 2
        let cy = sinPhi * cxp + cosPhi * cyp + (y0 + y1) / 2

        // passo 4: ângulos
        func angle(_ ux: Double, _ uy: Double, _ vx: Double, _ vy: Double) -> Double {
            atan2(ux * vy - uy * vx, ux * vx + uy * vy)
        }
        let ux = (x1p - cxp) / rx, uy = (y1p - cyp) / ry
        let vx = (-x1p - cxp) / rx, vy = (-y1p - cyp) / ry
        let theta1 = angle(1, 0, ux, uy)
        var delta = angle(ux, uy, vx, vy)
        if !sweep && delta > 0 { delta -= 2 * .pi }
        if sweep && delta < 0 { delta += 2 * .pi }

        // passo 5: divide em segmentos de até 90° e aproxima com cúbicas
        let segments = max(1, Int((abs(delta) / (.pi / 2)).rounded(.up)))
        let step = delta / Double(segments)
        let t = 4.0 / 3.0 * tan(step / 4)

        func map(_ u: Double, _ v: Double) -> CGPoint {
            CGPoint(x: cx + rx * cosPhi * u - ry * sinPhi * v,
                    y: cy + rx * sinPhi * u + ry * cosPhi * v)
        }

        var a1 = theta1
        for i in 0..<segments {
            let a2 = a1 + step
            let cos1 = cos(a1), sin1 = sin(a1)
            let cos2 = cos(a2), sin2 = sin(a2)
            let c1 = map(cos1 - t * sin1, sin1 + t * cos1)
            let c2 = map(cos2 + t * sin2, sin2 - t * cos2)
            let end = (i == segments - 1) ? p1 : map(cos2, sin2)
            path.addCurve(to: end, control1: c1, control2: c2)
            a1 = a2
        }
    }
}

// MARK: - Cache (paths são lidos uma vez só)

final class SVGPathCache: @unchecked Sendable {
    static let shared = SVGPathCache()
    private var store: [String: Path] = [:]
    private let lock = NSLock()

    func path(for data: String) -> Path {
        lock.lock()
        if let cached = store[data] {
            lock.unlock()
            return cached
        }
        lock.unlock()
        let parsed = SVGPathParser.parse(data)
        lock.lock()
        store[data] = parsed
        lock.unlock()
        return parsed
    }
}

// MARK: - Shape que desenha um path SVG ajustado ao quadro

/// Desenha `path` (coordenadas do `viewBox`) escalado para caber no quadro,
/// mantendo a proporção e centralizado (como `preserveAspectRatio="xMidYMid meet"`).
/// Use `.fill(style: FillStyle(eoFill: true))` para `fill-rule="evenodd"`.
struct SVGShape: Shape {
    let pathData: String
    let viewBox: CGRect

    init(path: String, viewBox: CGRect) {
        self.pathData = path
        self.viewBox = viewBox
    }

    func path(in rect: CGRect) -> Path {
        let source = SVGPathCache.shared.path(for: pathData)
        return source.applying(SVGShape.transform(viewBox: viewBox, into: rect))
    }

    /// Transformação viewBox → retângulo (escala uniforme, centralizada).
    static func transform(viewBox: CGRect, into rect: CGRect) -> CGAffineTransform {
        guard viewBox.width > 0, viewBox.height > 0 else { return .identity }
        let scale = min(rect.width / viewBox.width, rect.height / viewBox.height)
        let drawnW = viewBox.width * scale, drawnH = viewBox.height * scale
        let tx = rect.minX + (rect.width - drawnW) / 2 - viewBox.minX * scale
        let ty = rect.minY + (rect.height - drawnH) / 2 - viewBox.minY * scale
        return CGAffineTransform(a: scale, b: 0, c: 0, d: scale, tx: tx, ty: ty)
    }
}

/// Círculo dentro de um viewBox (para os `<circle>` dos ícones), com a mesma escala do SVGShape.
struct SVGCircleShape: Shape {
    let cx: CGFloat
    let cy: CGFloat
    let r: CGFloat
    let viewBox: CGRect

    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.addEllipse(in: CGRect(x: cx - r, y: cy - r, width: r * 2, height: r * 2))
        return p.applying(SVGShape.transform(viewBox: viewBox, into: rect))
    }
}
