import Foundation
import SystemConfiguration

/// Facts about the Mac we're running on.
enum ThisMac {
    /// "Rob's MacBook Pro" (System Settings › General › About › Name).
    static var computerName: String {
        (SCDynamicStoreCopyComputerName(nil, nil) as String?) ?? Host.current().localizedName ?? "Mac"
    }

    /// Bonjour name, e.g. "Robs-MacBook-Pro".
    static var localHostName: String {
        (SCDynamicStoreCopyLocalHostName(nil) as String?) ?? ""
    }

    /// Phase 2: the derived default alias + network name. Phase 3 adds user-edited aliases from the registry.
    static var derivedAliases: [String] {
        var aliases = [AliasDeriver.defaultAlias(computerName: computerName)]
        let network = AliasDeriver.networkAlias(localHostName: localHostName)
        if !network.isEmpty, !aliases.contains(network) { aliases.append(network) }
        return aliases.filter { !$0.isEmpty }
    }
}
