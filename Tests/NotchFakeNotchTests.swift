// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation
import CoreGraphics

/// Contracts for the fake-notch seam. Every geometry value is built from a
/// CGRect and an isolated UserDefaults suite: no display, camera or hardware
/// access is involved, so these run on any host.
enum NotchFakeNotchTests {
    private static let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)

    private static func withDefaults(_ values: [String: Any] = [:], _ body: (UserDefaults) -> Void) {
        let name = "com.vorssaint.tests.notch-fake-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        var registered: [String: Any] = [
            DefaultsKey.notchSilhouette: NotchSilhouette.capsule.rawValue,
            DefaultsKey.notchSize: NotchSize.spacious.rawValue,
            DefaultsKey.notchCustomWidth: Double(NotchSize.defaultWidth),
            DefaultsKey.notchCustomHeight: Double(NotchSize.defaultHeight),
            DefaultsKey.notchCameraFitWidth: 0.0,
            DefaultsKey.notchCameraFitHeight: 0.0,
            DefaultsKey.notchCapsuleFitWidth: 0.0,
            DefaultsKey.notchCapsuleFitHeight: 0.0,
            DefaultsKey.notchCapsuleFitDrop: 0.0,
            DefaultsKey.notchHideMenuBarGap: false,
            DefaultsKey.notchOutlineEnabled: false,
            DefaultsKey.notchFakeNotch: false,
            DefaultsKey.notchFakeNotchWidth: Double(HackintoshNotchGeometryProvider.defaultCameraWidth),
            DefaultsKey.notchAlwaysVisible: true,
            DefaultsKey.notchReserveMenuBarSpace: false,
        ]
        for (key, value) in values { registered[key] = value }
        defaults.register(defaults: registered)
        body(defaults)
    }

    private static func input(safeAreaTop: CGFloat = 0, left: CGRect? = nil, right: CGRect? = nil,
                              bar: CGFloat = 24, builtIn: Bool = true) -> NotchDisplayGeometryInput {
        NotchDisplayGeometryInput(frame: screen, safeAreaTop: safeAreaTop,
                                  auxiliaryTopLeft: left, auxiliaryTopRight: right,
                                  menuBarHeight: bar, backingScaleFactor: 2,
                                  builtIn: builtIn, displayID: 1)
    }

    static func run(_ suite: TestSuite) {
        suite.expect(Defaults.registeredDefaults[DefaultsKey.notchFakeNotch] as? Bool == false
                 && Defaults.registeredDefaults[DefaultsKey.notchAlwaysVisible] as? Bool == true
                 && Defaults.registeredDefaults[DefaultsKey.notchReserveMenuBarSpace] as? Bool == false
                 && Defaults.registeredDefaults[DefaultsKey.notchFakeNotchWidth] as? Double == 180
                 && Defaults.registeredDefaults[DefaultsKey.notchSilhouette] as? String == NotchSilhouette.capsule.rawValue,
                     "fake notch is off, always visible is on, reservation is off, and real Macs keep the capsule default")
        let english = FeatureStrings.notch(.enUS)
        suite.expect(!english.fakeNotch.isEmpty && !english.fakeNotchHint.isEmpty
                 && !english.fakeNotchAlwaysVisible.isEmpty && !english.fakeNotchReserveMenuBar.isEmpty
                 && !english.fakeNotchWidth.isEmpty,
                     "base English carries every new fake-notch string")

        withDefaults { defaults in
            let provider = DefaultNotchGeometryProvider()
            suite.expect(!provider.simulatesCutout, "the default provider never claims a simulated cutout")
            let flat = provider.geometry(for: input(), defaults: defaults)
            suite.expect(!flat.isNotched && flat.cameraWidth == 0 && flat.floats,
                         "the default provider still draws a flat display as a floating capsule")
            let left = CGRect(x: 600, y: 876, width: 20, height: 24)
            let right = CGRect(x: 820, y: 876, width: 20, height: 24)
            let physical = provider.geometry(for: input(safeAreaTop: 24, left: left, right: right), defaults: defaults)
            suite.expect(physical.isNotched && abs(physical.cameraWidth - 200) < 0.5
                     && abs((physical.physicalCamera?.minX ?? 0) - 620) < 0.5,
                         "the default provider still reads a reported camera housing verbatim")
            suite.expect(NotchSilhouette.effective(in: defaults) == .capsule,
                         "fake mode off leaves the stock silhouette choice alone")
        }

        withDefaults([DefaultsKey.notchFakeNotch: true]) { defaults in
            let provider = HackintoshNotchGeometryProvider()
            suite.expect(provider.simulatesCutout, "the Hackintosh provider declares its cutout simulated")
            let cutout = provider.geometry(for: input(), defaults: defaults)
            suite.expect(cutout.isNotched && !cutout.floats
                     && abs(cutout.cameraWidth - 180) < 0.5
                     && abs((cutout.physicalCamera?.midX ?? 0) - screen.midX) < 0.5
                     && abs(cutout.cameraHeight - 24) < 0.5,
                         "the fake cutout hangs from the menu bar, centered on the built-in display")
            suite.expect(NotchSilhouette.effective(in: defaults) == .notch,
                         "fake mode picks the notch silhouette without changing the saved capsule default")
            let external = provider.geometry(for: input(builtIn: false), defaults: defaults)
            suite.expect(!external.isNotched && external.floats,
                         "a non-built-in display keeps the stock capsule even in fake mode")
            let housing = provider.geometry(for: input(left: CGRect(x: 600, y: 876, width: 20, height: 24),
                                                       right: CGRect(x: 820, y: 876, width: 20, height: 24)),
                                            defaults: defaults)
            suite.expect(abs(housing.cameraWidth - 180) < 0.5,
                         "fake geometry never derives a camera from reported display areas")
        }

        withDefaults([DefaultsKey.notchFakeNotch: true, DefaultsKey.notchFakeNotchWidth: 220.0]) { defaults in
            let wide = HackintoshNotchGeometryProvider().geometry(for: input(), defaults: defaults)
            suite.expect(abs(wide.cameraWidth - 220) < 0.5, "the cutout width is configurable")
        }
        withDefaults([DefaultsKey.notchFakeNotchWidth: 999.0]) { defaults in
            let clamped = HackintoshNotchGeometryProvider().geometry(for: input(), defaults: defaults)
            suite.expect(abs(clamped.cameraWidth - 320) < 0.5, "an out-of-range width is clamped")
        }
        withDefaults([DefaultsKey.notchFakeNotchWidth: 0.0]) { defaults in
            let fallback = HackintoshNotchGeometryProvider().geometry(for: input(), defaults: defaults)
            suite.expect(abs(fallback.cameraWidth - 180) < 0.5, "a missing or zero width falls back to 180")
        }

        let flat = NotchGeometry(screen: screen, safeAreaTop: 0, cameraWidth: 0, silhouette: .capsule)
        let cutout = NotchGeometry(screen: screen, safeAreaTop: 24, cameraWidth: 180)
        func rests(_ geometry: NotchGeometry, simulated: Bool, always: Bool, fullscreen: Bool, open: Bool = false) -> Bool {
            NotchFakeNotchPolicy.keepsAtRest(geometry: geometry, simulatesCutout: simulated,
                                             alwaysVisible: always, hiddenAtRestInFullscreen: fullscreen, isOpen: open)
        }
        suite.expect(!rests(flat, simulated: false, always: true, fullscreen: false),
                     "a display with no cutout still hides at rest")
        suite.expect(rests(cutout, simulated: false, always: false, fullscreen: false),
                     "a real camera keeps the island at rest as before")
        suite.expect(rests(cutout, simulated: true, always: true, fullscreen: false),
                     "fake notch and always visible keep the cutout present at rest")
        suite.expect(!rests(cutout, simulated: true, always: false, fullscreen: false),
                     "turning always visible off restores the stock rest behaviour")
        suite.expect(!rests(cutout, simulated: true, always: true, fullscreen: true),
                     "the fake cutout still yields to a full-screen app at rest")
        suite.expect(rests(cutout, simulated: true, always: true, fullscreen: true, open: true),
                     "a notice or hover still opens the island in full screen")
        var withRoom = flat
        withRoom.compactSideRoom = 0
        suite.expect(rests(withRoom, simulated: false, always: false, fullscreen: false),
                     "measured menu-bar room still keeps a stock island at rest")

        suite.expect(!NotchFakeNotchPolicy.reservesMenuBarRoom(simulatesCutout: true, reserve: false, coversMenus: true)
                 && NotchFakeNotchPolicy.reservesMenuBarRoom(simulatesCutout: true, reserve: true, coversMenus: true)
                 && !NotchFakeNotchPolicy.reservesMenuBarRoom(simulatesCutout: false, reserve: true, coversMenus: true)
                 && NotchFakeNotchPolicy.reservesMenuBarRoom(simulatesCutout: false, reserve: false, coversMenus: false),
                     "only an opt-in fake notch reserves the menu bar; stock Macs keep cover-menus")
    }
}
