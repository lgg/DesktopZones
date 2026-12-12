import AppKit
import CoreGraphics
import Foundation
import Darwin
import ImageIO
import ServiceManagement

@main
enum DesktopZonesSelfTest {
    @MainActor
    static func main() async throws {
        if let code = FinderWorker.runIfRequested() { exit(code) }
        try testFinderWorkerDirectoryCleanup()
        try await testFinderWorkerTransport()
        try await testLateProcessExitObservation()
        testFinderScriptCompilation()
        try await testBoundedLoginProcess()
        require(LoginItemManager.legacyState(for: .enabled) == .enabled, "registered legacy login item is enabled")
        require(LoginItemManager.legacyState(for: .notRegistered) == .legacyNeedsCleanup &&
            LoginItemManager.legacyState(for: .notFound) == .legacyNeedsCleanup,
            "stale legacy registration is not reported as enabled")
        testAXTimeBudget()
        var hover = DropHoverAdmission()
        let hoverKey = DropHoverAdmission.Key(sequence: 1, pasteboardChange: 2)
        require(hover.value(for: hoverKey) == nil, "new drag requires admission")
        hover.store(true, for: hoverKey)
        require(hover.value(for: hoverKey) == true, "same drag reuses presentation hint")
        require(hover.value(for: .init(sequence: 1, pasteboardChange: 3)) == nil &&
            hover.value(for: .init(sequence: 2, pasteboardChange: 2)) == nil, "changed drag or pasteboard invalidates hint")
        hover.reset()
        require(hover.value(for: hoverKey) == nil, "drag exit retires hover hint")
        var readGate = FinderReadGate()
        require(readGate.acquire() && readGate.isOccupied, "first Finder scan reserves slot")
        require(!readGate.acquire(), "overlapping Finder scan refused")
        readGate.release()
        require(readGate.acquire(), "slot reusable after actual completion")
        readGate.release()
        try testPreviewAcceptancePolicy()
        try testNativeHideRecoveryPolicy()
        try testNativeHideEvidenceAndJournal()
        try testNativeHideTransitionSession()
        try await testGroupPublicationContext()
        try testIdentityBatchRootContinuity()
        try await testDirectoryEntrySignatures()
        try await testDirectoryEntryBudget()
        try await testDropOriginVerification()
        try await testCancelledWatcherDoesNotReplay()
        try await testObservationEndpointChanges()
        try await testRevokedRestartFailure()
        try await testRestartReadEndpointChanges()
        try await testInitialReadEndpointChanges()
        try testRoutineBackupRotation()
        var visibility = SessionVisibilityState()
        require(visibility.set(.inactiveSession, active: true) && !visibility.visible, "session inactive hides")
        require(!visibility.set(.systemSleep, active: true), "additional blocker doesn't show")
        require(!visibility.set(.systemSleep, active: false) && !visibility.visible, "wake does not unlock session")
        require(visibility.set(.inactiveSession, active: false) && visibility.visible, "last blocker cleared")
        for visible in [false, true] {
            for drop in [false, true] {
                for modal in [false, true] {
                    for active in [false, true] {
                        for updating in [false, true] {
                            require(ManualCommandPolicy.canStart(visible: visible, dropQueued: drop, modal: modal,
                                finderActive: active, loginUpdating: updating) == (visible && !drop && !modal && !active && !updating),
                                "manual command admission rejects every conflicting context")
                        }
                    }
                }
            }
        }
        require(ManualCommandPolicy.consentStillCurrent(captured: 5, current: 5, allowed: true),
            "unchanged admitted confirmation can proceed")
        require(!ManualCommandPolicy.consentStillCurrent(captured: 5, current: 6, allowed: true) &&
            !ManualCommandPolicy.consentStillCurrent(captured: 5, current: 5, allowed: false),
            "stale or conflicting consent cannot authorize an action")
        for topologyChanged in [false, true] {
            for generationChanged in [false, true] {
                require(AutomaticProfilePolicy.shouldReconsiderAfterRead(
                    topologyChanged: topologyChanged, generationChanged: generationChanged) ==
                    (topologyChanged || generationChanged),
                    "drained profile reader reconsiders changed generation even on the same display topology")
            }
        }
        require(!AutomaticProfilePolicy.shouldReconsiderAfterRead(topologyChanged: false, generationChanged: false),
            "unchanged cancellation cannot cause an automatic profile retry loop")
        let optionalFlags: [Bool?] = [nil, false, true]
        for busy in optionalFlags {
            for pending in optionalFlags {
                for manual in [false, true] {
                    for locked in [false, true] {
                        for visible in [false, true] {
                            for hidden in [false, true] {
                                for tracking in [false, true] {
                                    require(AutomaticProfilePolicy.canRestore(manualAllowed: manual, locked: locked,
                                        sessionVisible: visible, finderBusy: busy, recoveryPending: pending,
                                        quickHidden: hidden, dragTracking: tracking) ==
                                        (manual && locked && visible && busy != true && pending != true && !hidden && !tracking),
                                        "automatic profiles reject conflicting context, including optional Finder controller")
                                }
                            }
                        }
                    }
                }
            }
        }
        require(TerminationSafetyPolicy.decision(modal: true, updatingLogin: false, activeFinder: false) == .waitForModal,
            "system Quit cannot bypass a modal operation")
        require(TerminationSafetyPolicy.decision(modal: false, updatingLogin: true, activeFinder: true) == .waitForLogin,
            "in-flight login service mutation prevents termination")
        require(TerminationSafetyPolicy.decision(modal: false, updatingLogin: false, activeFinder: true) == .cancelFinderAndWait,
            "active Finder operation must drain before graceful termination")
        require(TerminationSafetyPolicy.decision(modal: false, updatingLogin: false, activeFinder: false) == .checkLayout,
            "idle quit verifies layout persistence")
        require(QuickHidePolicy.ancestryBoundary(role: "AXWindow", subrole: "AXFloatingWindow") == .ordinaryWindow,
            "known non-desktop window subrole cannot use layer fallback")
        require(QuickHidePolicy.ancestryBoundary(role: "AXWindow", subrole: nil) == .requiresLayerEvidence,
            "unknown window requires independent layer evidence")
        require(QuickHidePolicy.ancestryBoundary(role: "AXApplication", subrole: nil) == .requiresLayerEvidence,
            "explicit application root permits independent layer check")
        require(QuickHidePolicy.ancestryBoundary(role: "AXLayoutArea", subrole: nil) == .continueTraversal,
            "layout area is not a completed ancestry walk")
        require(QuickHidePolicy.ancestryBoundary(role: "AXDesktop", subrole: nil) == .desktop,
            "desktop is an explicit ancestry boundary")
        require(QuickHidePolicy.acceptsClick(count: 2, modified: false), "plain double click")
        require(QuickHidePolicy.acceptsDesktopHit(role: "AXWindow", hasDesktopAncestor: true, subrole: "AXDesktop"), "explicit desktop subrole")
        require(!QuickHidePolicy.acceptsDesktopHit(role: "AXWindow", hasDesktopAncestor: false, subrole: "AXStandardWindow"), "ordinary window")
        require(QuickHidePolicy.acceptsDesktopLayerFallback(role: "AXLayoutArea", hasOrdinaryWindowAncestor: false, verifiedFinderDesktopLayer: true), "verified desktop layer fallback")
        require(!QuickHidePolicy.acceptsDesktopLayerFallback(role: "AXImage", hasOrdinaryWindowAncestor: false, verifiedFinderDesktopLayer: true), "fallback rejects icons")
        require(!QuickHidePolicy.acceptsDesktopLayerFallback(role: "AXLayoutArea", hasOrdinaryWindowAncestor: true, verifiedFinderDesktopLayer: true), "fallback rejects ordinary windows")
        for subrole in [nil, "AXUnknown"] as [String?] {
            require(QuickHidePolicy.acceptsDesktopLayerFallback(role: "AXWindow", hasOrdinaryWindowAncestor: false,
                verifiedFinderDesktopLayer: true, subrole: subrole), "ambiguous AXWindow requires verified desktop-icon layer")
            require(!QuickHidePolicy.acceptsDesktopLayerFallback(role: "AXWindow", hasOrdinaryWindowAncestor: false,
                verifiedFinderDesktopLayer: false, subrole: subrole), "ambiguous AXWindow without desktop evidence refused")
            require(!QuickHidePolicy.acceptsDesktopLayerFallback(role: "AXWindow", hasOrdinaryWindowAncestor: false,
                verifiedFinderDesktopLayer: true, hasIconAncestor: true, subrole: subrole), "AXWindow icon ancestry refused")
        }
        require(!QuickHidePolicy.acceptsDesktopLayerFallback(role: "AXWindow", hasOrdinaryWindowAncestor: false,
            verifiedFinderDesktopLayer: true, subrole: "AXStandardWindow"), "known Finder window cannot use layer fallback")
        require(!QuickHidePolicy.acceptsDesktopLayerFallback(role: "AXApplication", hasOrdinaryWindowAncestor: false,
            verifiedFinderDesktopLayer: true), "application-wide hit cannot hide")
        for mask in [0, 1] {
            require(QuickHidePolicy.acceptsGlobalLeftEvent(buttonNumber: 0, liveButtons: mask, modified: false),
                "queued left event accepts either live left-button state")
            require(!QuickHidePolicy.acceptsGlobalLeftEvent(buttonNumber: 0, liveButtons: mask, modified: true),
                "modified queued click refused")
            require(!QuickHidePolicy.acceptsGlobalLeftEvent(buttonNumber: 1, liveButtons: mask, modified: false),
                "non-left event refused")
        }
        for mask in [2, 3, 4, 5, 6, 7] {
            require(!QuickHidePolicy.acceptsGlobalLeftEvent(buttonNumber: 0, liveButtons: mask, modified: false),
                "other held buttons refuse global gesture")
        }
        for count in [0, 1, 2, 3] {
            for mask in 0...7 {
                for modified in [false, true] {
                    for button in [0, 1] {
                        let expected = button == 0 && !modified &&
                            ((count == 1 && mask <= 1) || (count == 2 && mask == 0))
                        require(QuickHidePolicy.acceptsCoverRelease(count: count, buttonNumber: button,
                            liveButtons: mask, modified: modified) == expected,
                            "cover release handles queued first click without relaxing final restore")
                    }
                }
            }
        }
        var queuedClick = DesktopDoubleClickState()
        let queuedPoint = CGPoint(x: 10, y: 10)
        queuedClick.down(count: 1, point: queuedPoint,
            eligible: QuickHidePolicy.acceptsGlobalLeftEvent(buttonNumber: 0, liveButtons: 0, modified: false),
            timestamp: 1, maximumInterval: 0.5)
        require(!queuedClick.up(count: 1, point: queuedPoint,
            eligible: QuickHidePolicy.acceptsGlobalLeftEvent(buttonNumber: 0, liveButtons: 1, modified: false),
            timestamp: 1.05), "first queued release is not a double click")
        queuedClick.down(count: 2, point: queuedPoint,
            eligible: QuickHidePolicy.acceptsGlobalLeftEvent(buttonNumber: 0, liveButtons: 0, modified: false),
            timestamp: 1.2, maximumInterval: 0.5)
        require(queuedClick.up(count: 2, point: queuedPoint,
            eligible: QuickHidePolicy.acceptsGlobalLeftEvent(buttonNumber: 0, liveButtons: 0, modified: false),
            timestamp: 1.25), "queued double-click sequence accepted despite live left-bit mismatch")
        var collapsedClick = DesktopDoubleClickState()
        collapsedClick.down(count: 1, point: queuedPoint,
            eligible: QuickHidePolicy.acceptsGlobalLeftEvent(buttonNumber: 0, liveButtons: 0, modified: false),
            timestamp: 2, maximumInterval: 0.5)
        require(!collapsedClick.up(count: 1, point: queuedPoint,
            eligible: QuickHidePolicy.acceptsCoverRelease(count: 1, buttonNumber: 0, liveButtons: 1, modified: false),
            timestamp: 2.05), "collapsed first queued release admits the later press")
        collapsedClick.down(count: 2, point: queuedPoint,
            eligible: QuickHidePolicy.acceptsGlobalLeftEvent(buttonNumber: 0, liveButtons: 0, modified: false),
            timestamp: 2.2, maximumInterval: 0.5)
        require(collapsedClick.up(count: 2, point: queuedPoint,
            eligible: QuickHidePolicy.acceptsCoverRelease(count: 2, buttonNumber: 0, liveButtons: 0, modified: false),
            timestamp: 2.25), "collapsed cover shares final release admission")
        var windowBudget = OverlayWindowBudget()
        require(windowBudget.reserve(size: CGSize(width: 1920, height: 1080), scale: 2), "Retina editor surface fits")
        require(windowBudget.remainingPixels == 128_000_000 - 3840 * 2160, "window budget accounts for scale")
        var acceptedWindows = 0
        for _ in 0..<512 {
            if windowBudget.reserve(size: CGSize(width: 2024, height: 1184), scale: 2) { acceptedWindows += 1 }
        }
        require(acceptedWindows < 512 && windowBudget.remainingPixels >= 0, "aggregate overlapping surfaces limited")
        var countBudget = OverlayWindowBudget()
        for _ in 0..<256 {
            require(countBudget.reserve(size: CGSize(width: 1, height: 1), scale: 1), "small window within count budget")
        }
        require(!countBudget.reserve(size: CGSize(width: 1, height: 1), scale: 1), "window count bounded")
        require(!countBudget.reserve(size: CGSize(width: 10, height: 10), scale: .nan), "nonfinite window scale rejected")
        let fullCover = CGSize(width: 8_000, height: 8_000)
        require(QuickHidePolicy.admitsCoverSurfaces([fullCover, fullCover]),
            "native cover surfaces admit the exact aggregate limit")
        let excessiveCovers = [fullCover, fullCover, CGSize(width: 100, height: 100)]
        require(QuickHidePolicy.snapshotScale(sizes: excessiveCovers) != nil &&
            !QuickHidePolicy.admitsCoverSurfaces(excessiveCovers),
            "downsampled wallpaper cannot authorize excessive native window surfaces")
        require(!QuickHidePolicy.admitsCoverSurfaces([CGSize(width: 16_385, height: 100)]) &&
            !QuickHidePolicy.admitsCoverSurfaces([]), "cover surface admission rejects invalid dimensions and empty topology")
        require(QuickHidePolicy.snapshotScale(totalPixels: 128_000_000) == 0.5, "multi-display cover downsampling")
        require(QuickHidePolicy.snapshotScale(totalPixels: 0) == nil, "invalid pixel budget input")
        let mixedRasters = [CGSize(width: 7680, height: 4320), CGSize(width: 5120, height: 2880)]
        guard let mixedScale = QuickHidePolicy.snapshotScale(sizes: mixedRasters) else {
            require(false, "mixed raster scale available"); return
        }
        let mixedCost = mixedRasters.reduce(0.0) { total, size in
            total + (Double(size.width) * mixedScale).rounded() * (Double(size.height) * mixedScale).rounded()
        }
        require(mixedScale < 1 && mixedCost <= 32_000_000, "rounded mixed-screen aggregate budget")
        let wide = QuickHidePolicy.snapshotScale(sizes: [CGSize(width: 30_000, height: 200)])!
        require((30_000 * wide).rounded() <= 16_384, "per-raster width limit")
        require(QuickHidePolicy.snapshotScale(sizes: [CGSize(width: 0, height: 10)]) == nil, "invalid screen size")
        require(QuickHidePolicy.eventIsFresh(timestamp: 10, now: 10.1), "fresh gesture")
        require(!QuickHidePolicy.eventIsFresh(timestamp: 10, now: 11), "queued stale gesture rejected")
        require(!QuickHidePolicy.eventIsFresh(timestamp: 11, now: 10), "future gesture rejected")
        require(QuickHidePolicy.rasterCost(width: 100, height: 100, budget: 10_000) == 10_000, "raster budget exact fit")
        require(QuickHidePolicy.rasterCost(width: 100, height: 100, budget: 9_999) == nil, "raster budget exceeded")
        var click = DesktopDoubleClickState()
        let point = CGPoint(x: 10, y: 10)
        click.down(count: 2, point: point, eligible: true)
        require(!click.up(count: 2, point: point, eligible: true), "orphan second click rejected")
        click.down(count: 1, point: point, eligible: true)
        require(!click.up(count: 1, point: point, eligible: true), "first click does not trigger")
        click.down(count: 2, point: point, eligible: true)
        require(click.up(count: 2, point: point, eligible: true), "two eligible clicks trigger")
        click.down(count: 1, point: point, eligible: true)
        _ = click.up(count: 1, point: point, eligible: true)
        click.down(count: 2, point: point, eligible: false)
        require(!click.up(count: 2, point: point, eligible: true), "ineligible second press rejected")
        click.down(count: 1, point: point, eligible: true, timestamp: 10, maximumInterval: 0.5)
        _ = click.up(count: 1, point: point, eligible: true, timestamp: 10.1)
        click.down(count: 2, point: point, eligible: true, timestamp: 12, maximumInterval: 0.5)
        require(!click.up(count: 2, point: point, eligible: true, timestamp: 12.1), "expired first click rejected")
        click.down(count: 1, point: point, eligible: true, timestamp: 20, maximumInterval: 0.5)
        _ = click.up(count: 1, point: point, eligible: true, timestamp: 20.1)
        click.down(count: 2, point: point, eligible: true, timestamp: 20.2, maximumInterval: 0.5)
        require(!click.up(count: 2, point: point, eligible: true, timestamp: 21), "long held second click rejected")
        click.down(count: 1, point: point, eligible: true, timestamp: 30, maximumInterval: 0.5)
        _ = click.up(count: 1, point: point, eligible: true, timestamp: 29)
        click.down(count: 2, point: point, eligible: true, timestamp: 30.1, maximumInterval: 0.5)
        require(!click.up(count: 2, point: point, eligible: true, timestamp: 30.2), "out of order timestamps rejected")
        click.down(count: 1, point: point, eligible: true, timestamp: 40, maximumInterval: 0.5)
        _ = click.up(count: 1, point: point, eligible: true, timestamp: 40.4)
        click.down(count: 2, point: point, eligible: true, timestamp: 40.7, maximumInterval: 0.5)
        require(!click.up(count: 2, point: point, eligible: true, timestamp: 40.8), "first hold cannot extend double-click interval")
        click.down(count: 1, point: point, eligible: true, timestamp: 50, maximumInterval: 0.5)
        _ = click.up(count: 1, point: point, eligible: true, timestamp: 50.1)
        click.down(count: 2, point: point, eligible: true, timestamp: 50.2, maximumInterval: 0.5)
        click.down(count: 2, point: point, eligible: true, timestamp: 50.3, maximumInterval: 0.5)
        require(!click.up(count: 2, point: point, eligible: true, timestamp: 50.4), "duplicate second press invalidates gesture")
        let preferenceSuite = "DesktopZonesGeneralTests." + UUID().uuidString
        let preferenceDefaults = UserDefaults(suiteName: preferenceSuite)!
        defer { preferenceDefaults.removePersistentDomain(forName: preferenceSuite) }
        let general = GeneralSettings(defaults: preferenceDefaults)
        require(general.fallback == .refuse && !general.shortcutEnabled, "safe preference defaults")
        require(L10n.text("Edit Layout", language: .russian) == "Редактировать раскладку", "Russian UI translation")
        require(L10n.text("Edit Layout", language: .english) == "Edit Layout", "English UI translation")
        require(L10n.text("unknown", language: .russian) == "unknown", "unknown translation fallback")
        require(!general.lockedDropTargets, "locked drop targets disabled by default")
        general.lockedDropTargets = true
        general.language = .russian
        general.fallback = .solid
        general.shortcut = .controlShiftH
        general.shortcutEnabled = true
        let reopened = GeneralSettings(defaults: preferenceDefaults)
        require(reopened.fallback == .solid && reopened.shortcut == .controlShiftH && reopened.shortcutEnabled && reopened.language == .russian && reopened.lockedDropTargets, "preferences persist")
        require(!QuickHidePolicy.acceptsClick(count: 3, modified: false), "triple click rejected")
        require(!QuickHidePolicy.acceptsClick(count: 2, modified: true), "modified click rejected")
        require(QuickHidePolicy.acceptsDesktopHit(role: "AXDesktop", hasDesktopAncestor: false), "desktop role")
        require(QuickHidePolicy.acceptsDesktopHit(role: "AXLayoutArea", hasDesktopAncestor: true), "desktop layout area")
        require(!QuickHidePolicy.acceptsDesktopHit(role: "AXLayoutArea", hasDesktopAncestor: false), "ordinary Finder window rejected")
        require(!QuickHidePolicy.acceptsDesktopHit(role: "AXImage", hasDesktopAncestor: true), "icon rejected")
        require(!QuickHidePolicy.acceptsDesktopHit(role: "AXGroup", hasDesktopAncestor: true), "ambiguous group rejected")
        require(!QuickHidePolicy.acceptsDesktopHit(role: "AXLayoutArea", hasDesktopAncestor: true, hasIconAncestor: true),
            "layout area beneath an icon cannot trigger Quick Hide")
        require(!QuickHidePolicy.acceptsDesktopLayerFallback(role: "AXScrollArea", hasOrdinaryWindowAncestor: false,
            verifiedFinderDesktopLayer: true, hasIconAncestor: true),
            "verified layer cannot override icon ancestry")
        try await withTemporaryLayoutAsync { url in
            let large = CGSize(width: 1440, height: 900)
            let small = CGSize(width: 800, height: 600)
            let store = LayoutStore(storageURL: url, viewport: large)
            store.updateDisplays(["main": large, "external": small], primary: "main")
            require(store.zones(on: "main").count == 1, "legacy zone assigned")
            store.addZone(on: "external")
            let added = store.zones(on: "external")[0]
            store.rename(id: added.id, name: "  Work  ")
            require(store.configure(id: added.id, transparency: 0.5, extensions: ["pdf"], exclusions: ["private.pdf"]), "valid zone settings accepted")
            require(!store.configure(id: added.id, transparency: .nan, extensions: [], exclusions: []), "invalid transparency rejected")
            require(store.zones(on: "external").first?.extensionRules == ["pdf"], "invalid setting preserves prior rules")
            store.setCollapsed(id: added.id, collapsed: true)
            store.flushSave()
            store.updateDisplays(["main": large], primary: "main")
            require(store.zones(on: "external").isEmpty, "disconnected zone not rendered")
            require(store.zones.count == 2, "disconnected zone retained")
            let loaded = LayoutStore(storageURL: url, viewport: large)
            loaded.updateDisplays(["main": large, "external": small], primary: "main")
            require(loaded.zones(on: "external").first?.name == "Work", "name and display persisted")
            require(loaded.zones(on: "external").first?.transparencyOverride == 0.5, "zone appearance persisted")
            require(loaded.zones(on: "external").first?.extensionRules == ["pdf"], "zone rules persisted")
            require(loaded.zones(on: "external").first?.collapsed == true, "collapsed state persisted")
            require(loaded.zones(on: "external").first?.id == added.id, "reconnected zone retains identity")
            let topology = LayoutTopology(primaryID: "main", screens: [
                .init(id: "main", x: 0, y: 0, width: 1440, height: 900, scale: 2)
            ])
            let otherTopology = LayoutTopology(primaryID: "main", screens: [
                .init(id: "main", x: 0, y: 0, width: 1440, height: 900, scale: 2),
                .init(id: "external", x: -800, y: 900, width: 800, height: 600, scale: 1)
            ])
            let mapped = FinderCoordinateMapper.map(zones: loaded.zones(on: "external"), topology: otherTopology)!
            require(mapped[0].x == loaded.zones(on: "external")[0].x - 800, "negative display x")
            require(mapped[0].y == loaded.zones(on: "external")[0].y - 600, "top display y conversion")
            require(FinderCoordinateMapper.accepts(position: [-10, -10], topology: otherTopology), "negative Finder coordinates")
            require(!FinderCoordinateMapper.containsFootprint(position: [1, 1], metrics: .baseline, topology: topology),
                "anchor inside screen is not enough when footprint crosses edge")
            require(FinderCoordinateMapper.containsFootprint(position: [200, 200], metrics: .baseline, topology: topology),
                "complete footprint fits screen")
            require(!FinderCoordinateMapper.accepts(position: [3000, 0], topology: otherTopology), "outside display rejected")
            let mirrored = LayoutTopology(primaryID: "main", screens: [
                .init(id: "main", x: 0, y: 0, width: 1440, height: 900, scale: 2),
                .init(id: "external", x: 0, y: 0, width: 800, height: 600, scale: 1)
            ])
            require(FinderCoordinateMapper.map(zones: loaded.zones(on: "external"), topology: mirrored) == nil, "ambiguous mirrored Finder mapping blocked")
            require(!FinderCoordinateMapper.accepts(position: [200, 200], topology: mirrored),
                "ambiguous topology rejects standalone anchor validation")
            require(!FinderCoordinateMapper.containsFootprint(position: [200, 200], metrics: .baseline, topology: mirrored),
                "ambiguous topology rejects standalone footprint validation")
            require(!FinderCoordinateMapper.accepts(position: [1200, 800], topology: mirrored),
                "an unshared region does not make an ambiguous topology safe")
            require(FinderCoordinateMapper.validatedFrames(for: mirrored) == nil,
                "bulk validation refuses ambiguous topology")
            if let frames = FinderCoordinateMapper.validatedFrames(for: otherTopology) {
                for point in [[-10, -10], [200, 200], [3000, 0], [Int.max, 0], [1]] {
                    require(frames.accepts(position: point) == FinderCoordinateMapper.accepts(position: point, topology: otherTopology),
                        "bulk and single anchor validation agree")
                    require(frames.containsFootprint(position: point, metrics: .baseline) ==
                        FinderCoordinateMapper.containsFootprint(position: point, metrics: .baseline, topology: otherTopology),
                        "bulk and single footprint validation agree")
                }
            } else { require(false, "valid topology prepares reusable frames") }
            let profiles = LayoutProfileStore(url: url.deletingLastPathComponent().appendingPathComponent("profiles.json"))
            let emptyCatalog = try await profiles.captureBaselineAsync()
            require(emptyCatalog.bytes == nil, "async profile capture preserves missing catalog")
            try await profiles.save(name: "Work", topology: topology, zones: loaded.zones, automatic: true)
            let backgroundCatalog = try await profiles.captureBaselineAsync()
            let foregroundCatalog = try profiles.captureBaseline()
            require(backgroundCatalog.bytes == foregroundCatalog.bytes, "async profile capture binds exact catalog bytes")
            try profiles.requireBaseline(backgroundCatalog)
            do {
                try profiles.requireBaseline(emptyCatalog)
                require(false, "async capture of missing catalog becomes stale after save")
            } catch {}
            do {
                try await profiles.save(name: "Stale", topology: topology, zones: loaded.zones, automatic: false, expected: emptyCatalog)
                require(false, "stale profile catalog confirmation rejected")
            } catch {}
            let profile = try profiles.automatic(for: topology)!
            let sameBaseline = try profiles.captureBaseline()
            try await profiles.save(name: "Work", topology: topology, zones: loaded.zones, automatic: true)
            let sameAfter = try profiles.captureBaseline()
            require(sameAfter.bytes == sameBaseline.bytes, "unchanged profile save does not rewrite catalog")
            var validationCount = 0
            do {
                try await profiles.save(name: "Cancelled", topology: topology, zones: loaded.zones, automatic: false) {
                    validationCount += 1
                    if validationCount == 2 { throw CancellationError() }
                }
                require(false, "late profile cancellation must abort")
            } catch is CancellationError {}
            let afterCancellation = try profiles.captureBaseline()
            require(validationCount == 2 && afterCancellation.bytes == sameBaseline.bytes,
                "cancelled staged profile leaves active catalog unchanged")
            let capturedCatalog = try profiles.captureBaseline()
            try await profiles.save(name: "Other", topology: topology, zones: loaded.zones, automatic: false)
            do {
                try await profiles.remove(id: profile.id, expected: profile, expectedCatalog: capturedCatalog)
                require(false, "stale catalog cannot remove a profile even when the profile itself is unchanged")
            } catch {}
            let remainingProfiles = try profiles.matching(topology)
            require(remainingProfiles.contains(profile) && remainingProfiles.count == 2, "stale removal preserves both profiles")
            do {
                try await profiles.save(name: "Work", topology: topology, zones: loaded.zones,
                    automatic: true, expected: capturedCatalog)
                require(false, "stale no-op save must verify the live catalog")
            } catch {}
            do {
                try await profiles.remove(id: UUID(), expectedCatalog: capturedCatalog)
                require(false, "stale no-op removal must verify the live catalog")
            } catch {}
            let beforeNoop = try profiles.captureBaseline()
            try await profiles.save(name: "Work", topology: topology, zones: loaded.zones, automatic: true)
            let afterNoop = try profiles.captureBaseline()
            require(beforeNoop.bytes == afterNoop.bytes, "saving an unchanged first profile does not reorder the catalog")
            let catalogURL = url.deletingLastPathComponent().appendingPathComponent("profiles.json")
            guard let catalogBytes = afterNoop.bytes else { throw LayoutProfileError.invalid }
            let originalVersion = try ManagedStateFile.ownedVersion(at: catalogURL)
            func replaceCatalogWithIdenticalBytes() throws {
                let independent = catalogURL.deletingLastPathComponent().appendingPathComponent(UUID().uuidString)
                try ManagedStateFile.createExclusive(catalogBytes, at: independent)
                try FileManager.default.removeItem(at: catalogURL)
                try FileManager.default.moveItem(at: independent, to: catalogURL)
            }
            try replaceCatalogWithIdenticalBytes()
            let replacementVersion = try ManagedStateFile.ownedVersion(at: catalogURL)
            require(replacementVersion != originalVersion, "independent catalog replacement changes identity")
            do {
                try profiles.requireBaseline(afterNoop)
                require(false, "same-byte catalog replacement invalidates confirmation")
            } catch LayoutProfileError.invalid {}
            do {
                try await profiles.save(name: "Work", topology: topology, zones: loaded.zones,
                    automatic: true, expected: afterNoop)
                require(false, "same-byte replacement rejects stale no-op save")
            } catch LayoutProfileError.invalid {}
            do {
                try await profiles.remove(id: profile.id, expected: profile, expectedCatalog: afterNoop)
                require(false, "same-byte replacement rejects stale removal")
            } catch LayoutProfileError.invalid {}
            let replacementBytes = try ManagedStateFile.read(catalogURL)
            let preservedVersion = try ManagedStateFile.ownedVersion(at: catalogURL)
            require(replacementBytes == catalogBytes && preservedVersion == replacementVersion,
                "stale catalog operations preserve the independent replacement")
            let freshCatalog = try await profiles.captureBaselineAsync()
            try profiles.requireBaseline(freshCatalog)
            var lateValidationCount = 0
            do {
                try await profiles.save(name: "Late replacement", topology: topology, zones: loaded.zones,
                    automatic: false, expected: freshCatalog) {
                    lateValidationCount += 1
                    if lateValidationCount == 2 { try replaceCatalogWithIdenticalBytes() }
                }
                require(false, "same-byte replacement after staging must prevent publication")
            } catch LayoutProfileError.invalid {}
            let lateBytes = try ManagedStateFile.read(catalogURL)
            let lateVersion = try ManagedStateFile.ownedVersion(at: catalogURL)
            require(lateValidationCount == 2 && lateBytes == catalogBytes && lateVersion != replacementVersion,
                "late same-byte replacement survives staged mutation")
            let currentCatalog = try profiles.captureBaseline()
            try profiles.requireBaseline(currentCatalog)
            let otherStore = LayoutProfileStore(url: url.deletingLastPathComponent().appendingPathComponent("other-profiles.json"))
            do {
                try otherStore.requireBaseline(emptyCatalog)
                require(false, "profile baseline is bound to the original store")
            } catch {}
            require(profile.zones.count == 1, "profile contains only topology zones")
            try await loaded.restoreProfile(profile, topology: topology)
            try await profiles.save(name: "Work", topology: topology, zones: loaded.zones, automatic: false)
            let profileBackups = try FileManager.default.contentsOfDirectory(at: url.deletingLastPathComponent(), includingPropertiesForKeys: nil)
            require(profileBackups.contains { $0.lastPathComponent.hasPrefix("layout-profiles.previous-") }, "profile replacement keeps backup")
            require(loaded.zones(on: "external").first?.id == added.id, "profile preserves disconnected zones")
            let snapshot = url.deletingLastPathComponent().appendingPathComponent("snapshot.json")
            try await loaded.exportLayout(to: snapshot)
            require(loaded.transfer(id: added.id, to: "main"), "transfer to connected display")
            require(loaded.zones(on: "external").isEmpty, "old display no longer owns transferred zone")
            require(!loaded.transfer(id: added.id, to: "unavailable"), "unknown display rejected")
            try await loaded.importLayout(from: snapshot)
            require(loaded.zones(on: "external").first?.id == added.id, "snapshot restores display assignment")
            let bad = url.deletingLastPathComponent().appendingPathComponent("bad.json")
            try Data("invalid".utf8).write(to: bad)
            do {
                try await loaded.importLayout(from: bad)
                require(false, "bad snapshot rejected")
            } catch {
                require(loaded.zones(on: "external").first?.id == added.id, "invalid import preserves state")
            }
        }
        let viewport = CGSize(width: 1440, height: 900)
        let defaultZone = ZoneLayout.defaultZones(in: viewport)[0]
        let dropRects = ZoneLayout.lockedDropRects(zones: [defaultZone], viewport: viewport)
        require(dropRects.count == 1, "eligible zone receives a drop strip")
        require(dropRects[defaultZone.id]?.maxY ?? 0 < defaultZone.y, "drop strip is outside zone body")
        var clippedDropZone = defaultZone
        clippedDropZone.x = -20
        require(ZoneLayout.lockedDropRects(zones: [clippedDropZone], viewport: viewport).isEmpty, "offscreen drop strip rejected")
        var blockedDropZone = defaultZone
        blockedDropZone.id = "blocker"
        blockedDropZone.y -= 200
        let blockedDropRects = ZoneLayout.lockedDropRects(zones: [defaultZone, blockedDropZone], viewport: viewport)
        require(blockedDropRects[defaultZone.id] == nil, "drop strip avoids another panel")
        var ruleZone = defaultZone
        ruleZone.extensionRules = [" .PDF ", "<folder>"]
        ruleZone.excludedNames = ["private.pdf"]
        let pdf = FinderDesktopEntry(name: "report.pdf", position: [100, 100], nameExtension: "PDF")
        let excludedPDF = FinderDesktopEntry(name: "private.pdf", position: [200, 100], nameExtension: "pdf")
        let rulesSnapshot = FileMembershipSnapshot(finderItemCount: 2,
            memberships: [ZoneFileMembership(zone: FileZoneGeometry(zone: ruleZone), items: [])],
            outsideItems: [pdf, excludedPDF], failures: [])
        require(OrganizationRules.snapshotMatchesZones(rulesSnapshot, zones: [ruleZone]), "matching rule snapshot")
        var staleRuleZone = ruleZone
        staleRuleZone.x += 1
        require(!OrganizationRules.snapshotMatchesZones(rulesSnapshot, zones: [staleRuleZone]), "stale rule geometry rejected")
        var laterRule = ruleZone
        laterRule.id = "later-rule"
        require(OrganizationRules.firstTargets(zones: [ruleZone, laterRule])["pdf"] == ruleZone.id,
            "compiled rules retain first matching zone")
        var closedRule = ruleZone
        closedRule.collapsed = true
        require(OrganizationRules.firstTargets(zones: [closedRule, laterRule])["pdf"] == laterRule.id,
            "compiled rules skip collapsed first target")
        var largeRules: [Zone] = []
        for index in 0..<512 {
            var zone = ruleZone
            zone.id = "rule-\(index)"
            zone.extensionRules = (0..<256).map { " ext-\(index)-\($0) " }
            largeRules.append(zone)
        }
        let compiled = OrganizationRules.firstTargets(zones: largeRules)
        require(compiled.count == 512 * 256 && compiled["ext-511-255"] == "rule-511",
            "maximum rule matrix compiled once without loss")
        let noMatchItems = (0..<4096).map { index in
            FinderDesktopEntry(name: "no-match-\(index).xyz", position: [index, 0], nameExtension: "xyz")
        }
        let maxRulesSnapshot = FileMembershipSnapshot(finderItemCount: noMatchItems.count,
            memberships: largeRules.map { ZoneFileMembership(zone: FileZoneGeometry(zone: $0), items: []) },
            outsideItems: noMatchItems, failures: [], iconMetrics: .baseline)
        let noMatchPlan = try OrganizationRules.preview(snapshot: maxRulesSnapshot, zones: largeRules,
            eligible: { _ in true }, groupByType: false)
        require(noMatchPlan.moves.isEmpty && noMatchPlan.warnings.isEmpty,
            "maximum rule matrix and item count safely produce an empty unmatched plan")
        var conflicts = OrganizationRules.Conflicts()
        for index in 0..<4096 { conflicts.add("Conflict \(index)") }
        require(conflicts.count == 4096 && conflicts.messages.count == 65 &&
            conflicts.messages.last == "Additional conflicts: 4032", "conflict report bounded without dropping count")
        for count in [0, 1, 2, 5, 4096] {
            let key = "Arrange %ld Finder icons in Zones?"
            require(L10n.count(key, count, language: .english) == "Arrange \(count) Finder icons in Zones?",
                "English count formatting")
            require(L10n.count(key, count, language: .russian) == "Разместить значки Finder в зонах (количество: \(count))?",
                "Russian count formatting")
        }
        let localizedCountKeys = [
            "Save %ld current group memberships?",
            "Restore %ld saved group members?",
            "Assign %ld Desktop items to this zone?",
            "Resize Zones and reflow %ld icons?",
            "Reflow %ld captured icons into the resized Zones?",
            "Desktop Zones will temporarily preserve the current members of %ld populated Zone(s), then enter Edit Layout. Resize or move the Zones and choose Lock Layout. A complete reflow preview will appear before any Finder coordinates change. New items that enter a Zone during editing will not be added."
        ]
        for key in localizedCountKeys {
            require(L10n.text(key, language: .russian) != key, "confirmation has Russian translation")
            for count in [0, 1, 2, 5, 4096] {
                let en = L10n.count(key, count, language: .english)
                let ru = L10n.count(key, count, language: .russian)
                require(en.contains(String(count)) && ru.contains(String(count)) &&
                    !en.contains("%ld") && !ru.contains("%ld") && en != ru,
                    "both locales interpolate count without losing translated warning")
            }
        }
        let rulesPreview = try OrganizationRules.preview(snapshot: rulesSnapshot, zones: [ruleZone],
            eligible: { _ in true }, groupByType: false)
        require(rulesPreview.moves.map(\.name) == ["report.pdf"], "extension rule and exclusion")
        let protectedRule = try OrganizationRules.preview(snapshot: rulesSnapshot, zones: [ruleZone],
            eligible: { _ in true }, groupByType: false, savedAssignments: ["report.pdf": "disconnected-zone"])
        require(protectedRule.moves.isEmpty, "rules cannot override saved assignment on a disconnected display")
        var collapsedRule = ruleZone
        collapsedRule.collapsed = true
        require(!OrganizationRules.snapshotMatchesZones(rulesSnapshot, zones: [collapsedRule]), "collapse changes invalidate stale snapshot")
        let closedSnapshot = FileMembershipSnapshot(finderItemCount: 1,
            memberships: [ZoneFileMembership(zone: FileZoneGeometry(zone: collapsedRule),
                items: [FinderDesktopEntry(name: "closed.pdf", position: [10, 10])])], outsideItems: [], failures: [])
        let closedPlan = FileArrangementPlanner.plan(closedSnapshot)
        require(closedPlan.moves.isEmpty && !closedPlan.warnings.isEmpty, "collapsed populated zone refuses arrangement")
        let noEligible = try OrganizationRules.preview(snapshot: rulesSnapshot, zones: [ruleZone],
            eligible: { _ in false }, groupByType: false)
        require(noEligible.moves.isEmpty, "unidentified item not organized")
        let dropPreview = try OrganizationRules.dropPreview(snapshot: rulesSnapshot, zones: [ruleZone],
            names: ["private.pdf"], targetID: ruleZone.id, eligible: { _ in true }, groupByType: false)
        require(dropPreview.moves.map(\.name) == ["private.pdf"], "explicit drag bypasses automatic exclusions")
        do {
            _ = try OrganizationRules.dropPreview(snapshot: rulesSnapshot, zones: [ruleZone],
                names: ["missing.pdf"], targetID: ruleZone.id, eligible: { _ in true }, groupByType: false)
            require(false, "unknown drag item rejected")
        } catch {}
        let identity = DesktopFileIdentity(volume: "test-volume", inode: 42, created: Date(timeIntervalSince1970: 100))
        let item = FinderDesktopEntry(name: "original.txt", position: [1100, 250])
        let captured = FileMembershipSnapshot(finderItemCount: 1,
            memberships: [ZoneFileMembership(zone: FileZoneGeometry(zone: defaultZone), items: [item])],
            outsideItems: [], failures: [])
        let saved = try PersistentMembershipStore.makeDocument(snapshot: captured) { _ in identity }
        let renamed = FinderDesktopEntry(name: "renamed.txt", position: [100, 100])
        let observed = FileMembershipSnapshot(finderItemCount: 1, memberships: [],
            outsideItems: [renamed], failures: [])
        let restored = try PersistentMembershipStore.retarget(document: saved, observed: observed,
            zones: [defaultZone]) { _ in identity }
        require(restored.memberships[0].items == [renamed], "saved group follows stable identity after rename")
        var collapsedSavedZone = defaultZone
        collapsedSavedZone.collapsed = true
        let collapsedRestore = try PersistentMembershipStore.retarget(document: saved, observed: observed,
            zones: [collapsedSavedZone]) { _ in identity }
        require(collapsedRestore.isComplete && collapsedRestore.memberships[0].items.isEmpty &&
            collapsedRestore.outsideItems == [renamed], "collapsed group members remain untouched obstacles")
        require(FileArrangementPlanner.plan(collapsedRestore).moves.isEmpty, "no coordinate moves into a collapsed saved group")
        var otherZone = defaultZone
        otherZone.id = "expanded-other"
        otherZone.x = 0
        otherZone.y = 0
        otherZone.width = 300
        otherZone.height = 300
        let otherIdentity = DesktopFileIdentity(volume: "test-volume", inode: 987, created: identity.created)
        let otherItem = FinderDesktopEntry(name: "other.txt", position: [500, 500])
        let hiddenItem = FinderDesktopEntry(name: renamed.name, position: [Int(defaultZone.x + 50), Int(defaultZone.y + 50)])
        let combinedDocument = PersistentZoneDocument(version: 1, members: saved.members + [
            PersistentZoneMember(identity: otherIdentity, zoneID: otherZone.id)
        ])
        let combinedObserved = FileMembershipSnapshot(finderItemCount: 2, memberships: [],
            outsideItems: [hiddenItem, otherItem], failures: [])
        let combinedRestore = try PersistentMembershipStore.retarget(document: combinedDocument, observed: combinedObserved,
            zones: [collapsedSavedZone, otherZone]) { $0 == otherItem.name ? otherIdentity : identity }
        let combinedPlan = FileArrangementPlanner.plan(combinedRestore)
        require(combinedPlan.warnings.isEmpty && combinedPlan.moves.map(\.name) == [otherItem.name] &&
            combinedRestore.outsideItems == [hiddenItem], "expanded group can restore independently of collapsed group")
        let unavailable = try PersistentMembershipStore.retarget(document: saved, observed: observed,
            zones: []) { _ in identity }
        require(unavailable.isComplete && unavailable.outsideItems == [renamed], "unavailable saved zone leaves icon untouched")
        let noDesktop = PersistentMembershipStore(desktop: nil)
        do { _ = try noDesktop.identity(for: "test.txt"); require(false, "unavailable desktop must not crash or identify") }
        catch {}
        let transaction = PendingFinderTransaction(version: 1, action: "ARRANGE",
            document: FileArrangementUndoDocument(version: 1, createdAt: "test",
                items: [FileArrangementUndoItem(name: "original.txt", originalPosition: [100, 100],
                    targetPosition: [200, 200], identity: identity)]))
        require(transaction.isValid, "valid recovery journal")
        require(transaction.acceptsActiveUndo(nil), "recovery permits missing active undo")
        require(transaction.acceptsActiveUndo(transaction.document), "recovery permits own active undo")
        var firstExactTransaction = transaction
        let firstCommittedBytes = try transaction.document.encodedForStorage()
        firstExactTransaction.committedUndoDigest = PendingFinderTransaction.digest(firstCommittedBytes)
        require(firstExactTransaction.isValid && firstExactTransaction.acceptsActiveUndoBytes(firstCommittedBytes),
            "first arrangement accepts exact committed endpoint")
        var independentlyRewritten = firstCommittedBytes
        independentlyRewritten.append(Data("\n ".utf8))
        require(!firstExactTransaction.acceptsActiveUndoBytes(independentlyRewritten),
            "first arrangement rejects same-content rewritten Undo")
        firstExactTransaction.committedUndoDigest = Data([0])
        require(!firstExactTransaction.isValid, "invalid commit digest length rejected")
        let unrelatedUndo = FileArrangementUndoDocument(version: 1, createdAt: "other",
            items: [FileArrangementUndoItem(name: "original.txt", originalPosition: [50, 50],
                targetPosition: [90, 90], identity: identity)])
        require(!transaction.acceptsActiveUndo(unrelatedUndo), "unrelated undo blocks recovery")
        let undoTransaction = PendingFinderTransaction(version: 1, action: "UNDO",
            document: FileArrangementUndoDocument(version: 1, createdAt: "undo", items: transaction.originalUndoItems),
            previousUndo: transaction.document)
        require(undoTransaction.acceptsActiveUndo(transaction.document), "interrupted undo recognizes original record")
        require(!undoTransaction.acceptsActiveUndo(unrelatedUndo), "interrupted undo rejects unrelated record")
        var corruptUndoTransaction = undoTransaction
        corruptUndoTransaction.previousUndo = unrelatedUndo
        require(!corruptUndoTransaction.isValid, "interrupted Undo rejects mismatched predecessor")
        var exactUndoTransaction = undoTransaction
        var predecessorBytes = try transaction.document.encodedForStorage()
        predecessorBytes.append(Data("\n ".utf8))
        exactUndoTransaction.previousUndoBytes = predecessorBytes
        require(exactUndoTransaction.isValid && exactUndoTransaction.acceptsActiveUndoBytes(predecessorBytes),
            "exact predecessor bytes validate")
        let reformatted = try transaction.document.encodedForStorage()
        require(!exactUndoTransaction.acceptsActiveUndoBytes(reformatted),
            "same-content external predecessor rewrite is not accepted")
        exactUndoTransaction.previousUndoBytes = try unrelatedUndo.encodedForStorage()
        require(!exactUndoTransaction.isValid, "raw predecessor must match decoded document")
        require(transaction.document.hasChanges, "changed transaction recognized")
        let same = FileArrangementUndoItem(name: "original.txt", originalPosition: [100, 100], targetPosition: [100, 100], identity: identity)
        let unchanged = FileArrangementUndoDocument(version: 1, createdAt: "test", items: [same])
        require(unchanged.isValidForWrites && !unchanged.hasChanges, "unchanged transaction recognized")
        let duplicateIdentity = FileArrangementUndoItem(name: "another.txt", originalPosition: [300, 300], targetPosition: [400, 400], identity: identity)
        require(!FileArrangementUndoDocument(version: 1, createdAt: "test", items: [same, duplicateIdentity]).isValidForWrites, "ambiguous journal identities rejected")
        let recover = try transaction.recoveryMoves(observed: [FinderDesktopEntry(name: "original.txt", position: [200, 200])])
        require(recover.first?.targetPosition == [100, 100], "recovery restores original endpoint")
        let alreadyRestored = try transaction.recoveryMoves(observed: [FinderDesktopEntry(name: "original.txt", position: [100, 100])])
        require(alreadyRestored.isEmpty, "already recovered is idempotent")
        let overlapIdentity = DesktopFileIdentity(volume: identity.volume, inode: identity.inode + 1, created: identity.created)
        let stationary = FileArrangementUndoItem(name: "stationary.txt", originalPosition: [110, 110],
            targetPosition: [400, 400], identity: overlapIdentity)
        let overlapDocument = FileArrangementUndoDocument(version: 1, createdAt: "overlap",
            items: [transaction.document.items[0], stationary])
        let overlapTransaction = PendingFinderTransaction(version: 1, action: "ARRANGE", document: overlapDocument)
        let partial = [FinderDesktopEntry(name: "original.txt", position: [200, 200]),
            FinderDesktopEntry(name: "stationary.txt", position: [110, 110])]
        let subset = try overlapTransaction.recoveryMoves(observed: partial)
        require(subset.count == 1, "partial recovery selects only the unrestored member")
        let completePlan = try overlapTransaction.recoveryMoves(observed: partial, includeRestored: true)
        require(completePlan.count == 2 && completePlan.filter { $0.originalPosition != $0.targetPosition }.count == 1,
            "recovery verification includes the restored journal member without changing it")
        require(FileArrangementExecutor.positionConflicts(items: completePlan, observed: partial,
            topology: nil, checkTargetOverlap: false).isEmpty,
            "partial recovery permits the original overlap between recorded members")
        do {
            _ = try overlapTransaction.recoveryMoves(observed: partial + [
                FinderDesktopEntry(name: "unrelated.txt", position: [100, 100])], includeRestored: true)
            require(false, "unrelated icon still blocks recovery")
        } catch PersistentMembershipError.conflict { }
        let noOp = FileArrangementUndoItem(name: "stationary.txt", originalPosition: [110, 110],
            targetPosition: [110, 110], identity: overlapIdentity)
        require(FileArrangementExecutor.positionConflicts(items: [noOp], observed: [
            partial[1], FinderDesktopEntry(name: "unrelated.txt", position: [110, 110])],
            topology: nil, checkTargetOverlap: false).isEmpty,
            "unchanged recovery member does not cause a new overlap")
        try PersistentMembershipStore.requireIncludedIdentities(["original.txt": identity],
            in: ["original.txt": identity, "stationary.txt": overlapIdentity])
        do {
            try PersistentMembershipStore.requireIncludedIdentities(["original.txt": identity],
                in: ["original.txt": overlapIdentity])
            require(false, "same-name replacement cannot inherit accepted drop authorization")
        } catch PersistentMembershipError.conflict { }
        do {
            try PersistentMembershipStore.requireIncludedIdentities(["original.txt": identity], in: [:])
            require(false, "missing accepted drop identity cannot authorize a preview")
        } catch PersistentMembershipError.conflict { }
        do {
            _ = try transaction.recoveryMoves(observed: [FinderDesktopEntry(name: "original.txt", position: [200, 200], isDirectDesktopItem: false)])
            require(false, "virtual object cannot be used for recovery")
        } catch {}
        do {
            _ = try transaction.recoveryMoves(observed: [FinderDesktopEntry(name: "original.txt", position: [300, 300])])
            require(false, "user-moved icon must block recovery")
        } catch {}
        let visibleOutside = FileMembershipSnapshot(finderItemCount: 1,
            memberships: [ZoneFileMembership(zone: FileZoneGeometry(zone: defaultZone), items: [])],
            outsideItems: [renamed], failures: [])
        let draggedOutside = FileMembershipSnapshot(finderItemCount: 1,
            memberships: [ZoneFileMembership(zone: FileZoneGeometry(zone: defaultZone), items: [])],
            outsideItems: [FinderDesktopEntry(name: item.name, position: [100, 100])], failures: [])
        let unchangedDrag = try PersistentMembershipStore.mergeDragged(previous: saved, before: captured, after: captured,
            zones: [defaultZone], identities: [item.name: identity], selectedNames: [item.name]) { _ in identity }
        require(unchangedDrag == saved, "cancelled native drag leaves groups unchanged")
        let movedDrag = try PersistentMembershipStore.mergeDragged(previous: saved, before: captured, after: draggedOutside,
            zones: [defaultZone], identities: [item.name: identity], selectedNames: [item.name]) { _ in identity }
        require(movedDrag.members.isEmpty, "native drag only removes actually moved icon")
        let renamedDuringDrag = try PersistentMembershipStore.mergeDragged(previous: saved, before: captured, after: visibleOutside,
            zones: [defaultZone], identities: [item.name: identity], selectedNames: [item.name]) { _ in identity }
        require(renamedDuringDrag == saved, "rename or copy during native drag leaves groups unchanged")
        let unrelatedIdentity = DesktopFileIdentity(volume: "test-volume", inode: 99, created: identity.created)
        let unrelated = FinderDesktopEntry(name: "unrelated.txt", position: [120, 120])
        let prior = PersistentZoneDocument(version: 1, members: saved.members + [
            PersistentZoneMember(identity: unrelatedIdentity, zoneID: defaultZone.id)])
        let beforeTwo = FileMembershipSnapshot(finderItemCount: 2, memberships: captured.memberships,
            outsideItems: [unrelated], failures: [])
        let afterTwo = FileMembershipSnapshot(finderItemCount: 2, memberships: draggedOutside.memberships,
            outsideItems: draggedOutside.outsideItems + [unrelated], failures: [])
        let scoped = try PersistentMembershipStore.mergeDragged(previous: prior, before: beforeTwo, after: afterTwo,
            zones: [defaultZone], identities: [item.name: identity, unrelated.name: unrelatedIdentity], selectedNames: [item.name]) {
            $0 == item.name ? identity : unrelatedIdentity
        }
        require(scoped.members == [PersistentZoneMember(identity: unrelatedIdentity, zoneID: defaultZone.id)],
            "unrelated icon saved assignment survives another native drag")
        do {
            _ = try PersistentMembershipStore.mergeDragged(previous: saved, before: captured, after: draggedOutside,
                zones: [defaultZone], identities: [item.name: identity], selectedNames: [item.name]) { _ in unrelatedIdentity }
            require(false, "same-name replacement during native drag rejected")
        } catch {}
        // Multiple native Finder items, including folders, can move together.
        var secondZone = defaultZone
        secondZone.id = "native-drag-second"
        secondZone.x = defaultZone.x + defaultZone.width + 100
        let firstPoint = [Int(defaultZone.x + 20), Int(defaultZone.y + 20)]
        let secondPoint = [Int(secondZone.x + 20), Int(secondZone.y + 20)]
        let fileStart = FinderDesktopEntry(name: "native-file", position: firstPoint)
        let folderStart = FinderDesktopEntry(name: "native-folder", position: [firstPoint[0]+30, firstPoint[1]], isFolder: true)
        let fileEnd = FinderDesktopEntry(name: fileStart.name, position: secondPoint)
        let folderEnd = FinderDesktopEntry(name: folderStart.name, position: [secondPoint[0]+30, secondPoint[1]], isFolder: true)
        func dragSnapshot(_ first: [FinderDesktopEntry], _ second: [FinderDesktopEntry]) -> FileMembershipSnapshot {
            FileMembershipSnapshot(finderItemCount: first.count + second.count, memberships: [
                ZoneFileMembership(zone: FileZoneGeometry(zone: defaultZone), items: first),
                ZoneFileMembership(zone: FileZoneGeometry(zone: secondZone), items: second)
            ], outsideItems: [], failures: [])
        }
        let multiBefore = dragSnapshot([fileStart, folderStart], [])
        let multiAfter = dragSnapshot([], [fileEnd, folderEnd])
        let ids = [fileStart.name: identity, folderStart.name: unrelatedIdentity]
        var evidenceBefore = multiBefore
        var evidenceAfter = multiAfter
        evidenceBefore.iconMetrics = FinderIconMetrics(iconSize: 16, textSize: 12, labelsBelow: true, showsInfo: false, freeArrangement: true)
        evidenceAfter.iconMetrics = evidenceBefore.iconMetrics
        let start = CGPoint(x: firstPoint[0], y: firstPoint[1])
        let end = CGPoint(x: secondPoint[0], y: secondPoint[1])
        let evidence = NativeDragEvidence(sourceName: fileStart.name, start: start, end: end)
        require(evidence.matches(before: evidenceBefore, after: evidenceAfter, selectedNames: Set(ids.keys)), "drag matches selected source and endpoint")
        require(NativeDragEvidence.matchSource(at: start, in: evidenceBefore, selectedNames: [folderStart.name]) == nil,
            "stale selection that excludes clicked item rejected")
        let labelStart = CGPoint(x: start.x, y: start.y + 30)
        let labelEnd = CGPoint(x: end.x, y: end.y + 30)
        require(NativeDragEvidence.matchSource(at: labelStart, in: evidenceBefore, selectedNames: Set(ids.keys)) == nil,
            "estimated label alone cannot identify drag source")
        require(NativeDragEvidence.matchSource(at: labelStart, in: evidenceBefore, selectedNames: Set(ids.keys),
            accessibilityTitle: fileStart.name) == fileStart.name, "exact AX label and selected footprint identify source")
        require(NativeDragEvidence.matchSource(at: labelStart, in: evidenceBefore, selectedNames: [folderStart.name],
            accessibilityTitle: fileStart.name) == nil, "label must belong to selected file")
        require(NativeDragEvidence.matchSource(at: start, in: evidenceBefore, selectedNames: Set(ids.keys),
            accessibilityTitle: folderStart.name) == nil, "contradictory image and exact AX title are rejected")
        require(NativeDragEvidence.matchSource(at: start, in: evidenceBefore, selectedNames: Set(ids.keys),
            accessibilityTitle: "not-present") == nil, "unresolved AX title cannot fall back to image geometry")
        require(NativeDragEvidence.matchSource(at: start, in: evidenceBefore, selectedNames: Set(ids.keys),
            accessibilityTitle: fileStart.name) == fileStart.name, "matching AX title and image geometry identify source")
        let unresolvedEvidence = NativeDragEvidence(sourceName: fileStart.name, start: start, end: end,
            accessibilityTitle: "not-present")
        require(!unresolvedEvidence.matches(before: evidenceBefore, after: evidenceAfter, selectedNames: Set(ids.keys)),
            "completion cannot publish membership using an unresolved AX title")
        let labelEvidence = NativeDragEvidence(sourceName: fileStart.name, start: labelStart, end: labelEnd,
            accessibilityTitle: fileStart.name)
        require(labelEvidence.matches(before: evidenceBefore, after: evidenceAfter, selectedNames: Set(ids.keys)),
            "label drag validates the same source and translation at completion")
        let unrelatedEndpoint = NativeDragEvidence(sourceName: fileStart.name, start: start, end: CGPoint(x: end.x + 200, y: end.y))
        require(!unrelatedEndpoint.matches(before: evidenceBefore, after: evidenceAfter, selectedNames: Set(ids.keys)),
            "drag endpoint must correspond to movement of clicked icon")
        var divergent = dragSnapshot([], [fileEnd,
            FinderDesktopEntry(name: folderEnd.name, position: [secondPoint[0]+30, secondPoint[1]+100], isFolder: true)])
        divergent.iconMetrics = evidenceBefore.iconMetrics
        require(!evidence.matches(before: evidenceBefore, after: divergent, selectedNames: Set(ids.keys)),
            "independently moved selected icon rejects native drag")
        var changedKind = dragSnapshot([], [fileEnd,
            FinderDesktopEntry(name: folderEnd.name, position: folderEnd.position, isFolder: false)])
        changedKind.iconMetrics = evidenceBefore.iconMetrics
        require(!evidence.matches(before: evidenceBefore, after: changedKind, selectedNames: Set(ids.keys)),
            "changed Finder object type rejects gesture even at matching positions")
        var selectedBefore = evidenceBefore
        selectedBefore.selectedNames = [fileStart.name]
        require(!evidence.matches(before: selectedBefore, after: evidenceAfter, selectedNames: Set(ids.keys)),
            "caller cannot broaden captured native selection")
        require(NativeDragEvidence.matchSource(at: start, in: evidenceBefore,
            selectedNames: [fileStart.name, "not-present"]) == nil, "missing selected object rejects gesture")
        let multi = try PersistentMembershipStore.mergeDragged(previous: prior, before: multiBefore, after: multiAfter,
            zones: [defaultZone, secondZone], identities: ids, selectedNames: Set(ids.keys)) {
            guard let found = ids[$0] else { throw PersistentMembershipError.unavailable($0) }
            return found
        }
        require(multi.members.count == 2 && multi.members.allSatisfy { $0.zoneID == secondZone.id },
            "multi-item native drag reassigns only moved identities")
        let unselectedMoved = try PersistentMembershipStore.mergeDragged(previous: prior, before: multiBefore, after: multiAfter,
            zones: [defaultZone, secondZone], identities: ids, selectedNames: [fileStart.name]) {
            guard let found = ids[$0] else { throw PersistentMembershipError.unavailable($0) }
            return found
        }
        require(unselectedMoved == prior, "an independently moved unselected icon aborts group tracking")
        secondZone.collapsed = true
        do {
            _ = try PersistentMembershipStore.mergeDragged(previous: prior, before: multiBefore, after: multiAfter,
                zones: [defaultZone, secondZone], identities: ids, selectedNames: Set(ids.keys)) {
                guard let found = ids[$0] else { throw PersistentMembershipError.unavailable($0) }
                return found
            }
            require(false, "stale expanded geometry cannot authorize a collapsed-zone drag")
        } catch {}
        let collapsedBefore = dragSnapshot([fileStart, folderStart], [])
        let collapsedAfter = dragSnapshot([], [fileEnd, folderEnd])
        let collapsedDrag = try PersistentMembershipStore.mergeDragged(previous: prior, before: collapsedBefore, after: collapsedAfter,
            zones: [defaultZone, secondZone], identities: ids, selectedNames: Set(ids.keys)) {
            guard let found = ids[$0] else { throw PersistentMembershipError.unavailable($0) }
            return found
        }
        require(collapsedDrag == prior, "native drag into collapsed zone does not change membership")
        let explicit = try PersistentMembershipStore.mergeExplicit(previous: prior, identities: [identity], targetID: secondZone.id)
        let explicitBytes = try JSONEncoder().encode(explicit)
        let priorBytes = try JSONEncoder().encode(prior)
        let groupChange = PersistentGroupTransition(before: priorBytes, after: explicitBytes)
        require(groupChange.isValid(for: [identity]), "journal group delta scoped to coordinate identity")
        require(!groupChange.isValid(for: [unrelatedIdentity]), "journal rejects changes to unrelated identities")
        require(groupChange.reversed.reversed == groupChange, "group undo is reversible")
        let dropUndo = FileArrangementUndoDocument(version: 1, createdAt: "test",
            items: [same], groupChange: groupChange)
        require(dropUndo.isValidForWrites && dropUndo.hasChanges, "group-only drop is undoable")
        let dropUndoJournal = PendingFinderTransaction(version: 1, action: "UNDO",
            document: FileArrangementUndoDocument(version: 1, createdAt: "test",
                items: [same], groupChange: groupChange.reversed), previousUndo: dropUndo)
        require(dropUndoJournal.isValid, "group-aware undo journal validates")
        let wrongGroupJournal = PendingFinderTransaction(version: 1, action: "UNDO",
            document: FileArrangementUndoDocument(version: 1, createdAt: "test",
                items: [same], groupChange: groupChange), previousUndo: dropUndo)
        require(!wrongGroupJournal.isValid, "undo journal rejects wrong group direction")
        try await withTemporaryLayoutAsync { url in
            let groups = PersistentMembershipStore(url: url, desktop: nil)
            try priorBytes.write(to: url)
            try groups.requireTransitionSource(groupChange)
            let prepared = try await groups.prepareTransition(groupChange)
            defer { prepared.discard() }
            let beforePublish = try ManagedStateFile.read(url)
            require(beforePublish == priorBytes, "prepared group transition does not publish early")
            let otherURL = url.deletingLastPathComponent().appendingPathComponent("other-groups.json")
            try priorBytes.write(to: otherURL)
            let other = PersistentMembershipStore(url: otherURL, desktop: nil)
            do { try other.commitTransition(prepared); require(false, "prepared transition cannot target another store") }
            catch {}
            let otherBytes = try ManagedStateFile.read(otherURL)
            let originalBytes = try ManagedStateFile.read(url)
            require(otherBytes == priorBytes && originalBytes == priorBytes, "wrong-store refusal preserves both endpoints")
            try groups.commitTransition(prepared)
            let committed = try Data(contentsOf: url)
            require(committed == explicitBytes, "group endpoint committed exactly")
            let reverse = try await groups.prepareTransition(groupChange.reversed)
            defer { reverse.discard() }
            try groups.commitTransition(reverse)
            let restoredBytes = try Data(contentsOf: url)
            require(restoredBytes == priorBytes, "group undo restores exact prior bytes")
            let idempotent = try await groups.prepareTransition(groupChange.reversed, allowAlreadyApplied: true)
            defer { idempotent.discard() }
            try groups.commitTransition(idempotent)
            let beforeChanged = try await groups.prepareTransition(groupChange.reversed, allowAlreadyApplied: true)
            defer { beforeChanged.discard() }
            try explicitBytes.write(to: url)
            do { try groups.requirePreparedSource(beforeChanged); require(false, "recovery must reject changed prepared group endpoint") }
            catch {}
            try priorBytes.write(to: url)
            let competing = try await groups.prepareTransition(groupChange)
            defer { competing.discard() }
            let conflicting = Data("external-change".utf8)
            try conflicting.write(to: url)
            do { try groups.commitTransition(competing); require(false, "external group update blocks prepared transaction") }
            catch {}
            let actualConflict = try Data(contentsOf: url)
            require(actualConflict == conflicting, "external group update not overwritten")
            for transition in [groupChange, groupChange.reversed] {
                guard let source = transition.before else { throw PersistentMembershipError.invalidDocument }
                try source.write(to: url)
                let prepared = try await groups.prepareTransition(transition)
                defer { prepared.discard() }
                let independent = url.deletingLastPathComponent().appendingPathComponent(UUID().uuidString)
                try ManagedStateFile.createExclusive(source, at: independent)
                try FileManager.default.removeItem(at: url)
                try FileManager.default.moveItem(at: independent, to: url)
                let independentVersion = try ManagedStateFile.ownedVersion(at: url)
                do {
                    try groups.requirePreparedSource(prepared)
                    require(false, "same-byte group replacement must revoke preparation")
                } catch {}
                do {
                    try groups.commitTransition(prepared)
                    require(false, "same-byte group replacement must not be overwritten")
                } catch {}
                let preserved = try ManagedStateFile.read(url)
                let version = try ManagedStateFile.ownedVersion(at: url)
                require(preserved == source && version == independentVersion,
                    "independent group file survives stale publication")
            }
        }
        try await withTemporaryLayoutAsync { url in
            let groups = PersistentMembershipStore(url: url, desktop: nil)
            let initial = PersistentZoneDocument(version: 1, members: [PersistentZoneMember(identity: identity, zoneID: defaultZone.id)])
            let create = PersistentGroupTransition(before: nil, after: try JSONEncoder().encode(initial))
            require(create.isValid(for: [identity]), "group creation is a valid transition")
            let prepared = try await groups.prepareTransition(create)
            defer { prepared.discard() }
            try groups.commitTransition(prepared)
            let staleRemoval = try await groups.prepareTransition(create.reversed)
            defer { staleRemoval.discard() }
            guard let source = create.after else { throw PersistentMembershipError.invalidDocument }
            let independent = url.deletingLastPathComponent().appendingPathComponent(UUID().uuidString)
            try ManagedStateFile.createExclusive(source, at: independent)
            try FileManager.default.removeItem(at: url)
            try FileManager.default.moveItem(at: independent, to: url)
            let independentVersion = try ManagedStateFile.ownedVersion(at: url)
            do {
                try groups.commitTransition(staleRemoval)
                require(false, "same-byte group replacement must not be archived")
            } catch {}
            let preserved = try ManagedStateFile.read(url)
            let version = try ManagedStateFile.ownedVersion(at: url)
            require(preserved == source && version == independentVersion, "independent group survives stale removal")
            let reverse = try await groups.prepareTransition(create.reversed)
            defer { reverse.discard() }
            try groups.commitTransition(reverse)
            require(!FileManager.default.fileExists(atPath: url.path), "undo restores absent group file")
            let idempotent = try await groups.prepareTransition(create.reversed, allowAlreadyApplied: true)
            defer { idempotent.discard() }
            try groups.commitTransition(idempotent)
        }
        require(Set(explicit.members) == Set([
            PersistentZoneMember(identity: identity, zoneID: secondZone.id),
            PersistentZoneMember(identity: unrelatedIdentity, zoneID: defaultZone.id)
        ]), "explicit drop persists selected member and preserves unrelated groups")
        do {
            _ = try PersistentMembershipStore.mergeExplicit(previous: prior, identities: [identity, identity], targetID: secondZone.id)
            require(false, "explicit drop rejects ambiguous identity")
        } catch {}
        do {
            _ = try OrganizationRules.dropPreview(snapshot: multiBefore, zones: [defaultZone, secondZone],
                names: [fileStart.name], targetID: secondZone.id, eligible: { _ in true }, groupByType: false)
            require(false, "explicit drop into collapsed zone rejected")
        } catch {}
        let remembered = try PersistentMembershipStore.mergeVisible(previous: saved, snapshot: visibleOutside) { _ in identity }
        require(remembered.members.isEmpty, "native drag outside removes visible assignment")
        let disconnectedRetained = try PersistentMembershipStore.mergeVisible(previous: saved, snapshot: observed) { _ in identity }
        require(disconnectedRetained == saved, "disconnected group assignment retained")
        let collapsedOutside = FileMembershipSnapshot(finderItemCount: 1,
            memberships: [ZoneFileMembership(zone: FileZoneGeometry(zone: collapsedSavedZone), items: [])],
            outsideItems: [renamed], failures: [])
        let collapsedRetained = try PersistentMembershipStore.mergeVisible(previous: saved, snapshot: collapsedOutside) { _ in identity }
        require(collapsedRetained == saved, "capture preserves prior collapsed assignment when item is outside")
        let insideCollapsed = FileMembershipSnapshot(finderItemCount: 1,
            memberships: [ZoneFileMembership(zone: FileZoneGeometry(zone: collapsedSavedZone), items: [item])],
            outsideItems: [], failures: [])
        let emptyGroups = PersistentZoneDocument(version: 1, members: [])
        let collapsedNew = try PersistentMembershipStore.mergeVisible(previous: emptyGroups, snapshot: insideCollapsed) { _ in identity }
        require(collapsedNew == emptyGroups, "capture does not create assignments from concealed icons")
        let virtualCollapsed = FileMembershipSnapshot(finderItemCount: 1,
            memberships: [ZoneFileMembership(zone: FileZoneGeometry(zone: collapsedSavedZone), items: [
                FinderDesktopEntry(name: "Mounted volume", position: item.position, isDirectDesktopItem: false)
            ])], outsideItems: [], failures: [])
        let skippedVirtual = try PersistentMembershipStore.mergeVisible(previous: saved, snapshot: virtualCollapsed) { _ in
            throw PersistentMembershipError.invalidDocument
        }
        require(skippedVirtual == saved, "concealed virtual items do not erase or block saved groups")
        try await withTemporaryLayoutAsync { url in
            let groups = PersistentMembershipStore(url: url, desktop: nil)
            let baseline = try await groups.captureBaselineAsync()
            require(baseline.bytes == nil, "missing group state baseline")
            let existing = try JSONEncoder().encode(saved)
            try existing.write(to: url)
            let current = try await groups.captureBaselineAsync()
            require(current.bytes == existing, "background membership read captures exact existing bytes")
            do {
                _ = try await groups.capture(FileMembershipSnapshot(finderItemCount: 0, memberships: [], outsideItems: [], failures: []), expectedBaseline: baseline,
                    readCurrent: { FileMembershipSnapshot(finderItemCount: 0, memberships: [], outsideItems: [], failures: []) })
                require(false, "stale capture baseline rejected")
            } catch {}
            let preserved = try Data(contentsOf: url)
            require(preserved == existing, "capture preserves externally changed group state")
        }
        let missingSnapshot = FileMembershipSnapshot(finderItemCount: 0, memberships: [], outsideItems: [], failures: [])
        let missingRetained = try PersistentMembershipStore.mergeVisible(previous: saved, snapshot: missingSnapshot) { _ in identity }
        require(missingRetained == saved, "native drag sync retains unavailable members")
        let replacementIdentity = DesktopFileIdentity(volume: "test-volume", inode: 43, created: identity.created)
        let outsideReplacement = try PersistentMembershipStore.mergeVisible(previous: saved, snapshot: visibleOutside) { _ in replacementIdentity }
        require(outsideReplacement == saved, "same-name outside replacement cannot erase original saved identity")
        let expectedIdentity = try PersistentMembershipStore.identities(names: ["original.txt"]) { _ in identity }
        try PersistentMembershipStore.verify(expectedIdentity) { _ in identity }
        require(PersistentMembershipStore.supportsIdentity(mode: mode_t(S_IFREG), links: 1),
            "ordinary regular files and Finder alias files are eligible")
        require(!PersistentMembershipStore.supportsIdentity(mode: mode_t(S_IFREG), links: 2),
            "hard-linked files cannot identify a unique Finder icon")
        require(PersistentMembershipStore.supportsIdentity(mode: mode_t(S_IFDIR), links: 3),
            "directory link count does not imply hard-link ambiguity")
        require(!PersistentMembershipStore.supportsIdentity(mode: mode_t(S_IFLNK), links: 1),
            "symbolic links are not Finder alias files")
        let invalidIdentity = DesktopFileIdentity(volume: "", inode: 0, created: identity.created)
        do {
            _ = try PersistentMembershipStore.identities(names: ["valid"]) { _ in invalidIdentity }
            require(false, "invalid returned identity refused")
        } catch {}
        do {
            _ = try PersistentMembershipStore.identities(names: ["same.txt", "SAME.txt"]) { _ in identity }
            require(false, "ambiguous names refused before identity access")
        } catch {}
        do {
            try PersistentMembershipStore.verify(["a": identity, "b": identity]) { _ in identity }
            require(false, "ambiguous expected identities cannot authorize a write")
        } catch {}
        do {
            try PersistentMembershipStore.verify(expectedIdentity) { _ in replacementIdentity }
            require(false, "same-name replacement must fail identity verification")
        } catch {}
        do {
            _ = try PersistentMembershipStore.identities(names: ["a", "b"]) { _ in identity }
            require(false, "duplicate stable identity must fail")
        } catch {}
        let replacement = try PersistentMembershipStore.retarget(document: saved, observed: observed,
            zones: [defaultZone]) { _ in replacementIdentity }
        require(replacement.memberships[0].items.isEmpty, "replacement file is not assigned")
        require(replacement.outsideItems == [renamed], "unassigned replacement remains outside")
        require(defaultZone.x == 1060, "default zone right-edge position")
        require(defaultZone.y == 210, "top-left coordinate model")

        let moved = ZoneLayout.move(defaultZone, toX: -1000, y: 2000, in: viewport)
        require(
            moved.x == ZoneLayout.minimumVisible - defaultZone.width,
            "minimum horizontal visibility"
        )
        require(
            moved.y == viewport.height - ZoneLayout.minimumVisible,
            "minimum vertical visibility"
        )

        let edgeMoved = ZoneLayout.move(defaultZone, toX: viewport.width - 40, y: viewport.height - 40, in: viewport)
        let edgeClamped = ZoneLayout.clamp(edgeMoved, to: viewport)
        require(edgeClamped.width == defaultZone.width && edgeClamped.height == defaultZone.height,
            "moving near bottom/right edge never shrinks the zone")
        require(ZoneLayout.clamp(edgeClamped, to: viewport) == edgeClamped, "edge clamp is idempotent")
        let resizedFromLeft = ZoneLayout.resize(moved, width: 160, height: 120, in: viewport)
        require(resizedFromLeft.x >= ZoneLayout.minimumVisible - resizedFromLeft.width, "resizing preserves minimum visible area")
        let resized = ZoneLayout.resize(defaultZone, width: 10, height: 10, in: viewport)
        require(resized.width == 160, "minimum width")
        require(resized.height == 120, "minimum height")

        let firstNewZone = ZoneLayout.newZone(existing: [], in: viewport, offsetIndex: 0).0
        let secondNewZone = ZoneLayout.newZone(
            existing: [firstNewZone],
            in: viewport,
            offsetIndex: 1
        ).0
        require(firstNewZone.id != secondNewZone.id, "unique zone identifiers")

        let defaultGlass = GlassStyle.current(environment: [:])
        require(
            defaultGlass.materialChoice == .underWindowBackground,
            "default native glass material"
        )
        require(defaultGlass.preset == .standard, "default glass preset")
        require(
            GlassPreset.clear.tintOpacity < GlassPreset.standard.tintOpacity
                && GlassPreset.standard.tintOpacity < GlassPreset.strong.tintOpacity,
            "ordered tint presets"
        )
        let previewGlass = GlassStyle.current(environment: [
            "DESKTOP_ZONES_GLASS_MATERIAL": "sidebar",
            "DESKTOP_ZONES_GLASS_PRESET": "clear",
        ])
        require(
            previewGlass.materialChoice == .sidebar && previewGlass.preset == .clear,
            "developer glass preview overrides"
        )

        let defaultAppearance = AppearanceSettings.default
        require(defaultAppearance.renderer == .wallpaperGlass, "default renderer")
        require(defaultAppearance.wallpaperTone == .dark, "default wallpaper tone")
        require(defaultAppearance.transparency == 0.88, "default transparency")
        require(defaultAppearance.glassPresence == 0.44, "expanded default glass presence")
        require(defaultAppearance.backgroundBlur == 0.30, "default background blur")
        let clampedAppearance = AppearanceSettings(
            transparency: 2,
            glassPresence: -1,
            backgroundBlur: 3
        )
        require(
            clampedAppearance.transparency == 1
                && clampedAppearance.glassPresence == 0
                && clampedAppearance.backgroundBlur == 1,
            "appearance bounds"
        )
        let adjustableGlass = GlassStyle.current(
            settings: AppearanceSettings(
                transparency: 0.75,
                glassPresence: 0.40,
                backgroundBlur: 0.30
            ),
            environment: [:]
        )
        require(
            abs(adjustableGlass.resolvedMaterialAlpha - 0.45) < 0.0001,
            "glass strength mapping"
        )
        require(
            abs(adjustableGlass.resolvedTintOpacity - 0.04) < 0.0001,
            "transparency mapping"
        )
        require(
            GlassRenderer.resolved(saved: .wallpaperGlass, environment: [:]) == .wallpaperGlass,
            "saved renderer selection"
        )
        require(
            GlassRenderer.resolved(
                saved: .nativeMaterial,
                environment: ["DESKTOP_ZONES_GLASS_RENDERER": "custom"]
            ) == .wallpaperGlass,
            "developer renderer override"
        )
        let wallpaperGlass = WallpaperGlassParameters(
            settings: AppearanceSettings(
                transparency: 0.80,
                glassPresence: 0.72,
                backgroundBlur: 0.50
            )
        )
        require(wallpaperGlass.blurRadius > 4 && wallpaperGlass.blurRadius < 5, "wallpaper blur mapping")
        require(abs(wallpaperGlass.tintOpacity - 0.028) < 0.0001, "linear surface transparency mapping")
        require(wallpaperGlass.saturation == 1, "wallpaper saturation remains neutral")
        require(wallpaperGlass.brightness == 0, "wallpaper brightness remains neutral")
        require(abs(wallpaperGlass.edgePresence - 0.72) < 0.0001, "edge presence mapping")
        require(
            abs(wallpaperGlass.contourOpacity - 0.148) < 0.0001,
            "dark wallpaper contour mapping"
        )
        require(
            abs(wallpaperGlass.innerHighlightStartOpacity - 0.316) < 0.0001,
            "dark wallpaper reflection mapping"
        )
        let absentGlass = WallpaperGlassParameters(
            settings: AppearanceSettings(
                transparency: 1,
                glassPresence: 0,
                backgroundBlur: 0.5
            )
        )
        let fullGlass = WallpaperGlassParameters(
            settings: AppearanceSettings(
                transparency: 1,
                glassPresence: 1,
                backgroundBlur: 0.5
            )
        )
        require(absentGlass.shadowOpacity == 0 && fullGlass.shadowOpacity == 0, "wallpaper glass has no drop shadow")
        require(
            absentGlass.edgePresence == 0 && fullGlass.edgePresence == 1,
            "edge presence bounds"
        )
        require(
            absentGlass.contourOpacity == 0.04
                && abs(fullGlass.contourOpacity - 0.19) < 0.0001,
            "dark contour range"
        )
        require(
            abs(fullGlass.innerHighlightStartOpacity - 0.40) < 0.0001
                && abs(fullGlass.innerHighlightMidOpacity - 0.155) < 0.0001,
            "dark reflection range"
        )
        require(fullGlass.contourWhiteComponent == 1, "dark wallpaper uses white contour")
        let lightGlass = WallpaperGlassParameters(
            settings: AppearanceSettings(
                wallpaperTone: .light,
                transparency: 1,
                glassPresence: 1,
                backgroundBlur: 0.5
            )
        )
        require(
            lightGlass.contourWhiteComponent == 0.18
                && abs(lightGlass.contourOpacity - 0.115) < 0.0001,
            "light wallpaper neutral contour"
        )
        require(
            abs(lightGlass.innerHighlightStartOpacity - 0.21) < 0.0001
                && abs(lightGlass.innerHighlightMidOpacity - 0.07) < 0.0001,
            "light wallpaper reflection range"
        )
        let migratedDarkGlass = WallpaperGlassParameters(
            settings: AppearanceSettings(
                transparency: 1,
                glassPresence: 0.8,
                backgroundBlur: 0.5
            )
        )
        require(
            abs(migratedDarkGlass.contourOpacity - 0.16) < 0.0001
                && abs(migratedDarkGlass.innerHighlightStartOpacity - 0.34) < 0.0001
                && abs(migratedDarkGlass.innerHighlightMidOpacity - 0.13) < 0.0001,
            "new dark 80 percent preserves old 100 percent appearance"
        )
        let migratedLightGlass = WallpaperGlassParameters(
            settings: AppearanceSettings(
                wallpaperTone: .light,
                transparency: 1,
                glassPresence: 0.8,
                backgroundBlur: 0.5
            )
        )
        require(
            abs(migratedLightGlass.contourOpacity - 0.10) < 0.0001
                && abs(migratedLightGlass.innerHighlightStartOpacity - 0.18) < 0.0001
                && abs(migratedLightGlass.innerHighlightMidOpacity - 0.06) < 0.0001,
            "new light 80 percent preserves old 100 percent appearance"
        )
        require(absentGlass.blurRadius == fullGlass.blurRadius, "presence does not change blur")
        require(absentGlass.saturation == fullGlass.saturation, "presence does not change color")
        testWallpaperLayout()
        await testWallpaperRendering()
        try testWallpaperFrameDecoding()
        try testSingleInstanceGuard()
        try testLaunchAgentConfiguration()

        try testPersistence()
        try await testBackgroundLayoutSave()
        try testCorruptLayoutFallback()
        try await testFutureLayoutPreserved()
        try testReadOnlyLayout()
        try await testExternalLayoutChange()
        try await testLayoutIdentityReplacement()
        try await testLayoutBackupRestore()
        try await testImportSourceIdentity()
        try testFinderDescriptorDecoding()
        try await testChangedRecoveryConfirmation()
        try await testArchiveConfirmationContinuity()
        try await testAsyncGroupTransactionCancellation()
        try await testPartialCoordinateFailure()
        try await testLegacyRemovalUncertainty()
        try await testExportConsentBaseline()
        try await testProtectedExportEndpoints()
        try await testLegacyUndoMetricChange()
        try testManagedStateSafety()
        testAppearancePersistence()
        testFileOrganizationCore()
        try testAdaptiveGridAndResizeReflow()
        testFileTypeGrouping()
        testFileOrganizationSettings()
        print("Desktop Zones self-test passed")
    }

