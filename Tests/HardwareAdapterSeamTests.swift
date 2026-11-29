// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Host-level checks for the adapter seams. Every assertion here runs without
/// opening a user client, a battery service or a fan; unknown values stay nil.
enum HardwareAdapterSeamTests {
    private final class EmptyBatteryProvider: BatteryProviding {}

    private final class FixedCapacityProvider: MaxCapacityProviding {
        let percent: Int? = 87
    }

    private final class UnknownCapacityProvider: MaxCapacityProviding {
        var percent: Int? { nil }
    }

    /// The helper and hardware sources are not part of the test target's curated
    /// source list (see build.sh). These mirrors keep the generated copies of
    /// the production bodies compiling and check the same capability contract.
    private final class NoCapabilityHardware: FanControlRecoveryContract.FanHardware {
        func validateAutomaticControl() throws {}
        func startCooling(level: Int) throws -> [FanControlFanReading] { [] }
        func updateCooling(level: Int) throws -> [FanControlFanReading] { [] }
        func holdCooling(level: Int) throws {}
        func restoreAutomatic() -> Bool { false }
        func coolingIsIntact() -> Bool { false }
        func readTemperatures() -> FanControlTemperatureSample {
            FanControlTemperatureSample(readings: [], gpuPoweredDown: false)
        }
        func snapshot(isCooling: Bool, endsAt: Date?, stopReason: FanControlStopReason?,
                      coolingLevel: Int?, configuration: FanControlConfiguration?) throws -> FanControlSnapshot {
            FanControlSnapshot(fans: [], isCooling: isCooling, endsAt: endsAt,
                               stopReason: stopReason, coolingLevel: coolingLevel,
                               configuration: configuration, temperatures: nil,
                               gpuPoweredDown: false)
        }
    }

    static func run(_ suite: TestSuite) {
        let empty = EmptyBatteryProvider()
        suite.expect(!empty.batteryInstalled && empty.batteryStateProperties() == nil
                         && empty.estimatedTimeRemaining() == nil,
                     "a battery provider with no source claims no battery and invents no state")

        let unknownCapacity = UnknownCapacityProvider()
        unknownCapacity.refreshIfStale()
        let fixedCapacity = FixedCapacityProvider()
        fixedCapacity.refreshIfStale()
        suite.expect(unknownCapacity.percent == nil && fixedCapacity.percent == 87,
                     "the default capacity refresh leaves a provider's real (or missing) reading unchanged")

        let probe: any MaxCapacityProviding = MaxCapacityProbe.shared
        suite.expect(probe.percent == nil || (1...100).contains(probe.percent ?? -1),
                     "the shipped system_profiler reader is a valid max-capacity delegate")

        let previousMapping = TemperatureSensorSelector.keyMapping
        defer { TemperatureSensorSelector.keyMapping = previousMapping }
        TemperatureSensorSelector.keyMapping = IntelTemperatureKeyMapping()
        suite.expect(TemperatureSensorSelector.isCPUTemperatureKey("TC0P", platform: .generic)
                         && TemperatureSensorSelector.isCPUTemperatureKey("TC0D", platform: .generic)
                         && !TemperatureSensorSelector.isCPUTemperatureKey("Tp01", platform: .generic)
                         && !TemperatureSensorSelector.isCPUTemperatureKey("Tg05", platform: .generic),
                     "the Intel map accepts only real Intel/VirtualSMC temperature keys")
        suite.expect(!TemperatureSensorSelector.isCPUCoreKey("TC0P", platform: .generic)
                         && !TemperatureSensorSelector.hasCPUCoreSet(platform: .generic),
                     "package-level Intel sensors are never presented as a per-core map")
        suite.expect(TemperatureSensorSelector.displayedCPUTemperature(
            readings: [("TC0P", 52.5)], platform: .generic) == 52.5,
                     "a real Intel key still feeds the existing temperature selection")
        TemperatureSensorSelector.keyMapping = previousMapping
        suite.expect(TemperatureSensorSelector.isCPUTemperatureKey("Tp01", platform: .appleM1Family)
                         && TemperatureSensorSelector.isCPUCoreKey("Tp09", platform: .appleM1Family)
                         && TemperatureSensorSelector.hasCPUCoreSet(platform: .appleM1Family),
                     "Apple mapping remains the default delegate for real Macs")

        let noCapability: any FanControlRecoveryContract.FanHardware = NoCapabilityHardware()
        suite.expect(!noCapability.canControlFans,
                     "a fan provider without drivable hardware reports no capability")
    }
}

// MARK: - Generated-body contract mirrors

extension FanControlHardwareContract {
    protocol SensorKey {
        var name: String { get }
    }

    protocol SensorClient<SensorKeyType>: AnyObject {
        associatedtype SensorKeyType: SensorKey
        func keys(where filter: (String) -> Bool) -> [SensorKeyType]
        func key(named name: String) -> SensorKeyType?
        func readValue(_ key: SensorKeyType) -> Double?
        func readBytes(_ key: SensorKeyType) -> [UInt8]?
        func writeValue(_ value: Double, to key: SensorKeyType) throws
        func writeBytes(_ bytes: [UInt8], to key: SensorKeyType) throws
    }
}

extension FanControlHardwareContract.SMCClient.Key: FanControlHardwareContract.SensorKey {}

extension FanControlHardwareContract.SMCClient: FanControlHardwareContract.SensorClient {
    typealias SensorKeyType = FanControlHardwareContract.SMCClient.Key
}

extension FanControlRecoveryContract {
    protocol FanHardware: AnyObject {
        var canControlFans: Bool { get }
        func validateAutomaticControl() throws
        func startCooling(level: Int) throws -> [FanControlFanReading]
        func updateCooling(level: Int) throws -> [FanControlFanReading]
        func holdCooling(level: Int) throws
        func restoreAutomatic() -> Bool
        func coolingIsIntact() -> Bool
        func readTemperatures() -> FanControlTemperatureSample
        func snapshot(isCooling: Bool, endsAt: Date?, stopReason: FanControlStopReason?,
                      coolingLevel: Int?, configuration: FanControlConfiguration?) throws -> FanControlSnapshot
    }
}

extension FanControlRecoveryContract.FanHardware {
    var canControlFans: Bool { false }
}

extension FanControlRecoveryContract.FanControlHardware: FanControlRecoveryContract.FanHardware {}
