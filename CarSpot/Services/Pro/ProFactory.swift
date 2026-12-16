import Foundation

extension AppServices {
    static func makeProService() -> any ProService {
        StorePro()
    }
}