    @MainActor
    private static func testPersistence() throws {
        try withTemporaryLayout { url in
            let viewport = CGSize(width: 1200, height: 800)
            let first = LayoutStore(storageURL: url, viewport: viewport)
            first.addZone()
            require(first.hasUnsavedChanges, "debounced change is unsaved")
            require(first.confirmPersistedLayout(), "coordinate baseline flushes layout")
            require(!first.hasUnsavedChanges, "confirmed layout matches disk")

            let second = LayoutStore(storageURL: url, viewport: viewport)
            require(second.zones.count == 2, "zone count persistence")
            require(second.zones == first.zones, "layout value persistence")
        }
    }

    @MainActor
    private static func testBackgroundLayoutSave() async throws {
        try await withTemporaryLayoutAsync { url in
            let store = LayoutStore(storageURL: url, viewport: CGSize(width: 1200, height: 800))
            store.addZone()
            await store.savePendingInBackground()
            let persisted = try ManagedStateFile.read(url)
            require(!store.hasUnsavedChanges && persisted != nil, "background save publishes current layout")
            store.addZone()
            var resetBytes: Data?
            var reachedBoundary = false
            await store.savePendingInBackground {
                reachedBoundary = true
                store.delete(id: store.zones.last!.id)
                store.flushSave()
                resetBytes = try? ManagedStateFile.read(url)
            }
            let after = try ManagedStateFile.read(url)
            require(reachedBoundary && resetBytes != nil && after == resetBytes && !store.hasUnsavedChanges,
                "obsolete prepared save cannot overwrite a newer synchronous flush")
            store.addZone()
            let before = store.zones
            let beforeBytes = try ManagedStateFile.read(url)
            var checks = 0
            do {
                try await store.reset {
                    checks += 1
                    if checks == 2 {
                        require(store.isReplacing, "replacement is active at late authorization")
                        require(!store.confirmPersistedLayout(), "Finder cannot authorize during layout replacement")
                        store.addZone()
                        require(store.zones == before, "ordinary edits are blocked during replacement")
                        throw CancellationError()
                    }
                }
                require(false, "late reset cancellation must abort")
            } catch is CancellationError {}
            let afterCancelled = try ManagedStateFile.read(url)
            require(checks == 2 && before == store.zones && beforeBytes == afterCancelled && store.hasUnsavedChanges,
                "cancelled reset preserves both prior edits and disk baseline")
            await store.savePendingInBackground()
            require(!store.hasUnsavedChanges, "previous edits remain savable after cancellation")
            let stableZones = store.zones
            let concurrent = Data("{\"version\":99,\"zones\":[]}".utf8)
            var resetChecks = 0
            do {
                try await store.reset {
                    resetChecks += 1
                    if resetChecks == 2 { try concurrent.write(to: url) }
                }
                require(false, "independent edit after reset staging must abort")
            } catch {}
            let preservedConcurrent = try ManagedStateFile.read(url)
            require(resetChecks == 2 && store.writesBlocked && store.zones == stableZones &&
                preservedConcurrent == concurrent, "late external edit preserved during reset")
        }
        try await withTemporaryLayoutAsync { url in
            let store = LayoutStore(storageURL: url, viewport: CGSize(width: 1200, height: 800))
            store.addZone()
            let external = Data("{\"version\":99,\"zones\":[]}".utf8)
            try external.write(to: url)
            await store.savePendingInBackground()
            let preserved = try ManagedStateFile.read(url)
            require(store.writesBlocked && preserved == external, "background save preserves independently changed layout")
        }
    }

