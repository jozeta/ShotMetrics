import Foundation
import Testing
@testable import ShotMetricsCore

struct DivisionTests {
    @Test func thresholdsMatchTheJanuary2026Rules() {
        let expected: [Division: Int?] = [
            .open: 160, .standard: 170, .classic: 170, .revolver: 170,
            .production: nil, .productionOptics: nil, .optics: nil,
            .pccOptics: nil, .pccIron: nil, .miniRifleOpen: nil, .miniRifleStandard: nil, .dmr: 320
        ]
        let otherMinors: [Division: Int] = [.miniRifleOpen: 0, .miniRifleStandard: 0, .dmr: 150]
        #expect(Set(Division.allCases) == Set(expected.keys))
        for (division, major) in expected {
            #expect(division.rules.minimumPowerFactorForMajor == major, "\(division)")
            #expect(division.rules.minimumPowerFactorForMinor == otherMinors[division] ?? 125, "\(division)")
        }
    }

    /// .22LR has no limit at all, so no load is too weak for it.
    @Test func aMiniRifleIsAlwaysMinor() throws {
        let factor = try #require(PowerFactor(bulletWeightInGrains: 40, velocity: .feetPerSecond(1_050)))
        #expect(factor.rating(in: .miniRifleOpen) == .minor && factor.rating(in: .pccIron) == .belowMinor)
        #expect(PowerSelection.level(.major).level(in: .miniRifleStandard) == .minor)
    }

    /// Saved with every run, so they can't be changed.
    @Test func theNamesStay() {
        #expect(Division.allCases.map(\.rawValue) == [
            "Open", "Standard", "Classic", "Production", "Production Optics", "Optics", "Revolver",
            "PCC Optics", "PCC Iron", "Mini Rifle Open", "Mini Rifle Standard", "DMR"
        ])
    }
}

struct PowerFactorTests {
    private func factor(grains: String, feetPerSecond: String) throws -> PowerFactor {
        let weight = try #require(Decimal(string: grains))
        let velocity = try #require(Decimal(string: feetPerSecond))
        return try #require(PowerFactor(bulletWeightInGrains: weight, velocity: .feetPerSecond(velocity)))
    }

    @Test(arguments: [
        ("125", "1000", 125),
        ("124", "1008.06", 124),       // 124.99944: decimals are ignored, never rounded up
        ("147", "850.35", 125),        // 125.00145
        ("124.5", "1004.016", 124),    // 124.999992
        ("180", "944.5", 170)          // 170.01
    ])
    func ignoresDecimals(grains: String, velocity: String, expected: Int) throws {
        #expect(try factor(grains: grains, feetPerSecond: velocity).value == expected)
    }

    @Test func convertsMetresPerSecondExactly() throws {
        // 304.8 m/s is exactly 1000 ft/s, so this must not land on 124.
        let velocity = try #require(Decimal(string: "304.8"))
        #expect(PowerFactor(bulletWeightInGrains: 125, velocity: .metresPerSecond(velocity))?.value == 125)
    }

    @Test(arguments: [(0, 1_000), (125, 0), (-1, 1_000), (125, -5)])
    func rejectsImpossibleInput(grains: Int, velocity: Int) {
        #expect(PowerFactor(
            bulletWeightInGrains: Decimal(grains), velocity: .feetPerSecond(Decimal(velocity))
        ) == nil)
    }

    @Test func rejectsNumbersTooLargeToBeReal() {
        #expect(PowerFactor(
            bulletWeightInGrains: .greatestFiniteMagnitude, velocity: .feetPerSecond(.greatestFiniteMagnitude)
        ) == nil)
        #expect(PowerFactor(bulletWeightInGrains: .nan, velocity: .feetPerSecond(1_000)) == nil)
    }

    @Test(arguments: [
        (Division.open, "120", "1334", PowerRating.major),      // 160.08
        (.open, "119", "1400", .minor),                         // 166.6, but the bullet is too light for Major
        (.open, "124", "1290", .minor),                         // 159.96
        (.standard, "180", "945", .major),
        (.production, "180", "945", .minor),                    // Major isn't available
        (.optics, "124", "900", .belowMinor)
    ])
    func ratesAgainstTheDivision(division: Division, grains: String, velocity: String, expected: PowerRating) throws {
        #expect(try factor(grains: grains, feetPerSecond: velocity).rating(in: division) == expected)
    }

    @Test(arguments: [(6, PowerRating.major), (7, .minor), (8, .minor)])
    func revolversWithSevenOrMoreRoundsAreMinorOnly(capacity: Int, expected: PowerRating) throws {
        let factor = try factor(grains: "180", feetPerSecond: "945")
        #expect(factor.rating(in: .revolver, cylinderCapacity: capacity) == expected)
        #expect(factor.rating(in: .standard, cylinderCapacity: capacity) == .major)
    }

    /// Loads that land exactly on a whole number, in metres per second. None may fall to the number below.
    @Test func exactLoadsInMetresPerSecondAreNotOneTooLow() {
        // grains * m/s * 10 000 / 3 048 000 is whole when grains * m/s is a multiple of 304.8.
        #expect(PowerFactor(bulletWeightInGrains: 127, velocity: .metresPerSecond(300))?.value == 125)
        #expect(PowerFactor(bulletWeightInGrains: 127, velocity: .metresPerSecond(408))?.value == 170)
        for grains in 80...250 {
            for velocity in 200...500 where grains * velocity * 10 % 3_048 == 0 {
                let factor = PowerFactor(
                    bulletWeightInGrains: Decimal(grains), velocity: .metresPerSecond(Decimal(velocity))
                )
                #expect(factor?.value == grains * velocity * 10 / 3_048, "\(grains) gr at \(velocity) m/s")
            }
        }
    }

    @Test func aRevolverWithUnknownCapacityIsNotAssumedToQualifyForMajor() throws {
        #expect(try factor(grains: "180", feetPerSecond: "950").rating(in: .revolver) == .minor)
    }
}
