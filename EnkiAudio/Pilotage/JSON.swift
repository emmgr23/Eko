//
//  JSON.swift
//  Eko
//
//  Une valeur JSON typée, pour l'interface de pilotage et les plugins :
//  ce qui arrive du réseau se lit sans [String: Any] et se compare.
//

import Foundation

nonisolated enum JSON: Codable, Equatable, Sendable {
    case nul
    case bool(Bool)
    case nombre(Double)
    case texte(String)
    case liste([JSON])
    case objet([String: JSON])

    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        // Ordre voulu : JSONDecoder refuse un nombre pour un Bool et un
        // booléen pour un Double, chaque cas ne prend que le sien.
        if c.decodeNil() { self = .nul }
        else if let b = try? c.decode(Bool.self) { self = .bool(b) }
        else if let n = try? c.decode(Double.self) { self = .nombre(n) }
        else if let t = try? c.decode(String.self) { self = .texte(t) }
        else if let l = try? c.decode([JSON].self) { self = .liste(l) }
        else if let o = try? c.decode([String: JSON].self) { self = .objet(o) }
        else { throw DecodingError.dataCorruptedError(in: c, debugDescription: "Valeur JSON illisible") }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .nul: try c.encodeNil()
        case .bool(let b): try c.encode(b)
        case .nombre(let n):
            // Un entier reste écrit sans « .0 » : 3 et non 3.0.
            if n.rounded() == n, abs(n) < 1e15 { try c.encode(Int64(n)) } else { try c.encode(n) }
        case .texte(let t): try c.encode(t)
        case .liste(let l): try c.encode(l)
        case .objet(let o): try c.encode(o)
        }
    }

    subscript(_ cle: String) -> JSON? {
        if case .objet(let o) = self { return o[cle] }
        return nil
    }

    var texte: String? { if case .texte(let t) = self { return t }; return nil }
    var nombre: Double? { if case .nombre(let n) = self { return n }; return nil }
    var bool: Bool? { if case .bool(let b) = self { return b }; return nil }
    var liste: [JSON]? { if case .liste(let l) = self { return l }; return nil }

    /// Texte compact, clés triées : deux états égaux donnent le même texte.
    var chaine: String {
        let e = JSONEncoder()
        e.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return (try? e.encode(self)).flatMap { String(data: $0, encoding: .utf8) } ?? "null"
    }

    static func lire(_ d: Data) -> JSON? { try? JSONDecoder().decode(JSON.self, from: d) }

    /// N'importe quelle valeur Encodable (réglages d'un bloc…) en JSON.
    static func depuis<T: Encodable>(_ v: T) -> JSON {
        (try? JSONEncoder().encode(v)).flatMap(lire) ?? .nul
    }

    /// Pour les fonctions qui attendent des objets Foundation (réglages par
    /// leur forme JSON) : nombre et booléen en NSNumber, texte en String.
    var foundation: Any {
        switch self {
        case .nul: NSNull()
        case .bool(let b): NSNumber(value: b)
        case .nombre(let n): NSNumber(value: n)
        case .texte(let t): t
        case .liste(let l): l.map(\.foundation)
        case .objet(let o): o.mapValues(\.foundation)
        }
    }
}

extension JSON: ExpressibleByStringLiteral, ExpressibleByBooleanLiteral, ExpressibleByFloatLiteral,
                ExpressibleByIntegerLiteral, ExpressibleByArrayLiteral, ExpressibleByDictionaryLiteral, ExpressibleByNilLiteral {
    nonisolated init(stringLiteral v: String) { self = .texte(v) }
    nonisolated init(booleanLiteral v: Bool) { self = .bool(v) }
    nonisolated init(floatLiteral v: Double) { self = .nombre(v) }
    nonisolated init(integerLiteral v: Int) { self = .nombre(Double(v)) }
    nonisolated init(arrayLiteral v: JSON...) { self = .liste(v) }
    nonisolated init(dictionaryLiteral v: (String, JSON)...) { self = .objet(Dictionary(v, uniquingKeysWith: { $1 })) }
    nonisolated init(nilLiteral: ()) { self = .nul }
}