    @MainActor
    private static func testImportSourceIdentity() async throws {
        try await withTemporaryLayoutAsync { url in
            let store = LayoutStore(storageURL: url, viewport: CGSize(width: 1200, height: 800))
            let imported = store.zones
            let source = url.deletingLastPathComponent().appendingPathComponent("source.json")
            try await store.exportLayout(to: source)
            guard let sourceBytes = try ManagedStateFile.read(source) else { throw CocoaError(.fileReadUnknown) }
            let old = try await store.readImportData(from: source)
            store.addZone()
            store.flushSave()
            let priorZones = store.zones
            let priorBytes = try ManagedStateFile.read(url)
            require(priorZones != imported, "import source identity fixture changes live layout")
            func substitute() throws -> ManagedStateFile.OwnedFileVersion {
                let independent = source.deletingLastPathComponent().appendingPathComponent(UUID().uuidString)
                try ManagedStateFile.createExclusive(sourceBytes, at: independent)
                try FileManager.default.removeItem(at: source)
                try FileManager.default.moveItem(at: independent, to: source)
                return try ManagedStateFile.ownedVersion(at: source)
            }
            let firstVersion = try substitute()
            do {
                try await store.importLayout(from: source, expected: old)
                require(false, "stale same-byte import source must be refused")
            } catch LayoutStore.ImportConsentError.sourceChanged {}
            let preserved = try ManagedStateFile.read(url)
            require(store.zones == priorZones && preserved == priorBytes && !store.writesBlocked,
                "source refusal preserves live layout without blocking further writes")
            let fresh = try await store.readImportData(from: source)
            var lateVersion: ManagedStateFile.OwnedFileVersion?
            do {
                try await store.importLayout(from: source, expected: fresh) {
                    if store.isReplacing { lateVersion = try substitute() }
                }
                require(false, "late same-byte import source substitution must be refused")
            } catch LayoutStore.ImportConsentError.sourceChanged {}
            let currentVersion = try ManagedStateFile.ownedVersion(at: source)
            let currentBytes = try ManagedStateFile.read(url)
            require(lateVersion == currentVersion && currentVersion != firstVersion &&
                store.zones == priorZones && currentBytes == priorBytes && !store.writesBlocked,
                "late import refusal preserves both endpoints")
            // External input is read-only, not an owned state mutation.
            let alias = source.deletingLastPathComponent().appendingPathComponent("source-hardlink.json")
            try FileManager.default.linkItem(at: source, to: alias)
            let confirmed = try await store.readImportData(from: alias)
            try await store.importLayout(from: alias, expected: confirmed)
            let importedBytes = try ManagedStateFile.read(url)
            require(store.zones == imported && importedBytes == sourceBytes && !store.writesBlocked,
                "fresh confirmation of readable hard-linked source succeeds")
        }
    }

    @MainActor
    private static func testLayoutBackupRestore() async throws {
        try await withTemporaryLayoutAsync { url in
            let store = LayoutStore(storageURL: url, viewport: CGSize(width: 1200, height: 800))
            store.addZone()
            store.flushSave()
            let expected = store.zones
            try await store.reset()
            require(store.lastPersistenceError == nil, "reset persists without a subsequent flush")
            let resetBytes = try Data(contentsOf: url)
            let resetDocument = try JSONDecoder().decode(LayoutDocument.self, from: resetBytes)
            require(resetDocument.zones == store.zones, "reset replacement already persisted before caller returns")
            let backups = try FileManager.default.contentsOfDirectory(at: url.deletingLastPathComponent(), includingPropertiesForKeys: nil)
            guard let backup = backups.first(where: { $0.lastPathComponent.hasPrefix("layout.before-reset-") }) else {
                require(false, "reset backup exists")
                return
            }
            try await store.importLayout(from: backup)
            require(store.zones == expected, "managed layout backup can be restored directly")
            let selected = url.deletingLastPathComponent().appendingPathComponent("selected.json")
            try await store.exportLayout(to: selected)
            let input = try await store.readImportData(from: selected)
            let original = store.zones
            let originalBytes = try ManagedStateFile.read(url)
            try Data("changed import".utf8).write(to: selected)
            do { try await store.importLayout(from: selected, expected: input); require(false, "changed selected import must be refused") }
            catch {}
            let preserved = try ManagedStateFile.read(url)
            require(store.zones == original && preserved == originalBytes, "stale import preserves layout")
            var exportChecks = 0
            let beforeExport = try ManagedStateFile.read(selected)
            do {
                try await store.exportLayout(to: selected) {
                    exportChecks += 1
                    if exportChecks == 2 { throw CancellationError() }
                }
                require(false, "late export cancellation must abort")
            } catch is CancellationError {}
            let afterExport = try ManagedStateFile.read(selected)
            require(exportChecks == 2 && beforeExport == afterExport, "cancelled export preserves destination")
            let competingExport = Data("independent export update".utf8)
            var competingChecks = 0
            do {
                try await store.exportLayout(to: selected) {
                    competingChecks += 1
                    if competingChecks == 2 { try competingExport.write(to: selected) }
                }
                require(false, "external change after export staging must abort")
            } catch {}
            let competingBytes = try ManagedStateFile.read(selected)
            require(competingChecks == 2 && competingBytes == competingExport,
                "late external export update remains intact")
            do { try await store.exportLayout(to: backup); require(false, "backup cannot be overwritten by export") }
            catch {}
            let sentinel = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            let bytes = Data("sentinel".utf8)
            try bytes.write(to: sentinel)
            defer { try? FileManager.default.removeItem(at: sentinel) }
            let managed = url.deletingLastPathComponent().appendingPathComponent("persistent-membership.json")
            try FileManager.default.createSymbolicLink(at: managed, withDestinationURL: sentinel)
            do { try await store.exportLayout(to: managed); require(false, "managed symlink cannot be replaced by export") }
            catch {}
            let unchanged = try Data(contentsOf: sentinel)
            require(unchanged == bytes, "managed symlink destination unchanged")
            let destination = try FileManager.default.destinationOfSymbolicLink(atPath: managed.path)
            require(destination == sentinel.path, "managed symlink remains intact")
            let alias = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            try FileManager.default.createSymbolicLink(at: alias, withDestinationURL: url.deletingLastPathComponent())
            defer { try? FileManager.default.removeItem(at: alias) }
            let aliasedManaged = alias.appendingPathComponent("persistent-membership.json")
            do { try await store.exportLayout(to: aliasedManaged); require(false, "managed leaf under directory alias remains protected") }
            catch {}
            let exportLink = url.deletingLastPathComponent().appendingPathComponent("export-link.json")
            try FileManager.default.createSymbolicLink(at: exportLink, withDestinationURL: sentinel)
            do { try await store.exportLayout(to: exportLink); require(false, "export cannot write through an arbitrary leaf symlink") }
            catch {}
            let stillUnchanged = try Data(contentsOf: sentinel)
            require(stillUnchanged == bytes, "export refusal preserves symlink target")
        }
    }

    @MainActor
    private static func testLegacyUndoMetricChange() async throws {
        try await withTemporaryLayoutAsync { undoURL in
            let groupsURL = undoURL.deletingLastPathComponent().appendingPathComponent("persistent-membership.json")
            let identity = DesktopFileIdentity(volume: "fixture-volume", inode: 99, created: Date(timeIntervalSince1970: 1))
            let name = "legacy.txt"
            let point = [100, 100]
            let groups = PersistentZoneDocument(version: 1, members: [
                PersistentZoneMember(identity: identity, zoneID: "zone-legacy")
            ])
            let groupBytes = try JSONEncoder().encode(groups)
            let transition = PersistentGroupTransition(before: nil, after: groupBytes)
            let document = FileArrangementUndoDocument(version: 1, createdAt: "legacy",
                items: [FileArrangementUndoItem(name: name, originalPosition: point, targetPosition: point, identity: identity)],
                groupChange: transition)
            let undoBytes = try document.encodedForStorage()
            try ManagedStateFile.createExclusive(groupBytes, at: groupsURL)
            try ManagedStateFile.createExclusive(undoBytes, at: undoURL)
            let entry = FinderDesktopEntry(name: name, position: point, finderURL: "file:///fixture/Desktop/legacy.txt")
            let changedMetrics = FinderIconMetrics(iconSize: 64, textSize: 12, labelsBelow: true, showsInfo: false, freeArrangement: true)
            var reads = 0
            let access = FinderTransactionAccess(read: {
                reads += 1
                return FileMembershipSnapshot(finderItemCount: 1, memberships: [], outsideItems: [entry],
                    failures: [], iconMetrics: reads == 1 ? .baseline : changedMetrics)
            }, identify: { requested in
                guard requested == name else { throw PersistentMembershipError.unavailable(requested) }
                return identity
            }, runningPID: { 1234 })
            let executor = FileArrangementExecutor(undoURL: undoURL, access: access)
            do {
                _ = try await executor.undo()
                require(false, "legacy Undo refuses changed live metrics before publication")
            } catch PersistentMembershipError.conflict { }
            let activeUndo = try ManagedStateFile.read(undoURL)
            let activeGroups = try ManagedStateFile.read(groupsURL)
            require(reads == 2 && !executor.hasPendingRecovery && activeUndo == undoBytes && activeGroups == groupBytes,
                "legacy metric change preserves exact group and Undo endpoints")
        }
    }

    @MainActor
    private static func testChangedRecoveryConfirmation() async throws {
        let identity = DesktopFileIdentity(volume: "fixture-volume", inode: 77, created: Date(timeIntervalSince1970: 1))
        let item = FileArrangementUndoItem(name: "fixture.txt", originalPosition: [100, 100],
            targetPosition: [200, 200], identity: identity)
        let document = FileArrangementUndoDocument(version: 1, createdAt: "fixture", items: [item],
            iconMetrics: .baseline)
        let undo = try document.encodedForStorage()
        let journal = PendingFinderTransaction(version: 1, action: "ARRANGE", document: document,
            committedUndoDigest: PendingFinderTransaction.digest(undo))
        let first = try JSONEncoder().encode(journal)
        // Different bytes, same valid decoded records. Corrupt fixtures
        // would also fail without the confirmation guard and mask a regression.
        let replacement = first + Data(" ".utf8)
        let changedUndo = undo + Data(" ".utf8)
        var accessCalls = 0
        let access = FinderTransactionAccess(read: {
            accessCalls += 1
            throw FileOrganizationError.malformedFinderResult
        }, identify: { name in
            accessCalls += 1
            throw PersistentMembershipError.unavailable(name)
        }, runningPID: {
            accessCalls += 1
            return 1234
        })
        try await withTemporaryLayoutAsync { url in
            let executor = FileArrangementExecutor(undoURL: url, access: access)
            let pending = url.deletingLastPathComponent().appendingPathComponent("file-organization-pending.json")
            try first.write(to: pending)
            let expected = try executor.pendingBaseline()
            let undoBefore = try executor.undoStateForArchive()
            try undo.write(to: url)
            do { try executor.archiveUnrecoverablePending(expected: expected, expectedUndo: undoBefore); require(false, "stale Undo archive refused") }
            catch PersistentMembershipError.conflict { }
            do { _ = try await executor.recoverPending(expected: expected, expectedUndo: undoBefore); require(false, "stale Undo recovery refused before Finder") }
            catch PersistentMembershipError.conflict { }
            let actualUndo = try executor.undoStateForArchive()
            try replacement.write(to: pending)
            // Keep Undo unchanged to exercise the journal mismatch separately.
            do { try executor.archiveUnrecoverablePending(expected: expected, expectedUndo: actualUndo); require(false, "stale archive refused") }
            catch PersistentMembershipError.conflict { }
            do { _ = try await executor.recoverPending(expected: expected, expectedUndo: actualUndo); require(false, "stale recovery refused before Finder") }
            catch PersistentMembershipError.conflict { }
            let persisted = try Data(contentsOf: pending)
            let persistedUndo = try Data(contentsOf: url)
            require(persisted == replacement && persistedUndo == undo, "changed journal and active Undo preserved")
        }
        try await withTemporaryLayoutAsync { url in
            let executor = FileArrangementExecutor(undoURL: url, access: access)
            try undo.write(to: url)
            let expected = try executor.undoBaseline()
            try changedUndo.write(to: url)
            do { _ = try await executor.undo(expected: expected); require(false, "stale undo refused before Finder") }
            catch PersistentMembershipError.conflict { }
            let persisted = try Data(contentsOf: url)
            require(persisted == changedUndo, "changed undo preserved")
        }
        require(accessCalls == 0, "stale confirmations never contact Finder or inspect live file identities")
    }

