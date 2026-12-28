import Testing
@testable import ShotMetricsCore

struct EntitlementsTests {
    @Test func proOpensEverything() {
        let pro = Entitlements(hasPro: true, used: [.overlayVideos: 50])
        #expect(ProFeature.allCases.allSatisfy(pro.allows))
        #expect(FreeAllowance.allCases.allSatisfy { pro.allowsOneMore($0, kept: 100) && pro.remaining($0, kept: 100) == nil })
        #expect(!pro.marksVideos)
    }

    @Test func powerFeaturesAreOnlyInPro() {
        let free = Entitlements(hasPro: false)
        #expect(!ProFeature.allCases.contains(where: free.allows))
        #expect(free.marksVideos)
    }

    /// Chosen by Johan on 2026-12-28.
    @Test(arguments: [
        (FreeAllowance.overlayVideos, 3), (.slowVideos, 3), (.timerRuns, 3), (.comparisons, 1), (.matches, 1), (.pictures, 1)
    ])
    func theRestIsFreeAFewTimes(allowance: FreeAllowance, limit: Int) {
        #expect(allowance.limit == limit)
        for count in 0...limit + 1 {
            // Some are counted as they are used up, and the others by how many there are now.
            let free = Entitlements(hasPro: false, used: allowance.isCountedInTotal ? [allowance: count] : [:])
            let kept = allowance.isCountedInTotal ? 0 : count
            #expect(free.remaining(allowance, kept: kept) == max(0, limit - count))
            #expect(free.allowsOneMore(allowance, kept: kept) == (count < limit))
        }
    }

    @Test func oneIsNotTakenFromAnother() {
        let free = Entitlements(hasPro: false, used: [.overlayVideos: 3])
        #expect(!free.allowsOneMore(.overlayVideos) && free.allowsOneMore(.slowVideos) && free.allowsOneMore(.timerRuns))
    }
}
