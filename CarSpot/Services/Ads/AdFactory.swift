import Foundation

extension AppServices {
    static func makeAdService() -> any AdService {
        AppConfig.isAdMobConfigured ? GoogleAdsService() : NoopAds()
    }
}