    @MainActor
    private static func testArchiveConfirmationContinuity() async throws {
        for withUndo in [false, true] {
            for injection in (withUndo ? [1, 2, 3] : [1, 2]) {
                try await withTemporaryLayoutAsync { undoURL in
                    let directory = undoURL.deletingLastPathComponent()
                    let pending = directory.appendingPathComponent("file-organization-pending.json")
                    let journal = Data("unresolved journal fixture".utf8)
                    let undo = withUndo ? Data("active Undo fixture".utf8) : nil
                    try ManagedStateFile.createExclusive(journal, at: pending)
                    if let undo { try ManagedStateFile.createExclusive(undo, at: undoURL) }
                    let access = FinderTransactionAccess(read: {
                        require(false, "archive must not contact Finder")
                        throw FileOrganizationError.malformedFinderResult
                    }, identify: { name in
                        require(false, "archive must not inspect live file identities")
                        throw PersistentMembershipError.unavailable(name)
                    }, runningPID: {
                        require(false, "archive must not inspect Finder PID")
                        return 1234
                    })
                    let executor = FileArrangementExecutor(undoURL: undoURL, access: access)
                    let confirmation = try executor.captureConfirmation(recovery: true, includeGroups: false)
                    let originalUndo = try ManagedStateFile.captureEndpoint(at: undoURL)
                    var calls = 0
                    var replacementVersion: ManagedStateFile.OwnedFileVersion?
                    do {
                        try executor.archiveUnrecoverablePending(expected: journal, expectedUndo: undo,
                            confirmation: confirmation) {
                            calls += 1
                            if calls == injection {
                                let replacement = directory.appendingPathComponent(UUID().uuidString)
                                try ManagedStateFile.createExclusive(journal, at: replacement)
                                try FileManager.default.removeItem(at: pending)
                                try FileManager.default.moveItem(at: replacement, to: pending)
                                replacementVersion = try ManagedStateFile.ownedVersion(at: pending)
                            }
                        }
                        require(false, "late same-byte journal replacement must block archive")
                    } catch {}
                    let current = try ManagedStateFile.captureEndpoint(at: pending)
                    let currentUndo = try ManagedStateFile.captureEndpoint(at: undoURL)
                    let entries = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
                    let quarantinedUndo = entries.filter { $0.lastPathComponent.hasPrefix("file-organization-undo.stale-") }
                    let quarantineBytes = try quarantinedUndo.map { try ManagedStateFile.read($0) }
                    require(calls == injection && replacementVersion != nil &&
                        replacementVersion != confirmation.pending.version &&
                        current.version == replacementVersion && current.bytes == journal &&
                        executor.hasPendingRecovery &&
                        !entries.contains(where: { $0.lastPathComponent.hasPrefix("file-organization-pending.abandoned-") }),
                        "injected substitution preserves independent journal without retiring it")
                    if injection == 3 {
                        require(currentUndo.bytes == nil && quarantinedUndo.count == 1 &&
                            quarantineBytes == [undo],
                            "late journal conflict preserves already quarantined Undo")
                    } else {
                        require(currentUndo == originalUndo && quarantinedUndo.isEmpty,
                            "early journal conflict preserves confirmed Undo without archive")
                    }
                    let fresh = try executor.captureConfirmation(recovery: true, includeGroups: false)
                    try executor.archiveUnrecoverablePending(expected: journal, expectedUndo: fresh.undo.bytes, confirmation: fresh)
                    let archived = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
                    let journals = archived.filter { $0.lastPathComponent.hasPrefix("file-organization-pending.abandoned-") }
                    let undos = archived.filter { $0.lastPathComponent.hasPrefix("file-organization-undo.stale-") }
                    let journalBytes = try journals.map { try ManagedStateFile.read($0) }
                    let undoBytes = try undos.map { try ManagedStateFile.read($0) }
                    require(!executor.hasPendingRecovery && !ManagedStateFile.existsOrUncertain(undoURL) &&
                        journals.count == 1 && journalBytes == [Optional(journal)] &&
                        undoBytes == (undo.map { [Optional($0)] } ?? []),
                        "fresh confirmation archives exactly the admitted bytes")
                }
            }
        }
    }

    @MainActor
    private final class TransactionFixtureState {
        var reads = 0
        var cancelAt: Int? = 1
        var contextValid = true
        var pid: pid_t = 1234
        var restartAt: Int?
    }

    @MainActor
    private static func testAsyncGroupTransactionCancellation() async throws {
        try await withTemporaryLayoutAsync { undoURL in
            let groupsURL = undoURL.deletingLastPathComponent().appendingPathComponent("persistent-membership.json")
            let identity = DesktopFileIdentity(volume: "fixture-volume", inode: 77, created: Date(timeIntervalSince1970: 1))
            let zone = ZoneLayout.defaultZones(in: CGSize(width: 1200, height: 800))[0]
            let point = [Int(zone.x + zone.width / 2), Int(zone.y + zone.height / 2)]
            let name = "fixture.txt"
            let entry = FinderDesktopEntry(name: name, position: point, finderURL: "file:///fixture/Desktop/fixture.txt")
            let snapshot = FileMembershipSnapshot(finderItemCount: 1, memberships: [],
                outsideItems: [entry], failures: [], iconMetrics: .baseline)
            let preview = FileArrangementPreview(zonePlans: [ZoneFileArrangement(zone: FileZoneGeometry(zone: zone),
                columns: 1, rows: 1, horizontalGap: 12, verticalGap: 12,
                moves: [PlannedFinderMove(name: name, originalPosition: point, targetPosition: point)])],
                warnings: [], typeGroupingEnabled: false, iconMetrics: .baseline)
            // This fixture deliberately has zero coordinate changes. The
            // production AppleScript writer is never invoked by this test.
            let groups = PersistentZoneDocument(version: 1, members: [
                PersistentZoneMember(identity: identity, zoneID: zone.id)
            ])
            let bytes = try JSONEncoder().encode(groups)
            let transition = PersistentGroupTransition(before: nil, after: bytes)
            let state = TransactionFixtureState()
            let access = FinderTransactionAccess(read: {
                state.reads += 1
                await Task.yield()
                if state.reads == state.cancelAt { throw CancellationError() }
                if state.reads == state.restartAt { state.pid += 1 }
                return snapshot
            }, identify: { requested in
                guard requested == name else { throw PersistentMembershipError.unavailable(requested) }
                return identity
            }, runningPID: { state.pid })
            let executor = FileArrangementExecutor(undoURL: undoURL, access: access)
            let ids = [name: identity]
            do {
                _ = try await executor.apply(preview, expectedIdentities: ids, groupChange: transition)
                require(false, "cancel before initial preflight must refuse")
            } catch is CancellationError {}
            require(!executor.hasPendingRecovery && !executor.canUndo, "early cancel does not publish journal")
            let earlyGroups = try ManagedStateFile.read(groupsURL)
            require(earlyGroups == nil, "early cancel does not write membership")

            state.reads = 0
            state.cancelAt = nil
            state.contextValid = false
            do {
                _ = try await executor.apply(preview, expectedIdentities: ids, groupChange: transition) {
                    if !state.contextValid { throw CancellationError() }
                }
                require(false, "invalid context must refuse")
            } catch is CancellationError {}
            require(state.reads == 0 && !executor.hasPendingRecovery, "invalid context is checked before any read")

            state.contextValid = true
            state.reads = 0
            state.restartAt = 1
            do {
                _ = try await executor.apply(preview, expectedIdentities: ids, groupChange: transition)
                require(false, "Finder restart during initial scan must refuse")
            } catch {}
            require(!executor.hasPendingRecovery && !executor.canUndo, "restart before publication is harmless")
            state.restartAt = nil
            let movingPreview = FileArrangementPreview(zonePlans: [ZoneFileArrangement(zone: FileZoneGeometry(zone: zone),
                columns: 1, rows: 1, horizontalGap: 12, verticalGap: 12,
                moves: [PlannedFinderMove(name: name, originalPosition: point, targetPosition: [point[0]+1, point[1]])])],
                warnings: [], typeGroupingEnabled: false, iconMetrics: .baseline)
            do {
                _ = try await executor.apply(movingPreview, expectedIdentities: ids)
                require(false, "injected test reader cannot reach production coordinate writer")
            } catch {}
            require(!executor.hasPendingRecovery, "fixture write refusal precedes journal publication")

            state.reads = 0
            state.cancelAt = 3 // initial preflight, execution preflight, postflight
            do {
                _ = try await executor.apply(preview, expectedIdentities: ids, groupChange: transition)
                require(false, "postflight cancellation must refuse commit")
            } catch {}
            require(state.reads == 3 && executor.hasPendingRecovery && !executor.canUndo,
                "postflight cancellation retains pending recovery")
            let interruptedGroups = try ManagedStateFile.read(groupsURL)
            require(interruptedGroups == nil, "cancelled group-only transaction does not commit membership")
            let journal = try executor.pendingBaseline()
            state.cancelAt = nil
            _ = try await executor.recoverPending(expected: journal)
            require(!executor.hasPendingRecovery && !executor.canUndo, "group-only interruption safely retired")
            let recoveredGroups = try ManagedStateFile.read(groupsURL)
            require(recoveredGroups == nil, "recovery preserves original absent membership")

            _ = try await executor.apply(preview, expectedIdentities: ids, groupChange: transition)
            require(!executor.hasPendingRecovery && executor.canUndo, "successful group-only transaction exposes Undo")
            let committed = try ManagedStateFile.read(groupsURL)
            require(committed == bytes, "group-only transaction commits exact bytes")
            let staleUndoConfirmation = try executor.captureConfirmation(recovery: false)
            guard let undoBytes = staleUndoConfirmation.undo.bytes else { throw FileOrganizationError.noUndoSnapshot }
            let independentUndo = undoURL.deletingLastPathComponent().appendingPathComponent(UUID().uuidString)
            try ManagedStateFile.createExclusive(undoBytes, at: independentUndo)
            try FileManager.default.removeItem(at: undoURL)
            try FileManager.default.moveItem(at: independentUndo, to: undoURL)
            let independentUndoVersion = try ManagedStateFile.ownedVersion(at: undoURL)
            do {
                _ = try await executor.undo(expected: undoBytes, confirmation: staleUndoConfirmation)
                require(false, "stale Undo confirmation must be refused")
            } catch {}
            let currentUndoVersion = try ManagedStateFile.ownedVersion(at: undoURL)
            let currentGroups = try ManagedStateFile.read(groupsURL)
            require(currentUndoVersion == independentUndoVersion && currentGroups == committed &&
                !executor.hasPendingRecovery, "stale Undo confirmation preserves both endpoints")
            let groupConfirmation = try executor.captureConfirmation(recovery: false)
            guard let groupBytes = groupConfirmation.groups?.bytes else { throw PersistentMembershipError.invalidDocument }
            let independentGroup = groupsURL.deletingLastPathComponent().appendingPathComponent(UUID().uuidString)
            try ManagedStateFile.createExclusive(groupBytes, at: independentGroup)
            try FileManager.default.removeItem(at: groupsURL)
            try FileManager.default.moveItem(at: independentGroup, to: groupsURL)
            let independentGroupVersion = try ManagedStateFile.ownedVersion(at: groupsURL)
            do {
                _ = try await executor.undo(expected: undoBytes, confirmation: groupConfirmation)
                require(false, "same-byte group substitution must revoke combined Undo consent")
            } catch {}
            let preservedGroupVersion = try ManagedStateFile.ownedVersion(at: groupsURL)
            let preservedUndoVersion = try ManagedStateFile.ownedVersion(at: undoURL)
            require(preservedGroupVersion == independentGroupVersion && preservedUndoVersion == independentUndoVersion &&
                !executor.hasPendingRecovery, "stale group confirmation preserves both active endpoints")
            _ = try await executor.undo()
            let restored = try ManagedStateFile.read(groupsURL)
            require(restored == nil && !executor.hasPendingRecovery && !executor.canUndo,
                "group-only Undo restores absence and retires journal")

            let predecessor = FileArrangementUndoDocument(version: 1, createdAt: "predecessor",
                items: [FileArrangementUndoItem(name: name, originalPosition: [point[0] - 100, point[1]],
                    targetPosition: point, identity: identity)], iconMetrics: .baseline)
            var predecessorBytes = try predecessor.encodedForStorage()
            predecessorBytes.append(Data("\n ".utf8))
            try ManagedStateFile.createExclusive(predecessorBytes, at: undoURL)
            state.reads = 0
            state.cancelAt = 3
            do {
                _ = try await executor.apply(preview, expectedIdentities: ids, groupChange: transition)
                require(false, "interrupted arrangement with predecessor must retain journal")
            } catch {}
            require(executor.hasPendingRecovery, "predecessor recorded in interrupted transaction")
            let exactJournal = try executor.pendingBaseline()
            // Simulate the predecessor being absent after a partially
            // completed archival/recovery step, in this temporary fixture.
            try FileManager.default.removeItem(at: undoURL)
            state.cancelAt = nil
            _ = try await executor.recoverPending(expected: exactJournal)
            let recoveredPredecessor = try ManagedStateFile.read(undoURL)
            require(recoveredPredecessor == predecessorBytes && !executor.hasPendingRecovery && executor.canUndo,
                "recovery restores exact predecessor bytes, including formatting")

            // Simulate interruption after committing a new Undo whose decoded
            // document equals its predecessor, but whose exact bytes differ.
            let equalDocument = FileArrangementUndoDocument(version: 1, createdAt: "same-second",
                items: [FileArrangementUndoItem(name: name, originalPosition: point,
                    targetPosition: point, identity: identity)], groupChange: transition, iconMetrics: .baseline)
            let committedBytes = try equalDocument.encodedForStorage()
            var priorExact = committedBytes
            priorExact.append(Data("\n ".utf8))
            let interrupted = PendingFinderTransaction(version: 1, action: "ARRANGE", document: equalDocument,
                previousUndo: equalDocument, previousUndoBytes: priorExact,
                committedUndoDigest: PendingFinderTransaction.digest(committedBytes))
            require(interrupted.isValid && interrupted.acceptsActiveUndoBytes(committedBytes) &&
                !interrupted.isActivePredecessor(committedBytes) && interrupted.isActivePredecessor(priorExact),
                "equal decoded Undo endpoints retain distinct byte identities")
            try ManagedStateFile.replace(committedBytes, at: undoURL, expected: predecessorBytes)
            try ManagedStateFile.createExclusive(bytes, at: groupsURL)
            let pendingURL = undoURL.deletingLastPathComponent().appendingPathComponent("file-organization-pending.json")
            let interruptedBytes = try JSONEncoder().encode(interrupted)
            try ManagedStateFile.createExclusive(interruptedBytes, at: pendingURL)
            _ = try await executor.recoverPending(expected: interruptedBytes, expectedUndo: committedBytes)
            let equalRestored = try ManagedStateFile.read(undoURL)
            let equalGroups = try ManagedStateFile.read(groupsURL)
            require(equalRestored == priorExact && equalGroups == nil && !executor.hasPendingRecovery,
                "recovery restores exact predecessor even when committed document is semantically equal")

            var swapped = false
            var checks = 0
            let originalVersion = try ManagedStateFile.ownedVersion(at: undoURL)
            do {
                _ = try await executor.apply(preview, expectedIdentities: ids, groupChange: transition) {
                    checks += 1
                    if checks == 2 {
                        let independent = undoURL.deletingLastPathComponent().appendingPathComponent(UUID().uuidString)
                        try ManagedStateFile.createExclusive(priorExact, at: independent)
                        try FileManager.default.removeItem(at: undoURL)
                        try FileManager.default.moveItem(at: independent, to: undoURL)
                        swapped = true
                    }
                }
                require(false, "same-byte Undo replacement must revoke transaction")
            } catch {}
            let preservedUndo = try ManagedStateFile.read(undoURL)
            let swappedVersion = try ManagedStateFile.ownedVersion(at: undoURL)
            require(swapped && checks >= 2 && swappedVersion != originalVersion && preservedUndo == priorExact &&
                !executor.hasPendingRecovery, "pre-journal Undo substitution is preserved and refused")

            // A successful group publication can still be substituted during
            // endpoint synchronization. The journal must remain recoverable.
            let flushWitness = undoURL.deletingLastPathComponent().appendingPathComponent("group-flush-witness")
            let lateAccess = FinderTransactionAccess(read: { snapshot }, identify: { _ in identity },
                runningPID: { 1234 }, synchronizeJournal: { endpoint, expected in
                    try ManagedStateFile.synchronizeEndpoint(endpoint, expected: expected)
                    if endpoint == groupsURL, let expected {
                        let replacement = endpoint.deletingLastPathComponent().appendingPathComponent(UUID().uuidString)
                        try ManagedStateFile.createExclusive(expected, at: replacement)
                        try FileManager.default.removeItem(at: endpoint)
                        try FileManager.default.moveItem(at: replacement, to: endpoint)
                        let version = try ManagedStateFile.ownedVersion(at: endpoint)
                        try ManagedStateFile.createExclusive(JSONEncoder().encode(version), at: flushWitness)
                    }
                })
            let lateExecutor = FileArrangementExecutor(undoURL: undoURL, access: lateAccess)
            do {
                _ = try await lateExecutor.apply(preview, expectedIdentities: ids, groupChange: transition)
                require(false, "same-byte group substitution during flush must block retirement")
            } catch FileOrganizationError.recoveryRequired {}
            let lateGroups = try ManagedStateFile.read(groupsURL)
            guard let witness = try ManagedStateFile.read(flushWitness) else {
                throw PersistentMembershipError.invalidDocument
            }
            let witnessedVersion = try JSONDecoder().decode(ManagedStateFile.OwnedFileVersion.self, from: witness)
            let liveGroupVersion = try ManagedStateFile.ownedVersion(at: groupsURL)
            require(lateExecutor.hasPendingRecovery && lateGroups == bytes && !lateExecutor.canUndo &&
                witnessedVersion == liveGroupVersion,
                "post-publication group replacement leaves active journal and exact independent endpoint")
            let journalBeforeSwap = try lateExecutor.pendingBaseline()
            let committedBeforeSwap = try lateExecutor.undoStateForArchive()
            let staleConfirmation = try lateExecutor.captureConfirmation(recovery: true)
            let staleReplacement = pendingURL.deletingLastPathComponent().appendingPathComponent(UUID().uuidString)
            try ManagedStateFile.createExclusive(journalBeforeSwap, at: staleReplacement)
            try FileManager.default.removeItem(at: pendingURL)
            try FileManager.default.moveItem(at: staleReplacement, to: pendingURL)
            let staleVersion = try ManagedStateFile.ownedVersion(at: pendingURL)
            var admitted = false
            do {
                _ = try await lateExecutor.recoverPending(expected: journalBeforeSwap, expectedUndo: committedBeforeSwap,
                    confirmation: staleConfirmation) { admitted = true }
                require(false, "same-byte journal substitution before recovery admission must be refused")
            } catch {}
            let preservedStaleVersion = try ManagedStateFile.ownedVersion(at: pendingURL)
            require(!admitted && preservedStaleVersion == staleVersion && lateExecutor.hasPendingRecovery,
                "stale recovery confirmation refuses before mutation")
            do {
                try lateExecutor.archiveUnrecoverablePending(expected: journalBeforeSwap, expectedUndo: committedBeforeSwap,
                    confirmation: staleConfirmation)
                require(false, "stale archive confirmation must not retire independent journal")
            } catch {}
            let afterArchive = try ManagedStateFile.ownedVersion(at: pendingURL)
            require(afterArchive == staleVersion && lateExecutor.hasPendingRecovery, "stale archive preserves independent journal")
            var swappedJournalVersion: ManagedStateFile.OwnedFileVersion?
            do {
                _ = try await lateExecutor.recoverPending(expected: journalBeforeSwap, expectedUndo: committedBeforeSwap) {
                    if swappedJournalVersion == nil {
                        let replacement = pendingURL.deletingLastPathComponent().appendingPathComponent(UUID().uuidString)
                        try ManagedStateFile.createExclusive(journalBeforeSwap, at: replacement)
                        try FileManager.default.removeItem(at: pendingURL)
                        try FileManager.default.moveItem(at: replacement, to: pendingURL)
                        swappedJournalVersion = try ManagedStateFile.ownedVersion(at: pendingURL)
                    }
                }
                require(false, "same-byte journal substitution after recovery admission must be refused")
            } catch {}
            let preservedJournal = try lateExecutor.pendingBaseline()
            let preservedJournalVersion = try ManagedStateFile.ownedVersion(at: pendingURL)
            let preservedGroups = try ManagedStateFile.read(groupsURL)
            let preservedCommittedUndo = try lateExecutor.undoStateForArchive()
            require(swappedJournalVersion == preservedJournalVersion && preservedJournal == journalBeforeSwap &&
                preservedGroups == bytes && preservedCommittedUndo == committedBeforeSwap && lateExecutor.hasPendingRecovery,
                "recovery refuses a substituted journal before altering committed endpoints")
        }
    }

    @MainActor
    private final class PartialCoordinateFixtureFlags {
        var fail = true
        var replaceSecond = false
        var replaceWritten = false
    }

    @MainActor
    private static func testPartialCoordinateFailure() async throws {
        try await withTemporaryLayoutAsync { url in
            let zone = ZoneLayout.defaultZones(in: CGSize(width: 1200, height: 800))[0]
            let names = ["first.txt", "second.txt"]
            let ids = Dictionary(uniqueKeysWithValues: names.enumerated().map {
                ($0.element, DesktopFileIdentity(volume: "fixture", inode: UInt64($0.offset + 10),
                    created: Date(timeIntervalSince1970: 1)))
            })
            var points = [names[0]: [100, 100], names[1]: [500, 100]]
            let original = points
            let moves = names.map { name in
                PlannedFinderMove(name: name, originalPosition: points[name]!,
                    targetPosition: [points[name]![0], 350])
            }
            func entry(_ name: String) -> FinderDesktopEntry {
                FinderDesktopEntry(name: name, position: points[name]!, finderURL: "file:///fixture/Desktop/" + name)
            }
            let flags = PartialCoordinateFixtureFlags()
            var liveIDs = ids
            var writes = 0
            let access = FinderTransactionAccess(read: {
                FileMembershipSnapshot(finderItemCount: 2, memberships: [],
                    outsideItems: names.map { entry($0) }, failures: [], iconMetrics: .baseline)
            }, identify: { name in
                guard let id = liveIDs[name] else { throw PersistentMembershipError.unavailable(name) }
                return id
            }, runningPID: { 1234 }, simulatedWrite: { item in
                writes += 1
                if flags.fail && writes == 2 { throw FileOrganizationError.malformedFinderResult }
                points[item.name] = item.targetPosition
                if flags.replaceWritten {
                    liveIDs[item.name] = DesktopFileIdentity(volume: "fixture", inode: 998, created: Date(timeIntervalSince1970: 2))
                }
                if flags.replaceSecond && item.name == names[0] {
                    liveIDs[names[1]] = DesktopFileIdentity(volume: "fixture", inode: 999,
                        created: Date(timeIntervalSince1970: 2))
                }
                return entry(item.name)
            })
            let executor = FileArrangementExecutor(undoURL: url, access: access)
            let preview = FileArrangementPreview(zonePlans: [ZoneFileArrangement(zone: FileZoneGeometry(zone: zone),
                columns: 2, rows: 1, horizontalGap: 12, verticalGap: 12, moves: moves)],
                warnings: [], typeGroupingEnabled: false, iconMetrics: .baseline)
            let denied = FinderTransactionAccess(read: access.read, identify: access.identify,
                runningPID: access.runningPID, simulatedWrite: access.simulatedWrite,
                synchronizeJournal: { _, _ in throw CocoaError(.fileWriteUnknown) })
            let deniedExecutor = FileArrangementExecutor(undoURL: url, access: denied)
            do {
                _ = try await deniedExecutor.apply(preview, expectedIdentities: ids)
                require(false, "failed journal flush cannot authorize coordinate write")
            } catch FileOrganizationError.recoveryRequired {}
            require(writes == 0 && points == original && deniedExecutor.hasPendingRecovery,
                "failed flush retains journal and never dispatches")
            let deniedJournal = try deniedExecutor.pendingBaseline()
            _ = try await executor.recoverPending(expected: deniedJournal)
            require(writes == 0 && !executor.hasPendingRecovery, "unwritten journal recovers without coordinate writes")
            do {
                _ = try await executor.apply(preview, expectedIdentities: ids)
                require(false, "partial coordinate failure cannot commit")
            } catch FileOrganizationError.recoveryRequired {}
            require(writes == 2 && points[names[0]] == moves[0].targetPosition &&
                points[names[1]] == original[names[1]] && executor.hasPendingRecovery && !executor.canUndo,
                "partial failure retains journal and exact coordinate evidence")
            let journal = try executor.pendingBaseline()
            flags.fail = false
            _ = try await executor.recoverPending(expected: journal)
            require(points == original && writes == 3 && !executor.hasPendingRecovery && !executor.canUndo,
                "recovery writes only unrestored coordinate and retires journal")

            writes = 0
            flags.replaceSecond = true
            do {
                _ = try await executor.apply(preview, expectedIdentities: ids)
                require(false, "replacement between writes must not be moved")
            } catch FileOrganizationError.recoveryRequired {}
            require(writes == 1 && points[names[1]] == original[names[1]] && executor.hasPendingRecovery,
                "second identity is checked before dispatch")
            let replacementJournal = try executor.pendingBaseline()
            do {
                _ = try await executor.recoverPending(expected: replacementJournal)
                require(false, "recovery must refuse replaced item")
            } catch PersistentMembershipError.conflict {}
            require(writes == 1 && executor.hasPendingRecovery, "conflict preserves recovery record")
            liveIDs = ids
            flags.replaceSecond = false
            _ = try await executor.recoverPending(expected: replacementJournal)
            require(points == original && writes == 2 && !executor.hasPendingRecovery,
                "original identities permit recovery retry")

            writes = 0
            flags.replaceWritten = true
            do {
                _ = try await executor.apply(preview, expectedIdentities: ids)
                require(false, "identity replaced during write must stop immediately")
            } catch FileOrganizationError.recoveryRequired {}
            require(writes == 1 && executor.hasPendingRecovery, "post-write identity check stops batch")
            liveIDs = ids
            flags.replaceWritten = false
            let postWriteJournal = try executor.pendingBaseline()
            _ = try await executor.recoverPending(expected: postWriteJournal)
            require(points == original && !executor.hasPendingRecovery, "post-write conflict is recoverable")

            writes = 0
            let swapped = FinderTransactionAccess(read: access.read, identify: access.identify,
                runningPID: access.runningPID, simulatedWrite: access.simulatedWrite,
                synchronizeJournal: { endpoint, bytes in
                    try ManagedStateFile.synchronizeEndpoint(endpoint, expected: bytes)
                    if endpoint.lastPathComponent == "file-organization-pending.json", let bytes {
                        let replacement = endpoint.deletingLastPathComponent().appendingPathComponent(UUID().uuidString)
                        try ManagedStateFile.createExclusive(bytes, at: replacement)
                        try FileManager.default.removeItem(at: endpoint)
                        try FileManager.default.moveItem(at: replacement, to: endpoint)
                    }
                })
            let swappedExecutor = FileArrangementExecutor(undoURL: url, access: swapped)
            do {
                _ = try await swappedExecutor.apply(preview, expectedIdentities: ids)
                require(false, "same-byte replacement after flush must not authorize writes")
            } catch FileOrganizationError.recoveryRequired {}
            require(writes == 0 && swappedExecutor.hasPendingRecovery, "journal identity survives flush boundary")
            let swappedJournal = try swappedExecutor.pendingBaseline()
            let pendingPath = url.deletingLastPathComponent().appendingPathComponent("file-organization-pending.json")
            let beforeRecovery = try ManagedStateFile.ownedVersion(at: pendingPath)
            let encodedVersion = try JSONEncoder().encode(beforeRecovery)
            let decodedVersion = try JSONDecoder().decode(ManagedStateFile.OwnedFileVersion.self, from: encodedVersion)
            require(decodedVersion == beforeRecovery, "worker transport preserves exact journal version")
            do {
                _ = try await swappedExecutor.recoverPending(expected: swappedJournal)
                require(false, "replacement during recovery flush must refuse recovery")
            } catch {}
            let afterRecovery = try ManagedStateFile.ownedVersion(at: pendingPath)
            require(writes == 0 && swappedExecutor.hasPendingRecovery && afterRecovery != beforeRecovery,
                "recovery flush refusal preserves replaced journal evidence")
            _ = try await executor.recoverPending(expected: swappedJournal)
            let priorUndo = try executor.undoStateForArchive()
            require(points == original && priorUndo == nil && !executor.hasPendingRecovery,
                "retirement fixture begins with original coordinates and absent Undo/journal")
            writes = 0
            let expectedTargets = Dictionary(uniqueKeysWithValues: moves.map { ($0.name, $0.targetPosition) })
            let retirementFault = "Injected journal retirement synchronization failure " + UUID().uuidString
            let retirementFailure = FinderTransactionAccess(read: access.read, identify: access.identify,
                runningPID: access.runningPID, simulatedWrite: access.simulatedWrite,
                synchronizeJournal: { endpoint, bytes in
                    if endpoint.lastPathComponent == "file-organization-pending.json", bytes == nil {
                        guard !ManagedStateFile.existsOrUncertain(endpoint) else {
                            throw CocoaError(.fileWriteUnknown)
                        }
                        // A unique error proves this exact post-archive fault was reached.
                        throw NSError(domain: "DesktopZonesSelfTest.retirement", code: 1,
                            userInfo: [NSLocalizedDescriptionKey: retirementFault])
                    }
                    try ManagedStateFile.synchronizeEndpoint(endpoint, expected: bytes)
                })
            let retirementExecutor = FileArrangementExecutor(undoURL: url, access: retirementFailure)
            do {
                _ = try await retirementExecutor.apply(preview, expectedIdentities: ids)
                require(false, "failed retirement must not report commit success")
            } catch FileOrganizationError.recoveryRequired(let message) {
                require(message == retirementFault, "must reach the injected post-archive retirement fault")
            }
            require(writes == moves.count && points == expectedTargets,
                "both coordinate writes must complete before retirement fails")
            require(retirementExecutor.hasPendingRecovery, "retirement failure re-establishes active journal")
            let retirementJournal = try retirementExecutor.pendingBaseline()
            let transaction = try JSONDecoder().decode(PendingFinderTransaction.self, from: retirementJournal)
            guard let committed = try retirementExecutor.undoStateForArchive() else {
                throw FileOrganizationError.invalidUndoSnapshot
            }
            let committedDocument = try JSONDecoder().decode(FileArrangementUndoDocument.self, from: committed)
            require(transaction.isValid && transaction.action == "ARRANGE" &&
                transaction.previousUndo == nil && transaction.document == committedDocument &&
                transaction.committedUndoDigest == PendingFinderTransaction.digest(committed),
                "published Undo must match the exact committed journal endpoint")
            let archiveDirectory = pendingPath.deletingLastPathComponent()
            let archives = try FileManager.default.contentsOfDirectory(at: archiveDirectory, includingPropertiesForKeys: nil)
                .filter { $0.lastPathComponent.hasPrefix("file-organization-pending.resolved-slot-") }
            let archivedBytes = try archives.compactMap { try ManagedStateFile.read($0) }
            require(archivedBytes.contains(retirementJournal), "resolved archive retains exact restored journal bytes")
            _ = try await executor.recoverPending(expected: retirementJournal, expectedUndo: committed)
            let restoredUndo = try executor.undoStateForArchive()
            require(writes == moves.count * 2 && points == original && restoredUndo == priorUndo &&
                !executor.hasPendingRecovery && !executor.canUndo,
                "retirement recovery restores both original coordinates and exact prior Undo/journal state")
        }
    }

    @MainActor
    private static func testLegacyRemovalUncertainty() async throws {
        try await withTemporaryLayoutAsync { url in
            let plist = url.deletingLastPathComponent().appendingPathComponent("agent.plist")
            let data = try PropertyListSerialization.data(fromPropertyList: LoginItemManager.launchAgentPropertyList(
                appURL: URL(fileURLWithPath: "/Applications/Desktop Zones.app")), format: .xml, options: 0)
            try ManagedStateFile.createExclusive(data, at: plist)
            let manager = LoginItemManager(launchAgentURL: plist)
            var calls = 0
            do {
                try await manager.removeLegacyLaunchAgent { _ in
                    calls += 1
                    let replacement = plist.deletingLastPathComponent().appendingPathComponent("replacement.plist")
                    try ManagedStateFile.createExclusive(data, at: replacement)
                    try FileManager.default.removeItem(at: plist)
                    try FileManager.default.moveItem(at: replacement, to: plist)
                    return 0
                }
                require(false, "replaced plist cannot be removed")
            } catch {}
            require(manager.state == .unavailable && calls == 1, "bootout uncertainty blocks further operations")
            do {
                try await manager.removeLegacyLaunchAgent { _ in calls += 1; return 0 }
                require(false, "uncertain service cannot be changed again")
            } catch {}
            let preserved = try ManagedStateFile.read(plist)
            require(calls == 1 && preserved == data, "replacement remains intact")
        }
    }

    @MainActor
    private static func testExportConsentBaseline() async throws {
        try await withTemporaryLayoutAsync { url in
            let store = LayoutStore(storageURL: url, viewport: CGSize(width: 1200, height: 800))
            let export = url.deletingLastPathComponent().appendingPathComponent("export.json")
            let absent = try store.captureExportBaseline(to: export)
            let bytes = Data("independent".utf8)
            try ManagedStateFile.createExclusive(bytes, at: export)
            do {
                try await store.exportLayout(to: export, expected: absent)
                require(false, "new export file cannot inherit absent destination consent")
            } catch LayoutStore.ExportConsentError.destinationChanged {}
            let existing = try store.captureExportBaseline(to: export)
            let other = export.deletingLastPathComponent().appendingPathComponent("replacement.json")
            try ManagedStateFile.createExclusive(bytes, at: other)
            try FileManager.default.removeItem(at: export)
            try FileManager.default.moveItem(at: other, to: export)
            do {
                try await store.exportLayout(to: export, expected: existing)
                require(false, "same-byte independent replacement cannot inherit export consent")
            } catch LayoutStore.ExportConsentError.destinationChanged {}
            let preserved = try ManagedStateFile.read(export)
            require(preserved == bytes, "independent export destination preserved")
        }
    }

