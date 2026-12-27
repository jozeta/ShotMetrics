import Testing
@testable import ShotMetricsCore

struct EntitlementsTests {
    @Test func proOpensEverything() {
        let pro = Entitlements(hasPro: true, overlayExportsUsed: 50)
        #expect(ProFeature.allCases.allSatisfy(pro.allows))
        #expect(pro.canExportWithOverlay)
        #expect(pro.remainingFreeOverlayExports == nil)
    }

    @Test func freeUsersGetThreeOverlayExports() {
        #expect(Entitlements(hasPro: false, overlayExportsUsed: 0).remainingFreeOverlayExports == 3)
        #expect(Entitlements(hasPro: false, overlayExportsUsed: 2).canExportWithOverlay)
        #expect(!Entitlements(hasPro: false, overlayExportsUsed: 3).canExportWithOverlay)
        #expect(Entitlements(hasPro: false, overlayExportsUsed: 9).remainingFreeOverlayExports == 0)
    }

    @Test func freeUsersDoNotGetProFeatures() {
        let free = Entitlements(hasPro: false, overlayExportsUsed: 0)
        #expect(!ProFeature.allCases.contains(where: free.allows))
    }
}
