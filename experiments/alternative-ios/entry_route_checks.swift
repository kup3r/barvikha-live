// SPDX-License-Identifier: AGPL-3.0-only
@main struct EntryRouteChecks {
    static func main() {
        // A fresh install must not ask for a development Mac or send HTTP.
        precondition(NativeLegacyEntryRoute.resolve(hasOriginalReceipt: false,
            hasPreparedInstallation: false) == .gameFilesRequired)
        precondition(NativeLegacyEntryRoute.resolve(hasOriginalReceipt: true,
            hasPreparedInstallation: false) == .originalInstallation)
        precondition(NativeLegacyEntryRoute.resolve(hasOriginalReceipt: false,
            hasPreparedInstallation: true) == .preparedInstallation)
        // A verified prepared installation wins when both stores exist.
        precondition(NativeLegacyEntryRoute.resolve(hasOriginalReceipt: true,
            hasPreparedInstallation: true) == .preparedInstallation)
        print("PASS: fresh, original, prepared and dual local-resource routes")
    }
}