    @MainActor
    private static func testProtectedExportEndpoints() async throws {
        try await withTemporaryLayoutAsync { url in
            let store = LayoutStore(storageURL: url, viewport: CGSize(width: 1200, height: 800))
            let endpoints = [
                SingleInstanceGuard.lockURL(identifier: SingleInstanceGuard.applicationIdentifier),
                SingleInstanceGuard.lockURL(identifier: SingleInstanceGuard.finderWorkerIdentifier),
                FileManager.default.homeDirectoryForCurrentUser
                    .appendingPathComponent("Library/LaunchAgents", isDirectory: true)
                    .appendingPathComponent("\(LoginItemManager.legacyLabel).plist")
            ]
            // Admission only: never attempt to overwrite a real lock or
            // login registration even if the regression returns.
            for endpoint in endpoints {
                do {
                    _ = try store.captureExportBaseline(to: endpoint)
                    require(false, "managed external endpoint cannot be selected for export")
                } catch {}
            }
            let alias = url.deletingLastPathComponent().appendingPathComponent("temp-alias")
            try FileManager.default.createSymbolicLink(at: alias, withDestinationURL: FileManager.default.temporaryDirectory)
            for endpoint in endpoints.prefix(2) {
                let aliased = alias.appendingPathComponent(endpoint.lastPathComponent)
                do {
                    _ = try store.captureExportBaseline(to: aliased)
                    require(false, "parent alias cannot bypass lock export protection")
                } catch {}
            }
            let ordinary = url.deletingLastPathComponent().appendingPathComponent(endpoints[0].lastPathComponent)
            let baseline = try store.captureExportBaseline(to: ordinary)
            require(!baseline.replacesExisting, "unrelated same-name file is not a protected endpoint")
            try await store.exportLayout(to: ordinary, expected: baseline)
            let exported = try ManagedStateFile.read(ordinary)
            require(exported != nil, "ordinary same-name export succeeds")
        }
    }

    @MainActor
    private static func testFinderDescriptorDecoding() throws {
        func list(_ descriptors: [NSAppleEventDescriptor]) -> NSAppleEventDescriptor {
            let result = NSAppleEventDescriptor.list()
            for (index, descriptor) in descriptors.enumerated() { result.insert(descriptor, at: index + 1) }
            return result
        }
        let name = NSAppleEventDescriptor(string: "test.txt")
        let coordinate = NSAppleEventDescriptor(int32: 100)
        let point = list([coordinate, coordinate])
        let valid = list([list([name, point])])
        let decoded = try FileArrangementExecutor.decode(valid)
        require(decoded.first?.position == [100, 100], "numeric coordinate decoded")
        let planned = FileArrangementUndoItem(name: "test.txt", originalPosition: [100, 100], targetPosition: [200, 200])
        let outside = FinderDesktopEntry(name: "other.txt", position: [500, 500])
        let endpoint = FinderDesktopEntry(name: "test.txt", position: [200, 200])
        require(FileArrangementExecutor.postflightConflicts(items: [planned], before: decoded + [outside], after: [endpoint, outside]).isEmpty,
            "verified endpoints preserve unrelated coordinates")
        let movedOutside = FinderDesktopEntry(name: outside.name, position: [501, 500])
        require(!FileArrangementExecutor.postflightConflicts(items: [planned], before: decoded + [outside], after: [endpoint, movedOutside]).isEmpty,
            "collateral icon movement detected")
        require(!FileArrangementExecutor.postflightConflicts(items: [planned], before: decoded + [outside], after: [endpoint]).isEmpty,
            "concurrent removal detected")
        let changedKind = FinderDesktopEntry(name: outside.name, position: outside.position, isFolder: true)
        require(!FileArrangementExecutor.postflightConflicts(items: [planned], before: decoded + [outside],
            after: [endpoint, changedKind]).isEmpty, "changed object kind detected despite unchanged position")
        let caseAlias = FinderDesktopEntry(name: "OTHER.TXT", position: [700, 700])
        require(!FileArrangementExecutor.postflightConflicts(items: [planned], before: decoded + [outside, caseAlias],
            after: [endpoint, outside, caseAlias]).isEmpty, "folded-name ambiguity blocks postflight")
        let invalidMove = FileArrangementUndoItem(name: "bad", originalPosition: [], targetPosition: [1, 2])
        require(FileArrangementExecutor.appleScript(items: [invalidMove]).contains("7207"), "malformed script input fails safely")
        let invalid = list([list([name, list([name, coordinate])])])
        do { _ = try FileArrangementExecutor.decode(invalid); require(false, "text coordinate rejected") }
        catch {}
        let desktop = URL(fileURLWithPath: "/tmp/example-desktop", isDirectory: true)
        let direct = desktop.appendingPathComponent("test.txt").absoluteString
        require(FinderMembershipService.directDesktopURL(direct, name: "test.txt", desktop: desktop), "direct Finder URL accepted")
        require(!FinderMembershipService.directDesktopURL("file:///Volumes/test.txt", name: "test.txt", desktop: desktop), "same-name mounted volume is not a Desktop file")
        require(!FinderMembershipService.directDesktopURL("file://remote/tmp/example-desktop/test.txt", name: "test.txt", desktop: desktop), "remote file URL rejected")
        let folderURL = desktop.appendingPathComponent("folder", isDirectory: true)
        let localURL = desktop.appendingPathComponent("test.txt")
        require(DesktopItemURLPolicy.dropNames([localURL, folderURL], desktop: desktop) == ["test.txt", "folder"],
            "direct file and folder drop names preserve order")
        require(DesktopItemURLPolicy.dropNames([localURL, localURL], desktop: desktop) == nil,
            "duplicate drop URLs rejected before identity reads")
        require(DesktopItemURLPolicy.dropNames([localURL, desktop.appendingPathComponent("TEST.txt")], desktop: desktop) == nil,
            "case-ambiguous drop names rejected")
        require(DesktopItemURLPolicy.dropNames(Array(repeating: localURL, count: 513), desktop: desktop) == nil,
            "drop count bounded before validation")
        for raw in ["file://remote/tmp/example-desktop/test.txt",
                    "file:///tmp/example-desktop/test.txt?metadata=1",
                    "file:///tmp/example-desktop/test.txt#fragment",
                    "file:///tmp/example-desktop/folder/test.txt",
                    "https://example.com/tmp/example-desktop/test.txt"] {
            guard let url = URL(string: raw) else { require(false, "URL rejection fixture parses"); continue }
            require(DesktopItemURLPolicy.dropNames([url], desktop: desktop) == nil,
                "remote, annotated or non-direct drop refused")
        }
        require(DesktopItemURLPolicy.dropNames([], desktop: desktop) == nil, "empty drop rejected")
        let scanRow = list([name, point, NSAppleEventDescriptor(string: "txt"), NSAppleEventDescriptor(boolean: false), NSAppleEventDescriptor(string: direct)])
        let scan = list([NSAppleEventDescriptor(int32: 1), list([scanRow]), list([])])
        let actual = try FinderMembershipService.decode(scan, desktop: desktop)
        require(actual.items.first?.isDirectDesktopItem == true && actual.items.first?.finderURL == direct, "Finder scan preserves direct URL evidence")
        let folderName = NSAppleEventDescriptor(string: "folder.pkg")
        let folderWithExtension = list([folderName, point, NSAppleEventDescriptor(string: "pkg"),
            NSAppleEventDescriptor(boolean: true), NSAppleEventDescriptor(string: "")])
        let folderWithoutExtension = list([folderName, point, NSAppleEventDescriptor(string: ""),
            NSAppleEventDescriptor(boolean: true), NSAppleEventDescriptor(string: "")])
        let bulkFolder = try FinderMembershipService.decode(list([NSAppleEventDescriptor(int32: 1), list([folderWithExtension]), list([])]))
        let fallbackFolder = try FinderMembershipService.decode(list([NSAppleEventDescriptor(int32: 1), list([folderWithoutExtension]), list([])]))
        require(bulkFolder.items == fallbackFolder.items && bulkFolder.items.first?.isFolder == true,
            "folder metadata normalized across bulk and fallback scans")
        require(FinderMembershipService.selectedNames(urls: [direct], items: actual.items) == ["test.txt"], "exact selected Finder URL matches direct item")
        require(FinderMembershipService.selectedNames(urls: [direct, direct], items: actual.items) == nil, "ambiguous duplicate selection rejected")
        require(FinderMembershipService.selectedNames(urls: ["file:///Volumes/test.txt"], items: actual.items) == nil, "external Finder selection rejected")
        let metricsDescriptor = list([NSAppleEventDescriptor(int32: 96), NSAppleEventDescriptor(int32: 14),
            NSAppleEventDescriptor(boolean: true), NSAppleEventDescriptor(boolean: false), NSAppleEventDescriptor(boolean: true)])
        let selectedScan = list([NSAppleEventDescriptor(int32: 1), list([scanRow]), list([]),
            metricsDescriptor, list([NSAppleEventDescriptor(string: direct)])])
        let selectedDecoded = try FinderMembershipService.decode(selectedScan, desktop: desktop)
        require(selectedDecoded.selectedURLs == [direct], "selected URL list decoded")
        require(selectedDecoded.iconMetrics?.iconSize == 96 && selectedDecoded.iconMetrics?.textSize == 14, "actual Finder view metrics decoded")
        let largeMetrics = FinderIconMetrics(iconSize: 128, textSize: 16, labelsBelow: true, showsInfo: true, freeArrangement: true)
        require(largeMetrics.width > FinderIconMetrics.baseline.width && largeMetrics.height > FinderIconMetrics.baseline.height,
            "large icon and info labels expand estimated footprint")
        require(FileArrangementPlanner.positionsOverlap([0, 0], [100, 0], metrics: largeMetrics), "large icons use wider collision distance")
        require(!FileArrangementPlanner.positionsOverlap([0, 0], [100, 0]), "baseline does not need large spacing")
        let indexedPositions = [[-160, -80], [-1, -1], [80, 80], [500, 300]]
        for metrics in [FinderIconMetrics.baseline, largeMetrics] {
            let index = FinderFootprintIndex(metrics: metrics, positions: indexedPositions)
            for x in stride(from: -250, through: 650, by: 13) {
                for y in stride(from: -170, through: 450, by: 17) {
                    let query = [x, y]
                    let expected = indexedPositions.contains { FileArrangementPlanner.positionsOverlap($0, query, metrics: metrics) }
                    require(index.overlaps(query) == expected, "spatial index agrees with brute-force overlap")
                }
            }
        }
        let invalidIndex = FinderFootprintIndex(metrics: .baseline, positions: [[Int.max, 0]])
        require(invalidIndex.overlaps([0, 0]), "malformed indexed coordinates fail closed")
        let largeScript = FileArrangementExecutor.appleScript(items: [planned], metrics: largeMetrics)
        require(largeScript.contains("icon size of currentOptions is not equal to 128") &&
            largeScript.contains("shows item info of currentOptions is not equal to true"), "write script checks confirmed view options")
        let sorted = FinderIconMetrics(iconSize: 48, textSize: 12, labelsBelow: true, showsInfo: false, freeArrangement: false)
        let freePreferences: [String: Any] = ["GroupBy": "None", "IconViewSettings": ["arrangeBy": "none"]]
        let stackedPreferences: [String: Any] = ["GroupBy": "Kind", "IconViewSettings": ["arrangeBy": "none"]]
        let dateSortedPreferences: [String: Any] = ["GroupBy": "None", "IconViewSettings": ["arrangeBy": "dateAdded"]]
        require(FinderDesktopPreferenceEvidence.classify(freePreferences).permitsFreeArrangement(true),
            "manual view requires compatible preferences and live script report")
        require(!FinderDesktopPreferenceEvidence.classify(freePreferences).permitsFreeArrangement(false),
            "preferences do not override the live script conflict")
        require(FinderDesktopPreferenceEvidence.classify(stackedPreferences) == .conflicting &&
            !FinderDesktopPreferenceEvidence.classify(stackedPreferences).permitsFreeArrangement(true),
            "Stacks conflict even when script reports not arranged")
        require(FinderDesktopPreferenceEvidence.classify(dateSortedPreferences) == .conflicting,
            "unsupported Date Added sort is independently blocked")
        require(FinderDesktopPreferenceEvidence.classify(["GroupBy": "None"]) == .unknown &&
            FinderDesktopPreferenceEvidence.classify(nil) == .unknown &&
            FinderDesktopPreferenceEvidence.classify(["GroupBy": true, "IconViewSettings": ["arrangeBy": "none"]]) == .unknown,
            "absent or malformed preference evidence is not compatible")
        require(!FinderDesktopPreferenceEvidence.unknown.permitsFreeArrangement(true),
            "unknown evidence cannot authorize coordinate writes")
        let unsupported = FileMembershipSnapshot(finderItemCount: 0, memberships: [], outsideItems: [], failures: [], iconMetrics: sorted)
        require(!FileArrangementPlanner.plan(unsupported).warnings.isEmpty, "sorted Finder blocks coordinate planning")
        require(!unsupported.supportsGeometryCapture, "sorted Finder blocks persistent group and resize capture")
        var compatibleSnapshot = unsupported
        compatibleSnapshot.iconMetrics = .baseline
        require(compatibleSnapshot.supportsGeometryCapture, "valid complete manual view supports geometry capture")
        compatibleSnapshot.iconMetrics = nil
        require(!compatibleSnapshot.supportsGeometryCapture, "missing metrics cannot authorize geometry capture")
        // The script's per-item fallback must report an extension-property
        // failure instead of silently turning an unknown type into <none>.
        let failedExtensionRow = list([name, NSAppleEventDescriptor(int32: -1728),
            NSAppleEventDescriptor(string: "name extension unavailable")])
        let failedExtensionScan = list([NSAppleEventDescriptor(int32: 1), list([]),
            list([failedExtensionRow]), metricsDescriptor])
        let extensionFailure = try FinderMembershipService.decode(failedExtensionScan, desktop: desktop)
        var incomplete = FinderMembershipService.assign(items: extensionFailure.items,
            finderItemCount: extensionFailure.totalCount, failures: extensionFailure.failures, zones: [])
        incomplete.iconMetrics = .baseline
        require(!incomplete.isComplete && FileArrangementPlanner.plan(incomplete).moves.isEmpty &&
            !FileArrangementPlanner.plan(incomplete).warnings.isEmpty,
            "unknown file extension cannot authorize a plan as an extensionless file")
        let malformedScan = list([NSAppleEventDescriptor(int32: 0), name, list([])])
        do { _ = try FinderMembershipService.decode(malformedScan); require(false, "non-list scan rows rejected") }
        catch {}
    }

    @MainActor
    private static func testManagedStateSafety() throws {
        try withTemporaryLayout { url in
            let first = Data("first".utf8)
            let second = Data("second".utf8)
            let staged = try ManagedStateFile.prepareExclusive(first, at: url)
            require(!ManagedStateFile.existsOrUncertain(url), "preparing journal does not publish active state")
            ManagedStateFile.discardPrepared(staged)
            require(!ManagedStateFile.existsOrUncertain(url), "canceled preparation leaves no active journal")
            let folder = url.deletingLastPathComponent()
            let tampered = try ManagedStateFile.prepareExclusive(first, at: url)
            let stages = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
                .filter { $0.lastPathComponent.hasPrefix(".state-") }
            require(stages.count == 1, "one private staging path")
            if let stage = stages.first {
                let external = Data("foreign-stage".utf8)
                try external.write(to: stage)
                do { try ManagedStateFile.publishExclusive(tampered); require(false, "changed staging bytes cannot publish") }
                catch {}
                ManagedStateFile.discardPrepared(tampered)
                let retained = try ManagedStateFile.read(stage)
                require(retained == external && !ManagedStateFile.existsOrUncertain(url),
                    "changed staging path is preserved, active endpoint remains absent")
                try FileManager.default.removeItem(at: stage)
            }
            let competing = try ManagedStateFile.prepareExclusive(second, at: url)
            defer { ManagedStateFile.discardPrepared(competing) }
            try ManagedStateFile.createExclusive(first, at: url)
            do { try ManagedStateFile.publishExclusive(competing); require(false, "staged journal cannot clobber competing publication") }
            catch {}
            do { try ManagedStateFile.createExclusive(second, at: url); require(false, "exclusive state creation refuses replacement") }
            catch {}
            let original = try ManagedStateFile.read(url)
            require(original == first, "original journal preserved")
            do { try ManagedStateFile.replace(second, at: url, expected: nil); require(false, "absent baseline cannot overwrite existing state") }
            catch {}
            try ManagedStateFile.replace(second, at: url, expected: first)
            let replaced = try ManagedStateFile.read(url)
            require(replaced == second, "exact baseline allows state replacement")
            let replacement = try ManagedStateFile.prepareExclusive(first, at: url)
            defer { ManagedStateFile.discardPrepared(replacement) }
            do {
                try ManagedStateFile.publishReplacement(replacement, expected: first)
                require(false, "prepared replacement must still check its original endpoint")
            } catch {}
            let unchanged = try ManagedStateFile.read(url)
            require(unchanged == second, "stale prepared replacement preserves current state")
            var publishedInfo = stat()
            require(lstat(url.path, &publishedInfo) == 0 && publishedInfo.st_nlink == 1,
                "exclusive publication leaves no second staging hard link")
            let permissions = try FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? NSNumber
            require(permissions?.intValue == 0o600, "new managed state is private to the current user")
            let dangling = url.deletingLastPathComponent().appendingPathComponent("dangling.json")
            try FileManager.default.createSymbolicLink(at: dangling, withDestinationURL: url.deletingLastPathComponent().appendingPathComponent("missing.json"))
            require(ManagedStateFile.existsOrUncertain(dangling), "dangling journal is not absent")
            do { _ = try ManagedStateFile.read(dangling); require(false, "managed state refuses symlink") }
            catch {}
            let archive = url.deletingLastPathComponent().appendingPathComponent("archive.json")
            do { try ManagedStateFile.archive(url, to: archive, expected: first); require(false, "stale archive refused") }
            catch {}
            try ManagedStateFile.createExclusive(first, at: archive)
            do { try ManagedStateFile.archive(url, to: archive, expected: second); require(false, "archive cannot replace existing destination") }
            catch {}
            let preservedArchive = try ManagedStateFile.read(archive)
            let preservedSource = try ManagedStateFile.read(url)
            require(preservedArchive == first && preservedSource == second, "archive collision preserves both files")
            let sameByteURL = folder.appendingPathComponent("same-byte.json")
            let sameByteStage = try ManagedStateFile.prepareExclusive(first, at: sameByteURL)
            defer { ManagedStateFile.discardPrepared(sameByteStage) }
            try ManagedStateFile.publishExclusive(sameByteStage)
            try ManagedStateFile.verifyExclusive(sameByteStage)
            let owned = try ManagedStateFile.ownedVersion(at: sameByteURL)
            let independentURL = folder.appendingPathComponent("same-byte-independent.json")
            try ManagedStateFile.createExclusive(first, at: independentURL)
            try FileManager.default.removeItem(at: sameByteURL)
            try FileManager.default.moveItem(at: independentURL, to: sameByteURL)
            do { try ManagedStateFile.verifyExclusive(sameByteStage); require(false, "same-byte independent publication rejected") }
            catch {}
            do { try ManagedStateFile.unlinkOwned(owned, at: sameByteURL, bytes: first); require(false, "same-byte independent login file not removed") }
            catch {}
            let preservedIndependent = try ManagedStateFile.read(sameByteURL)
            require(preservedIndependent == first, "replacement preserved after verification and unlink refusal")
            let linked = folder.appendingPathComponent("same-byte-link.json")
            try FileManager.default.linkItem(at: sameByteURL, to: linked)
            do { _ = try ManagedStateFile.ownedVersion(at: sameByteURL); require(false, "hard-linked file cannot authorize removal") }
            catch {}
            let directoryReplacement = folder.appendingPathComponent("directory-replacement")
            try ManagedStateFile.createExclusive(first, at: directoryReplacement)
            let directoryVersion = try ManagedStateFile.ownedVersion(at: directoryReplacement)
            try FileManager.default.removeItem(at: directoryReplacement)
            try FileManager.default.createDirectory(at: directoryReplacement, withIntermediateDirectories: false)
            let untouched = directoryReplacement.appendingPathComponent("keep")
            try first.write(to: untouched)
            do { try ManagedStateFile.unlinkOwned(directoryVersion, at: directoryReplacement, bytes: first); require(false, "directory replacement cannot be removed") }
            catch {}
            require(FileManager.default.fileExists(atPath: untouched.path), "foreign directory contents retained")
            let archiveSource = folder.appendingPathComponent("archive-source.json")
            let archiveReplacement = folder.appendingPathComponent("archive-replacement.json")
            let archiveDestination = folder.appendingPathComponent("archive-destination.json")
            try ManagedStateFile.createExclusive(first, at: archiveSource)
            try ManagedStateFile.createExclusive(first, at: archiveReplacement)
            do {
                try ManagedStateFile.archive(archiveSource, to: archiveDestination, expected: first) {
                    try FileManager.default.removeItem(at: archiveSource)
                    try FileManager.default.moveItem(at: archiveReplacement, to: archiveSource)
                }
                require(false, "archive cannot move a same-byte independent replacement")
            } catch let error as CocoaError {
                require(error.code == .fileWriteUnknown, "archive rejects changed object identity")
            }
            require(ManagedStateFile.existsOrUncertain(archiveSource) &&
                !ManagedStateFile.existsOrUncertain(archiveDestination), "independent archive source remains")
            let freshArchive = url.deletingLastPathComponent().appendingPathComponent("fresh-archive.json")
            try ManagedStateFile.archive(url, to: freshArchive, expected: second)
            let archived = try ManagedStateFile.read(freshArchive)
            require(archived == second && !ManagedStateFile.existsOrUncertain(url), "archive preserves exact bytes and source absence")
            let executor = FileArrangementExecutor(undoURL: url)
            let pending = url.deletingLastPathComponent().appendingPathComponent("file-organization-pending.json")
            try FileManager.default.createSymbolicLink(at: pending, withDestinationURL: dangling)
            require(executor.hasPendingRecovery && !executor.canUndo, "unreadable pending entry blocks coordinate operations")
        }
    }

    @MainActor
    private static func testExternalLayoutChange() async throws {
        try await withTemporaryLayoutAsync { url in
            let store = LayoutStore(storageURL: url, viewport: CGSize(width: 1200, height: 800))
            store.addZone()
            let external = Data("{\"version\":99,\"zones\":[]}".utf8)
            try external.write(to: url)
            store.flushSave()
            require(store.writesBlocked, "external state change blocks writes")
            let persisted = try Data(contentsOf: url)
            require(persisted == external, "external layout preserved byte-for-byte")
            let pending = url.deletingLastPathComponent().appendingPathComponent("file-organization-pending.json")
            do {
                try await store.exportLayout(to: pending)
                require(false, "managed state path cannot be exported over")
            } catch {}
        }
    }

    @MainActor
    private static func testLayoutIdentityReplacement() async throws {
        for mode in ["flush", "background", "reset", "inspection"] {
            try await withTemporaryLayoutAsync { url in
                let viewport = CGSize(width: 1200, height: 800)
                let store = LayoutStore(storageURL: url, viewport: viewport)
                store.updateDisplays(["main": viewport], primary: "main")
                store.flushSave()
                require(store.confirmPersistedLayout(), "identity fixture has a persisted baseline")
                guard let originalBytes = try ManagedStateFile.read(url) else {
                    throw CocoaError(.fileReadUnknown)
                }
                let originalVersion = try ManagedStateFile.ownedVersion(at: url)
                let inspection = LayoutStore(storageURL: url, viewport: viewport, readOnly: true)
                require(inspection.confirmInspectionBaseline(), "read-only fixture starts authorized")
                var replacedVersion: ManagedStateFile.OwnedFileVersion?
                var injected = false
                var fixtureError: Error?
                func inject() throws {
                    let replacement = url.deletingLastPathComponent().appendingPathComponent(UUID().uuidString)
                    try ManagedStateFile.createExclusive(originalBytes, at: replacement)
                    try FileManager.default.removeItem(at: url)
                    try FileManager.default.moveItem(at: replacement, to: url)
                    replacedVersion = try ManagedStateFile.ownedVersion(at: url)
                    injected = true
                }
                switch mode {
                case "flush":
                    store.addZone()
                    try inject()
                    store.flushSave()
                case "background":
                    store.addZone()
                    await store.savePendingInBackground {
                        do { try inject() } catch { fixtureError = error }
                    }
                    if let fixtureError { throw fixtureError }
                case "reset":
                    let prior = store.zones
                    var checks = 0
                    do {
                        try await store.reset {
                            checks += 1
                            if checks == 2 { try inject() }
                        }
                        require(false, "same-byte layout replacement must refuse reset")
                    } catch {}
                    require(checks == 2 && store.zones == prior, "late reset refusal preserves in-memory layout")
                default:
                    try inject()
                    require(!inspection.confirmInspectionBaseline(), "same-byte replacement revokes CLI Finder admission")
                    require(!store.confirmPersistedLayout(), "same-byte replacement revokes live Finder admission")
                }
                let bytes = try ManagedStateFile.read(url)
                let version = try ManagedStateFile.ownedVersion(at: url)
                require(injected && replacedVersion != originalVersion && replacedVersion == version &&
                    bytes == originalBytes && store.writesBlocked,
                    "independent layout survives " + mode + " without stale publication")
            }
        }
    }

    @MainActor
    private static func testReadOnlyLayout() throws {
        try withTemporaryLayout { url in
            let viewport = CGSize(width: 1200, height: 800)
            let store = LayoutStore(storageURL: url, viewport: viewport, readOnly: true)
            store.updateDisplays(["main": viewport], primary: "main")
            store.flushSave()
            require(!FileManager.default.fileExists(atPath: url.path), "read-only startup never creates layout")
            let corrupt = Data("corrupt".utf8)
            try corrupt.write(to: url)
            let loaded = LayoutStore(storageURL: url, viewport: viewport, readOnly: true)
            loaded.flushSave()
            let persisted = try Data(contentsOf: url)
            require(persisted == corrupt, "read-only corrupt data unchanged")
            let files = try FileManager.default.contentsOfDirectory(atPath: url.deletingLastPathComponent().path)
            require(files.count == 1, "read-only inspection makes no backup")
            require(!loaded.confirmInspectionBaseline(), "corrupt read-only layout cannot authorize Finder mutation")
        }
        try withTemporaryLayout { url in
            let viewport = CGSize(width: 1200, height: 800)
            let writable = LayoutStore(storageURL: url, viewport: viewport)
            let legacy = LayoutStore(storageURL: url, viewport: viewport, readOnly: true)
            legacy.updateDisplays(["main": viewport], primary: "main")
            require(!legacy.confirmInspectionBaseline(), "in-memory legacy assignment cannot authorize Finder mutation")
            writable.updateDisplays(["main": viewport], primary: "main")
            writable.flushSave()
            let inspection = LayoutStore(storageURL: url, viewport: viewport, readOnly: true)
            inspection.updateDisplays(["main": viewport], primary: "main")
            require(inspection.confirmInspectionBaseline(), "unchanged migrated inspection layout authorizes context")
            let original = try Data(contentsOf: url)
            var rewritten = original
            rewritten.append(Data("\n ".utf8))
            try rewritten.write(to: url)
            require(!inspection.confirmInspectionBaseline(), "same-content external layout rewrite invalidates acceptance")
            let after = try Data(contentsOf: url)
            require(after == rewritten, "read-only acceptance never changes independent edit")
        }
    }

    @MainActor
    private static func testFutureLayoutPreserved() async throws {
        try await withTemporaryLayoutAsync { url in
            let data = Data("{\"version\":99,\"zones\":[]}".utf8)
            try data.write(to: url)
            let store = LayoutStore(storageURL: url, viewport: CGSize(width: 1200, height: 800))
            require(store.writesBlocked, "future layout is read-only")
            do { try await store.reset(); require(false, "future layout reset refused") }
            catch {}
            store.flushSave()
            let persisted = try Data(contentsOf: url)
            require(persisted == data, "future version preserved byte-for-byte")
        }
        try await withTemporaryLayoutAsync { url in
            let store = LayoutStore(storageURL: url, viewport: CGSize(width: 1200, height: 800))
            let old = store.zones[0].id
            try await store.reset()
            require(store.zones[0].id != old, "reset does not resurrect old membership IDs")
            store.flushSave()
        }
    }

    @MainActor
    private static func testCorruptLayoutFallback() throws {
        try withTemporaryLayout { url in
            try Data("not-json".utf8).write(to: url)
            let store = LayoutStore(
                storageURL: url,
                viewport: CGSize(width: 1200, height: 800)
            )
            require(store.zones.count == 1 && store.zones[0].id.hasPrefix("zone-"), "corrupt data fallback")
            let backups = try FileManager.default.contentsOfDirectory(
                at: url.deletingLastPathComponent(),
                includingPropertiesForKeys: nil
            ).filter { $0.lastPathComponent.hasPrefix("layout.corrupt-") }
            require(backups.count == 1, "corrupt layout backup created")
            let backupData = try Data(contentsOf: backups[0])
            require(
                backupData == Data("not-json".utf8),
                "corrupt backup preserves original data"
            )
        }
    }

