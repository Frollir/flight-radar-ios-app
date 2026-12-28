import UIKit

/// Draws aircraft markers in code. The nose points up.
enum PlaneGlyph {
    enum Band: Int, CaseIterable {
        case ground, low, mid, high

        init(_ a: Aircraft) {
            if a.onGround { self = .ground; return }
            switch a.altitudeFt ?? 0 {
            case ..<10000: self = .low
            case ..<27000: self = .mid
            default: self = .high
            }
        }

        var color: UIColor {
            switch self {
            case .ground: return UIColor(red: 0.52, green: 0.57, blue: 0.63, alpha: 1)
            case .low: return UIColor(red: 0.93, green: 0.58, blue: 0.16, alpha: 1)
            case .mid: return UIColor(red: 0.10, green: 0.62, blue: 0.56, alpha: 1)
            case .high: return UIColor(red: 0.33, green: 0.42, blue: 0.93, alpha: 1)
            }
        }

        var title: String {
            switch self {
            case .ground: return "On ground"
            case .low: return "Below 10,000 ft (3,000 m)"
            case .mid: return "10,000 to 27,000 ft (8,200 m)"
            case .high: return "Above 27,000 ft (8,200 m)"
            }
        }
    }

    static let selectedColor = UIColor(red: 1.0, green: 0.42, blue: 0.29, alpha: 1)
    private static var cache: [String: UIImage] = [:]

    static func image(band: Band, helicopter: Bool, selected: Bool) -> UIImage {
        let key = "\(band.rawValue)\(helicopter)\(selected)"
        if let hit = cache[key] { return hit }
        let side: CGFloat = selected ? 36 : (band == .ground ? 18 : 26)
        let img = UIGraphicsImageRenderer(size: CGSize(width: side, height: side)).image { ctx in
            let c = ctx.cgContext
            c.scaleBy(x: side / 100, y: side / 100)
            let path = helicopter ? rotor() : plane()
            path.lineJoinStyle = .round
            path.lineWidth = 11
            UIColor.white.setStroke()
            path.stroke()
            (selected ? selectedColor : band.color).setFill()
            path.fill()
        }
        cache[key] = img
        return img
    }

    private static func plane() -> UIBezierPath {
        // Right half, from nose to tail. The left half is its mirror.
        let half: [(CGFloat, CGFloat)] = [(5, 16), (6, 38), (42, 62), (42, 69), (6, 58), (4, 78), (17, 88), (17, 93), (0, 89)]
        let p = UIBezierPath()
        p.move(to: CGPoint(x: 50, y: 7))
        for (x, y) in half { p.addLine(to: CGPoint(x: 50 + x, y: y)) }
        for (x, y) in half.reversed().dropFirst() { p.addLine(to: CGPoint(x: 50 - x, y: y)) }
        p.close()
        return p
    }

    private static func rotor() -> UIBezierPath {
        let p = UIBezierPath(ovalIn: CGRect(x: 36, y: 20, width: 28, height: 42))
        p.append(UIBezierPath(rect: CGRect(x: 47, y: 60, width: 6, height: 32)))
        p.append(UIBezierPath(rect: CGRect(x: 38, y: 87, width: 24, height: 6)))
        for angle in [CGFloat.pi / 4, -CGFloat.pi / 4] {
            let blade = UIBezierPath(rect: CGRect(x: -42, y: -3, width: 84, height: 6))
            blade.apply(CGAffineTransform(translationX: 50, y: 41).rotated(by: angle))
            p.append(blade)
        }
        return p
    }
}
