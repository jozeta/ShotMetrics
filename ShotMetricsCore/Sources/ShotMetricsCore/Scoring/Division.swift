/// The IPSC divisions for handgun, pistol caliber carbine and mini rifle, and DMR for training. Their names are the same
/// in every language, so they aren't translated.
public enum Division: String, Sendable, Codable, CaseIterable {
    case open = "Open"
    case standard = "Standard"
    case classic = "Classic"
    case production = "Production"
    case productionOptics = "Production Optics"
    case optics = "Optics"
    case revolver = "Revolver"
    case pccOptics = "PCC Optics"
    case pccIron = "PCC Iron"
    case miniRifleOpen = "Mini Rifle Open"
    case miniRifleStandard = "Mini Rifle Standard"
    /// Designated marksman rifle. Not an IPSC division.
    case dmr = "DMR"
}

/// The limits a division sets for scoring Major and Minor.
public struct DivisionRules: Hashable, Sendable {
    /// `nil` where the division only scores Minor.
    public let minimumPowerFactorForMajor: Int?
    /// 0 where the division has no limit.
    public let minimumPowerFactorForMinor: Int
    /// The lightest bullet, in grains, that can score Major.
    public let minimumBulletWeightForMajor: Int?
    /// The largest cylinder that can score Major.
    public let largestCylinderForMajor: Int?
    /// Where the values come from in the rulebook.
    public let ruleReference: String

    init(major: Int?, minor: Int, bulletWeight: Int? = nil, cylinder: Int? = nil, reference: String) {
        minimumPowerFactorForMajor = major
        minimumPowerFactorForMinor = minor
        minimumBulletWeightForMajor = bulletWeight
        largestCylinderForMajor = cylinder
        ruleReference = reference
    }
}