    private static func testSingleInstanceGuard() throws {
        let identifier = "DesktopZonesSelfTest.\(UUID().uuidString)"
        let first = SingleInstanceGuard.acquire(identifier: identifier)
        let second = SingleInstanceGuard.acquire(identifier: identifier)
        require(first != nil && second == nil, "single instance lock")
        withExtendedLifetime(first) {}
        require(SingleInstanceGuard.acquire(identifier: "../invalid") == nil, "lock identifier cannot escape temp directory")
        let symlinkIdentifier = "DesktopZonesSelfTest.\(UUID().uuidString)"
        let link = FileManager.default.temporaryDirectory.appendingPathComponent("\(symlinkIdentifier).instance.lock")
        let sentinel = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let bytes = Data("sentinel".utf8)
        try bytes.write(to: sentinel)
        defer { try? FileManager.default.removeItem(at: link); try? FileManager.default.removeItem(at: sentinel) }
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: sentinel)
        require(SingleInstanceGuard.acquire(identifier: symlinkIdentifier) == nil, "lock refuses symlink")
        let unchanged = try Data(contentsOf: sentinel)
        require(unchanged == bytes, "lock symlink destination remains unchanged")
    }

    @MainActor
    private static func testDirectoryEntrySignatures() async throws {
        try await withTemporaryLayoutAsync { url in
            let root = url.deletingLastPathComponent()
            let fd = Darwin.open(root.path, O_EVTONLY | O_CLOEXEC)
            require(fd >= 0, "test directory opened")
            guard fd >= 0 else { return }
            defer { _ = Darwin.close(fd) }
            let identity = try DesktopDirectoryEntries.directoryIdentity(fd)
            let original = try DesktopDirectoryEntries.read(url: root, expectedRoot: identity)
            let hidden = root.appendingPathComponent(".DS_Store")
            try Data("metadata".utf8).write(to: hidden)
            let metadataOnly = try DesktopDirectoryEntries.read(url: root, expectedRoot: identity)
            require(metadataOnly == original, "hidden Finder metadata does not change entry signature")
            let visible = root.appendingPathComponent("visible.txt")
            try Data("first".utf8).write(to: visible)
            let added = try DesktopDirectoryEntries.read(url: root, expectedRoot: identity)
            require(added != original, "visible entry creation detected")
            try Data("second".utf8).write(to: visible)
            let contentOnly = try DesktopDirectoryEntries.read(url: root, expectedRoot: identity)
            require(contentOnly == added, "file content edits are not directory-entry changes")
            let other = root.appendingPathComponent("replacement.txt")
            try Data("replacement".utf8).write(to: other)
            try FileManager.default.removeItem(at: visible)
            try FileManager.default.moveItem(at: other, to: visible)
            let replaced = try DesktopDirectoryEntries.read(url: root, expectedRoot: identity)
            require(replaced != added, "same-name replacement detected by identity")
            let watcher = DesktopDirectoryWatcher()
            let firstDirectory = root.appendingPathComponent("first", isDirectory: true)
            let secondDirectory = root.appendingPathComponent("second", isDirectory: true)
            try FileManager.default.createDirectory(at: firstDirectory, withIntermediateDirectories: false)
            try FileManager.default.createDirectory(at: secondDirectory, withIntermediateDirectories: false)
            let link = root.appendingPathComponent("DesktopLink")
            try FileManager.default.createSymbolicLink(at: link, withDestinationURL: firstDirectory)
            let startedWatch1 = await watcher.start(url: link)
            require(startedWatch1, "watch resolved Desktop directory")
            defer { watcher.stop() }
            guard let stamp = watcher.stamp else { require(false, "watcher stamp available"); return }
            require(watcher.matches(stamp), "unchanged directory matches triggering stamp")
            let fullMatch = await watcher.matchesFull(stamp)
            require(fullMatch, "full background observation matches initial stamp")
            let startedWatch2 = await watcher.start(url: link)
            require(startedWatch2, "idempotent start for unchanged watched path")
            let cancelledRestart = Task { @MainActor in await watcher.start(url: link) }
            cancelledRestart.cancel()
            let cancelledResult = await cancelledRestart.value
            require(!cancelledResult, "cancelled idempotent restart cannot report success")
            require(watcher.running && watcher.matches(stamp),
                "cancelled idempotent restart preserves the existing watch")
            let startedWatch3 = await watcher.start(url: secondDirectory)
            require(!startedWatch3, "active watch cannot authorize a different requested directory")
            require(watcher.matches(stamp), "rejected different path preserves original watch")
            watcher.cancelPending()
            require(!watcher.matches(stamp), "cancellation revokes a previously dispatched directory stamp")
            require(watcher.running && watcher.stamp == nil,
                "cancelled observation cannot authorize work until its new baseline is ready")
            let deadline = ProcessInfo.processInfo.systemUptime + 3
            while watcher.running && watcher.stamp == nil && ProcessInfo.processInfo.systemUptime < deadline {
                try await Task.sleep(nanoseconds: 10_000_000)
            }
            guard let renewed = watcher.stamp else { require(false, "new stamp after cancellation"); return }
            require(renewed != stamp && watcher.matches(renewed),
                "cancellation does not stop the watcher or change its entry baseline")
            try Data("new".utf8).write(to: firstDirectory.appendingPathComponent("new.txt"))
            require(!watcher.matches(renewed), "new directory entry invalidates old authorization before event delivery")
            let staleFullMatch = await watcher.matchesFull(renewed)
            require(!staleFullMatch, "background verification rejects changed directory")
            watcher.stop()
            let startedWatch4 = await watcher.start(url: link)
            require(startedWatch4, "restart watcher")
            guard let fresh = watcher.stamp else { require(false, "fresh stamp available"); return }
            require(fresh != stamp, "restarted watcher rejects old stamp")
            try FileManager.default.removeItem(at: link)
            try FileManager.default.createSymbolicLink(at: link, withDestinationURL: secondDirectory)
            let startedWatch5 = await watcher.start(url: link)
            require(!startedWatch5 && !watcher.running, "repeated start detects retargeted original Desktop path")
            require(!watcher.matches(fresh), "invalidated watch rejects old stamp")
            let startedWatch6 = await watcher.start(url: link)
            require(startedWatch6, "restart after retargeting")
            guard let retargeted = watcher.stamp else { require(false, "retargeted stamp available"); return }
            try FileManager.default.removeItem(at: link)
            try FileManager.default.createSymbolicLink(at: link, withDestinationURL: firstDirectory)
            require(!watcher.matches(retargeted) && !watcher.running,
                "stamp authorization independently rejects a retargeted Desktop before event delivery")
        }
    }

    @MainActor
    private static func testDirectoryEntryBudget() async throws {
        try await withTemporaryLayoutAsync { url in
            let root = url.deletingLastPathComponent()
            for index in 0..<4096 {
                try Data().write(to: root.appendingPathComponent("entry-\(index)"))
            }
            let watcher = DesktopDirectoryWatcher()
            let started = await watcher.start(url: root)
            require(started, "watcher admits 4096 visible entries")
            defer { watcher.stop() }
            guard let stamp = watcher.stamp else {
                require(false, "large directory baseline available")
                return
            }
            require(watcher.matches(stamp), "large directory root admission succeeds")
            let fullMatch = await watcher.matchesFull(stamp)
            require(fullMatch, "large directory background verification succeeds")
            try Data().write(to: root.appendingPathComponent("overflow"))
            require(!watcher.matches(stamp), "large directory mutation revokes prior admission")
            let stale = await watcher.matchesFull(stamp)
            require(!stale, "overflow directory rejects stale full verification")
            watcher.stop()
            let overflow = await watcher.start(url: root)
            require(!overflow, "watcher refuses 4097 visible entries")
        }
    }

    @MainActor
    private static func testDropOriginVerification() async throws {
        try await withTemporaryLayoutAsync { url in
            let root = url.deletingLastPathComponent()
            let desktop = root.appendingPathComponent("Desktop", isDirectory: true)
            try FileManager.default.createDirectory(at: desktop, withIntermediateDirectories: false)
            let item = desktop.appendingPathComponent("item.txt")
            try Data([1]).write(to: item)
            let origin = try DesktopDropOrigin.capture(desktop)
            let expected = try await PersistentMembershipStore.readDropIdentities(urls: [item], origin: origin)
            require(expected.count == 1 && expected["item.txt"]?.isValid == true,
                "drop captures verified identities from the original directory")
            let outside = root.appendingPathComponent("outside.txt")
            try Data([2]).write(to: outside)
            do {
                _ = try await PersistentMembershipStore.readDropIdentities(urls: [outside], origin: origin)
                require(false, "external URL must not be accepted by background drop verification")
            } catch {}
            let replacement = desktop.appendingPathComponent("replacement.txt")
            try Data([3]).write(to: replacement)
            try FileManager.default.removeItem(at: item)
            try FileManager.default.moveItem(at: replacement, to: item)
            do {
                _ = try await PersistentMembershipStore.readDropIdentities(urls: [item], origin: origin)
                require(false, "same-name replacement after drop must be refused")
            } catch {}
            let fresh = try DesktopDropOrigin.capture(desktop)
            let newIDs = try await PersistentMembershipStore.readDropIdentities(urls: [item], origin: fresh)
            require(newIDs["item.txt"] != nil && newIDs != expected, "new drop captures a different file identity")
            let link = root.appendingPathComponent("DesktopLink")
            try FileManager.default.createSymbolicLink(at: link, withDestinationURL: desktop)
            let linked = try DesktopDropOrigin.capture(link)
            try FileManager.default.removeItem(at: link)
            try FileManager.default.createSymbolicLink(at: link, withDestinationURL: root)
            do { try linked.verify(); require(false, "retargeted Desktop alias must be refused") }
            catch {}
        }
    }

    @MainActor
    private static func testRevokedRestartFailure() async throws {
        try await withTemporaryLayoutAsync { url in
            let watcher = DesktopDirectoryWatcher()
            let root = url.deletingLastPathComponent()
            let started = await watcher.start(url: root)
            require(started, "watcher starts for injected restart fault")
            defer { watcher.stop() }
            let stamp = watcher.stamp
            let task = Task { @MainActor in
                await watcher.start(url: root, onRestartRead: {
                    withUnsafeCurrentTask { $0?.cancel() }
                    throw CocoaError(.fileReadUnknown)
                })
            }
            let cancelled = await task.value
            require(!cancelled && watcher.running && watcher.stamp == stamp,
                "cancelled restart failure cannot stop valid watcher")
            let revoked = await watcher.start(url: root, onRestartRead: {
                watcher.cancelPending()
                throw CocoaError(.fileReadUnknown)
            })
            require(!revoked && watcher.running, "revoked restart failure cannot invalidate watcher")
            let deadline = ProcessInfo.processInfo.systemUptime + 3
            while watcher.stamp == nil && ProcessInfo.processInfo.systemUptime < deadline {
                try await Task.sleep(nanoseconds: 10_000_000)
            }
            require(watcher.stamp != nil, "valid watch rebaselines")
            let failed = await watcher.start(url: root, onRestartRead: { throw CocoaError(.fileReadUnknown) })
            require(!failed && !watcher.running, "current restart failure still invalidates watcher")
        }
    }

    @MainActor
    private static func testRestartReadEndpointChanges() async throws {
        try await withTemporaryLayoutAsync { url in
            let parent = url.deletingLastPathComponent()
            let first = parent.appendingPathComponent("first", isDirectory: true)
            let second = parent.appendingPathComponent("second", isDirectory: true)
            let alias = parent.appendingPathComponent("Desktop")
            try FileManager.default.createDirectory(at: first, withIntermediateDirectories: false)
            try FileManager.default.createDirectory(at: second, withIntermediateDirectories: false)
            try FileManager.default.createSymbolicLink(at: alias, withDestinationURL: first)
            let watcher = DesktopDirectoryWatcher()
            defer { watcher.stop() }
            let started = await watcher.start(url: alias)
            require(started, "watcher starts on original Desktop alias")
            var changed = false
            let stale = await watcher.start(url: alias, onRestartRead: {
                try Data([7]).write(to: first.appendingPathComponent("new.txt"))
                changed = true
            })
            require(changed && !stale && watcher.running, "new same-root revision refuses stale restart success")
            let deadline = ProcessInfo.processInfo.systemUptime + 5
            while watcher.stamp == nil && watcher.running && ProcessInfo.processInfo.systemUptime < deadline {
                try await Task.sleep(nanoseconds: 10_000_000)
            }
            guard let renewed = watcher.stamp else {
                require(false, "same-root revision is observed again")
                return
            }
            require(watcher.matches(renewed), "new directory revision is verified")
            var retargeted = false
            let invalid = await watcher.start(url: alias, onRestartRead: {
                try FileManager.default.removeItem(at: alias)
                try FileManager.default.createSymbolicLink(at: alias, withDestinationURL: second)
                retargeted = true
            })
            require(retargeted && !invalid && !watcher.running,
                "alias retargeted after read invalidates watcher")
            require(!watcher.matches(renewed), "retargeting revokes prior authorization")
        }
    }

    @MainActor
    private static func testInitialReadEndpointChanges() async throws {
        for mode in ["revision", "alias", "root", "cancel", "revoke", "failure"] {
            try await withTemporaryLayoutAsync { url in
                let parent = url.deletingLastPathComponent()
                let first = parent.appendingPathComponent("first", isDirectory: true)
                let second = parent.appendingPathComponent("second", isDirectory: true)
                let alias = parent.appendingPathComponent("Desktop")
                try FileManager.default.createDirectory(at: first, withIntermediateDirectories: false)
                try FileManager.default.createDirectory(at: second, withIntermediateDirectories: false)
                try FileManager.default.createSymbolicLink(at: alias, withDestinationURL: first)
                let watcher = DesktopDirectoryWatcher()
                defer { watcher.stop() }
                var injected = false
                var deliveries = 0
                watcher.onChange = { deliveries += 1 }
                watcher.canSchedule = { true }
                let task = Task { @MainActor in
                    await watcher.start(url: alias, onInitialRead: {
                        // This callback runs after the background read, before
                        // publishing the first baseline. No stale stamp exists.
                        require(watcher.stamp == nil && watcher.isStarting, "initial read is not yet authorized")
                        switch mode {
                        case "revision":
                            try Data([1]).write(to: first.appendingPathComponent("new.txt"))
                        case "alias":
                            try FileManager.default.removeItem(at: alias)
                            try FileManager.default.createSymbolicLink(at: alias, withDestinationURL: second)
                        case "root":
                            let retired = parent.appendingPathComponent("retired", isDirectory: true)
                            try FileManager.default.moveItem(at: first, to: retired)
                            try FileManager.default.moveItem(at: second, to: first)
                        case "cancel":
                            withUnsafeCurrentTask { $0?.cancel() }
                        case "revoke":
                            watcher.cancelPending()
                        default:
                            injected = true
                            throw CocoaError(.fileReadUnknown)
                        }
                        injected = true
                    })
                }
                let started = await task.value
                require(injected && !started && !watcher.running && !watcher.isStarting &&
                    watcher.stamp == nil, "initial admission refuses " + mode + " without retaining a watch")
                require(deliveries == 0, "rejected startup does not dispatch automatic organization")
                let fresh = await watcher.start(url: alias)
                require(fresh, "explicit fresh startup succeeds after " + mode)
                guard let stamp = watcher.stamp else {
                    require(false, "fresh startup supplies a stamp")
                    return
                }
                require(watcher.matches(stamp), "fresh startup authorizes only the live endpoint")
                let full = await watcher.matchesFull(stamp)
                require(full, "fresh startup verifies the full live snapshot")
            }
        }
    }

    @MainActor
    private static func testCancelledWatcherDoesNotReplay() async throws {
        try await withTemporaryLayoutAsync { url in
            let root = url.deletingLastPathComponent()
            let watcher = DesktopDirectoryWatcher()
            var deliveries = 0
            watcher.onChange = { deliveries += 1 }
            watcher.canSchedule = { true }
            let started = await watcher.start(url: root)
            require(started, "watcher starts for cancellation regression")
            defer { watcher.stop() }
            guard started, let original = watcher.stamp else { require(false, "started watcher must supply cancellation baseline"); return }
            // Write and cancel in the same main-actor turn, before the queued
            // filesystem notification can be handled.
            try Data([1]).write(to: root.appendingPathComponent("cancelled.txt"))
            watcher.cancelPending()
            require(!watcher.matches(original), "cancel invalidates the old stamp immediately")
            let deadline = ProcessInfo.processInfo.systemUptime + 5
            while watcher.running && watcher.stamp == nil && ProcessInfo.processInfo.systemUptime < deadline {
                try await Task.sleep(nanoseconds: 10_000_000)
            }
            require(watcher.running && watcher.stamp != nil, "new baseline completes after cancellation")
            try await Task.sleep(nanoseconds: 2_000_000_000)
            require(deliveries == 0, "queued pre-cancellation notification is not replayed")
            try Data([2]).write(to: root.appendingPathComponent("new-event.txt"))
            let deliveryDeadline = ProcessInfo.processInfo.systemUptime + 8
            while deliveries == 0 && watcher.running && ProcessInfo.processInfo.systemUptime < deliveryDeadline {
                try await Task.sleep(nanoseconds: 20_000_000)
            }
            require(deliveries == 1, "independent post-cancellation event is still delivered")
        }
    }

    @MainActor
    private static func testObservationEndpointChanges() async throws {
        for retarget in [false, true] {
            try await withTemporaryLayoutAsync { url in
                let root = url.deletingLastPathComponent()
                let first = root.appendingPathComponent("first", isDirectory: true)
                let second = root.appendingPathComponent("second", isDirectory: true)
                try FileManager.default.createDirectory(at: first, withIntermediateDirectories: false)
                try FileManager.default.createDirectory(at: second, withIntermediateDirectories: false)
                let alias = root.appendingPathComponent("DesktopLink")
                try FileManager.default.createSymbolicLink(at: alias, withDestinationURL: first)
                let watcher = DesktopDirectoryWatcher()
                defer { watcher.stop() }
                var deliveries = 0
                var invalidations = 0
                watcher.onChange = { deliveries += 1 }
                watcher.onInvalidated = { invalidations += 1 }
                watcher.canSchedule = { true }
                let started = await watcher.start(url: alias)
                require(started, "watcher starts for late observation regression")
                var injected = false
                watcher.onObservationRead = {
                    watcher.onObservationRead = nil
                    do {
                        if retarget {
                            try FileManager.default.removeItem(at: alias)
                            try FileManager.default.createSymbolicLink(at: alias, withDestinationURL: second)
                        } else {
                            try Data([1]).write(to: first.appendingPathComponent("late.txt"))
                        }
                        injected = true
                    } catch { require(false, "late observation fixture mutation succeeds") }
                }
                watcher.cancelPending()
                let deadline = ProcessInfo.processInfo.systemUptime + 5
                while ProcessInfo.processInfo.systemUptime < deadline &&
                    (!injected || (retarget ? watcher.running : watcher.stamp == nil)) {
                    try await Task.sleep(nanoseconds: 10_000_000)
                }
                require(injected, "late observation fault was actually injected")
                if retarget {
                    require(!watcher.running && watcher.stamp == nil && invalidations == 1,
                        "late alias retarget invalidates watch without authorizing obsolete root")
                } else {
                    guard let renewed = watcher.stamp else {
                        require(false, "same-root revision rebaselined after late observation")
                        return
                    }
                    require(watcher.matches(renewed), "late revision baseline is current")
                    let full = await watcher.matchesFull(renewed)
                    require(full, "late revision baseline matches complete live observation")
                    try await Task.sleep(nanoseconds: 2_000_000_000)
                    require(watcher.running && invalidations == 0,
                        "same-root revision does not invalidate watcher")
                }
                require(deliveries == 0, "canceled observation cannot replay late directory change")
            }
        }
    }

    private static func testNativeHideRecoveryPolicy() throws {
        for originalValue in [NativeHidePreferenceValue.absent, .shown] {
            let original = NativeHidePreferenceSnapshot(anyHost: originalValue, currentHost: .absent,
                effective: originalValue == .absent ? .absent : .shown)
            guard let intent = NativeHideIntent(original: original) else {
                require(false, "supported original preference forms a candidate")
                return
            }
            require(intent.recoveryDecision(observed: original) == .noWriteNeeded,
                "crash before hide or after restoration needs no write")
            require(intent.recoveryDecision(observed: intent.expectedHidden) == .explicitRestoreCandidate(originalValue),
                "exact hide endpoint requires explicit restore to original value or absence")
            let foreign = NativeHidePreferenceSnapshot(anyHost: .hidden, currentHost: .shown, effective: .shown)
            require(intent.recoveryDecision(observed: foreign) == .conflict, "external host override prevents restore")
            let bytes = try JSONEncoder().encode(intent)
            let restored = try JSONDecoder().decode(NativeHideIntent.self, from: bytes)
            require(restored == intent && restored.isValid, "intent preserves exact original preference across encoding")
        }
        let hidden = NativeHidePreferenceSnapshot(anyHost: .hidden, currentHost: .absent, effective: .hidden)
        require(hidden.preparation == .alreadyHidden && NativeHideIntent(original: hidden) == nil,
            "do not claim ownership of a user's preexisting hide setting")
        let hostOverride = NativeHidePreferenceSnapshot(anyHost: .absent, currentHost: .shown, effective: .shown)
        require(hostOverride.preparation == .unsupported, "current-host override blocks preparation")
        let malformed = NativeHidePreferenceSnapshot(anyHost: .unsupported, currentHost: .absent, effective: .shown)
        require(malformed.preparation == .unsupported, "non-boolean preference blocks preparation")
        let inconsistentHidden = NativeHidePreferenceSnapshot(anyHost: .shown, currentHost: .absent, effective: .hidden)
        require(inconsistentHidden.preparation == .unsupported, "contradictory hidden effective value is unsupported")
        let inconsistentHost = NativeHidePreferenceSnapshot(anyHost: .hidden, currentHost: .shown, effective: .hidden)
        require(inconsistentHost.preparation == .unsupported, "explicit host override must agree with effective value")
        require(NativeHidePreferenceValue.decode(nil) == .absent, "missing preference differs from false")
    }

    private static func testNativeHideEvidenceAndJournal() throws {
        let left = CGRect(x: -1200, y: 0, width: 1200, height: 800)
        let right = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        let finderLeft = NativeHideWindowEvidence(role: .finderDesktop, frame: left, alpha: 1)
        let finderRight = NativeHideWindowEvidence(role: .finderDesktop, frame: right, alpha: 1)
        let coverLeft = NativeHideWindowEvidence(role: .windowManagerCandidate, frame: left, alpha: 1)
        let coverRight = NativeHideWindowEvidence(role: .windowManagerCandidate, frame: right, alpha: 1)
        let reveal = NativeHideWindowEvidence(role: .dockRevealCandidate, frame: right, alpha: 1)
        let partial = NativeHideWindowEvidence(role: .windowManagerCandidate, frame: right.insetBy(dx: 20, dy: 20), alpha: 1)
        let transparent = NativeHideWindowEvidence(role: .windowManagerCandidate, frame: right, alpha: 0.5)
        require(NativeHideEvidencePolicy.classify(display: left, windows: [coverLeft, finderLeft]) == .coverCandidate,
            "ordered covering candidate on negative-origin screen")
        require(NativeHideEvidencePolicy.classify(display: right, windows: [finderRight, coverRight]) == .finderInFront,
            "candidate behind Finder is not hidden evidence")
        require(NativeHideEvidencePolicy.classify(display: right, windows: [coverRight, reveal, finderRight]) == .revealCandidate,
            "possible Show Desktop reveal overrides covering candidate")
        require(NativeHideEvidencePolicy.classify(display: right, windows: [partial, finderRight]) == .inconclusive,
            "partial window does not cover display")
        require(NativeHideEvidencePolicy.classify(display: right, windows: [transparent, finderRight]) == .inconclusive,
            "translucent window is inconclusive")
        require(NativeHideEvidencePolicy.classify(display: right, windows: [coverRight]) == .inconclusive,
            "missing Finder window is not hiding evidence")
        let invalidAlpha = NativeHideWindowEvidence(role: .windowManagerCandidate, frame: right, alpha: 2)
        require(NativeHideEvidencePolicy.classify(display: right, windows: [invalidAlpha, finderRight]) == .inconclusive,
            "out-of-range alpha cannot authorize hiding evidence")
        let nonfinite = NativeHideWindowEvidence(role: .windowManagerCandidate, frame: .infinite, alpha: 1)
        require(NativeHideEvidencePolicy.classify(display: right, windows: [nonfinite, finderRight]) == .inconclusive,
            "malformed window geometry is inconclusive")
        require(NativeHideEvidencePolicy.validDisplayFrames([left, right]), "adjacent distinct displays are valid")
        require(!NativeHideEvidencePolicy.validDisplayFrames([right, right]), "duplicate display geometry is ambiguous")
        require(!NativeHideEvidencePolicy.validDisplayFrames([right, right.offsetBy(dx: 100, dy: 100)]), "overlapping displays are ambiguous")
        require(!NativeHideEvidencePolicy.allCovered([.coverCandidate, .revealCandidate]) &&
            !NativeHideEvidencePolicy.allCovered([]), "all connected displays require candidate evidence")

        try withTemporaryLayout { url in
            let journal = NativeHideJournalStore(url: url)
            let original = NativeHidePreferenceSnapshot(anyHost: .absent, currentHost: .absent, effective: .absent)
            var current = original
            let pending = try journal.prepare(original: original) { current }
            let loaded = try journal.read()
            require(loaded == pending && journal.hasPending, "exact native hide intent persisted")
            do { _ = try journal.prepare(original: original) { current }; require(false, "second intent refused") }
            catch {}
            current = pending.intent.expectedHidden
            do { try journal.retireAfterManualRestoration(pending) { current }; require(false, "hidden state cannot retire journal") }
            catch {}
            require(journal.hasPending, "journal retained until manual restoration")
            current = original
            var readCount = 0
            do {
                try journal.retireAfterManualRestoration(pending) {
                    readCount += 1
                    return readCount == 1 ? original : pending.intent.expectedHidden
                }
                require(false, "preference change during review blocks archive")
            } catch {}
            require(journal.hasPending, "changed preference retains the original journal")
            var contextChecks = 0
            do {
                try journal.retireAfterManualRestoration(pending, validateContext: {
                    contextChecks += 1
                    if contextChecks == 2 { throw CocoaError(.fileWriteUnknown) }
                }) { current }
                require(false, "changed confirmation context must prevent retirement")
            } catch {}
            require(contextChecks == 2 && journal.hasPending, "context rechecked before native journal archive")
            func substituteJournal() throws -> ManagedStateFile.OwnedFileVersion {
                let independent = url.deletingLastPathComponent().appendingPathComponent(UUID().uuidString)
                try ManagedStateFile.createExclusive(pending.bytes, at: independent)
                try FileManager.default.removeItem(at: url)
                try FileManager.default.moveItem(at: independent, to: url)
                return try ManagedStateFile.ownedVersion(at: url)
            }
            let originalVersion = try ManagedStateFile.ownedVersion(at: url)
            let independentVersion = try substituteJournal()
            require(originalVersion != independentVersion, "same-byte native journal has a new identity")
            do {
                try journal.retireAfterManualRestoration(pending) { current }
                require(false, "stale native hide confirmation cannot archive independent journal")
            } catch {}
            let preservedVersion = try ManagedStateFile.ownedVersion(at: url)
            require(preservedVersion == independentVersion && journal.hasPending,
                "same-byte replacement survives stale native hide consent")
            guard let fresh = try journal.read() else { throw CocoaError(.fileReadUnknown) }
            var lateVersion: ManagedStateFile.OwnedFileVersion?
            var checks = 0
            do {
                try journal.retireAfterManualRestoration(fresh, validateContext: {
                    checks += 1
                    if checks == 2 { lateVersion = try substituteJournal() }
                }) { current }
                require(false, "late native hide substitution must refuse archive")
            } catch {}
            let actualVersion = try ManagedStateFile.ownedVersion(at: url)
            let actualBytes = try ManagedStateFile.read(url)
            require(checks == 2 && lateVersion == actualVersion && actualVersion != independentVersion &&
                actualBytes == pending.bytes && journal.hasPending, "late substitution preserves exact independent endpoint")
            let synthetic = NativeHideJournalStore.Pending(intent: pending.intent, bytes: pending.bytes)
            do {
                try journal.retireAfterManualRestoration(synthetic) { current }
                require(false, "pure transition model cannot authorize live journal retirement")
            } catch {}
            guard let confirmed = try journal.read() else { throw CocoaError(.fileReadUnknown) }
            try journal.retireAfterManualRestoration(confirmed) { current }
            require(!journal.hasPending, "verified original allows intent retirement")
            let next = try journal.prepare(original: original) { current }
            try Data("external".utf8).write(to: url)
            do { try journal.retireAfterManualRestoration(next) { current }; require(false, "external journal edit blocks retirement") }
            catch {}
            let external = try Data(contentsOf: url)
            require(external == Data("external".utf8), "external native journal preserved")
        }
    }


    @MainActor
    private static func testGroupPublicationContext() async throws {
        try await withTemporaryLayoutAsync { url in
            let desktop = url.deletingLastPathComponent().appendingPathComponent("Desktop", isDirectory: true)
            try FileManager.default.createDirectory(at: desktop, withIntermediateDirectories: true)
            let file = desktop.appendingPathComponent("item.txt")
            try Data("fixture".utf8).write(to: file)
            let store = PersistentMembershipStore(url: url, desktop: desktop)
            let zone = ZoneLayout.defaultZones(in: CGSize(width: 1200, height: 800))[0]
            let point = [Int(zone.x + zone.width / 2), Int(zone.y + zone.height / 2)]
            let entry = FinderDesktopEntry(name: "item.txt", position: point, finderURL: file.absoluteString)
            let snapshot = FileMembershipSnapshot(finderItemCount: 1,
                memberships: [ZoneFileMembership(zone: FileZoneGeometry(zone: zone), items: [entry])],
                outsideItems: [], failures: [], iconMetrics: .baseline)
            let emptyBaseline = try store.captureBaseline()
            var validationCalls = 0
            do {
                _ = try await store.capture(snapshot, expectedBaseline: emptyBaseline, readCurrent: { snapshot }) {
                    validationCalls += 1
                    if validationCalls == 2 { throw CancellationError() }
                }
                require(false, "late group publication cancellation must abort")
            } catch is CancellationError {}
            let absent = try ManagedStateFile.read(url)
            require(validationCalls == 2 && absent == nil, "final guard cancels staged publication without a new group file")
            let count = try await store.capture(snapshot, expectedBaseline: emptyBaseline, readCurrent: { snapshot })
            require(count == 1, "same group capture succeeds without cancellation")
            let baseline = try store.captureBaseline()
            let moved = FileMembershipSnapshot(finderItemCount: 1,
                memberships: [ZoneFileMembership(zone: FileZoneGeometry(zone: zone), items: [])],
                outsideItems: [FinderDesktopEntry(name: entry.name, position: [100, 100], finderURL: file.absoluteString)],
                failures: [], iconMetrics: .baseline)
            // A fresh identity check alone cannot establish that the same
            // icons still occupy the confirmed positions after staging.
            var geometryReads = 0
            do {
                _ = try await store.capture(moved, expectedBaseline: baseline, readCurrent: {
                    geometryReads += 1
                    return snapshot
                })
                require(false, "stale geometry cannot authorize a new group document")
            } catch PersistentMembershipError.conflict {}
            let afterGeometryRefusal = try store.captureBaseline()
            require(geometryReads == 1 && afterGeometryRefusal == baseline,
                "geometry drift preserves exact active group endpoint")
            do {
                _ = try await store.capture(snapshot, expectedBaseline: baseline, readCurrent: { moved })
                require(false, "no-op capture still requires fresh geometry")
            } catch PersistentMembershipError.conflict {}
            let afterNoopRefusal = try store.captureBaseline()
            require(afterNoopRefusal == baseline, "stale no-op capture preserves exact endpoint")
            let dragURL = url.deletingLastPathComponent().appendingPathComponent("drag-groups.json")
            let dragStore = PersistentMembershipStore(url: dragURL, desktop: desktop)
            let outsidePosition = [Int(zone.x) - 100, Int(zone.y) - 100]
            let beforeDrag = FileMembershipSnapshot(finderItemCount: 1,
                memberships: [ZoneFileMembership(zone: FileZoneGeometry(zone: zone), items: [])],
                outsideItems: [FinderDesktopEntry(name: entry.name, position: outsidePosition, finderURL: file.absoluteString)],
                failures: [], iconMetrics: .baseline)
            let dragTopology = LayoutTopology(primaryID: "main", screens: [
                .init(id: "main", x: 0, y: 0, width: 1200, height: 800, scale: 1)
            ])
            let dragIDs = try await dragStore.captureIdentities(beforeDrag)
            let dragBaseline = NativeDragBaseline(finderPID: 123, zones: [zone], topology: dragTopology,
                snapshot: beforeDrag, identities: dragIDs, selectedNames: [entry.name],
                state: try dragStore.captureBaseline())
            let evidence = NativeDragEvidence(sourceName: entry.name,
                start: CGPoint(x: outsidePosition[0], y: outsidePosition[1]),
                end: CGPoint(x: point[0], y: point[1]))
            require(evidence.matches(before: beforeDrag, after: snapshot, selectedNames: [entry.name]),
                "native drag fixture is an otherwise admitted gesture")
            var dragReads = 0
            do {
                try await dragStore.synchronizeDrag(dragBaseline, evidence: evidence, after: snapshot, readCurrent: {
                    dragReads += 1
                    return moved
                })
                require(false, "native drag cannot publish stale geometry")
            } catch PersistentMembershipError.conflict {}
            let refusedDrag = try dragStore.captureBaseline()
            require(dragReads == 1 && refusedDrag == dragBaseline.state,
                "late drag scan preserves absent group state")
            try await dragStore.synchronizeDrag(dragBaseline, evidence: evidence, after: snapshot,
                readCurrent: { snapshot })
            let acceptedDrag = try dragStore.load()
            require(acceptedDrag.members.count == 1 && acceptedDrag.members[0].zoneID == zone.id,
                "fresh native drag geometry commits the intended assignment")
            var replacementChecks = 0
            do {
                _ = try await store.capture(moved, expectedBaseline: baseline, readCurrent: { moved }) {
                    replacementChecks += 1
                    if replacementChecks == 2 { throw CancellationError() }
                }
                require(false, "late cancellation cannot replace prior groups")
            } catch is CancellationError {}
            let preserved = try ManagedStateFile.read(url)
            require(replacementChecks == 2 && preserved == baseline.bytes, "late cancellation preserves prior group bytes")
            guard let source = baseline.bytes else { throw PersistentMembershipError.invalidDocument }
            let originalVersion = try ManagedStateFile.ownedVersion(at: url)
            func substitute() throws -> ManagedStateFile.OwnedFileVersion {
                let independent = url.deletingLastPathComponent().appendingPathComponent(UUID().uuidString)
                try ManagedStateFile.createExclusive(source, at: independent)
                try FileManager.default.removeItem(at: url)
                try FileManager.default.moveItem(at: independent, to: url)
                return try ManagedStateFile.ownedVersion(at: url)
            }
            let independentVersion = try substitute()
            require(independentVersion != originalVersion, "independent membership identity differs")
            do {
                _ = try await store.capture(snapshot, expectedBaseline: baseline, readCurrent: { snapshot })
                require(false, "stale no-op group confirmation must be refused")
            } catch {}
            let fresh = try await store.captureBaselineAsync()
            var lateVersion: ManagedStateFile.OwnedFileVersion?
            var checks = 0
            do {
                _ = try await store.capture(moved, expectedBaseline: fresh, readCurrent: { moved }) {
                    checks += 1
                    if checks == 2 { lateVersion = try substitute() }
                }
                require(false, "late same-byte membership replacement must block publication")
            } catch {}
            let lateBytes = try ManagedStateFile.read(url)
            let liveVersion = try ManagedStateFile.ownedVersion(at: url)
            require(checks == 2 && lateVersion == liveVersion && liveVersion != independentVersion &&
                lateBytes == source, "standalone group publication preserves independent same-byte replacement")
            let other = PersistentMembershipStore(url: url.deletingLastPathComponent().appendingPathComponent("other-groups"), desktop: desktop)
            do {
                try other.requireBaseline(emptyBaseline)
                require(false, "absent membership confirmation is bound to the original path")
            } catch {}
        }
    }

    private static func testIdentityBatchRootContinuity() throws {
        try withTemporaryLayout { url in
            let root = url.deletingLastPathComponent()
            let first = root.appendingPathComponent("first", isDirectory: true)
            let second = root.appendingPathComponent("second", isDirectory: true)
            try FileManager.default.createDirectory(at: first, withIntermediateDirectories: false)
            try FileManager.default.createDirectory(at: second, withIntermediateDirectories: false)
            let alias = root.appendingPathComponent("DesktopLink")
            let names = ["a.txt", "b.txt"]
            for strict in [true, false] {
                for retarget in [true, false] {
                    try FileManager.default.createSymbolicLink(at: alias, withDestinationURL: first)
                    var calls = 0
                    do {
                        _ = try PersistentMembershipStore.readIdentityBatch(names: names, desktop: alias, strict: strict) { name, resolved in
                            calls += 1
                            require(resolved == first.resolvingSymlinksInPath().standardizedFileURL, "identity batch uses the admitted resolved root")
                            if retarget {
                                try FileManager.default.removeItem(at: alias)
                                try FileManager.default.createSymbolicLink(at: alias, withDestinationURL: second)
                            } else {
                                try Data([1]).write(to: first.appendingPathComponent(UUID().uuidString))
                            }
                            if !strict { throw PersistentMembershipError.unavailable(name) }
                            return DesktopFileIdentity(volume: "fixture", inode: 1, created: Date(timeIntervalSince1970: 1))
                        }
                        require(false, "changed directory cannot produce a partial identity batch")
                    } catch PersistentMembershipError.conflict {}
                    require(calls == 1, "batch stops before reading any identity from a new root or revision")
                    try FileManager.default.removeItem(at: alias)
                }
            }
            try FileManager.default.createSymbolicLink(at: alias, withDestinationURL: first)
            let expected = DesktopFileIdentity(volume: "fixture", inode: 2, created: Date(timeIntervalSince1970: 1))
            let result = try PersistentMembershipStore.readIdentityBatch(names: names, desktop: alias, strict: false) { name, _ in
                if name == names[1] { throw PersistentMembershipError.unavailable(name) }
                return expected
            }
            require(result == [names[0]: expected], "stable root still allows best-effort omission of an unavailable item")
        }
    }

    private static func testPreviewAcceptancePolicy() throws {
        typealias Policy = PreviewAcceptancePolicy
        let exe = "DesktopZones"
        let permit = "--allow-finder-coordinate-writes"
        require(Policy.admission(arguments: [exe]) == .normal, "normal launch is not an acceptance command")
        require(Policy.admission(arguments: [exe, "-psn_0_123"]) == .normal, "normal AppKit launch argument is allowed")
        for command in Policy.Command.allCases {
            require(Policy.admission(arguments: [exe, command.rawValue]) == .command(command), "each known CLI command is admitted")
            require(Policy.startup(arguments: [exe, command.rawValue], finderAvailable: false) == .unavailable(command),
                "known unsupported CLI command retains its report destination")
            require(Policy.startup(arguments: [exe, command.rawValue], finderAvailable: true) == .run(command),
                "known supported CLI command reaches the existing execution guards")
            require(Policy.startup(arguments: [exe, command.rawValue, command.rawValue], finderAvailable: false) == .invalid,
                "invalid CLI command never obtains a report destination on unsupported builds")
            require(Policy.admission(arguments: [exe, command.rawValue, command.rawValue]) == .invalid, "duplicate command is rejected")
            require(Policy.admission(arguments: [exe, command.rawValue, "--preview-typo-and-quit"]) == .invalid, "unknown companion command is rejected")
            require(Policy.admission(arguments: [exe, command.rawValue, permit, permit]) == .invalid, "duplicate write permit is rejected")
            require(Policy.admission(arguments: [exe, command.rawValue, permit]) ==
                ((command == .arrange || command == .undo) ? .command(command) : .invalid), "write permit belongs only to write commands")
        }
        require(Policy.admission(arguments: [exe, "--preview-unknown-and-quit"]) == .invalid, "unknown preview command cannot open normal UI")
        require(Policy.admission(arguments: [exe, permit]) == .invalid, "standalone write permit cannot open normal UI")
        require(Policy.admission(arguments: [exe, Policy.Command.scan.rawValue, Policy.Command.undo.rawValue]) == .invalid,
            "multiple different commands are rejected")
        for available in [false, true] {
            require(Policy.startup(arguments: [exe], finderAvailable: available) == .normal, "normal launch is independent of CLI availability")
            require(Policy.startup(arguments: [exe, "--preview-unknown-and-quit"], finderAvailable: available) == .invalid,
                "unknown CLI flags cannot be mistaken for an unavailable known command")
        }
        try withTemporaryLayout { url in
            let root = url.deletingLastPathComponent()
            let directory = root.appendingPathComponent("reports", isDirectory: true)
            let initial = Data("original".utf8)
            let replacement = Data("replacement".utf8)
            try Policy.writeReport(initial, command: .scan, directory: directory)
            let report = directory.appendingPathComponent(Policy.Command.scan.reportName)
            let baseline = try ManagedStateFile.captureEndpoint(at: report)
            require(baseline.bytes == initial && baseline.version != nil, "report writes an owned private file")
            var external: ManagedStateFile.EndpointSnapshot?
            do {
                try Policy.writeReport(replacement, command: .scan, directory: directory) {
                    let independent = root.appendingPathComponent("independent")
                    try ManagedStateFile.createExclusive(initial, at: independent)
                    try FileManager.default.removeItem(at: report)
                    try FileManager.default.moveItem(at: independent, to: report)
                    external = try ManagedStateFile.captureEndpoint(at: report)
                }
                require(false, "same-byte independent report replacement must be refused")
            } catch {}
            let preserved = try ManagedStateFile.captureEndpoint(at: report)
            require(external != nil && preserved == external && preserved != baseline, "independent report identity and bytes survive")
            try Policy.writeReport(replacement, command: .scan, directory: directory)
            let updated = try ManagedStateFile.captureEndpoint(at: report)
            require(updated.bytes == replacement && updated != preserved, "unchanged owned report can be replaced")
            let alias = root.appendingPathComponent("report-alias")
            try FileManager.default.createSymbolicLink(at: alias, withDestinationURL: directory)
            do {
                try Policy.writeReport(initial, command: .scan, directory: alias)
                require(false, "symlinked report directory must be refused")
            } catch {}
            let afterAlias = try ManagedStateFile.captureEndpoint(at: report)
            require(afterAlias == updated, "report directory alias cannot alter target report")
            guard case .unavailable(let admitted) = Policy.startup(arguments: [exe, Policy.Command.scan.rawValue], finderAvailable: false) else {
                require(false, "unavailable CLI fixture retains known command"); return
            }
            let blocked = Data(Policy.unavailableReport.utf8)
            try Policy.writeReport(blocked, command: admitted, directory: directory)
            let afterBlocked = try ManagedStateFile.captureEndpoint(at: report)
            require(afterBlocked.bytes == blocked && afterBlocked != updated, "unavailable CLI report replaces stale success evidence")
        }
    }

    private static func testNativeHideTransitionSession() throws {
        let topology = LayoutTopology(primaryID: "main", screens: [
            .init(id: "main", x: 0, y: 0, width: 1440, height: 900, scale: 2),
            .init(id: "external", x: 1440, y: 0, width: 1920, height: 1080, scale: 1)
        ])
        for originalValue in [NativeHidePreferenceValue.absent, .shown] {
            let original = NativeHidePreferenceSnapshot(anyHost: originalValue, currentHost: .absent, effective: originalValue)
            guard let intent = NativeHideIntent(original: original) else { require(false, "valid native intent"); return }
            let bytes = try JSONEncoder().encode(intent)
            let pending = NativeHideJournalStore.Pending(intent: intent, bytes: bytes)
            func observed(_ preferences: NativeHidePreferenceSnapshot,
                          _ first: NativeHideVerifiedVisibility, _ second: NativeHideVerifiedVisibility,
                          pid: Int32 = 123) -> NativeHideTransitionObservation {
                .init(preferences: preferences, topology: topology, finderPID: pid,
                    visibility: ["main": first, "external": second])
            }
            let visible = observed(original, .visible, .visible)
            let hidden = observed(intent.expectedHidden, .hidden, .hidden)
            let partial = observed(intent.expectedHidden, .hidden, .visible)
            let unknown = observed(intent.expectedHidden, .hidden, .unknown)
            guard var session = NativeHideTransitionSession(pending: pending, initial: visible, now: 10) else {
                require(false, "verified original and journal prepare session"); return
            }
            require(NativeHideTransitionSession(pending: pending, initial: observed(original, .visible, .unknown), now: 10) == nil,
                "unknown initial visibility cannot prepare session")
            require(session.authorizeHide(confirmed: false, observed: visible, journalBytes: bytes, now: 10) == nil,
                "hide requires explicit intent")
            let request = session.authorizeHide(confirmed: true, observed: visible, journalBytes: bytes, now: 10)
            require(request?.expected == original && request?.anyHostValue == .hidden && request?.journalBytes == bytes,
                "write request binds exact original and journal")
            require(request?.matches(visible, journal: bytes, now: 10) == true &&
                request?.matches(visible, journal: bytes, now: 9) == false &&
                request?.matches(observed(original, .visible, .unknown), journal: bytes, now: 10) == false &&
                request?.matches(visible, journal: bytes, now: 16) == false &&
                request?.matches(observed(original, .visible, .visible, pid: 124), journal: bytes, now: 10) == false,
                "conditional write request expires and binds Finder environment")
            guard var unissued = NativeHideTransitionSession(pending: pending, initial: visible, now: 10) else { require(false, "unissued native session fixture must initialize"); return }
            require(unissued.observe(hidden, journalBytes: bytes, now: 11) == .recoveryRequired &&
                unissued.authorizeRestore(confirmed: true, observed: hidden, journalBytes: bytes, now: 11) == nil,
                "external hide before issuance cannot be restored by this session")
            require(session.authorizeHide(confirmed: true, observed: visible, journalBytes: bytes, now: 10) == nil,
                "hide request is not repeated")
            guard let request else { require(false, "hide request available"); return }
            require(session.consumeForDispatch(request, observed: visible, journalBytes: bytes, now: 10),
                "current request can be consumed before adapter write")
            require(!session.consumeForDispatch(request, observed: visible, journalBytes: bytes, now: 10),
                "a consumed request cannot be dispatched twice")
            guard var unconsumed = NativeHideTransitionSession(pending: pending, initial: visible, now: 10) else { require(false, "unconsumed native session fixture must initialize"); return }
            guard let unused = unconsumed.authorizeHide(confirmed: true, observed: visible, journalBytes: bytes, now: 10) else {
                require(false, "unconsumed fixture request"); return
            }
            require(unconsumed.observe(hidden, journalBytes: bytes, now: 11) == .recoveryRequired &&
                !unconsumed.consumeForDispatch(unused, observed: visible, journalBytes: bytes, now: 11) &&
                unconsumed.authorizeRestore(confirmed: true, observed: hidden, journalBytes: bytes, now: 11) == nil,
                "external hide before dispatch is not a session-owned hide")
            let propagation = observed(.init(anyHost: .hidden, currentHost: .absent, effective: originalValue), .visible, .visible)
            require(session.observe(propagation, journalBytes: bytes, now: 11) == .awaitingHide,
                "preference propagation alone is not hidden evidence")
            require(session.observe(partial, journalBytes: bytes, now: 12) == .awaitingHide &&
                session.observe(unknown, journalBytes: bytes, now: 13) == .awaitingHide,
                "partial or unknown display visibility cannot complete hide")
            require(session.observe(hidden, journalBytes: bytes, now: 14) == .hidden,
                "all displays independently verified hidden")
            require(session.authorizeRestore(confirmed: false, observed: hidden, journalBytes: bytes, now: 14) == nil,
                "restore requires explicit intent")
            let restore = session.authorizeRestore(confirmed: true, observed: hidden, journalBytes: bytes, now: 14)
            require(restore?.expected == intent.expectedHidden && restore?.anyHostValue == originalValue,
                "restore preserves absent versus explicit false")
            guard let restore else { require(false, "restore request available"); return }
            require(session.consumeForDispatch(restore, observed: hidden, journalBytes: bytes, now: 14),
                "restoration request consumed before write")
            require(!session.consumeForDispatch(request, observed: visible, journalBytes: bytes, now: 14),
                "old hide request cannot be reused during restore")
            require(session.observe(observed(original, .visible, .hidden), journalBytes: bytes, now: 15) == .awaitingRestore,
                "original preference without all displays visible cannot retire")
            require(!session.canRetire(observed: visible, journalBytes: bytes, now: 15),
                "retirement requires completed restoration")
            require(session.observe(visible, journalBytes: bytes, now: 16) == .restored &&
                session.canRetire(observed: visible, journalBytes: bytes, now: 16),
                "verified restoration authorizes retirement check")
            var restoredThenExternal = session
            require(restoredThenExternal.observe(hidden, journalBytes: bytes, now: 17) == .recoveryRequired &&
                restoredThenExternal.authorizeRestore(confirmed: true, observed: hidden, journalBytes: bytes, now: 17) == nil,
                "completed restore cannot authorize overwriting a new independent hide")
            require(!session.canRetire(observed: visible, journalBytes: Data(), now: 16),
                "changed journal blocks retirement")

            guard var timedOut = NativeHideTransitionSession(pending: pending, initial: visible, now: 20) else { require(false, "timedOut native session fixture must initialize"); return }
            guard let timeoutRequest = timedOut.authorizeHide(confirmed: true, observed: visible, journalBytes: bytes, now: 20, timeout: 1) else {
                require(false, "timeout fixture request"); return
            }
            require(timedOut.consumeForDispatch(timeoutRequest, observed: visible, journalBytes: bytes, now: 20),
                "timeout fixture dispatched")
            require(timedOut.observe(partial, journalBytes: bytes, now: 22) == .recoveryRequired,
                "timed out partial hide requires recovery")
            require(timedOut.authorizeRestore(confirmed: true, observed: partial, journalBytes: bytes, now: 22)?.anyHostValue == originalValue,
                "explicit restore can recover an exact hidden preference even when visibility is partial")
            timedOut.requireRecovery()
            let foreign = observed(.init(anyHost: .hidden, currentHost: .shown, effective: .shown), .visible, .visible)
            require(timedOut.authorizeRestore(confirmed: true, observed: foreign, journalBytes: bytes, now: 23) == nil,
                "external host override prevents restore request")

            guard var restarted = NativeHideTransitionSession(pending: pending, initial: visible, now: 30) else { require(false, "restarted native session fixture must initialize"); return }
            guard let restartRequest = restarted.authorizeHide(confirmed: true, observed: visible, journalBytes: bytes, now: 30) else {
                require(false, "restart fixture request"); return
            }
            require(restarted.consumeForDispatch(restartRequest, observed: visible, journalBytes: bytes, now: 30),
                "restart fixture dispatched")
            require(restarted.observe(observed(intent.expectedHidden, .hidden, .hidden, pid: 124),
                journalBytes: bytes, now: 31) == .recoveryRequired,
                "Finder restart invalidates session ownership")
            require(restarted.authorizeRestore(confirmed: true, observed: observed(intent.expectedHidden, .hidden, .hidden, pid: 124),
                journalBytes: bytes, now: 31) == nil, "changed environment requires separate manual recovery")
            require(restarted.authorizeRestore(confirmed: true, observed: hidden, journalBytes: bytes, now: 32) == nil,
                "invalidated environment cannot revive old session authorization")

            guard var reveal = NativeHideTransitionSession(pending: pending, initial: visible, now: 40) else { require(false, "reveal native session fixture must initialize"); return }
            guard let revealRequest = reveal.authorizeHide(confirmed: true, observed: visible, journalBytes: bytes, now: 40) else {
                require(false, "reveal fixture request"); return
            }
            require(reveal.consumeForDispatch(revealRequest, observed: visible, journalBytes: bytes, now: 40),
                "reveal fixture dispatched")
            _ = reveal.observe(hidden, journalBytes: bytes, now: 41)
            require(reveal.observe(partial, journalBytes: bytes, now: 42) == .recoveryRequired,
                "Show Desktop-like reveal invalidates verified hidden status")
        }
    }

    @MainActor
    private static func testLaunchAgentConfiguration() throws {
        let appURL = URL(fileURLWithPath: "/Applications/Desktop Zones.app")
        let propertyList = LoginItemManager.launchAgentPropertyList(appURL: appURL)
        require(
            propertyList["Label"] as? String == LoginItemManager.legacyLabel,
            "launch agent label"
        )
        let arguments = propertyList["ProgramArguments"] as? [String]
        require(
            arguments == ["/usr/bin/open", "-gja", appURL.path],
            "launch agent opens app bundle safely"
        )
        require(propertyList["RunAtLoad"] as? Bool == true, "launch agent runs at login")
        let bytes = try PropertyListSerialization.data(fromPropertyList: propertyList, format: .xml, options: 0)
        require(LoginItemManager.isOwnedLegacyPlist(bytes), "known legacy plist recognized")
        var foreign = propertyList
        foreign["ProgramArguments"] = ["/bin/sh", "-c", "echo unrelated"]
        let foreignBytes = try PropertyListSerialization.data(fromPropertyList: foreign, format: .xml, options: 0)
        require(!LoginItemManager.isOwnedLegacyPlist(foreignBytes), "unrelated launch agent is not owned")
        require(LoginItemManager.permitsLegacyPlistRemoval(bootoutStatus: 0),
            "successful bootout permits cleanup of the unchanged owned plist")
        for missing in [Int32(ESRCH), 113] {
            require(LoginItemManager.permitsLegacyPlistRemoval(bootoutStatus: missing,
                domainStatus: 0, serviceStatus: 113), "corroborated missing legacy service permits cleanup")
            require(!LoginItemManager.permitsLegacyPlistRemoval(bootoutStatus: missing),
                "missing bootout status alone is not proof of absence")
            require(!LoginItemManager.permitsLegacyPlistRemoval(bootoutStatus: missing,
                domainStatus: 113, serviceStatus: 113), "missing GUI domain cannot prove service absence")
            require(!LoginItemManager.permitsLegacyPlistRemoval(bootoutStatus: missing,
                domainStatus: 0, serviceStatus: 0), "registered service prevents plist cleanup")
            require(!LoginItemManager.permitsLegacyPlistRemoval(bootoutStatus: missing,
                domainStatus: 0, serviceStatus: 1), "unknown service-query failure prevents cleanup")
        }
        let otherFailures: [Int32] = [1, 5, 64, 150]
        for failure in otherFailures {
            require(!LoginItemManager.permitsLegacyPlistRemoval(bootoutStatus: failure,
                domainStatus: 0, serviceStatus: 113), "unrelated bootout failure never authorizes cleanup")
        }
    }

    @MainActor
    private static func testAppearancePersistence() {
        let suiteName = "DesktopZonesSelfTest.\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: suiteName) else {
            require(false, "appearance test defaults")
            return
        }
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let first = AppearanceStore(defaults: defaults)
        first.update(
            renderer: .wallpaperGlass,
            wallpaperTone: .light,
            transparency: 0.71,
            glassPresence: 0.44,
            backgroundBlur: 0.27
        )
        let beforeInvalid = first.settings
        first.update(transparency: .nan)
        require(first.settings == beforeInvalid, "invalid appearance update preserves prior state")
        let second = AppearanceStore(defaults: defaults)
        require(
            second.settings == AppearanceSettings(
                renderer: .wallpaperGlass,
                wallpaperTone: .light,
                transparency: 0.71,
                glassPresence: 0.44,
                backgroundBlur: 0.27
            ),
            "appearance persistence"
        )
        second.reset()
        require(second.settings == .default, "appearance reset")

        defaults.removePersistentDomain(forName: suiteName)
        defaults.set(1.0, forKey: "appearance.v2.glassPresence")
        let expanded = AppearanceStore(defaults: defaults)
        require(expanded.settings.glassPresence == 0.8, "legacy presence expands to new 80 percent")
        require(
            defaults.double(forKey: "appearance.v2.glassPresence") == 1,
            "legacy presence remains available for 0.6.9 rollback"
        )

        defaults.removePersistentDomain(forName: suiteName)
        defaults.set(0.63, forKey: "appearance.v1.glassStrength")
        let migrated = AppearanceStore(defaults: defaults)
        require(migrated.settings.glassPresence == 0.44, "expanded presence migration default")
        require(migrated.settings.backgroundBlur == 0.63, "legacy strength to blur migration")
        require(migrated.settings.wallpaperTone == .dark, "wallpaper tone migration default")
    }

    @MainActor
    private static func testWallpaperLayout() {
        let image = CGSize(width: 400, height: 300)
        let viewport = CGSize(width: 1600, height: 900)
        let source = WallpaperSourceState(url: URL(fileURLWithPath: "/tmp/wallpaper.png"),
            modified: Date(timeIntervalSince1970: 1), fileSize: 10,
            scaling: .scaleProportionallyUpOrDown, allowsClipping: true, fillColor: .black)
        let changed = WallpaperSourceState(url: source.url, modified: source.modified, fileSize: source.fileSize,
            scaling: source.scaling, allowsClipping: false, fillColor: source.fillColor)
        require(source != changed, "wallpaper cache invalidates when clipping changes")
        let recolored = WallpaperSourceState(url: source.url, modified: source.modified, fileSize: source.fileSize,
            scaling: source.scaling, allowsClipping: source.allowsClipping, fillColor: .white)
        require(source != recolored, "wallpaper cache invalidates when fill color changes")
        var replacedSource = source
        replacedSource.revision = WallpaperFileRevision(device: 1, inode: 2, changedSeconds: 1, changedNanoseconds: 0)
        var sameSizeReplacement = replacedSource
        sameSizeReplacement.revision = WallpaperFileRevision(device: 1, inode: 3, changedSeconds: 1, changedNanoseconds: 0)
        require(replacedSource != sameSizeReplacement, "same path/size/mtime with new inode invalidates wallpaper")
        let fill = WallpaperLayout.destinationRect(
            imageSize: image,
            viewportSize: viewport,
            scaling: .scaleProportionallyUpOrDown,
            allowsClipping: true
        )
        require(fill == CGRect(x: 0, y: -150, width: 1600, height: 1200), "wallpaper fill")

        let fit = WallpaperLayout.destinationRect(
            imageSize: image,
            viewportSize: viewport,
            scaling: .scaleProportionallyUpOrDown,
            allowsClipping: false
        )
        require(fit == CGRect(x: 200, y: 0, width: 1200, height: 900), "wallpaper fit")

        let stretch = WallpaperLayout.destinationRect(
            imageSize: image,
            viewportSize: viewport,
            scaling: .scaleAxesIndependently,
            allowsClipping: true
        )
        require(stretch == CGRect(origin: .zero, size: viewport), "wallpaper stretch")
    }

    @MainActor
    private static func testWallpaperFrameDecoding() throws {
        try withTemporaryLayout { url in
            guard let context = CGContext(data: nil, width: 32, height: 16,
                bitsPerComponent: 8, bytesPerRow: 128, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
                  let image = context.makeImage() else {
                require(false, "wallpaper fixture image created"); return
            }
            let png = url.deletingLastPathComponent().appendingPathComponent("wallpaper.png")
            guard let pngWriter = CGImageDestinationCreateWithURL(png as CFURL, "public.png" as CFString, 1, nil) else {
                require(false, "PNG fixture writer"); return
            }
            CGImageDestinationAddImage(pngWriter, image, nil)
            require(CGImageDestinationFinalize(pngWriter), "PNG fixture finalized")
            let decoded = WallpaperProvider.decodeFrame(at: png, requireStatic: true)
            require(decoded?.staticImage == true && decoded?.image.width == 32 && decoded?.image.height == 16,
                "single bounded static frame retains dimensions")
            guard let frame = decoded, let revision = WallpaperFileRevision.read(png) else {
                require(false, "static cover fixture revision"); return
            }
            let source = WallpaperSourceState(url: png, modified: Date(timeIntervalSince1970: 1),
                fileSize: 1, scaling: .scaleAxesIndependently, allowsClipping: true, fillColor: .black, revision: revision)
            let snapshot = WallpaperSnapshot(image: frame.image, viewportSize: CGSize(width: 32, height: 16),
                backingScale: 1, sourceURL: png, sourceState: source, staticImage: true)
            let zone = Zone(id: "cover-fixture", x: 0, y: 0, width: 32, height: 16, borderRadius: 0, opacity: 0)
            let provider = WallpaperProvider()
            require(provider.coverCrop(snapshot: snapshot, zone: zone, currentSource: source) != nil,
                "matching current static wallpaper permits cover")
            require(provider.coverCrop(snapshot: snapshot, zone: zone, currentSource: nil) == nil,
                "unreadable current wallpaper must not use a cached opaque cover")
            let changedSource = WallpaperSourceState(url: url, modified: source.modified, fileSize: source.fileSize,
                scaling: source.scaling, allowsClipping: source.allowsClipping, fillColor: source.fillColor, revision: revision)
            require(provider.coverCrop(snapshot: snapshot, zone: zone, currentSource: changedSource) == nil,
                "old readable static file cannot cover a different wallpaper")
            let changedOptions = WallpaperSourceState(url: png, modified: source.modified, fileSize: source.fileSize,
                scaling: source.scaling, allowsClipping: false, fillColor: source.fillColor, revision: revision)
            require(provider.coverCrop(snapshot: snapshot, zone: zone, currentSource: changedOptions) == nil,
                "changed presentation options invalidate opaque cover")
            let tiff = url.deletingLastPathComponent().appendingPathComponent("multiple.tiff")
            guard let tiffWriter = CGImageDestinationCreateWithURL(tiff as CFURL, "public.tiff" as CFString, 2, nil) else {
                require(false, "TIFF fixture writer"); return
            }
            CGImageDestinationAddImage(tiffWriter, image, nil)
            CGImageDestinationAddImage(tiffWriter, image, nil)
            require(CGImageDestinationFinalize(tiffWriter), "multi-frame TIFF fixture finalized")
            require(WallpaperProvider.decodeFrame(at: tiff, requireStatic: true) == nil,
                "multi-frame wallpaper cannot become static hide cover")
            let firstFrame = WallpaperProvider.decodeFrame(at: tiff)
            require(firstFrame?.staticImage == false && firstFrame?.image.width == 32,
                "glass can decode a single bounded nonstatic frame")
        }
    }

    @MainActor
    private static func testWallpaperRendering() async {
        let width = 64
        let height = 64
        var pixels = [UInt8](repeating: 255, count: width * height * 4)
        for y in 0..<height {
            for x in 0..<width {
                let offset = (y * width + x) * 4
                let value: UInt8 = ((x / 8 + y / 8) % 2 == 0) ? 0 : 255
                pixels[offset] = value
                pixels[offset + 1] = value
                pixels[offset + 2] = value
            }
        }
        let data = Data(pixels) as CFData
        let provider = CGDataProvider(data: data)!
        let image = CGImage(
            width: width,
            height: height,
            bitsPerComponent: 8,
            bitsPerPixel: 32,
            bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
            provider: provider,
            decode: nil,
            shouldInterpolate: false,
            intent: .defaultIntent
        )!
        let snapshot = WallpaperSnapshot(
            image: image,
            viewportSize: CGSize(width: width, height: height),
            backingScale: 1,
            sourceURL: URL(fileURLWithPath: "/tmp/test-wallpaper.png")
        )
        let zone = Zone(
            id: "render-test",
            x: 0,
            y: 0,
            width: CGFloat(width),
            height: CGFloat(height),
            borderRadius: 0,
            opacity: 0.16
        )
        let renderer = WallpaperProvider()
        let clear = await renderer.renderZonesAsync(snapshot: snapshot, zones: [zone],
            settings: AppearanceSettings(transparency: 1, glassPresence: 0, backgroundBlur: 0), pixelBudget: 4096)
        let strong = await renderer.renderZonesAsync(snapshot: snapshot, zones: [zone],
            settings: AppearanceSettings(transparency: 1, glassPresence: 1, backgroundBlur: 1), pixelBudget: 4096)
        require(clear.images[zone.id] != nil && strong.images[zone.id] != nil, "wallpaper zone rendering")
        require(clear.remaining == 0 && strong.remaining == 0, "wallpaper crops consume budget")
        let clearData = clear.images[zone.id]?.dataProvider?.data as Data?
        let strongData = strong.images[zone.id]?.dataProvider?.data as Data?
        require(clearData != strongData, "wallpaper blur changes pixels")
        let asyncCrop = await renderer.renderZonesAsync(snapshot: snapshot, zones: [zone],
            settings: AppearanceSettings(transparency: 1, glassPresence: 0, backgroundBlur: 0),
            pixelBudget: 4096)
        require(asyncCrop.images[zone.id]?.width == width && asyncCrop.images[zone.id]?.height == height &&
            asyncCrop.remaining == 0, "background raster retains exact dimensions and budget")
        let refused = await renderer.renderZonesAsync(snapshot: snapshot, zones: [zone],
            settings: .default, pixelBudget: 4095)
        require(refused.images.isEmpty && refused.remaining == 4095,
            "background raster does not exceed aggregate budget")
    }

    /// Compile only: never execute Finder AppleEvents in this preflight.
    @MainActor
    private static func testFinderScriptCompilation() {
        let item = FileArrangementUndoItem(name: "fixture.txt",
            originalPosition: [100, 100], targetPosition: [200, 200])
        let urls = [item.name: "file:///fixture/Desktop/fixture.txt"]
        let scripts: [(String, String)] = [
            ("membership scan", FinderMembershipService.scanScript),
            ("selection scan", FinderMembershipService.scanScriptWithSelection),
            ("drag completion scan", FinderMembershipService.scanScriptForDragCompletion),
            ("arrangement script", FileArrangementExecutor.appleScript(items: [item])),
            ("guarded arrangement script", FileArrangementExecutor.appleScript(
                items: [item], expectedURLs: urls, metrics: .baseline)),
            ("read-only arrangement preflight", FileArrangementExecutor.appleScript(
                items: [item], expectedURLs: urls, metrics: .baseline, writeCoordinates: false)),
            ("single-item dispatch", FileArrangementExecutor.appleScript(
                items: [item], expectedURLs: urls, metrics: .baseline, settle: false, verifyCoordinates: false))
        ]
        require(!scripts[5].1.contains("set desktop position of item"), "preflight cannot write coordinates")
        var failures = 0
        for (name, source) in scripts {
            if !checkAppleScriptCompilation(source, name: name) { failures += 1 }
        }
        // Keep all supported text considerations in every guarded variant.
        let comparison = "considering case, diacriticals, hyphens, punctuation and white space"
        for (name, source) in scripts where name != "arrangement script" {
            require(source.contains(comparison) && !source.contains("diacriticals, expansion"),
                "supported text comparison attributes: \(name)")
        }
        require(failures == 0, "Finder AppleScript compilation (\(failures) of \(scripts.count) failed)")
    }

    @MainActor
    private static func checkAppleScriptCompilation(_ source: String, name: String) -> Bool {
        var errorInfo: NSDictionary?
        guard NSAppleScript(source: source)?.compileAndReturnError(&errorInfo) == true else {
            var diagnostic = "AppleScript compile FAIL [\(name)]: \(String(describing: errorInfo))\n"
            let text = source as NSString
            if let value = errorInfo?[NSAppleScript.errorRange] as? NSValue {
                let range = value.rangeValue
                if range.location != NSNotFound, range.location <= text.length {
                    let prefix = text.substring(to: range.location)
                    let line = prefix.components(separatedBy: "\n").count
                    diagnostic += "Source line: \(line), UTF-16 range: \(range)\n"
                }
            }
            // Generated source contains only synthetic fixture names, not user files.
            diagnostic += source.components(separatedBy: "\n").enumerated()
                .map { "\($0.offset + 1): \($0.element)" }.joined(separator: "\n") + "\n"
            FileHandle.standardError.write(Data(diagnostic.utf8))
            return false
        }
        print("AppleScript compile PASS [\(name)]")
        return true
    }

    @MainActor
    private static func testFileOrganizationCore() {
        let malformed = FinderDesktopEntry(name: "malformed", position: [1])
        let invalid = FileMembershipSnapshot(finderItemCount: 1, memberships: [], outsideItems: [malformed], failures: [])
        require(!invalid.isComplete && invalid.report.contains("invalid position"), "malformed snapshot reports safely")
        require(!FileMembershipSnapshot.unambiguousNames(["Report.pdf", "report.pdf"]), "case-folded Finder name ambiguity")
        require(!FileMembershipSnapshot.unambiguousNames(["resume.pdf", "résumé.pdf"]), "diacritic-folded Finder name ambiguity")
        require(FileMembershipSnapshot.unambiguousNames(["report.pdf", "notes.pdf"]), "distinct Finder names")
        let tooLarge = FinderDesktopEntry(name: "overflow", position: [Int.max, 0])
        require(!tooLarge.hasValidPosition, "coordinates outside Finder integer range rejected")
        let completionScript = FinderMembershipService.scanScriptForDragCompletion
        require(completionScript.contains("set bulkData to") &&
            completionScript.contains("with timeout of 1 second") &&
            !completionScript.contains("get selection") && !completionScript.contains("set desktop position"),
            "release scan is bounded, bulk, read-only and selection-independent")
        require(FileOrganizationError.finder(message: "timeout", number: -1712).isTransientNativeDragFailure &&
            FileOrganizationError.finder(message: "changed", number: 7211).isTransientNativeDragFailure,
            "transient Finder error abandons a single gesture")
        require(!FileOrganizationError.finder(message: "denied", number: -1743).isTransientNativeDragFailure &&
            !FileOrganizationError.malformedFinderResult.isTransientNativeDragFailure,
            "permission and malformed response errors are not silently retried")
        let optimizedSelection = FinderMembershipService.scanScriptWithSelection
        require(optimizedSelection.contains("{name, desktop position, name extension, class, URL} of every item of desktop"),
            "native drag uses one grouped item property request")
        require(optimizedSelection.contains("namesAndURLsAfter is not equal to {bulkNames, bulkURLs}"),
            "bulk scan checks ordered name and URL endpoints")
        require(optimizedSelection.contains("errorNumber is not in {7207, -1700, -1708, -1728, -10000}"),
            "bulk fallback is limited to expected unsupported-response errors")
        require(optimizedSelection.contains("repeat with itemNameReference in itemNames"),
            "bounded per-item fallback retained")
        require(!optimizedSelection.contains("set desktop position"), "selection scan is read only")
        require(!FinderMembershipService.scanScript.contains("set desktop position"), "membership scan is read only")
        require(FinderMembershipService.scanScript.contains("with timeout of 5 seconds"), "Finder scan bounds each AppleEvent wait")
        require(FinderMembershipService.scanScriptWithSelection.contains("with timeout of 1 second") &&
            FinderMembershipService.scanScriptWithSelection.contains("(count of itemNames) > 256"),
            "native drag uses tighter read budget")
        require(FinderMembershipService.scanScript.contains("itemNamesAfter is not equal to itemNames"),
            "scan rejects concurrent desktop entry changes")
        require(FinderMembershipService.scanScript.contains("errorNumber is -1712"), "Finder timeout aborts scan")
        require(FinderMembershipService.scanScript.contains("name extension"), "membership scan reads public type metadata")
        require(FinderMembershipService.scanScript.contains("class of desktopItem is folder"), "membership scan identifies folders")

        let zoneModel = Zone(
            id: "file-zone",
            x: 100,
            y: 200,
            width: 348,
            height: 276,
            borderRadius: 32,
            opacity: 0.16
        )
        let items = (0..<6).map {
            FinderDesktopEntry(name: "item-\($0)", position: [120 + $0 * 5, 220 + $0 * 7])
        }
        let snapshot = FinderMembershipService.assign(
            items: items,
            finderItemCount: items.count,
            failures: [],
            zones: [FileZoneGeometry(zone: zoneModel)]
        )
        require(snapshot.memberships[0].items.count == 6, "Finder positions map to Zone membership")
        let preview = FileArrangementPlanner.plan(snapshot)
        require(preview.moves.count == 6, "arrangement preview covers Zone members")
        require(preview.zonePlans[0].columns == 3 && preview.zonePlans[0].rows == 2, "arrangement grid dimensions")
        require(preview.warnings.isEmpty, "valid arrangement has no warnings")
        let incomplete = FileMembershipSnapshot(finderItemCount: items.count + 1, memberships: snapshot.memberships, outsideItems: [], failures: [])
        require(!FileArrangementPlanner.plan(incomplete).warnings.isEmpty, "incomplete scan refuses plan")
        var overlapping = zoneModel
        overlapping.id = "overlap"
        let overlappingSnapshot = FileMembershipSnapshot(finderItemCount: items.count,
            memberships: snapshot.memberships + [ZoneFileMembership(zone: FileZoneGeometry(zone: overlapping), items: [])], outsideItems: [], failures: [])
        require(!FileArrangementPlanner.plan(overlappingSnapshot).warnings.isEmpty, "overlapping zone refuses plan")
        require(FileArrangementPlanner.gridDimensions(itemCount: 8, maximumColumns: 1, maximumRows: 1, aspectRatio: 1) == (0, 0), "impossible grid rejected")
        require(preview.zonePlans[0].horizontalGap == 27, "three visual footprints report the equal horizontal gap")
        require(
            preview.moves.allSatisfy {
                FileZoneGeometry(zone: zoneModel).rect.contains(
                    CGPoint(x: $0.targetPosition[0], y: $0.targetPosition[1])
                )
            },
            "arrangement targets stay inside Zone"
        )
        let targets = preview.moves.map(\.targetPosition)
        let footprintHalfWidth = Int(FileArrangementPlanner.visualFootprintWidth / 2)
        let footprintHeight = Int(FileArrangementPlanner.visualFootprintHeight)
        let anchorFromTop = Int(FileArrangementPlanner.finderAnchorFromVisualTop)
        let leftMargin = targets[0][0] - footprintHalfWidth - Int(zoneModel.x)
        let rightMargin = Int(zoneModel.x + zoneModel.width) - targets[2][0] - footprintHalfWidth
        let topMargin = targets[0][1] - anchorFromTop - Int(zoneModel.y)
        let bottomMargin = Int(zoneModel.y + zoneModel.height)
            - (targets[3][1] - anchorFromTop + footprintHeight)
        let firstColumnGap = targets[1][0] - targets[0][0] - footprintHalfWidth * 2
        let secondColumnGap = targets[2][0] - targets[1][0] - footprintHalfWidth * 2
        let rowGap = targets[3][1] - targets[0][1] - footprintHeight
        require(preview.zonePlans[0].verticalGap == 39, "two visual footprints report the equal vertical gap")
        require(abs(leftMargin - firstColumnGap) <= 1, "left edge and first column gap are equal")
        require(
            abs(firstColumnGap - secondColumnGap) <= 1
                && abs(secondColumnGap - rightMargin) <= 1,
            "all four horizontal gaps are equal"
        )
        require(abs(topMargin - rowGap) <= 1, "top edge and row gap are equal")
        require(
            abs(rowGap - bottomMargin) <= 1,
            "all three vertical gaps are equal"
        )
        let fiveItemSnapshot = FinderMembershipService.assign(
            items: Array(items.prefix(5)),
            finderItemCount: 5,
            failures: [],
            zones: [FileZoneGeometry(zone: zoneModel)]
        )
        let fiveItemTargets = FileArrangementPlanner.plan(fiveItemSnapshot).moves.map(\.targetPosition)
        let incompleteLeft = fiveItemTargets[3][0] - footprintHalfWidth - Int(zoneModel.x)
        let incompleteMiddle = fiveItemTargets[4][0] - fiveItemTargets[3][0] - footprintHalfWidth * 2
        let incompleteRight = Int(zoneModel.x + zoneModel.width)
            - fiveItemTargets[4][0] - footprintHalfWidth
        require(
            abs(incompleteLeft - incompleteMiddle) <= 1
                && abs(incompleteMiddle - incompleteRight) <= 1,
            "incomplete final row keeps equal edge and item gaps"
        )

        let undoItems = preview.moves.map {
            FileArrangementUndoItem(
                name: $0.name,
                originalPosition: $0.originalPosition,
                targetPosition: $0.targetPosition
            )
        }
        let applyScript = FileArrangementExecutor.appleScript(items: undoItems)
        require(!applyScript.contains("on error errorMessage number errorNumber"), "no blind name-based rollback; journal handles recovery")
        require(applyScript.contains("observedPosition is not equal to"), "arrangement script verifies targets")
        require(applyScript.contains("number 7202"), "arrangement script preflights all source positions")
        require(applyScript.contains("number 7203"), "arrangement refuses active Finder sorting")
        let guardedScript = FileArrangementExecutor.appleScript(items: undoItems,
            expectedURLs: Dictionary(uniqueKeysWithValues: undoItems.map { ($0.name, "file:///test/" + $0.name) }))
        require(guardedScript.contains("number 7205"), "coordinate writes check Finder object URL")
        require(guardedScript.contains("considering case, diacriticals"), "URL verification is case and diacritic sensitive")
        require(applyScript.contains("operationStarted") && applyScript.contains("number 7210"), "coordinate operation uses one elapsed budget")
        require(applyScript.contains("Finder preflight time budget exceeded.") &&
            applyScript.contains("Finder verification time budget exceeded."), "preflight and verification also check budget")
        require(FinderMembershipService.scanScriptWithSelection.contains("(count of selectionBefore) > 256") &&
            FinderMembershipService.scanScriptWithSelection.contains("(count of selectionAfter) > 256"),
            "selection reads capped before enumeration")
        require(FileArrangementExecutor.appleScript(items: undoItems, expectedURLs: ["unrelated": "file:///test/unrelated"]).contains("7207"),
            "partial or unrelated expected URL map is invalid")
        require(applyScript.contains("number 7204"), "each write checks current source position")
        require(applyScript.contains("with timeout of 5 seconds"), "Finder writes bound each AppleEvent wait")
        require(
            applyScript.range(of: "number 7202")!.lowerBound
                < applyScript.range(of: "set desktop position")!.lowerBound,
            "arrangement preflight runs before the first position write"
        )
        require(checkAppleScriptCompilation(applyScript, name: "multi-item arrangement"),
            "multi-item arrangement script compiles")
        require(FileArrangementExecutor.quote("a\\b\"c") == "\"a\\\\b\\\"c\"", "Finder item name escaping")
        require(!PersistentMembershipStore.isSafeName("a\nb"), "control-character name rejected for Finder writes")

        let undoDocument = FileArrangementUndoDocument(
            version: 1,
            createdAt: "test",
            items: undoItems
        )
        let conflict = FileArrangementExecutor.positionConflicts(items: undoItems, observed: items + [FinderDesktopEntry(name: "unrelated", position: undoItems[0].targetPosition)], topology: nil, checkTargetOverlap: true)
        require(!conflict.isEmpty, "occupied target blocks arrangement")
        let reversibleTopology = LayoutTopology(primaryID: "main", screens: [
            .init(id: "main", x: 0, y: 0, width: 1200, height: 800, scale: 1)
        ])
        let offscreenMove = FileArrangementUndoItem(name: "offscreen.txt",
            originalPosition: [-100, 100], targetPosition: [300, 300])
        let offscreenSource = FinderDesktopEntry(name: offscreenMove.name, position: offscreenMove.originalPosition)
        let offscreenIssues = FileArrangementExecutor.positionConflicts(items: [offscreenMove],
            observed: [offscreenSource], topology: reversibleTopology, checkTargetOverlap: true)
        require(offscreenIssues.contains(where: { $0.contains("Original position is outside connected displays") }),
            "new arrangement refuses a source anchor that Undo could not restore")
        let legacyRescue = FileArrangementExecutor.positionConflicts(items: [offscreenMove],
            observed: [offscreenSource], topology: reversibleTopology, checkTargetOverlap: false)
        require(legacyRescue.isEmpty, "legacy recovery may still rescue an offscreen source to a valid anchor")
        let sourceOverlap = FileArrangementUndoItem(name: "source.txt", originalPosition: [100, 100], targetPosition: [400, 400])
        let sourceObservation = [FinderDesktopEntry(name: sourceOverlap.name, position: sourceOverlap.originalPosition),
            FinderDesktopEntry(name: "other.txt", position: [110, 110])]
        require(FileArrangementExecutor.positionConflicts(items: [sourceOverlap], observed: sourceObservation,
            topology: reversibleTopology, checkTargetOverlap: true).contains(where: {
                $0.contains("Original position is near an unrelated icon")
            }), "new arrangement refuses a source footprint already blocked for Undo")
        let sourcePreviewZone = Zone(id: "source-preview", x: 350, y: 300, width: 300, height: 300,
            borderRadius: 16, opacity: 0.16)
        let sourcePreview = FileArrangementPlanner.plan(FileMembershipSnapshot(finderItemCount: 2,
            memberships: [ZoneFileMembership(zone: FileZoneGeometry(zone: sourcePreviewZone), items: [sourceObservation[0]])],
            outsideItems: [sourceObservation[1]], failures: [], iconMetrics: .baseline))
        require(sourcePreview.moves.isEmpty && sourcePreview.warnings.contains(where: {
            $0.contains("Original position is near an unrelated icon")
        }), "preview and executor agree on blocked Undo source clearance")
        let observed = undoItems.map {
            FinderDesktopEntry(name: $0.name, position: $0.targetPosition)
        }
        require(
            FileArrangementExecutor.undoStaleness(
                document: undoDocument,
                observed: observed
            ).isEmpty,
            "unchanged Finder items keep Undo valid"
        )
        require(
            FileArrangementExecutor.undoStaleness(
                document: undoDocument,
                observed: Array(observed.dropLast())
            ).last?.contains("missing or unreadable") == true,
            "missing Finder item makes Undo stale"
        )
    }

    @MainActor
    private static func testFileTypeGrouping() {
        let items = [
            FinderDesktopEntry(name: "Folder A", position: [100, 100], isFolder: true),
            FinderDesktopEntry(name: "one.md", position: [200, 100], nameExtension: "md"),
            FinderDesktopEntry(name: "one.txt", position: [300, 100], nameExtension: "txt"),
            FinderDesktopEntry(name: "two.MD", position: [100, 200], nameExtension: "MD"),
            FinderDesktopEntry(name: "Folder B", position: [200, 200], isFolder: true),
            FinderDesktopEntry(name: "two.txt", position: [300, 200], nameExtension: "txt"),
            FinderDesktopEntry(name: "paper.pdf", position: [400, 200], nameExtension: "pdf"),
        ]
        let grouped = FileTypeGrouping.groupPreservingFirstOccurrence(items)
        require(
            grouped.map(\.name) == [
                "Folder A", "Folder B", "one.md", "two.MD",
                "one.txt", "two.txt", "paper.pdf",
            ],
            "type grouping keeps first-seen group order"
        )

        let zone = Zone(
            id: "grouping-zone",
            x: 20,
            y: 30,
            width: 700,
            height: 400,
            borderRadius: 32,
            opacity: 0.16
        )
        let snapshot = FinderMembershipService.assign(
            items: items,
            finderItemCount: items.count,
            failures: [],
            zones: [FileZoneGeometry(zone: zone)]
        )
        let groupedPlan = FileArrangementPlanner.plan(snapshot, groupByType: true)
        let plainPlan = FileArrangementPlanner.plan(snapshot)
        require(groupedPlan.moves.map(\.name) == grouped.map(\.name), "planner applies type grouping")
        require(plainPlan.moves.map(\.name) == items.map(\.name), "planner defaults to spatial order")
        require(
            groupedPlan.moves.map(\.targetPosition) == plainPlan.moves.map(\.targetPosition),
            "type grouping changes order without changing grid geometry"
        )
        require(
            groupedPlan.moves.allSatisfy { $0.typeGroupLabel?.isEmpty == false },
            "grouped preview labels every type"
        )
        require(items[1].typeGroupKey == items[3].typeGroupKey, "extensions are case insensitive")
        require(grouped[0].isFolder && grouped[1].isFolder, "folders form one contiguous group")
    }

    @MainActor
    private static func testAdaptiveGridAndResizeReflow() throws {
        require(
            FileArrangementPlanner.gridDimensions(
                itemCount: 1,
                maximumColumns: 3,
                maximumRows: 3,
                aspectRatio: 1
            ) == (1, 1),
            "one item uses one centered cell"
        )
        require(
            FileArrangementPlanner.gridDimensions(
                itemCount: 5,
                maximumColumns: 3,
                maximumRows: 2,
                aspectRatio: 1.26
            ) == (3, 2),
            "five items use a three-plus-two layout"
        )
        require(
            FileArrangementPlanner.gridDimensions(
                itemCount: 7,
                maximumColumns: 5,
                maximumRows: 2,
                aspectRatio: 1.8
            ) == (4, 2),
            "seven items use four-plus-three in a wide Zone"
        )
        require(
            FileArrangementPlanner.gridDimensions(
                itemCount: 7,
                maximumColumns: 3,
                maximumRows: 4,
                aspectRatio: 0.87
            ) == (3, 3),
            "seven items use three-plus-three-plus-one in a tall Zone"
        )
        require(
            FileArrangementPlanner.gridDimensions(
                itemCount: 8,
                maximumColumns: 5,
                maximumRows: 2,
                aspectRatio: 1.8
            ) == (4, 2),
            "eight items use a complete four-by-two grid in a wide Zone"
        )

        let constrainedZone = Zone(
            id: "resize-zone",
            x: 100,
            y: 150,
            width: 348,
            height: 276,
            borderRadius: 32,
            opacity: 0.16
        )
        let sevenItems = (0..<7).map {
            FinderDesktopEntry(name: String(format: "item-%02d", $0), position: [120, 170])
        }
        let constrained = FinderMembershipService.assign(
            items: sevenItems,
            finderItemCount: 7,
            failures: [],
            zones: [FileZoneGeometry(zone: constrainedZone)]
        )
        let constrainedPlan = FileArrangementPlanner.plan(constrained)
        require(
            !constrainedPlan.warnings.isEmpty && constrainedPlan.moves.isEmpty,
            "capacity blocks seven items in the current-size Zone"
        )
        require(constrainedPlan.resizeMatrixOutcome(expectedCount: 7, permitsBlocked: false) == .failed,
            "blocked original matrix baseline must not pass acceptance")
        require(constrainedPlan.resizeMatrixOutcome(expectedCount: 7, permitsBlocked: true) == .safelyBlocked,
            "capacity-limited resized variant may safely block")

        let matrixZone = Zone(
            id: "matrix-zone",
            x: 40,
            y: 60,
            width: 700,
            height: 700,
            borderRadius: 32,
            opacity: 0.16
        )
        let matrixPlans = (1...20).map { count -> FileArrangementPreview in
            let items = (0..<count).map {
                FinderDesktopEntry(
                    name: String(format: "matrix-%02d", $0),
                    position: [80, 100]
                )
            }
            return FileArrangementPlanner.plan(FinderMembershipService.assign(
                items: items,
                finderItemCount: count,
                failures: [],
                zones: [FileZoneGeometry(zone: matrixZone)]
            ))
        }
        require(
            zip(1...20, matrixPlans).allSatisfy {
                $0.1.warnings.isEmpty && $0.1.moves.count == $0.0
            },
            "adaptive matrix plans every item count from one through twenty"
        )
        require(
            matrixPlans.flatMap(\.moves).allSatisfy { move in
                let x = CGFloat(move.targetPosition[0])
                let y = CGFloat(move.targetPosition[1])
                return x - FileArrangementPlanner.visualFootprintWidth / 2 >= matrixZone.x
                    && x + FileArrangementPlanner.visualFootprintWidth / 2
                        <= matrixZone.x + matrixZone.width
                    && y - FileArrangementPlanner.finderAnchorFromVisualTop >= matrixZone.y
                    && y - FileArrangementPlanner.finderAnchorFromVisualTop
                        + FileArrangementPlanner.visualFootprintHeight
                        <= matrixZone.y + matrixZone.height
            },
            "adaptive matrix keeps every visual footprint inside its Zone"
        )
        require(
            matrixPlans.allSatisfy {
                $0.zonePlans[0].horizontalGap >= Int(FileArrangementPlanner.minimumVisualGap)
                    && $0.zonePlans[0].verticalGap >= Int(FileArrangementPlanner.minimumVisualGap)
            },
            "adaptive matrix preserves the minimum visual gap"
        )

        let sixItems = (0..<6).map {
            FinderDesktopEntry(name: String(format: "member-%02d", $0), position: [120, 170])
        }
        let capturedSnapshot = FinderMembershipService.assign(
            items: sixItems,
            finderItemCount: sixItems.count,
            failures: [],
            zones: [FileZoneGeometry(zone: constrainedZone)]
        )
        let session = try ResizeReflowSession(snapshot: capturedSnapshot)
        let virtualCapture = FinderMembershipService.assign(
            items: [FinderDesktopEntry(name: "volume", position: [120, 170], isDirectDesktopItem: false)],
            finderItemCount: 1, failures: [], zones: [FileZoneGeometry(zone: constrainedZone)])
        do {
            _ = try ResizeReflowSession(snapshot: virtualCapture)
            require(false, "Resize Reflow refuses virtual captured members before entering edit mode")
        } catch FileOrganizationError.invalidResizeReflow { }
        require(
            session.memberCount == 6 && session.capturedZoneCount == 1,
            "Resize Reflow captures the explicit member set"
        )

        var resizedZone = constrainedZone
        resizedZone.width = 330
        resizedZone.height = 260
        let observedMembers = sixItems.enumerated().map {
            FinderDesktopEntry(name: $0.element.name, position: [180 + $0.offset, 220])
        }
        let outsider = FinderDesktopEntry(name: "new-during-resize", position: [900, 700])
        let reflowSnapshot = try session.retarget(
            zones: [resizedZone],
            observedItems: observedMembers + [outsider],
            finderItemCount: 7,
            failures: []
        )
        require(
            reflowSnapshot.memberships[0].items.count == 6,
            "Resize Reflow preserves the same member count after shrinking"
        )
        require(
            reflowSnapshot.memberships[0].items[0].position == observedMembers[0].position,
            "Resize Reflow uses each member's current pre-write position"
        )
        require(
            reflowSnapshot.outsideItems.map(\.name) == [outsider.name],
            "Resize Reflow does not absorb a new item during editing"
        )
        let reflowPlan = FileArrangementPlanner.plan(reflowSnapshot)
        let blockedSnapshot = FileMembershipSnapshot(finderItemCount: 7, memberships: reflowSnapshot.memberships,
            outsideItems: [FinderDesktopEntry(name: "blocked", position: reflowPlan.moves[0].targetPosition)], failures: [])
        let blockedPlan = FileArrangementPlanner.plan(blockedSnapshot)
        require(!blockedPlan.warnings.isEmpty && blockedPlan.moves.isEmpty, "occupied target blocks complete preview")
        var newZone = resizedZone
        newZone.id = "new-zone"
        let overlap = try session.retarget(zones: [resizedZone, newZone], observedItems: observedMembers,
            finderItemCount: 6, failures: [])
        require(!FileArrangementPlanner.plan(overlap).warnings.isEmpty, "new zone overlap blocks reflow")
        require(
            reflowPlan.warnings.isEmpty && reflowPlan.moves.count == 6,
            "Resize Reflow replans all captured members in a valid smaller Zone"
        )
        require(reflowPlan.resizeMatrixOutcome(expectedCount: 6, permitsBlocked: false) == .planned,
            "complete original matrix baseline passes")
        require(reflowPlan.resizeMatrixOutcome(expectedCount: 7, permitsBlocked: true) == .failed,
            "incomplete matrix plan is not a safe block")
        let contradictoryPlan = FileArrangementPreview(zonePlans: reflowPlan.zonePlans,
            warnings: ["unexpected warning"], typeGroupingEnabled: false)
        require(contradictoryPlan.resizeMatrixOutcome(expectedCount: 6, permitsBlocked: true) == .failed,
            "matrix plan with warnings and moves must fail")
        require(
            reflowPlan.moves.allSatisfy {
                FileZoneGeometry(zone: resizedZone).rect.contains(
                    CGPoint(x: $0.targetPosition[0], y: $0.targetPosition[1])
                )
            },
            "Resize Reflow targets stay inside the resized Zone"
        )

        var missingWasRejected = false
        do {
            _ = try session.retarget(
                zones: [resizedZone],
                observedItems: Array(observedMembers.dropLast()),
                finderItemCount: 5,
                failures: []
            )
        } catch FileOrganizationError.invalidResizeReflow {
            missingWasRejected = true
        }
        require(missingWasRejected, "Resize Reflow rejects a missing captured member")
        let first = observedMembers[0]
        let remainder = Array(observedMembers.dropFirst())
        let incompatible = [
            FinderDesktopEntry(name: first.name, position: first.position, isDirectDesktopItem: false),
            FinderDesktopEntry(name: first.name, position: first.position, isFolder: true),
            FinderDesktopEntry(name: first.name, position: first.position, nameExtension: "pdf"),
            FinderDesktopEntry(name: first.name, position: first.position, finderURL: "file:///tmp/other")
        ]
        for replacement in incompatible {
            do {
                _ = try session.retarget(zones: [resizedZone], observedItems: [replacement] + remainder,
                    finderItemCount: 6, failures: [])
                require(false, "Resize Reflow rejects changed captured Finder metadata")
            } catch FileOrganizationError.invalidResizeReflow { }
        }
        let ambiguous = FinderDesktopEntry(name: first.name.uppercased(), position: [900, 700])
        do {
            _ = try session.retarget(zones: [resizedZone], observedItems: observedMembers + [ambiguous],
                finderItemCount: 7, failures: [])
            require(false, "Resize Reflow rejects folded-name aliases before planning")
        } catch FileOrganizationError.invalidResizeReflow { }
        do {
            _ = try session.retarget(zones: [resizedZone], observedItems: observedMembers,
                finderItemCount: 6, failures: [], iconMetrics: FinderIconMetrics(iconSize: 0,
                    textSize: 12, labelsBelow: true, showsInfo: false, freeArrangement: true))
            require(false, "Resize Reflow rejects invalid observed metrics")
        } catch FileOrganizationError.invalidResizeReflow { }

        var deletedZoneWasRejected = false
        do {
            _ = try session.retarget(
                zones: [],
                observedItems: observedMembers,
                finderItemCount: 6,
                failures: []
            )
        } catch FileOrganizationError.invalidResizeReflow {
            deletedZoneWasRejected = true
        }
        require(deletedZoneWasRejected, "Resize Reflow rejects a deleted captured Zone")
    }

    @MainActor
    private static func testFileOrganizationSettings() {
        let suiteName = "DesktopZonesFileOrganizationSelfTest.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let unavailable = FileOrganizationSettings(
            defaults: defaults,
            availabilityOverride: false
        )
        unavailable.isEnabled = true
        require(!unavailable.isEnabled, "stable bundle cannot enable experimental integration")

        let preview = FileOrganizationSettings(
            defaults: defaults,
            availabilityOverride: true
        )
        require(!preview.isEnabled, "Preview Finder integration defaults off")
        require(!preview.groupByType, "Preview type grouping defaults off")
        preview.isEnabled = true
        require(preview.isEnabled, "Preview Finder integration opt-in persists")
        preview.groupByType = true
        require(preview.groupByType, "Preview type grouping preference persists")
    }

    @MainActor
    private static func withTemporaryLayoutAsync(_ body: @MainActor (URL) async throws -> Void) async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        try await body(directory.appendingPathComponent("layout.json"))
    }

    private static func withTemporaryLayout(_ body: (URL) throws -> Void) throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        try body(directory.appendingPathComponent("layout.json"))
    }

    @MainActor
    private static func testFinderWorkerDirectoryCleanup() throws {
        try withTemporaryLayout { url in
            let root = url.deletingLastPathComponent()
            let folder = root.appendingPathComponent("worker", isDirectory: true)
            let moved = root.appendingPathComponent("original", isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false,
                attributes: [.posixPermissions: 0o700])
            guard let owned = FinderWorkerDirectory(folder) else {
                require(false, "capture private worker directory")
                return
            }
            try Data("request".utf8).write(to: folder.appendingPathComponent("request.json"))
            try FileManager.default.moveItem(at: folder, to: moved)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false,
                attributes: [.posixPermissions: 0o700])
            let sentinel = folder.appendingPathComponent("request.json")
            try Data("replacement".utf8).write(to: sentinel)
            require(!owned.isCurrent() && !owned.cleanup(), "replaced worker directory must not be cleaned")
            require(FileManager.default.fileExists(atPath: sentinel.path), "replacement contents survive cleanup")
            guard let replacement = FinderWorkerDirectory(folder) else {
                require(false, "capture replacement directory")
                return
            }
            let extra = folder.appendingPathComponent("unrelated")
            try Data("keep".utf8).write(to: extra)
            require(!replacement.cleanup(), "unknown contents block recursive cleanup")
            require(FileManager.default.fileExists(atPath: extra.path), "unexpected worker contents survive")
            try FileManager.default.removeItem(at: extra)
            require(replacement.cleanup(), "empty owned worker directory can be removed")
        }
    }

    @MainActor
    private static func testFinderWorkerTransport() async throws {
        var authorized = false
        require(FinderWorker.isDrained, "no helper active before probe")
        let response = try await FinderWorker.run(.probe) {
            require(!FinderWorker.isDrained, "active helper excludes recovery")
            require(SingleInstanceGuard.acquire(identifier: FinderWorker.leaseIdentifier) == nil,
                "child itself holds the cross-process lease before authorization")
            authorized = true
        }
        if case .probe = response { require(authorized, "worker waits for authorization") }
        else { require(false, "worker probe response") }
        do {
            _ = try await FinderWorker.run(.probe) { throw CancellationError() }
            require(false, "denied worker authorization cannot succeed")
        } catch is CancellationError {}
        let subsequent = try await FinderWorker.run(.probe) {}
        if case .probe = subsequent {} else { require(false, "worker slot reusable after cancellation") }
        require(FinderWorker.isDrained, "helper lease released only after process exit")
    }

    @MainActor
    private static func testLateProcessExitObservation() async throws {
        try await withTemporaryLayoutAsync { url in
            let directory = url.deletingLastPathComponent()
            let worker = directory.appendingPathComponent("worker", isDirectory: true)
            try FileManager.default.createDirectory(at: worker, withIntermediateDirectories: false,
                attributes: [.posixPermissions: 0o700])
            guard let owned = FinderWorkerDirectory(worker) else {
                require(false, "owned late worker directory"); return
            }
            try ManagedStateFile.createExclusive(Data([1]), at: worker.appendingPathComponent("request.json"))
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/bin/sleep")
            process.arguments = ["0.2"]
            try process.run()
            var callbacks = 0
            FinderWorker.observeExit(process) {
                require(!process.isRunning, "exit observer only after child exit")
                callbacks += 1
                require(owned.cleanup(), "late worker identity cleanup without next run")
            }
            let deadline = ProcessInfo.processInfo.systemUptime + 5
            while callbacks == 0 && ProcessInfo.processInfo.systemUptime < deadline {
                try await Task.sleep(nanoseconds: 10_000_000)
            }
            require(callbacks == 1 && !ManagedStateFile.existsOrUncertain(worker),
                "late worker resources released exactly once")
        }
    }

    private static func testRoutineBackupRotation() throws {
        try withTemporaryLayout { url in
            let directory = url.deletingLastPathComponent()
            let prefix = "test-routine-"
            let validate: (Data) throws -> Void = { bytes in
                guard !bytes.isEmpty else { throw CocoaError(.fileReadCorruptFile) }
            }
            let historical = directory.appendingPathComponent("test-routine-historical.json")
            try ManagedStateFile.createExclusive(Data([99]), at: historical)
            for index in 0..<(RoutineBackupStore.slotCount + 3) {
                let bytes = Data([UInt8(index)])
                let stored = try RoutineBackupStore.save(bytes, directory: directory, prefix: prefix, validate: validate)
                let actual = try ManagedStateFile.read(stored)
                require(actual == bytes, "routine backup is verified after writing")
            }
            let entries = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
            require(entries.filter { $0.lastPathComponent.hasPrefix(prefix + "slot-") }.count == RoutineBackupStore.slotCount,
                "routine backup count remains bounded")
            let retained = try ManagedStateFile.read(historical)
            require(retained == Data([99]), "legacy backup is not deleted")
            let source = directory.appendingPathComponent("active.json")
            let payload = Data([42])
            try ManagedStateFile.createExclusive(payload, at: source)
            try RoutineBackupStore.archive(source, expected: payload, prefix: prefix, validate: validate)
            require(!ManagedStateFile.existsOrUncertain(source), "successful archive retires only the active endpoint")
            let files = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
            require(files.filter { $0.lastPathComponent.hasPrefix(prefix + "slot-") }.count == RoutineBackupStore.slotCount,
                "archive rotation remains bounded")
            let corrupt = directory.appendingPathComponent(prefix + "slot-0.json")
            try Data().write(to: corrupt)
            try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: 1)],
                ofItemAtPath: corrupt.path)
            _ = try RoutineBackupStore.save(Data([66]), directory: directory, prefix: prefix, validate: validate)
            let preservedCorrupt = try ManagedStateFile.read(corrupt)
            require(preservedCorrupt == Data(), "rotation preserves corrupt oldest slot and selects another")
            let target = directory.appendingPathComponent("foreign.json")
            try ManagedStateFile.createExclusive(Data([77]), at: target)
            let protected = directory.appendingPathComponent("protected-slot-0.json")
            try FileManager.default.createSymbolicLink(at: protected, withDestinationURL: target)
            do {
                _ = try RoutineBackupStore.save(Data([88]), directory: directory, prefix: "protected-", validate: validate)
                require(false, "rotation must refuse a symlink")
            } catch {
                let unchanged = try ManagedStateFile.read(target)
                require(unchanged == Data([77]), "rotation preserves the symlink destination")
            }
            let hardlinked = directory.appendingPathComponent("hardlink-slot-0.json")
            try FileManager.default.linkItem(at: target, to: hardlinked)
            do {
                _ = try RoutineBackupStore.save(Data([88]), directory: directory, prefix: "hardlink-", validate: validate)
                require(false, "rotation must refuse a hard-linked slot")
            } catch {
                let unchanged = try ManagedStateFile.read(target)
                require(unchanged == Data([77]), "rotation preserves the hard-link destination")
            }

            // Fill every slot, then replace the oldest with an independently
            // created file containing identical bytes during validation.
            let racePrefix = "race-"
            for index in 0..<RoutineBackupStore.slotCount {
                _ = try RoutineBackupStore.save(Data([UInt8(index + 1)]), directory: directory,
                    prefix: racePrefix, validate: validate)
            }
            let oldest = directory.appendingPathComponent(racePrefix + "slot-0.json")
            try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: 1)],
                ofItemAtPath: oldest.path)
            let independent = directory.appendingPathComponent("independent.json")
            try ManagedStateFile.createExclusive(Data([1]), at: independent)
            var replaced = false
            let saved = try RoutineBackupStore.save(Data([100]), directory: directory, prefix: racePrefix) { bytes in
                try validate(bytes)
                if bytes == Data([1]), !replaced {
                    replaced = true
                    try FileManager.default.removeItem(at: oldest)
                    try FileManager.default.moveItem(at: independent, to: oldest)
                }
            }
            require(replaced && saved != oldest, "rotation rejects changed slot identity even with identical bytes")
            let independentBytes = try ManagedStateFile.read(oldest)
            require(independentBytes == Data([1]), "independently replaced backup remains untouched")

            let activeLink = directory.appendingPathComponent("active-hardlink.json")
            try FileManager.default.linkItem(at: target, to: activeLink)
            do {
                try RoutineBackupStore.archive(activeLink, expected: Data([77]), prefix: "archive-link-", validate: validate)
                require(false, "archive refuses multiply linked active state")
            } catch {
                require(ManagedStateFile.existsOrUncertain(activeLink), "active alias retained on rejection")
                require(!ManagedStateFile.existsOrUncertain(directory.appendingPathComponent("archive-link-slot-0.json")),
                    "rejected active alias creates no routine archive")
            }
        }
    }

    private static func testAXTimeBudget() {
        require(QuickHidePolicy.remainingAXTimeout(deadline: 1.2, now: 1) == 0.08,
            "AX query uses per-call cap")
        let remaining = QuickHidePolicy.remainingAXTimeout(deadline: 1.03, now: 1)
        require(remaining.map { abs($0 - 0.03) < 0.0001 } == true, "AX query uses remaining budget")
        require(QuickHidePolicy.remainingAXTimeout(deadline: 1, now: 1) == nil &&
            QuickHidePolicy.remainingAXTimeout(deadline: 1, now: 2) == nil &&
            QuickHidePolicy.remainingAXTimeout(deadline: .infinity, now: 1) == nil &&
            QuickHidePolicy.remainingAXTimeout(deadline: 2, now: .nan) == nil,
            "AX query refuses expired or invalid budgets")
    }

    private static func testBoundedLoginProcess() async throws {
        let ok = try await BoundedLoginProcess.run(executable: URL(fileURLWithPath: "/usr/bin/true"),
            arguments: [], timeout: 5)
        require(ok == 0, "bounded child normal exit")
        let failed = try await BoundedLoginProcess.run(executable: URL(fileURLWithPath: "/bin/sh"),
            arguments: ["-c", "exit 7"], timeout: 5)
        require(failed == 7, "bounded child preserves exit status")
        let start = ProcessInfo.processInfo.systemUptime
        do {
            _ = try await BoundedLoginProcess.run(executable: URL(fileURLWithPath: "/bin/sleep"),
                arguments: ["30"], timeout: 0.1)
            require(false, "long-running child must time out")
        } catch BoundedLoginProcess.Failure.timedOut {
            require(ProcessInfo.processInfo.systemUptime - start < 5, "child timeout is bounded")
        }
        do {
            _ = try await BoundedLoginProcess.run(executable: URL(fileURLWithPath: "/usr/bin/true"),
                arguments: [], timeout: .nan)
            require(false, "invalid deadline refused")
        } catch BoundedLoginProcess.Failure.invalidTimeout {}
    }

    private static func require(_ condition: @autoclosure () -> Bool, _ name: String) {
        guard condition() else {
            FileHandle.standardError.write(Data("Self-test failed: \(name)\n".utf8))
            exit(1)
        }
    }
}
