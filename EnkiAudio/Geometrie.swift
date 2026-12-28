//
//  Geometrie.swift
//  Eko
//
//  Calculs du canevas, séparés de l'interface pour être vérifiés au banc.
//

import CoreGraphics

enum Geometrie {
    /// Points de contrôle d'un câble : départ horizontal vers la droite,
    /// arrivée horizontale par la gauche, au moins 40 points de courbure.
    static func controles(_ a: CGPoint, _ b: CGPoint) -> (CGPoint, CGPoint) {
        let dx = max(40, abs(b.x - a.x) * 0.5)
        return (CGPoint(x: a.x + dx, y: a.y), CGPoint(x: b.x - dx, y: b.y))
    }

    /// La courbe du câble en 48 segments : assez fin pour qu'un trait qui la
    /// frôle la touche.
    static func courbeCable(depart a: CGPoint, arrivee b: CGPoint) -> [CGPoint] {
        let (c1, c2) = controles(a, b)
        return (0...48).map { i in
            let t = CGFloat(i) / 48, u = 1 - t
            return CGPoint(x: u * u * u * a.x + 3 * u * u * t * c1.x + 3 * u * t * t * c2.x + t * t * t * b.x,
                           y: u * u * u * a.y + 3 * u * u * t * c1.y + 3 * u * t * t * c2.y + t * t * t * b.y)
        }
    }

    /// Vrai si deux lignes brisées se croisent (test segment contre segment).
    static func croise(_ a: [CGPoint], _ b: [CGPoint]) -> Bool {
        guard a.count > 1, b.count > 1 else { return false }
        for i in 1..<a.count {
            for j in 1..<b.count where segmentsSeCroisent(a[i - 1], a[i], b[j - 1], b[j]) { return true }
        }
        return false
    }

    static func segmentsSeCroisent(_ p1: CGPoint, _ p2: CGPoint, _ p3: CGPoint, _ p4: CGPoint) -> Bool {
        // Segment de longueur nulle (la souris renvoie parfois deux fois le même
        // point) : ignoré, sinon la règle « contact = coupe » pourrait se tromper.
        if p1 == p2 || p3 == p4 { return false }
        func orientation(_ a: CGPoint, _ b: CGPoint, _ c: CGPoint) -> CGFloat {
            (b.x - a.x) * (c.y - a.y) - (b.y - a.y) * (c.x - a.x)
        }
        let d1 = orientation(p3, p4, p1), d2 = orientation(p3, p4, p2)
        let d3 = orientation(p1, p2, p3), d4 = orientation(p1, p2, p4)
        // Segments alignés : on ne compte pas, un trait ne suit jamais un câble.
        if d1 == 0 && d2 == 0 { return false }
        // Un contact compte comme une coupe : avec un test strict, un trait qui
        // passait pile par une jonction de segments n'était pas détecté (banc du 25/10).
        return (d1 * d2 <= 0) && (d3 * d4 <= 0)
    }
}
