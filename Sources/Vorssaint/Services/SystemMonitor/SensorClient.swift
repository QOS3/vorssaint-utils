// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Name-based convenience on top of `SensorClient`. A missing key or an
/// unreadable value is `nil`; nothing is substituted or synthesized.
extension SensorClient {
    func readValue(named name: String) -> Double? {
        guard let key = key(named: name) else { return nil }
        return readValue(key)
    }

    func readBytes(named name: String) -> [UInt8]? {
        guard let key = key(named: name) else { return nil }
        return readBytes(key)
    }
}
