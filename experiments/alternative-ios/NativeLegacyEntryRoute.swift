// SPDX-License-Identifier: AGPL-3.0-only
// Barvikha research adaptation: normal SA-MP entry uses local resources.
enum NativeLegacyEntryRoute: Equatable {
    case originalInstallation, preparedInstallation, gameFilesRequired

    static func resolve(hasOriginalReceipt: Bool, hasPreparedInstallation: Bool) -> Self {
        if hasPreparedInstallation { return .preparedInstallation }
        if hasOriginalReceipt { return .originalInstallation }
        return .gameFilesRequired
    }
}
