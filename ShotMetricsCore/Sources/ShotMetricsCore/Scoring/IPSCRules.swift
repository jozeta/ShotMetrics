// Every number taken from the rulebook lives in this file and nowhere else.
//
// Source: IPSC Handgun Competition Rules, January 2026 Edition (marked-up version, final 29 December 2025),
// read from the Hungarian federation's copy because ipsc.org blocks automated access.
// PCC, Mini Rifle and the rifle limits: IPSC Combined Competition Rules (6 disciplines), January 2026 Edition, final
// 31 January 2026, read from a South African club's copy.
// NOT YET compared with the PDFs on ipsc.org. That check is on the release checklist (docs/PLAN.md, 9.8).

extension Division {
    public var rules: DivisionRules {
        switch self {
        case .open: DivisionRules(major: 160, minor: 125, bulletWeight: 120, reference: "Appendix D1")
        case .standard: DivisionRules(major: 170, minor: 125, reference: "Appendix D2")
        case .classic: DivisionRules(major: 170, minor: 125, reference: "Appendix D3")
        case .production: DivisionRules(major: nil, minor: 125, reference: "Appendix D4")
        case .productionOptics: DivisionRules(major: nil, minor: 125, reference: "Appendix D4a")
        case .revolver: DivisionRules(major: 170, minor: 125, cylinder: 6, reference: "Appendix D5")
        case .optics: DivisionRules(major: nil, minor: 125, reference: "Appendix D6")
        case .pccOptics, .pccIron: DivisionRules(major: nil, minor: 125, reference: "Combined rules, Appendix D10")
        // There are no power factors in Mini Rifle matches.
        case .miniRifleOpen, .miniRifleStandard: DivisionRules(major: nil, minor: 0, reference: "Combined rules, 5.6.1 and Appendix D9")
        // IPSC has no such division, so it has the limits of the rifle divisions.
        case .dmr: DivisionRules(major: 320, minor: 150, reference: "Combined rules, Appendix D7 (rifle)")
        }
    }
}

extension ShotScore {
    /// Points for a hit (Appendix B2 and C), or the penalty for a miss or no-shoot (rule 9.4).
    public func points(at level: PowerLevel) -> Int {
        switch self {
        case .alpha, .steel: 5
        case .charlie: level == .major ? 4 : 3
        case .delta: level == .major ? 2 : 1
        case .miss, .noShoot: -Penalties.pointsEach
        case .extra, .retry: 0
        }
    }
}

extension Penalties {
    /// A miss, a no-shoot and a procedural all cost the same (rules 9.4 and 10.1).
    public static let pointsEach = 10
}
