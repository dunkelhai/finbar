import Foundation
import FinbarCore

enum Locations {
    /// `Finbar.app/Contents/Resources/Packs`, or `./Packs` when running from a checkout.
    static var builtInPacks: URL? {
        if let resources = Bundle.main.resourceURL?.appendingPathComponent("Packs"),
           FileManager.default.fileExists(atPath: resources.path) {
            return resources
        }
        let local = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("Packs")
        return FileManager.default.fileExists(atPath: local.path) ? local : nil
    }

    static func discoverPacks(paths: AppPaths, extra: String? = nil) -> PackLoader.Discovery {
        var user = [paths.userPacksDirectory]
        if let extra { user.append(URL(fileURLWithPath: extra)) }
        return PackLoader().discover(builtIn: builtInPacks.map { [$0] } ?? [], user: user)
    }
}
