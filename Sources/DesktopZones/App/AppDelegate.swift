import AppKit
import UniformTypeIdentifiers
import ApplicationServices
import Darwin

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var store: LayoutStore?
    private var overlayCoordinator: OverlayCoordinator?
    private var menuBarManager: MenuBarManager?
    private var appearanceStore: AppearanceStore?
    private var appearancePanelController: AppearancePanelController?
    private var fileOrganizationSettings: FileOrganizationSettings?
    private var fileOrganizationController: FileOrganizationController?
    private var singleInstanceGuard: SingleInstanceGuard?
    private var quickHide: QuickHideController?
    private let quickHotKey = QuickHideHotKey()
    private let general = GeneralSettings()
    private let nativeHideJournal = NativeHideJournalStore()
    private let desktopWatcher = DesktopDirectoryWatcher()
    private let dragObserver = DesktopDragObserver()
    private var autoSortError: String?
    private var autoOrganizationStartGeneration: UInt64 = 0
    private var dropQueued = false
    private var dropPreparationActive = false
    private var dropPreparationTask: Task<Void, Never>?
    private var dropGeneration: UInt64 = 0
    private var deferredDrop: (@MainActor () -> Void)?
    private let profiles = LayoutProfileStore()
    private var automaticProfileReadActive = false
    private var manualProfileCommandActive = false
    private var lastTopology: LayoutTopology?
    private var autoProfilesEnabled = false
    private var multiDisplayFinderEnabled = false
    private let loginItemManager = LoginItemManager()
    private lazy var loginItemAvailable = Bundle.main.object(
        forInfoDictionaryKey: "DesktopZonesDisableLaunchAtLogin"
    ) as? Bool != true
    private var workspaceObservers: [NSObjectProtocol] = []
    private var applicationObservers: [NSObjectProtocol] = []
    private var delayedRefresh: DispatchWorkItem?
    private var refreshGeneration = 0
    private var visibility = SessionVisibilityState()
    private var acceptanceInProgress = false
    private var terminationApproved = false
    private var discardUnsavedLayoutOnExit = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        guard let instanceGuard = SingleInstanceGuard.acquire(
            identifier: "com.steven.DesktopZones"
        ) else {
            if Self.acceptanceCommand(arguments: ProcessInfo.processInfo.arguments) != nil {
                FileHandle.standardError.write(Data("BLOCKED: another Desktop Zones instance is running\n".utf8))
                Darwin.exit(2)
            }
            NSApp.terminate(nil)
            return
        }
        singleInstanceGuard = instanceGuard
        guard FinderWorker.isDrained else {
            if Self.acceptanceCommand(arguments: ProcessInfo.processInfo.arguments) != nil {
                FileHandle.standardError.write(Data("BLOCKED: previous Finder helper is still active\n".utf8))
            } else {
                let alert = NSAlert()
                alert.messageText = L10n.text("A previous Finder operation is still finishing.")
                alert.informativeText = L10n.text("Desktop Zones did not open or modify recovery data. Reopen after the previous operation exits.")
                alert.runModal()
            }
            Darwin.exit(2)
        }
        NSApp.setActivationPolicy(.accessory)

        let viewport = DisplayIdentity.primary?.frame.size ?? CGSize(width: 1440, height: 900)
        let acceptance = Self.acceptanceCommand(arguments: ProcessInfo.processInfo.arguments)
        let store = LayoutStore(viewport: viewport, readOnly: acceptance != nil)
        let fileOrganizationSettings = FileOrganizationSettings()
        self.store = store
        self.fileOrganizationSettings = fileOrganizationSettings
        if runPreviewAcceptanceCommand(settings: fileOrganizationSettings) {
            return
        }

        let appearanceStore = AppearanceStore()
        let overlayCoordinator = OverlayCoordinator(
            store: store,
            appearance: appearanceStore.settings
        )
        let appearancePanelController = AppearancePanelController(store: appearanceStore)
        let fileOrganizationController = fileOrganizationSettings.isAvailable
            ? FileOrganizationController(settings: fileOrganizationSettings)
            : nil
        let menuBarManager = MenuBarManager(
            target: self,
            fileOrganizationAvailable: fileOrganizationSettings.isAvailable
        )

        overlayCoordinator.onPanelVisibilityChanged = { [weak self, weak menuBarManager] hidden in
            self?.cancelDeferredOrganization()
            menuBarManager?.update(panelsHidden: hidden)
        }
        overlayCoordinator.onModeChanged = { [weak self, weak menuBarManager] mode in
            self?.cancelDeferredOrganization()
            menuBarManager?.update(mode: mode)
            self?.refreshMenuState()
        }
        menuBarManager.onMenuWillOpen = { [weak self] in
            guard let self else { return }
            self.quickHide?.revalidateGesturePermission()
            self.dragObserver.revalidatePermission()
            self.refreshMenuState()
        }
        appearanceStore.onChange = { [weak overlayCoordinator] settings in
            overlayCoordinator?.updateAppearance(settings)
        }
        fileOrganizationController?.onStateChanged = { [weak self] in
            guard let self else { return }
            self.cancelDeferredOrganization(invalidateOperation: false)
            self.organizationActivityChanged()
        }
        fileOrganizationController?.onBackgroundActivityChanged = { [weak self] in
            self?.organizationActivityChanged()
        }
        fileOrganizationController?.onBeginResizeReflow = { [weak overlayCoordinator] in
            overlayCoordinator?.setMode(.editing)
        }

        let quickHide = QuickHideController()
        quickHide.fallback = general.fallback
        quickHide.onGestureUnavailable = { [weak self] in self?.refreshMenuState() }
        quickHide.canHide = { [weak self, weak overlayCoordinator] in
            guard let self else { return false }
            guard let topology = DisplayIdentity.topology, overlayCoordinator?.matchesTopology(topology) == true else { return false }
            return self.canStartManualCommand && !self.nativeHideJournal.hasPending &&
                !self.dragObserver.hasConfirmedDrag && self.fileOrganizationController?.isBusy != true &&
                overlayCoordinator?.mode == .locked && overlayCoordinator?.isSessionVisible == true && NSApp.modalWindow == nil
        }
        quickHide.onVisibilityChanged = { [weak self, weak overlayCoordinator, weak menuBarManager] hidden in
            self?.cancelDeferredOrganization()
            // Preserve a user's independent panel-only toggle.
            overlayCoordinator?.setDesktopCovered(hidden)
            menuBarManager?.update(quickHidden: hidden)
            if !hidden { self?.reconsiderAutomaticProfile() }
        }
        self.quickHide = quickHide
        quickHide.restoreGesturePreference()
        quickHotKey.onPressed = { [weak self] in
            guard let self, NSApp.modalWindow == nil else { return }
            self.toggleQuickHide()
        }
        if general.shortcutEnabled, !quickHotKey.start(shortcut: general.shortcut) { general.shortcutEnabled = false }
        self.overlayCoordinator = overlayCoordinator
        self.menuBarManager = menuBarManager
        self.appearanceStore = appearanceStore
        self.appearancePanelController = appearancePanelController
        self.fileOrganizationController = fileOrganizationController

        overlayCoordinator.canMutateLayout = { [weak self] in
            guard let self else { return false }
            return self.canStartManualCommand &&
                self.fileOrganizationController?.hasPendingRecovery != true
        }
        overlayCoordinator.onDropFiles = { [weak self] id, urls in self?.acceptDrop(id: id, urls: urls) ?? false }
        overlayCoordinator.canAcceptDrop = { [weak self] id, urls in self?.dropContext(id: id, urls: urls) != nil }
        fileOrganizationController?.currentZones = { [weak self] in
            guard let self, NSApp.modalWindow == nil, self.store?.confirmPersistedLayout() == true else { return nil }
            return self.currentOrganizationZones()
        }
        fileOrganizationController?.currentTopology = { [weak self] in
            guard self?.visibility.visible == true, self?.overlayCoordinator?.isSessionVisible == true else { return nil }
            return DisplayIdentity.topology
        }
        fileOrganizationController?.canRecover = { [weak self] in self?.recoveryAvailable == true }
        desktopWatcher.canSchedule = { [weak self] in self?.canScheduleAutoOrganization == true }
        desktopWatcher.onChange = { [weak self] in self?.handleDesktopDirectoryChange() }
        desktopWatcher.onInvalidated = { [weak self] in
            // A failed watcher owns only its automatic transaction, not
            // a manual Arrange, Undo, recovery or native-drag publication.
            self?.fileOrganizationController?.cancelAutomaticOrganization()
            self?.autoSortError = L10n.text("Desktop folder changed or became inaccessible.")
            self?.refreshMenuState()
        }
        dragObserver.canObserve = { [weak self] in self?.canTrackNativeDrag == true }
        dragObserver.onBeginDesktopDrag = { [weak self] in await self?.beginNativeDrag() }
        dragObserver.onDesktopDrag = { [weak self] baseline, evidence in await self?.synchronizeNativeDrag(baseline, evidence: evidence) }
        dragObserver.onInvalidated = { [weak self] in self?.organizationActivityChanged() }
        dragObserver.onGestureEnded = { [weak self] in self?.organizationActivityChanged() }
        lastTopology = DisplayIdentity.topology
        observeLifecycle()
        refreshMenuState()
    }

    func applicationWillTerminate(_ notification: Notification) {
        fileOrganizationController?.invalidateOperationContext()
        desktopWatcher.stop()
        dragObserver.stop()
        quickHotKey.stop()
        quickHide?.stop()
        // The termination delegate already flushed the layout. Never retry
        // a save after the user explicitly chose Quit Without Saving.
        if discardUnsavedLayoutOnExit { store?.discardScheduledSave() }
        else if !terminationApproved { overlayCoordinator?.saveNow() }
        removeObservers()
    }

    private var manualCommandContextAvailable: Bool {
        ManualCommandPolicy.canStart(visible: visibility.visible, dropQueued: dropQueued,
            modal: NSApp.modalWindow != nil, finderActive: fileOrganizationController?.isPerformingOperation == true,
            loginUpdating: loginItemManager.isUpdating)
    }

    private var canStartManualCommand: Bool {
        manualCommandContextAvailable && store?.isReplacing != true
    }

    private func manualConsentIsCurrent(_ generation: UInt64, duringLayoutReplacement: Bool = false) -> Bool {
        ManualCommandPolicy.consentStillCurrent(captured: generation, current: dropGeneration,
            allowed: duringLayoutReplacement ? manualCommandContextAvailable : canStartManualCommand)
    }

    @objc func togglePanelsHidden() {
        guard canStartManualCommand, let coordinator = overlayCoordinator, coordinator.mode == .locked else { return }
        // The visibility callback invalidates background work after an accepted change.
        coordinator.setPanelsHidden(!coordinator.panelsHidden)
    }

    // Multi-display coordinates are implemented but deliberately opt-in.
    private func currentOrganizationZones() -> [Zone]? {
        guard visibility.visible, !nativeHideJournal.hasPending, overlayCoordinator?.isSessionVisible == true,
              let topology = DisplayIdentity.topology, overlayCoordinator?.matchesTopology(topology) == true,
              let store, !store.writesBlocked, !store.isReplacing,
              overlayCoordinator?.mode != .locked || overlayCoordinator?.presentationBudgetExceeded != true,
              topology.screens.count == 1 || multiDisplayFinderEnabled else { return nil }
        let zones = topology.screens.flatMap { store.zones(on: $0.id) }
        return FinderCoordinateMapper.map(zones: zones, topology: topology)
    }

    @objc func toggleMultiDisplayFinder() {
        defer { reconsiderAutomaticProfile() }
        guard canStartManualCommand else { return }
        cancelDeferredOrganization()
        let generation = dropGeneration
        if multiDisplayFinderEnabled {
            multiDisplayFinderEnabled = false
        } else {
            let alert = NSAlert()
            alert.messageText = L10n.text("Enable experimental multi-display Finder organization?")
            alert.informativeText = L10n.text("Coordinate mapping has not yet been verified on real multi-monitor hardware. The app changes icon positions only, verifies results and keeps undo snapshots. Keep Stacks off and Sort By None. This option resets when you quit.")
            alert.addButton(withTitle: L10n.text("Enable for This Session"))
            alert.addButton(withTitle: L10n.text("Cancel"))
            guard alert.runModal() == .alertFirstButtonReturn, canStartManualCommand,
                  dropGeneration == generation else { return }
            multiDisplayFinderEnabled = true
        }
        refreshMenuState()
    }

    private func organizationZones(showAlert: Bool = true) -> [Zone]? {
        defer { reconsiderAutomaticProfile() }
        guard canStartManualCommand else { return nil }
        cancelDeferredOrganization()
        quickHide?.restore()
        guard let zones = currentOrganizationZones() else {
            if showAlert {
                let alert = NSAlert()
                alert.messageText = L10n.text("Finder organization is unavailable for this layout.")
                alert.informativeText = nativeHideJournal.hasPending
                    ? L10n.text("Review the Native Hide recovery journal before hiding the desktop.")
                    : L10n.text("Use one display, or explicitly enable experimental multi-display Finder organization. Every zone must have a valid visible area.")
                alert.runModal()
            }
            return nil
        }
        return zones
    }

    @objc func toggleQuickHide() {
        guard let quickHide, quickHide.isHidden || canStartManualCommand else { return }
        Task { @MainActor [weak self, weak quickHide] in
            guard let self, let quickHide else { return }
            defer { self.reconsiderAutomaticProfile() }
            guard quickHide.isHidden || self.canStartManualCommand else { return }
            if !(await quickHide.toggle()) { self.showQuickHideFailure(quickHide) }
        }
    }

    private func showQuickHideFailure(_ quickHide: QuickHideController) {
        do {
            guard canStartManualCommand else { return }
            cancelDeferredOrganization()
            overlayCoordinator?.cancelEditInteractions()
            let alert = NSAlert()
            alert.messageText = L10n.text("Quick Hide unavailable")
            switch quickHide.lastFailure {
            case .unavailable:
                alert.informativeText = nativeHideJournal.hasPending
                    ? L10n.text("Review the Native Hide recovery journal before hiding the desktop.")
                    : L10n.text("Lock the layout and finish any active Finder operation before hiding the desktop.")
            case .displayChanged:
                alert.informativeText = L10n.text("The display configuration changed or is unavailable. Try again after displays settle.")
            case .rasterBudget:
                alert.informativeText = L10n.text("The display configuration exceeds the wallpaper snapshot budget.")
            case .wallpaperUnavailable, nil:
                alert.informativeText = L10n.text("Lock the layout and use readable static wallpaper on every display, or enable the optional solid-color fallback in General Settings. Dynamic wallpaper cannot be reproduced by this cover method.")
            }
            alert.runModal()
        }
    }

    @objc func toggleQuickHideHotKey() {
        defer { reconsiderAutomaticProfile() }
        guard canStartManualCommand else { return }
        cancelDeferredOrganization()
        overlayCoordinator?.cancelEditInteractions()
        if quickHotKey.enabled {
            quickHotKey.stop()
            general.shortcutEnabled = false
        } else if quickHotKey.start(shortcut: general.shortcut) {
            general.shortcutEnabled = true
        } else {
            general.shortcutEnabled = false
            let alert = NSAlert()
            alert.messageText = L10n.text("Could not register ") + general.shortcut.displayName
            alert.informativeText = L10n.text("The shortcut may already be used by another app. Menu and double-click controls remain available.")
            alert.runModal()
        }
        refreshMenuState()
    }

    @objc func toggleQuickHideGesture() {
        defer { reconsiderAutomaticProfile() }
        guard canStartManualCommand else { return }
        cancelDeferredOrganization()
        overlayCoordinator?.cancelEditInteractions()
        let requested = quickHide?.gestureEnabled != true
        quickHide?.toggleGesture()
        if requested, quickHide?.gestureEnabled != true {
            let alert = NSAlert()
            alert.messageText = L10n.text("Grant Accessibility access and enable again.")
            alert.runModal()
        }
        refreshMenuState()
    }

    @objc func editLayout() {
        guard canStartManualCommand else { return }
        quickHide?.restore()
        overlayCoordinator?.setMode(.editing)
    }

    @objc func lockLayout() {
        guard canStartManualCommand else { return }
        overlayCoordinator?.setMode(.locked)
        if fileOrganizationController?.hasPendingResizeReflow != true { handleTopologyChange() }
        guard fileOrganizationController?.hasPendingResizeReflow == true,
              let zones = organizationZones() else { return }
        fileOrganizationController?.completeResizeReflow(zones: zones)
    }

    private var canStartAddZone: Bool {
        canStartManualCommand && fileOrganizationController?.hasPendingRecovery != true
    }

    @objc func addZone() {
        guard canStartAddZone else { return }
        cancelDeferredOrganization()
        overlayCoordinator?.addZone()
    }

    @objc func addZoneOnDisplay(_ sender: NSMenuItem) {
        guard canStartAddZone, let id = sender.representedObject as? String else { return }
        cancelDeferredOrganization()
        overlayCoordinator?.addZone(on: id)
    }

    @objc func resetLayout() {
        defer { reconsiderAutomaticProfile() }
        guard canStartManualCommand, fileOrganizationController?.isBusy != true,
              fileOrganizationController?.hasPendingRecovery != true else { return }
        cancelDeferredOrganization()
        quickHide?.restore()
        overlayCoordinator?.cancelEditInteractions()
        let generation = dropGeneration
        let alert = NSAlert()
        let layoutBaseline = store?.zones
        let topology = DisplayIdentity.topology
        alert.messageText = L10n.text("Reset all zone layouts?")
        alert.informativeText = L10n.text("This also removes zones belonging to disconnected displays. Files remain unchanged.")
        alert.addButton(withTitle: L10n.text("Reset"))
        alert.addButton(withTitle: L10n.text("Cancel"))
        guard alert.runModal() == .alertFirstButtonReturn, manualConsentIsCurrent(generation),
              fileOrganizationController?.isBusy != true, fileOrganizationController?.hasPendingRecovery != true,
              store?.zones == layoutBaseline, DisplayIdentity.topology == topology else { return }
        cancelDeferredOrganization()
        overlayCoordinator?.cancelEditInteractions()
        guard let store else { return }
        let token = dropGeneration
        Task { @MainActor [weak self] in
            guard let self else { return }
            defer { self.reconsiderAutomaticProfile(); self.refreshMenuState() }
            do {
                try await store.reset {
                    guard self.manualConsentIsCurrent(token, duringLayoutReplacement: true), DisplayIdentity.topology == topology,
                          self.fileOrganizationController?.isBusy != true,
                          self.fileOrganizationController?.hasPendingRecovery != true,
                          store.zones == layoutBaseline else { throw CancellationError() }
                }
                self.overlayCoordinator?.refreshScreen()
                self.markExplicitLayoutChange(for: topology)
            } catch { self.reportLayoutOperationFailure(error) }
        }
    }

    private var profileCommandAvailable: Bool {
        canStartManualCommand && !manualProfileCommandActive && !automaticProfileReadActive &&
            !profiles.isWriting && store?.writesBlocked == false &&
            fileOrganizationController?.isBusy != true
    }

    @objc func saveLayoutProfile() { startProfileCommand(save: true) }

    @objc func restoreLayoutProfile() { startProfileCommand(save: false) }

    private func startProfileCommand(save: Bool) {
        guard profileCommandAvailable, let store, let topology = DisplayIdentity.topology else { return }
        manualProfileCommandActive = true
        cancelDeferredOrganization()
        if !save { quickHide?.restore() }
        overlayCoordinator?.cancelEditInteractions()
        let generation = dropGeneration
        let layoutBaseline = store.zones
        refreshMenuState()
        Task { @MainActor [weak self] in
            guard let self else { return }
            defer {
                self.manualProfileCommandActive = false
                self.refreshMenuState()
                self.reconsiderAutomaticProfile()
            }
            do {
                let profileBaseline = try await self.profiles.captureBaselineAsync()
                guard self.manualConsentIsCurrent(generation), DisplayIdentity.topology == topology,
                      self.fileOrganizationController?.isBusy != true, !store.writesBlocked,
                      store.zones == layoutBaseline else { throw CancellationError() }
                try self.profiles.requireBaseline(profileBaseline)
                if save {
                    await self.confirmProfileSave(store: store, topology: topology, generation: generation,
                        layoutBaseline: layoutBaseline, profileBaseline: profileBaseline)
                } else {
                    try await self.confirmProfileRestoreOrRemoval(store: store, topology: topology, generation: generation,
                        layoutBaseline: layoutBaseline, profileBaseline: profileBaseline)
                }
            } catch { self.reportLayoutOperationFailure(error) }
        }
    }

    private func confirmProfileSave(store: LayoutStore, topology: LayoutTopology, generation: UInt64,
                                    layoutBaseline: [Zone], profileBaseline: LayoutProfileStore.Baseline) async {
        let alert = NSAlert()
        alert.messageText = L10n.text("Save profile for connected displays")
        alert.informativeText = L10n.text("An existing profile with the same name and display configuration is replaced. Other displays remain independent.")
        let field = NSTextField(string: "")
        field.placeholderString = L10n.text("Profile name")
        let automatic = NSButton(checkboxWithTitle: L10n.text("Default profile for this display configuration"), target: nil, action: nil)
        let stack = NSStackView(views: [field, automatic])
        stack.orientation = .vertical
        field.widthAnchor.constraint(equalToConstant: 300).isActive = true
        stack.frame = NSRect(origin: .zero, size: stack.fittingSize)
        alert.accessoryView = stack
        alert.addButton(withTitle: L10n.text("Save"))
        alert.addButton(withTitle: L10n.text("Cancel"))
        guard alert.runModal() == .alertFirstButtonReturn, manualConsentIsCurrent(generation),
              DisplayIdentity.topology == topology, fileOrganizationController?.isBusy != true,
              store.zones == layoutBaseline, store.confirmDiskBaseline() else { return }
        let name = field.stringValue
        let isAutomatic = automatic.state == .on
        do {
            try await self.profiles.save(name: name, topology: topology, zones: layoutBaseline,
                automatic: isAutomatic, expected: profileBaseline) {
                guard self.manualConsentIsCurrent(generation), DisplayIdentity.topology == topology,
                      self.fileOrganizationController?.isBusy != true, store.zones == layoutBaseline,
                      store.confirmDiskBaseline() else { throw CancellationError() }
            }
        } catch is CancellationError {
            NSLog("Desktop Zones canceled profile save because the confirmed context changed.")
        } catch {
            if self.visibility.visible, NSApp.modalWindow == nil { NSAlert(error: error).runModal() }
            else { NSLog("Desktop Zones profile save failed: %@", error.localizedDescription) }
        }
    }

    private func confirmProfileRestoreOrRemoval(store: LayoutStore, topology: LayoutTopology, generation: UInt64,
                                                layoutBaseline: [Zone], profileBaseline: LayoutProfileStore.Baseline) async throws {
        let available = try profiles.matching(topology, baseline: profileBaseline)
        guard !available.isEmpty else {
            let alert = NSAlert()
            alert.messageText = L10n.text("No profile saved for this display configuration.")
            alert.runModal()
            return
        }
        let alert = NSAlert()
        alert.messageText = L10n.text("Restore or remove layout profile")
        alert.informativeText = L10n.text("Restoring replaces the zones on connected displays and creates a backup. Disconnected-display zones remain stored.")
        let choices = NSPopUpButton(frame: NSRect(x: 0, y: 0, width: 300, height: 26), pullsDown: false)
        for (index, profile) in available.enumerated() { choices.addItem(withTitle: "\(index + 1). \(profile.name)") }
        alert.accessoryView = choices
        alert.addButton(withTitle: L10n.text("Restore"))
        alert.addButton(withTitle: L10n.text("Cancel"))
        alert.addButton(withTitle: L10n.text("Remove Profile"))
        let choice = alert.runModal()
        guard manualConsentIsCurrent(generation), available.indices.contains(choices.indexOfSelectedItem),
              DisplayIdentity.topology == topology else { return }
        let profile = available[choices.indexOfSelectedItem]
        if choice == .alertFirstButtonReturn {
            guard fileOrganizationController?.isBusy != true, fileOrganizationController?.hasPendingRecovery != true,
                  visibility.visible, !dropQueued, store.zones == layoutBaseline else { return }
            try profiles.requireBaseline(profileBaseline)
            cancelDeferredOrganization()
            overlayCoordinator?.cancelEditInteractions()
            let token = dropGeneration
            do {
                try await store.restoreProfile(profile, topology: topology) {
                    guard self.manualConsentIsCurrent(token, duringLayoutReplacement: true), DisplayIdentity.topology == topology,
                          self.fileOrganizationController?.isBusy != true,
                          self.fileOrganizationController?.hasPendingRecovery != true,
                          store.zones == layoutBaseline else { throw CancellationError() }
                    try self.profiles.requireBaseline(profileBaseline)
                }
                self.overlayCoordinator?.refreshScreen()
                self.markExplicitLayoutChange(for: topology)
            } catch { self.reportLayoutOperationFailure(error) }
        } else if choice == .alertThirdButtonReturn {
            let confirm = NSAlert()
            confirm.messageText = L10n.text("Remove saved profile?")
            confirm.addButton(withTitle: L10n.text("Remove"))
            confirm.addButton(withTitle: L10n.text("Cancel"))
            if confirm.runModal() == .alertFirstButtonReturn, manualConsentIsCurrent(generation),
               DisplayIdentity.topology == topology {
                do {
                    try await self.profiles.remove(id: profile.id, expected: profile, expectedCatalog: profileBaseline) {
                        guard self.manualConsentIsCurrent(generation), DisplayIdentity.topology == topology,
                              self.fileOrganizationController?.isBusy != true else { throw CancellationError() }
                    }
                } catch is CancellationError {
                    NSLog("Desktop Zones canceled profile removal because the confirmed context changed.")
                } catch {
                    if self.visibility.visible, NSApp.modalWindow == nil { NSAlert(error: error).runModal() }
                    else { NSLog("Desktop Zones profile removal failed: %@", error.localizedDescription) }
                }
            }
        }
    }

    @objc func toggleAutomaticProfiles() {
        guard canStartManualCommand else { return }
        cancelDeferredOrganization()
        autoProfilesEnabled.toggle()
        lastTopology = DisplayIdentity.topology
        refreshMenuState()
    }

    private var automaticProfileContextAvailable: Bool {
        autoProfilesEnabled && !manualProfileCommandActive && !profiles.isWriting && store?.isReplacing != true && AutomaticProfilePolicy.canRestore(
            manualAllowed: canStartManualCommand, locked: overlayCoordinator?.mode == .locked,
            sessionVisible: overlayCoordinator?.isSessionVisible == true,
            finderBusy: fileOrganizationController?.isBusy,
            recoveryPending: fileOrganizationController?.hasPendingRecovery,
            quickHidden: quickHide?.isHidden == true, dragTracking: dragObserver.isTracking)
    }

    /// A successful explicit reset/import/profile restore takes precedence
    /// over a deferred automatic restore for that same display topology.
    private func markExplicitLayoutChange(for topology: LayoutTopology?) {
        guard let topology, DisplayIdentity.topology == topology,
              overlayCoordinator?.matchesTopology(topology) == true else { return }
        lastTopology = topology
    }

    private func reconsiderAutomaticProfile() {
        guard !automaticProfileReadActive, automaticProfileContextAvailable,
              let topology = DisplayIdentity.topology, topology != lastTopology else { return }
        scheduleOverlayRefresh(after: 0.25)
    }

    private func handleTopologyChange() {
        guard let topology = DisplayIdentity.topology else { return }
        guard autoProfilesEnabled else { lastTopology = topology; return }
        guard !automaticProfileReadActive, topology != lastTopology, automaticProfileContextAvailable,
              overlayCoordinator?.matchesTopology(topology) == true,
              let store else { return }
        cancelDeferredOrganization()
        let token = dropGeneration
        let original = store.zones
        automaticProfileReadActive = true
        Task { @MainActor [weak self] in
            guard let self else { return }
            defer {
                self.automaticProfileReadActive = false
                self.refreshMenuState()
                if AutomaticProfilePolicy.shouldReconsiderAfterRead(
                    topologyChanged: DisplayIdentity.topology != topology,
                    generationChanged: self.dropGeneration != token) {
                    self.reconsiderAutomaticProfile()
                }
            }
            do {
                let baseline = try await self.profiles.captureBaselineAsync()
                guard self.manualConsentIsCurrent(token), self.automaticProfileContextAvailable,
                      DisplayIdentity.topology == topology,
                      self.overlayCoordinator?.matchesTopology(topology) == true,
                      store.zones == original else { throw CancellationError() }
                try self.profiles.requireBaseline(baseline)
                guard let profile = try self.profiles.automatic(for: topology, baseline: baseline) else {
                    self.lastTopology = topology
                    return
                }
                try await store.restoreProfile(profile, topology: topology) {
                    guard self.manualConsentIsCurrent(token, duringLayoutReplacement: true),
                          self.autoProfilesEnabled, !self.profiles.isWriting,
                          DisplayIdentity.topology == topology, self.overlayCoordinator?.matchesTopology(topology) == true,
                          AutomaticProfilePolicy.canRestore(manualAllowed: self.manualCommandContextAvailable,
                              locked: self.overlayCoordinator?.mode == .locked,
                              sessionVisible: self.overlayCoordinator?.isSessionVisible == true,
                              finderBusy: self.fileOrganizationController?.isBusy,
                              recoveryPending: self.fileOrganizationController?.hasPendingRecovery,
                              quickHidden: self.quickHide?.isHidden == true, dragTracking: self.dragObserver.isTracking),
                          store.zones == original else { throw CancellationError() }
                    try self.profiles.requireBaseline(baseline)
                }
                self.overlayCoordinator?.refreshScreen()
                self.lastTopology = topology
            } catch is CancellationError {
                NSLog("Desktop Zones automatic profile context changed before publication.")
            } catch {
                guard self.dropGeneration == token, self.autoProfilesEnabled,
                      DisplayIdentity.topology == topology else { return }
                self.autoProfilesEnabled = false
                self.reportLayoutOperationFailure(error)
            }
        }
    }

    private func reportLayoutOperationFailure(_ error: Error) {
        NSLog("Desktop Zones layout operation did not complete: %@", error.localizedDescription)
        if !(error is CancellationError), visibility.visible, NSApp.modalWindow == nil {
            NSAlert(error: error).runModal()
        }
    }

    @objc func exportLayout() {
        defer { reconsiderAutomaticProfile() }
        guard canStartManualCommand, let store, !store.isExporting else { return }
        cancelDeferredOrganization()
        overlayCoordinator?.cancelEditInteractions()
        let generation = dropGeneration
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "DesktopZones-layout.json"
        guard panel.runModal() == .OK, manualConsentIsCurrent(generation), let url = panel.url else { return }
        Task { @MainActor [weak self] in
            guard let self else { return }
            defer { self.reconsiderAutomaticProfile(); self.refreshMenuState() }
            do {
                let baseline = try store.captureExportBaseline(to: url)
                if baseline.replacesExisting {
                    let confirmation = NSAlert()
                    confirmation.messageText = L10n.text("Replace the selected export file?")
                    confirmation.informativeText = url.lastPathComponent
                    confirmation.addButton(withTitle: L10n.text("Save"))
                    confirmation.addButton(withTitle: L10n.text("Cancel"))
                    guard confirmation.runModal() == .alertFirstButtonReturn,
                          self.manualConsentIsCurrent(generation) else { return }
                }
                try await store.exportLayout(to: url, expected: baseline) {
                    guard self.manualConsentIsCurrent(generation) else { throw CancellationError() }
                }
            } catch { self.reportLayoutOperationFailure(error) }
        }
    }

    @objc func importLayout() {
        defer { reconsiderAutomaticProfile() }
        guard canStartManualCommand, fileOrganizationController?.isBusy != true,
              fileOrganizationController?.hasPendingRecovery != true else { return }
        cancelDeferredOrganization()
        quickHide?.restore()
        guard let store else { return }
        overlayCoordinator?.cancelEditInteractions()
        let generation = dropGeneration
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        guard panel.runModal() == .OK, manualConsentIsCurrent(generation), let url = panel.url else { return }
        guard !store.isReadingImport else { return }
        let layoutBaseline = store.zones
        let topology = DisplayIdentity.topology
        Task { @MainActor [weak self] in
            guard let self else { return }
            defer { self.reconsiderAutomaticProfile(); self.refreshMenuState() }
            do {
                let input = try await store.readImportData(from: url)
                guard self.manualConsentIsCurrent(generation), store.zones == layoutBaseline,
                      DisplayIdentity.topology == topology else { return }
                let confirmation = NSAlert()
                confirmation.messageText = L10n.text("Replace the current zone layout?")
                confirmation.informativeText = L10n.text("A backup of the current layout is saved before importing. Files remain unchanged.")
                confirmation.addButton(withTitle: L10n.text("Import"))
                confirmation.addButton(withTitle: L10n.text("Cancel"))
                guard confirmation.runModal() == .alertFirstButtonReturn, self.manualConsentIsCurrent(generation),
                      self.fileOrganizationController?.isBusy != true, self.fileOrganizationController?.hasPendingRecovery != true,
                      store.zones == layoutBaseline, DisplayIdentity.topology == topology else { return }
                self.cancelDeferredOrganization()
                self.overlayCoordinator?.cancelEditInteractions()
                let token = self.dropGeneration
                try await store.importLayout(from: url, expected: input) {
                    guard self.manualConsentIsCurrent(token, duringLayoutReplacement: true), DisplayIdentity.topology == topology,
                          self.fileOrganizationController?.isBusy != true,
                          self.fileOrganizationController?.hasPendingRecovery != true,
                          store.zones == layoutBaseline else { throw CancellationError() }
                }
                self.overlayCoordinator?.refreshScreen()
                self.markExplicitLayoutChange(for: topology)
            } catch { self.reportLayoutOperationFailure(error) }
        }
    }

    /// Manual journal review only. Never write a Finder or WindowManager
    /// preference from this path, even if the hidden endpoint matches.
    @objc func reviewNativeHideJournal() {
        defer { reconsiderAutomaticProfile() }
        guard canStartManualCommand else { return }
        cancelDeferredOrganization()
        quickHide?.restore()
        defer { refreshMenuState() }
        do {
            guard let pending = try nativeHideJournal.read() else { return }
            let observed = NativeHidePreferenceSnapshot.readForDiagnostics()
            let decision = pending.intent.recoveryDecision(observed: observed)
            let alert = NSAlert()
            alert.messageText = L10n.text("Native Hide recovery journal")
            let original = pending.intent.original
            let values = [original.anyHost.rawValue, original.currentHost.rawValue, original.effective.rawValue].joined(separator: " / ")
            let current = [observed.anyHost.rawValue, observed.currentHost.rawValue, observed.effective.rawValue].joined(separator: " / ")
            var details = L10n.text("Recorded and current values (any host / current host / effective):") + "\n" + values + "\n" + current + "\n\n"
            switch decision {
            case .noWriteNeeded:
                // The user's visibility confirmation is valid only for the
                // same displays, Finder instance and uninterrupted session.
                guard let topology = DisplayIdentity.topology else { return }
                let finderPID = try FinderMembershipService.runningFinderPID()
                let generation = dropGeneration
                details += L10n.text("The original preference matches. Confirm that the desktop icons are visible on every display before archiving the journal. No system settings will change.")
                alert.informativeText = details
                alert.addButton(withTitle: L10n.text("Icons Visible — Archive"))
                alert.addButton(withTitle: L10n.text("Cancel"))
                guard alert.runModal() == .alertFirstButtonReturn, visibility.visible,
                      !dropQueued, fileOrganizationController?.isPerformingOperation != true else { return }
                try nativeHideJournal.retireAfterManualRestoration(pending, validateContext: {
                    guard visibility.visible, dropGeneration == generation,
                          DisplayIdentity.topology == topology,
                          try FinderMembershipService.runningFinderPID() == finderPID else {
                        throw CocoaError(.fileWriteUnknown)
                    }
                }) {
                    NativeHidePreferenceSnapshot.readForDiagnostics()
                }
            case .explicitRestoreCandidate:
                details += L10n.text("The hidden preference matches the recorded endpoint. Restore the original preference manually and review again. Matching values do not prove ownership; Desktop Zones will not write this setting.")
                alert.informativeText = details
                alert.addButton(withTitle: L10n.text("Close"))
                alert.runModal()
            case .conflict:
                details += L10n.text("The preference differs from both recorded endpoints. The journal will be retained for manual review; no settings will change.")
                alert.informativeText = details
                alert.addButton(withTitle: L10n.text("Close"))
                alert.runModal()
            }
        } catch {
            let alert = NSAlert()
            alert.messageText = L10n.text("Native Hide journal could not be verified")
            alert.informativeText = L10n.text("The journal has not been intentionally removed or replaced. Review the saved state manually before continuing.")
            alert.runModal()
        }
    }

    @objc func showDiagnostics() {
        defer { reconsiderAutomaticProfile() }
        guard canStartManualCommand else { return }
        cancelDeferredOrganization()
        quickHide?.restore()
        overlayCoordinator?.cancelEditInteractions()
        let generation = dropGeneration
        let topology = DisplayIdentity.topology
        let screens = topology?.screens ?? []
        let nativeHide = NativeHidePreferenceSnapshot.readForDiagnostics()
        let nativeWindows = NativeHideEvidencePolicy.readForDiagnostics()
        let nativeJournal = nativeHideJournal
        let nativeJournalStatus: String
        do {
            if let pending = try nativeJournal.read() {
                switch pending.intent.recoveryDecision(observed: nativeHide) {
                case .noWriteNeeded: nativeJournalStatus = "original preference present; journal retained"
                case .explicitRestoreCandidate: nativeJournalStatus = "manual restore candidate; journal retained"
                case .conflict: nativeJournalStatus = "conflict; journal retained"
                }
            } else { nativeJournalStatus = "none" }
        } catch { nativeJournalStatus = "invalid or unreadable; retained" }
        var lines: [String] = [
            "Desktop Zones diagnostic summary (no file names, paths or display UUIDs)",
            "macOS: " + ProcessInfo.processInfo.operatingSystemVersionString,
            "Displays: " + String(screens.count),
            "Accessibility: " + (AXIsProcessTrusted() ? "granted" : "not granted"),
            "Quick Hide gesture: " + (quickHide?.gestureEnabled == true ? "enabled" : "disabled"),
            "Quick Hide last second press: " + (quickHide?.lastSecondDown ?? "unavailable"),
            "Quick Hide last second release: " + (quickHide?.lastSecondUp ?? "unavailable"),
            "Native hide backend: not enabled (diagnostic only)",
            "WindowManager hide preference (any host / current host / effective): " +
                [nativeHide.anyHost.rawValue, nativeHide.currentHost.rawValue, nativeHide.effective.rawValue].joined(separator: " / "),
            "Native preference preparation: " + nativeHide.preparation.rawValue + " (not visibility evidence)",
            "Native hide journal: " + nativeJournalStatus,
            "Native desktop window evidence (heuristic): " + (nativeWindows?.map(\.rawValue).joined(separator: " / ") ?? "unavailable"),
            "All displays have cover candidates: " + (nativeWindows.map(NativeHideEvidencePolicy.allCovered) == true ? "yes (unverified)" : "no / unknown"),
            "Last Quick Hide failure: " + (quickHide?.lastFailure?.rawValue ?? "none"),
            "Global shortcut: " + (quickHotKey.enabled ? general.shortcut.displayName : "disabled"),
            "Finder integration: " + (fileOrganizationController?.isEnabled == true ? "enabled" : "disabled"),
            "Finder sort/Stacks preference evidence: " + FinderDesktopPreferenceEvidence.read().rawValue +
                " (read-only, not proof of live mode)",
            "Multi-display Finder: " + (multiDisplayFinderEnabled ? "experimental enabled" : "disabled"),
            "Pending recovery: " + (fileOrganizationController?.hasPendingRecovery == true ? "yes" : "no"),
            "Finder operation: " + (fileOrganizationController?.isCancellationPending == true ? "cancelling (waiting for read)" :
                (fileOrganizationController?.isPerformingOperation == true ? "active" : "idle")),
            "Locked zone window budget: " + (overlayCoordinator?.presentationBudgetExceeded == true ? "exceeded; edit layout" : "within estimate"),
            "Layout writes blocked: " + (store?.writesBlocked == true ? "yes" : "no"),
            "Layout save error: " + (store?.lastPersistenceError == nil ? "none" : "present"),
            "Native drag tracking: " + (dragObserver.enabled ? "enabled" : "disabled"),
            "Automatic organization: " + (desktopWatcher.running ? "enabled" : "disabled")
        ]
        for (index, screen) in screens.enumerated() {
            let displayNumber = index + 1
            let width = Int(screen.width)
            let height = Int(screen.height)
            let originX = Int(screen.x)
            let originY = Int(screen.y)
            let dimensions = "\(width) × \(height)"
            let origin = "(\(originX), \(originY))"
            lines.append("Display \(displayNumber): \(dimensions) @ \(screen.scale)x, origin \(origin)")
        }
        let summary = lines.joined(separator: "\n")
        let alert = NSAlert()
        alert.messageText = L10n.text("Diagnostics")
        alert.informativeText = summary
        alert.addButton(withTitle: L10n.text("Close"))
        alert.addButton(withTitle: L10n.text("Copy"))
        alert.addButton(withTitle: L10n.text("Test Desktop Hit"))
        let response = alert.runModal()
        if response == .alertSecondButtonReturn {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(summary, forType: .string)
        } else if response == .alertThirdButtonReturn, manualConsentIsCurrent(generation) {
            let prompt = NSAlert()
            prompt.messageText = L10n.text("Desktop hit diagnostic")
            prompt.informativeText = L10n.text("After clicking Start, move the pointer over an empty part of the desktop. A local diagnostic result appears after three seconds. No file names are collected.")
            prompt.addButton(withTitle: L10n.text("Start"))
            prompt.addButton(withTitle: L10n.text("Cancel"))
            guard prompt.runModal() == .alertFirstButtonReturn, manualConsentIsCurrent(generation) else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
                Task { @MainActor [weak self] in
                    guard let self, self.manualConsentIsCurrent(generation),
                          let primary = DisplayIdentity.primary else { return }
                    self.cancelDeferredOrganization()
                    self.overlayCoordinator?.cancelEditInteractions()
                    let pointer = NSEvent.mouseLocation
                    let point = CGPoint(x: pointer.x - primary.frame.minX, y: primary.frame.maxY - pointer.y)
                    let diagnosticGeneration = self.dropGeneration
                    let hit = await FinderDesktopHit.at(point)
                    guard self.manualConsentIsCurrent(diagnosticGeneration) else { return }
                    let result = NSAlert()
                    result.messageText = L10n.text("Desktop hit diagnostic")
                    if let hit {
                        result.informativeText = "AX role: \(hit.role)\nAX subrole: \(hit.subrole ?? "none")\nDesktop ancestor: \(hit.desktopAncestor)\nDesktop layer: \(hit.verifiedDesktopLayer)\nOrdinary window: \(hit.ordinaryWindowAncestor)\nAccepted empty desktop: \(hit.isEmptyDesktop)"
                    } else { result.informativeText = "No identifiable Finder accessibility element." }
                    result.runModal()
                    self.reconsiderAutomaticProfile()
                }
            }
        }
    }

    @objc func showGeneralSettings() {
        defer { reconsiderAutomaticProfile() }
        guard canStartManualCommand else { return }
        cancelDeferredOrganization()
        quickHide?.restore()
        overlayCoordinator?.cancelEditInteractions()
        let generation = dropGeneration
        let alert = NSAlert()
        alert.messageText = L10n.text("General Settings")
        alert.informativeText = L10n.text("Quick Hide does not change Finder settings. The solid fallback temporarily covers unsupported wallpaper and icons; it is not a privacy feature.")
        let gesture = NSButton(checkboxWithTitle: L10n.text("Double-click empty desktop to hide"), target: nil, action: nil)
        gesture.state = quickHide?.gestureEnabled == true ? .on : .off
        let hotkey = NSButton(checkboxWithTitle: L10n.text("Enable global Quick Hide shortcut"), target: nil, action: nil)
        hotkey.state = quickHotKey.enabled ? .on : .off
        let shortcut = NSPopUpButton(frame: .zero, pullsDown: false)
        shortcut.addItems(withTitles: QuickHideShortcut.allCases.map(\.displayName))
        shortcut.selectItem(at: QuickHideShortcut.allCases.firstIndex(of: general.shortcut) ?? 0)
        let fallback = NSButton(checkboxWithTitle: L10n.text("Use solid cover for unsupported wallpaper"), target: nil, action: nil)
        fallback.state = general.fallback == .solid ? .on : .off
        let drops = NSButton(checkboxWithTitle: L10n.text("Show experimental locked-zone drop targets"), target: nil, action: nil)
        drops.state = general.lockedDropTargets ? .on : .off
        let language = NSPopUpButton(frame: .zero, pullsDown: false)
        language.addItems(withTitles: AppLanguage.allCases.map(\.displayName))
        language.selectItem(at: AppLanguage.allCases.firstIndex(of: general.language) ?? 0)
        let languageLabel = NSTextField(labelWithString: "Language / Язык (restart / перезапуск)")
        let stack = NSStackView(views: [gesture, hotkey, shortcut, fallback, drops, languageLabel, language])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 12
        stack.frame = NSRect(origin: .zero, size: stack.fittingSize)
        alert.accessoryView = stack
        alert.addButton(withTitle: L10n.text("Save"))
        alert.addButton(withTitle: L10n.text("Cancel"))
        guard alert.runModal() == .alertFirstButtonReturn, manualConsentIsCurrent(generation),
              QuickHideShortcut.allCases.indices.contains(shortcut.indexOfSelectedItem),
              AppLanguage.allCases.indices.contains(language.indexOfSelectedItem) else { return }
        general.lockedDropTargets = drops.state == .on
        general.fallback = fallback.state == .on ? .solid : .refuse
        quickHide?.fallback = general.fallback
        // Complete the admitted settings change before opening any warning
        // dialog. A nested modal must not leave later settings writes waiting
        // on a potentially obsolete session.
        var notices: [NSAlert] = []
        let selected = QuickHideShortcut.allCases[shortcut.indexOfSelectedItem]
        if selected != general.shortcut || (hotkey.state == .on) != quickHotKey.enabled {
            let previous = general.shortcut
            let wasEnabled = quickHotKey.enabled
            quickHotKey.stop()
            if hotkey.state == .off {
                general.shortcut = selected
                general.shortcutEnabled = false
            } else if quickHotKey.start(shortcut: selected) {
                general.shortcut = selected
                general.shortcutEnabled = true
            } else {
                // A failed change should not silently discard a working
                // shortcut. Restore the previous registration when possible.
                let restored = wasEnabled && quickHotKey.start(shortcut: previous)
                general.shortcut = previous
                general.shortcutEnabled = restored
                let warning = NSAlert()
                warning.messageText = L10n.text("Could not register ") + selected.displayName
                warning.informativeText = restored
                    ? L10n.text("The previous shortcut remains active.")
                    : L10n.text("The shortcut may already be used by another app. Menu and double-click controls remain available.")
                notices.append(warning)
            }
        }
        let selectedLanguage = AppLanguage.allCases[language.indexOfSelectedItem]
        if selectedLanguage != general.language {
            general.language = selectedLanguage
            let restart = NSAlert()
            restart.messageText = "Restart Desktop Zones to apply language / Перезапусти Desktop Zones для смены языка"
            notices.append(restart)
        }
        if (gesture.state == .on) != (quickHide?.gestureEnabled == true) {
            let requested = gesture.state == .on
            quickHide?.toggleGesture()
            if requested, quickHide?.gestureEnabled != true {
                let warning = NSAlert()
                warning.messageText = L10n.text("Grant Accessibility access and enable again.")
                notices.append(warning)
            }
        }
        refreshMenuState()
        for notice in notices {
            guard manualConsentIsCurrent(generation) else { break }
            notice.runModal()
        }
    }

    @objc func showAppearance() {
        guard canStartManualCommand else { return }
        quickHide?.restore()
        appearancePanelController?.show()
    }

    @objc func refreshWallpaper() {
        guard canStartManualCommand else { return }
        quickHide?.restore()
        overlayCoordinator?.refreshWallpaper()
    }

    @objc func toggleFileOrganization() {
        defer { reconsiderAutomaticProfile() }
        guard canStartManualCommand else { return }
        cancelDeferredOrganization()
        let generation = dropGeneration
        fileOrganizationController?.toggleEnabled { [weak self] in
            guard let self else { return false }
            return ManualCommandPolicy.consentStillCurrent(captured: generation, current: self.dropGeneration,
                allowed: self.canStartManualCommand)
        }
        if fileOrganizationController?.isEnabled != true { desktopWatcher.stop(); dragObserver.stop() }
        refreshMenuState()
    }

    private func cancelDeferredOrganization(invalidateOperation: Bool = true) {
        quickHide?.cancelGestures()
        desktopWatcher.cancelPending()
        dragObserver.cancelPending()
        if invalidateOperation {
            autoOrganizationStartGeneration &+= 1
            if desktopWatcher.isStarting { desktopWatcher.stop() }
            if fileOrganizationController == nil { FinderWorker.cancelActiveWrite() }
            dropGeneration &+= 1
            dropPreparationTask?.cancel()
            dropQueued = false
            deferredDrop = nil
            fileOrganizationController?.invalidateOperationContext()
        }
    }

    private var canTrackNativeDrag: Bool {
        canStartManualCommand && fileOrganizationController?.isEnabled == true && fileOrganizationController?.isBusy == false &&
        fileOrganizationController?.hasPendingRecovery == false &&
        overlayCoordinator?.mode == .locked && overlayCoordinator?.isSessionVisible == true &&
        overlayCoordinator?.panelsHidden == false && quickHide?.isHidden != true &&
        NSApp.modalWindow == nil && currentOrganizationZones() != nil
    }

    @objc func toggleNativeDragTracking() {
        defer { reconsiderAutomaticProfile() }
        if dragObserver.enabled {
            dragObserver.stop()
            refreshMenuState()
            return
        }
        guard canTrackNativeDrag else { return }
        cancelDeferredOrganization()
        let generation = dropGeneration
        let alert = NSAlert()
        alert.messageText = L10n.text("Remember groups after native Finder drags?")
        alert.informativeText = L10n.text("For this session, a native Finder drag updates saved groups only for confirmed selected Desktop items whose positions actually changed. This never moves icons or files. Ambiguous or cancelled drags leave saved groups unchanged. Accessibility is required.")
        alert.addButton(withTitle: L10n.text("Enable"))
        alert.addButton(withTitle: L10n.text("Cancel"))
        guard alert.runModal() == .alertFirstButtonReturn, canTrackNativeDrag,
              dropGeneration == generation else { return }
        if !AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary) || !dragObserver.start() {
            let error = NSAlert()
            error.messageText = L10n.text("Grant Accessibility access and enable again.")
            error.runModal()
        }
        refreshMenuState()
    }

    private func beginNativeDrag() async -> NativeDragBaseline? {
        guard canTrackNativeDrag, let zones = currentOrganizationZones() else { return nil }
        desktopWatcher.cancelPending()
        do { return try await fileOrganizationController?.beginNativeDrag(zones: zones) }
        catch is CancellationError { return nil }
        catch let error as FileOrganizationError {
            if case .finder(_, let number) = error, number == -1743 {
                // Automation was denied or revoked. Stop prompting through
                // subsequent gestures; the user may re-enable explicitly.
                dragObserver.stop()
                refreshMenuState()
            }
            NSLog("Desktop Zones native drag baseline unavailable: %@", error.localizedDescription)
            return nil
        }
        catch {
            NSLog("Desktop Zones native drag baseline unavailable: %@", error.localizedDescription)
            return nil
        }
    }

    private func synchronizeNativeDrag(_ baseline: NativeDragBaseline, evidence: NativeDragEvidence) async {
        guard canTrackNativeDrag, let zones = currentOrganizationZones() else { return }
        do { try await fileOrganizationController?.synchronizeDraggedGroups(baseline, evidence: evidence, zones: zones) }
        catch is CancellationError { return }
        catch let error as FileOrganizationError where error.isTransientNativeDragFailure {
            // A read timeout or changed view/content abandons just this
            // gesture. Never replay it, but allow a new independent drag.
            NSLog("Desktop Zones native drag observation discarded: %@", error.localizedDescription)
        }
        catch {
            dragObserver.stop()
            NSLog("Desktop Zones native drag tracking stopped: %@", error.localizedDescription)
            refreshMenuState()
        }
    }

    @objc func toggleAutoOrganization() {
        defer { reconsiderAutomaticProfile() }
        if desktopWatcher.running || desktopWatcher.isStarting {
            autoOrganizationStartGeneration &+= 1
            desktopWatcher.stop()
            // Stopping the watcher revokes automatic work only. An explicit
            // Arrange, Undo or recovery may be draining its own transaction.
            fileOrganizationController?.cancelAutomaticOrganization()
            autoSortError = nil
            refreshMenuState()
            return
        }
        guard canStartManualCommand, fileOrganizationController?.isEnabled == true, fileOrganizationController?.isBusy == false,
              fileOrganizationController?.hasPendingRecovery == false, NSScreen.screens.count == 1,
              let zones = currentOrganizationZones(),
              zones.contains(where: { !($0.extensionRules ?? []).isEmpty }),
              let directory = FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first else { return }
        cancelDeferredOrganization()
        let generation = dropGeneration
        let alert = NSAlert()
        alert.messageText = L10n.text("Enable automatic icon organization for this session?")
        alert.informativeText = L10n.text("When Desktop folder entries change, matching outside icons and existing members of their target zones may be rearranged. Files never move. Keep Finder Stacks off and Sort By set to None. Automation pauses during editing, sleep, Quick Hide and multiple displays; on an error it disables itself.")
        alert.addButton(withTitle: L10n.text("Enable"))
        alert.addButton(withTitle: L10n.text("Cancel"))
        guard alert.runModal() == .alertFirstButtonReturn, canStartManualCommand, dropGeneration == generation,
              fileOrganizationController?.isEnabled == true, fileOrganizationController?.isBusy == false,
              fileOrganizationController?.hasPendingRecovery == false,
              NSScreen.screens.count == 1, currentOrganizationZones() == zones else { return }
        autoSortError = nil
        autoOrganizationStartGeneration &+= 1
        let startGeneration = autoOrganizationStartGeneration
        Task { @MainActor [weak self] in
            guard let self, self.autoOrganizationStartGeneration == startGeneration,
                  self.manualConsentIsCurrent(generation) else { return }
            let started = await self.desktopWatcher.start(url: directory, onStarting: {
                self.refreshMenuState()
            })
            guard self.autoOrganizationStartGeneration == startGeneration else {
                self.refreshMenuState()
                return
            }
            guard self.manualConsentIsCurrent(generation), self.currentOrganizationZones() == zones else {
                if started { self.desktopWatcher.stop() }
                self.refreshMenuState()
                return
            }
            if !started && !self.desktopWatcher.running && !self.desktopWatcher.isStarting {
                self.autoSortError = L10n.text("Could not watch the Desktop folder.")
                let error = NSAlert()
                error.messageText = self.autoSortError ?? L10n.text("Could not start.")
                error.runModal()
            }
            self.refreshMenuState()
        }
    }

    private var canScheduleAutoOrganization: Bool {
        desktopWatcher.running && !desktopWatcher.isStarting && canStartManualCommand && !dragObserver.isTracking &&
            overlayCoordinator?.panelsHidden == false && NSEvent.pressedMouseButtons == 0 &&
            fileOrganizationController?.isEnabled == true && fileOrganizationController?.isBusy == false &&
            fileOrganizationController?.hasPendingRecovery == false &&
            overlayCoordinator?.mode == .locked && overlayCoordinator?.isSessionVisible == true &&
            quickHide?.isHidden != true && NSApp.modalWindow == nil &&
            NSScreen.screens.count == 1 && currentOrganizationZones() != nil
    }

    private func handleDesktopDirectoryChange() {
        guard canScheduleAutoOrganization, let controller = fileOrganizationController,
              let zones = currentOrganizationZones(), let stamp = desktopWatcher.stamp else { return }
        Task { @MainActor [weak self, weak controller] in
            guard let self, let controller, self.canScheduleAutoOrganization,
                  self.currentOrganizationZones() == zones,
                  await self.desktopWatcher.matchesFull(stamp),
                  self.canScheduleAutoOrganization, self.currentOrganizationZones() == zones else { return }
            do {
                try await controller.autoOrganize(zones: zones) {
                    self.desktopWatcher.matches(stamp) && self.visibility.visible && !self.dropQueued &&
                    !self.dragObserver.isTracking && NSEvent.pressedMouseButtons == 0 &&
                    self.overlayCoordinator?.mode == .locked && self.overlayCoordinator?.panelsHidden == false &&
                    self.quickHide?.isHidden != true && NSApp.modalWindow == nil &&
                    self.currentOrganizationZones() == zones
                }
            } catch is CancellationError {
                // State changed while reading; do not retry an obsolete event.
            } catch {
                self.desktopWatcher.stop()
                self.autoSortError = error.localizedDescription
                NSLog("Desktop Zones auto organization stopped: %@", error.localizedDescription)
                self.refreshMenuState()
            }
        }
    }

    @objc func previewZoneMembership() {
        guard let zones = organizationZones() else { return }
        fileOrganizationController?.showMembership(zones: zones)
    }

    @objc func toggleTypeGrouping() {
        guard canStartManualCommand else { return }
        fileOrganizationController?.toggleTypeGrouping()
    }

    @objc func arrangeDesktopIcons() {
        guard let zones = organizationZones() else { return }
        fileOrganizationController?.arrange(zones: zones)
    }

    private var recoveryAvailable: Bool {
        guard visibility.visible, !nativeHideJournal.hasPending, overlayCoordinator?.isSessionVisible == true, NSApp.modalWindow == nil,
              fileOrganizationController?.isEnabled == true, let topology = DisplayIdentity.topology else { return false }
        return topology.screens.count == 1 || multiDisplayFinderEnabled
    }

    @objc func cancelFinderOperation() {
        guard fileOrganizationController?.isPerformingOperation == true else { return }
        // Explicit cancellation invalidates the queued strip drop too.
        cancelDeferredOrganization()
        refreshMenuState()
    }

    @objc func archiveInterruptedOperation() {
        guard canStartManualCommand, fileOrganizationController?.hasPendingRecovery == true else { return }
        cancelDeferredOrganization()
        fileOrganizationController?.archiveInterruptedOperation()
    }

    @objc func recoverInterruptedOperation() {
        guard canStartManualCommand, fileOrganizationController?.hasPendingRecovery == true else { return }
        cancelDeferredOrganization()
        quickHide?.restore()
        guard recoveryAvailable else { return }
        fileOrganizationController?.recoverInterruptedOperation()
    }

    @objc func undoDesktopIconArrangement() {
        guard organizationZones() != nil else { return }
        fileOrganizationController?.undo()
    }

    @objc func capturePersistentGroups() {
        guard let zones = organizationZones() else { return }
        fileOrganizationController?.capturePersistentGroups(zones: zones)
    }

    @objc func arrangePersistentGroups() {
        guard let zones = organizationZones() else { return }
        fileOrganizationController?.arrangePersistentGroups(zones: zones)
    }

    private func dropContext(id: String, urls: [URL], validatePaths: Bool = true) -> (zones: [Zone], mode: LayoutMode, topology: LayoutTopology)? {
        guard !loginItemManager.isUpdating, !dropQueued, !dropPreparationActive,
              let controller = fileOrganizationController, controller.isEnabled,
              controller.canQueueExplicitDrop, !controller.hasPendingRecovery, let coordinator = overlayCoordinator,
              !coordinator.panelsHidden, quickHide?.isHidden != true, NSApp.modalWindow == nil,
              coordinator.mode == .editing || general.lockedDropTargets,
              let topology = DisplayIdentity.topology,
              let zones = currentOrganizationZones(), zones.contains(where: { $0.id == id && $0.collapsed != true }),
              let desktop = FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first else { return nil }
        let names = validatePaths ? DesktopItemURLPolicy.dropNames(urls, desktop: desktop) :
            DesktopItemURLPolicy.candidateNames(urls)
        guard names != nil else { return nil }
        return (zones, coordinator.mode, topology)
    }

    private func acceptDrop(id: String, urls: [URL]) -> Bool {
        guard let context = dropContext(id: id, urls: urls, validatePaths: false),
              let desktop = FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first else { return false }
        let origin: DesktopDropOrigin
        do { origin = try DesktopDropOrigin.capture(desktop) }
        catch {
            NSLog("Desktop Zones could not capture the drop directory: %@", error.localizedDescription)
            return false
        }
        cancelDeferredOrganization()
        dropQueued = true
        dropPreparationActive = true
        let token = dropGeneration
        // Capture the directory version at drop delivery, then resolve names
        // and identities on the worker. Any entry change before or during
        // capture vetoes the drop instead of adopting a replacement file.
        dropPreparationTask = Task { @MainActor [weak self] in
            guard let self else { return }
            defer {
                self.dropPreparationActive = false
                self.dropPreparationTask = nil
                self.refreshMenuState()
                self.scheduleQueuedDropIfIdle()
            }
            do {
                let expected = try await PersistentMembershipStore.readDropIdentities(urls: urls, origin: origin)
                guard self.dropGeneration == token, self.dropQueued, !Task.isCancelled else { return }
                self.deferredDrop = { [weak self] in
                    guard let self else { return }
                    guard let current = self.dropContext(id: id, urls: urls, validatePaths: false),
                          current.mode == context.mode, current.topology == context.topology,
                          current.zones == context.zones else {
                        self.refreshMenuState()
                        return
                    }
                    self.fileOrganizationController?.assignDroppedItems(urls: urls, targetID: id,
                        zones: current.zones, expectedDrop: expected, origin: origin)
                }
            } catch {
                guard self.dropGeneration == token, self.dropQueued else { return }
                self.dropQueued = false
                self.deferredDrop = nil
                NSLog("Desktop Zones refused drop before any Finder write: %@", error.localizedDescription)
                if self.canStartManualCommand { NSAlert(error: error).runModal() }
            }
        }
        // The accepted operation is copy-only and never moves a file.
        // Confirmation is deferred until both evidence and the native reader are ready.
        return true
    }

    private func scheduleQueuedDropIfIdle() {
        guard dropQueued, deferredDrop != nil,
              fileOrganizationController?.isBusy == false else { return }
        let token = dropGeneration
        // Always leave the AppKit drag-destination callback before presenting
        // a confirmation, even when there was no active native reader.
        DispatchQueue.main.async { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.dropGeneration == token, self.dropQueued,
                      self.fileOrganizationController?.isBusy == false,
                      let action = self.deferredDrop else { return }
                self.dropQueued = false
                self.deferredDrop = nil
                action()
            }
        }
    }

    @objc func applyOrganizationRules() {
        guard let zones = organizationZones() else { return }
        fileOrganizationController?.applyOrganizationRules(zones: zones)
    }

    @objc func toggleResizeReflow() {
        guard canStartManualCommand else { return }
        if fileOrganizationController?.hasPendingResizeReflow == true {
            fileOrganizationController?.cancelResizeReflow()
            return
        }
        guard let zones = organizationZones() else { return }
        fileOrganizationController?.toggleResizeReflow(zones: zones)
    }

    @objc func toggleLaunchAtLogin() {
        guard loginItemAvailable, canStartManualCommand else { return }
        cancelDeferredOrganization()
        let generation = dropGeneration
        Task { @MainActor [weak self] in
            guard let self, ManualCommandPolicy.consentStillCurrent(captured: generation,
                current: self.dropGeneration, allowed: self.canStartManualCommand) else { return }
            self.cancelDeferredOrganization()
            self.overlayCoordinator?.cancelEditInteractions()
            do {
                try await self.loginItemManager.performMenuAction {
                    self.organizationActivityChanged()
                }
            } catch {
                if self.canStartManualCommand {
                    self.cancelDeferredOrganization()
                    NSAlert(error: error).runModal()
                } else {
                    NSLog("Desktop Zones login item update failed: %@", error.localizedDescription)
                }
            }
            self.organizationActivityChanged()
        }
    }

    @objc func quitApplication() {
        NSApp.terminate(nil)
    }

    /// The common AppKit exit path also covers system/application Quit,
    /// not just the status menu action.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if terminationApproved { return .terminateNow }
        if acceptanceInProgress {
            // The CLI has its own exit status and recovery boundary. Invalidate
            // authorization but let the active script/read drain and report.
            cancelDeferredOrganization()
            return .terminateCancel
        }
        if manualProfileCommandActive || profiles.isWriting || store?.isReplacing == true || store?.isExporting == true {
            // A confirmed layout/profile write is still being prepared.
            // Do not exit until it reaches its publication or cancellation boundary.
            if NSApp.modalWindow == nil {
                let alert = NSAlert()
                alert.messageText = L10n.text("Layout or profile is being saved.")
                alert.informativeText = L10n.text("Quit after the current layout operation finishes.")
                alert.runModal()
            }
            return .terminateCancel
        }
        let decision = TerminationSafetyPolicy.decision(
            modal: NSApp.modalWindow != nil, updatingLogin: loginItemManager.isUpdating,
            activeFinder: fileOrganizationController?.isPerformingOperation == true)
        switch decision {
        case .waitForModal: return .terminateCancel
        case .waitForLogin:
            let alert = NSAlert()
            alert.messageText = L10n.text("Launch at Login is being updated.")
            alert.informativeText = L10n.text("Quit after the system finishes the login item operation.")
            alert.runModal()
            return .terminateCancel
        case .cancelFinderAndWait:
            cancelFinderOperation()
            return .terminateCancel
        case .checkLayout: break
        }
        // Cancel queued drops and automatic organization before opening any
        // unsaved-layout confirmation. Do not replay old work if quit is cancelled.
        cancelDeferredOrganization()
        overlayCoordinator?.cancelEditInteractions()
        store?.flushSave()
        if store?.hasUnsavedChanges == true {
            let alert = NSAlert()
            alert.messageText = L10n.text("Layout changes could not be saved.")
            alert.informativeText = store?.lastPersistenceError ?? L10n.text("The current layout differs from the persisted layout.")
            alert.addButton(withTitle: L10n.text("Keep Desktop Zones Open"))
            alert.addButton(withTitle: L10n.text("Quit Without Saving"))
            guard alert.runModal() == .alertSecondButtonReturn else { return .terminateCancel }
            discardUnsavedLayoutOnExit = true
            store?.discardScheduledSave()
        }
        terminationApproved = true
        return .terminateNow
    }

    private func observeLifecycle() {
        let workspaceCenter = NSWorkspace.shared.notificationCenter
        let transitions: [(Notification.Name, SessionVisibilityState.Blocker, Bool)] = [
            (NSWorkspace.sessionDidResignActiveNotification, .inactiveSession, true),
            (NSWorkspace.sessionDidBecomeActiveNotification, .inactiveSession, false),
            (NSWorkspace.willSleepNotification, .systemSleep, true),
            (NSWorkspace.didWakeNotification, .systemSleep, false),
            (NSWorkspace.screensDidSleepNotification, .displaySleep, true),
            (NSWorkspace.screensDidWakeNotification, .displaySleep, false),
        ]
        for (name, blocker, active) in transitions {
            workspaceObservers.append(
                workspaceCenter.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated {
                        self?.updateSessionVisibility(blocker, active: active)
                    }
                }
            )
        }

        applicationObservers.append(
            NotificationCenter.default.addObserver(
                forName: NSApplication.didChangeScreenParametersNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.cancelDeferredOrganization()
                    self?.overlayCoordinator?.cancelEditInteractions()
                    self?.quickHide?.restore()
                    self?.scheduleOverlayRefresh(after: 0.3)
                }
            }
        )

        workspaceObservers.append(
            workspaceCenter.addObserver(
                forName: NSWorkspace.activeSpaceDidChangeNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.cancelDeferredOrganization()
                    self?.overlayCoordinator?.cancelEditInteractions()
                    self?.quickHide?.restore()
                    self?.scheduleOverlayRefresh(after: 0.25)
                }
            }
        )

        workspaceObservers.append(
            workspaceCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification,
                object: nil, queue: .main) { [weak self] note in
                let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                let isFinder = app?.bundleIdentifier == "com.apple.finder"
                let isOwnApp = app?.processIdentifier == ProcessInfo.processInfo.processIdentifier
                MainActor.assumeIsolated {
                    guard let self else { return }
                    if !isFinder { self.dragObserver.cancelPending() }
                    if !isFinder && !isOwnApp {
                        self.quickHide?.cancelGestures()
                        self.overlayCoordinator?.cancelCollapsedGestures()
                    }
                }
            }
        )

        for name in [
            NSWorkspace.didLaunchApplicationNotification,
            NSWorkspace.didTerminateApplicationNotification,
        ] {
            workspaceObservers.append(
                workspaceCenter.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                    let isFinder = (note.userInfo?[NSWorkspace.applicationUserInfoKey]
                        as? NSRunningApplication)?.bundleIdentifier == "com.apple.finder"
                    guard isFinder else { return }
                    MainActor.assumeIsolated {
                        self?.cancelDeferredOrganization()
                        self?.quickHide?.restore()
                        self?.scheduleOverlayRefresh(after: 1.0)
                    }
                }
            )
        }
    }

    private func updateSessionVisibility(_ blocker: SessionVisibilityState.Blocker, active: Bool) {
        guard visibility.set(blocker, active: active) else { return }
        if visibility.visible {
            quickHide?.revalidateGesturePermission()
            dragObserver.revalidatePermission()
            overlayCoordinator?.setSessionVisible(true)
            scheduleOverlayRefresh(after: 0.4)
        } else {
            // Hide overlays first; restoring Quick Hide must not briefly redraw zones.
            overlayCoordinator?.setSessionVisible(false)
            cancelDeferredOrganization()
            quickHide?.restore()
            delayedRefresh?.cancel()
            refreshGeneration += 1
        }
        refreshMenuState()
    }

    private func organizationActivityChanged() {
        refreshMenuState()
        scheduleQueuedDropIfIdle()
        // A display change may arrive while a reader is draining. Recheck
        // the same admission policy on idle, including without Finder support.
        reconsiderAutomaticProfile()
    }

    private func refreshMenuState() {
        menuBarManager?.update(displays: NSScreen.screens.compactMap { screen in
            DisplayIdentity.id(for: screen).map { (id: $0, name: screen.localizedName) }
        })
        overlayCoordinator?.setLockedDropTargets(general.lockedDropTargets && fileOrganizationController?.isEnabled == true &&
            currentOrganizationZones() != nil && fileOrganizationController?.hasPendingRecovery != true &&
            fileOrganizationController?.canQueueExplicitDrop == true && !dropQueued && !loginItemManager.isUpdating)
        menuBarManager?.update(presentationBudgetExceeded: overlayCoordinator?.presentationBudgetExceeded == true)
        menuBarManager?.update(automaticProfiles: autoProfilesEnabled)
        menuBarManager?.update(profileCommandsAvailable: profileCommandAvailable)
        menuBarManager?.update(nativeHideRecoveryPending: nativeHideJournal.hasPending,
            available: canStartManualCommand)
        menuBarManager?.update(quickHotKeyEnabled: quickHotKey.enabled, shortcut: general.shortcut.displayName)
        menuBarManager?.update(quickGestureEnabled: quickHide?.gestureEnabled ?? false)
        menuBarManager?.update(
            loginItemState: loginItemAvailable ? loginItemManager.state : .unavailable
        )
        menuBarManager?.update(recoveryPending: fileOrganizationController?.hasPendingRecovery == true,
            enabled: recoveryAvailable, operationActive: fileOrganizationController?.isPerformingOperation == true)
        menuBarManager?.update(nativeDragTracking: dragObserver.enabled, available: canTrackNativeDrag)
        menuBarManager?.update(multiDisplayFinder: multiDisplayFinderEnabled)
        menuBarManager?.update(autoOrganization: desktopWatcher.running || desktopWatcher.isStarting,
            available: fileOrganizationController?.isEnabled == true && fileOrganizationController?.isBusy == false &&
                fileOrganizationController?.hasPendingRecovery == false && NSScreen.screens.count == 1 && currentOrganizationZones() != nil,
            error: autoSortError)
        menuBarManager?.update(savedGroups: fileOrganizationController?.hasSavedGroups ?? false,
            enabled: fileOrganizationController?.isEnabled == true && fileOrganizationController?.isBusy == false &&
                fileOrganizationController?.hasPendingRecovery == false && currentOrganizationZones() != nil)
        menuBarManager?.update(
            operationsAvailable: currentOrganizationZones() != nil && fileOrganizationController?.isBusy == false &&
                fileOrganizationController?.hasPendingRecovery != true,
            fileOrganizationEnabled: fileOrganizationController?.isEnabled ?? false,
            groupByType: fileOrganizationController?.groupsByType ?? false,
            canUndoFileOrganization: fileOrganizationController?.canUndo ?? false,
            hasPendingResizeReflow: fileOrganizationController?.hasPendingResizeReflow ?? false
        )
        menuBarManager?.updateOperationState(active: fileOrganizationController?.isPerformingOperation == true,
            cancelling: fileOrganizationController?.isCancellationPending == true,
            manualAllowed: canStartManualCommand, mode: overlayCoordinator?.mode ?? .locked,
            quickHidden: quickHide?.isHidden == true,
            hasPendingResizeReflow: fileOrganizationController?.hasPendingResizeReflow == true)
    }

    private func scheduleOverlayRefresh(after delay: TimeInterval) {
        delayedRefresh?.cancel()
        refreshGeneration += 1
        let generation = refreshGeneration
        let workItem = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.refreshGeneration == generation, self.visibility.visible else { return }
                self.delayedRefresh = nil
                self.overlayCoordinator?.reassertOverlay()
                self.handleTopologyChange()
                self.refreshMenuState()
            }
        }
        delayedRefresh = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: workItem)
    }

    private func removeObservers() {
        delayedRefresh?.cancel()
        refreshGeneration += 1
        delayedRefresh = nil
        let workspaceCenter = NSWorkspace.shared.notificationCenter
        workspaceObservers.forEach(workspaceCenter.removeObserver)
        applicationObservers.forEach(NotificationCenter.default.removeObserver)
        workspaceObservers.removeAll()
        applicationObservers.removeAll()
    }

    private static let acceptanceCommands = [
        "--preview-scan-and-quit", "--preview-plan-and-quit", "--preview-arrange-and-quit",
        "--preview-undo-and-quit", "--preview-resize-matrix-and-quit"
    ]

    private static func acceptanceCommand(arguments: [String]) -> String? {
        acceptanceCommands.first(where: arguments.contains)
    }

    private func runPreviewAcceptanceCommand(settings: FileOrganizationSettings) -> Bool {
        let arguments = ProcessInfo.processInfo.arguments
        guard let command = Self.acceptanceCommand(arguments: arguments) else { return false }
        let selected = Self.acceptanceCommands.filter(arguments.contains)
        guard settings.isAvailable, selected.count == 1 else {
            return finishAcceptance(command: command, report: "BLOCKED: unsupported or ambiguous acceptance command", status: 2)
        }
        let writes = command == "--preview-arrange-and-quit" || command == "--preview-undo-and-quit"
        guard let store, let baseline = DisplayIdentity.topology, baseline.screens.count == 1,
              let primary = baseline.screens.first else {
            return finishAcceptance(command: command, report: "BLOCKED: Finder coordinates require one identified display", status: 2)
        }
        DisplayIdentity.apply(baseline, to: store)
        guard !writes || (arguments.contains("--allow-finder-coordinate-writes") && store.confirmInspectionBaseline()) else {
            return finishAcceptance(command: command, report: "BLOCKED: explicit --allow-finder-coordinate-writes and an unchanged, migrated persisted layout are required", status: 2)
        }
        guard let zones = FinderCoordinateMapper.map(zones: store.zones(on: baseline.primaryID), topology: baseline),
              DisplayIdentity.topology == baseline else {
            return finishAcceptance(command: command, report: "BLOCKED: invalid or changed display geometry", status: 2)
        }
        let viewport = CGSize(width: primary.width, height: primary.height)
        // The CLI skips normal UI startup, but must not skip the lifecycle
        // guards used by the UI. A transient Space/session/display change
        // invalidates authorization even if the original topology returns.
        acceptanceInProgress = true
        observeLifecycle()
        let generation = dropGeneration

        Task { @MainActor [self] in
            let report: String
            var successful = true
            do {
                guard settings.isEnabled else {
                    throw FileOrganizationError.disabled
                }
                let executor = FileArrangementExecutor()
                executor.topologyProvider = { DisplayIdentity.topology == baseline ? baseline : nil }
                let validateWriteContext: @MainActor () throws -> Void = { [self] in
                    guard self.visibility.visible, self.dropGeneration == generation,
                          settings.isEnabled, !self.nativeHideJournal.hasPending, DisplayIdentity.topology == baseline,
                          store.confirmInspectionBaseline() else {
                        throw PersistentMembershipError.conflict(["Acceptance layout, display configuration or Finder integration changed."])
                    }
                }
                if writes { try validateWriteContext() }
                switch command {
                case "--preview-scan-and-quit":
                    let snapshot = try await FinderMembershipService().scanAsync(zones: zones)
                    report = snapshot.report
                    successful = snapshot.isComplete
                case "--preview-plan-and-quit":
                    let snapshot = try await FinderMembershipService().scanAsync(zones: zones)
                    let preview = FileArrangementPlanner.plan(snapshot, groupByType: settings.groupByType)
                    report = preview.report
                    successful = preview.warnings.isEmpty
                case "--preview-arrange-and-quit":
                    let snapshot = try await FinderMembershipService().scanAsync(zones: zones)
                    let preview = FileArrangementPlanner.plan(
                        snapshot,
                        groupByType: settings.groupByType
                    )
                    let identityStore = PersistentMembershipStore()
                    let expected = try PersistentMembershipStore.identities(names: preview.moves.map(\.name), identify: identityStore.identity(for:))
                    report = preview.report + "\n\n" + (try await executor.apply(preview, expectedIdentities: expected,
                        validateContext: validateWriteContext)).report
                case "--preview-undo-and-quit":
                    report = try await executor.undo(validateContext: validateWriteContext).report
                case "--preview-resize-matrix-and-quit":
                    let matrix = try await resizeReflowMatrixReport(zones: zones, viewport: viewport, groupByType: settings.groupByType)
                    report = matrix.report
                    successful = matrix.successful
                default:
                    _ = finishAcceptance(command: command, report: "BLOCKED: unsupported command", status: 2)
                    return
                }
                guard visibility.visible, dropGeneration == generation, DisplayIdentity.topology == baseline else {
                    throw PersistentMembershipError.conflict(["Display configuration or session changed during acceptance command."])
                }
                if writes { try validateWriteContext() }
                _ = finishAcceptance(command: command, report: report, status: successful ? 0 : 1)
            } catch {
                _ = finishAcceptance(command: command, report: "FAILED\n\n\(error.localizedDescription)", status: 1)
            }
        }
        return true
    }

    private func finishAcceptance(command: String, report: String, status: Int32) -> Bool {
        var exitCode = status
        do {
            try writePreviewAcceptanceReport(command: command, text: report)
        } catch {
            FileHandle.standardError.write(Data(("Could not write acceptance report: " + error.localizedDescription + "\n").utf8))
            exitCode = 1
        }
        let code = exitCode
        removeObservers()
        // Acceptance commands never create the normal UI or directory watchers. A process
        // exit communicates the real status and releases the OS-owned lock.
        DispatchQueue.main.async { Darwin.exit(code) }
        return true
    }

    private func resizeReflowMatrixReport(
        zones: [Zone],
        viewport: CGSize,
        groupByType: Bool
    ) async throws -> (report: String, successful: Bool) {
        let service = FinderMembershipService()
        let captured = try await service.scanAsync(zones: zones)
        guard captured.supportsGeometryCapture else {
            throw FileOrganizationError.invalidResizeReflow(["Original Finder geometry is unverified."])
        }
        let session = try ResizeReflowSession(snapshot: captured)
        let identityStore = PersistentMembershipStore()
        let expected = try PersistentMembershipStore.identities(
            names: session.memberships.flatMap(\.items).map(\.name), identify: identityStore.identity(for:))
        let observed = try await service.scanAsync(zones: [])
        try PersistentMembershipStore.verify(expected, identify: identityStore.identity(for:))
        guard observed.supportsGeometryCapture, observed.iconMetrics == captured.iconMetrics else {
            throw FileOrganizationError.invalidResizeReflow(["Finder geometry changed or became unverified between scans."])
        }
        let observedItems = observed.outsideItems

        let variants: [(String, [Zone])] = [
            ("Original", zones),
            ("Same-area wider", resizedZones(zones, widthScale: 1.20, heightScale: 1 / 1.20, viewport: viewport)),
            ("Same-area taller", resizedZones(zones, widthScale: 1 / 1.20, heightScale: 1.20, viewport: viewport)),
            ("Larger", resizedZones(zones, widthScale: 1.15, heightScale: 1.15, viewport: viewport)),
            ("Valid smaller", resizedZones(zones, widthScale: 0.90, heightScale: 0.90, viewport: viewport)),
            ("Capacity-insufficient", resizedZones(zones, fixedSize: CGSize(width: 160, height: 120), viewport: viewport)),
        ]

        var sections = [
            "RESIZE REFLOW — READ-ONLY SIZE MATRIX",
            "Captured members: \(session.memberCount)",
            "Captured Zones: \(session.capturedZoneCount)",
            "Finder writes: 0",
            "Layout writes: 0",
        ]
        var successful = true
        for (name, variantZones) in variants {
            let retargeted = try session.retarget(
                zones: variantZones,
                observedItems: observedItems,
                finderItemCount: observed.finderItemCount,
                failures: observed.failures, iconMetrics: observed.iconMetrics
            )
            let preview = FileArrangementPlanner.plan(
                retargeted,
                groupByType: groupByType
            )
            let dimensions = variantZones.map {
                "\($0.id) \(Int($0.width.rounded()))×\(Int($0.height.rounded()))"
            }.joined(separator: ", ")
            let grids = preview.zonePlans.map {
                "\($0.zone.id) \($0.columns)×\($0.rows) (\($0.moves.count) items)"
            }.joined(separator: ", ")
            let state: String
            switch preview.resizeMatrixOutcome(expectedCount: session.memberCount, permitsBlocked: name != "Original") {
            case .planned:
                state = "PASS — same \(session.memberCount) members, all targets planned"
            case .safelyBlocked:
                state = "BLOCKED SAFELY — zero planned writes"
            case .failed:
                state = "FAIL — original baseline blocked or incomplete/partial plan"
                successful = false
            }
            var detail = [
                name,
                "  Geometry: \(dimensions)",
                "  Grid: \(grids)",
                "  Result: \(state)",
            ]
            if !preview.warnings.isEmpty {
                detail.append(contentsOf: preview.warnings.map { "  Warning: \($0)" })
            }
            sections.append(detail.joined(separator: "\n"))
        }
        return (sections.joined(separator: "\n\n"), successful)
    }

    private func resizedZones(
        _ zones: [Zone],
        widthScale: CGFloat = 1,
        heightScale: CGFloat = 1,
        fixedSize: CGSize? = nil,
        viewport: CGSize
    ) -> [Zone] {
        zones.map { original in
            var zone = original
            let center = CGPoint(x: original.x + original.width / 2, y: original.y + original.height / 2)
            let requestedWidth = fixedSize?.width ?? original.width * widthScale
            let requestedHeight = fixedSize?.height ?? original.height * heightScale
            zone.width = min(max(requestedWidth, 160), viewport.width)
            zone.height = min(max(requestedHeight, 120), viewport.height)
            zone.x = min(max(center.x - zone.width / 2, 0), max(viewport.width - zone.width, 0))
            zone.y = min(max(center.y - zone.height / 2, 0), max(viewport.height - zone.height, 0))
            return zone
        }
    }

    private func writePreviewAcceptanceReport(command: String, text: String) throws {
        guard let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
            throw PersistentMembershipError.conflict(["Application Support is unavailable."])
        }
        let directory = support.appendingPathComponent("DesktopZonesPreviewAcceptance", isDirectory: true)
        try FileManager.default.createDirectory(
            at: directory,
            withIntermediateDirectories: true
        )
        let name = command
            .replacingOccurrences(of: "--preview-", with: "")
            .replacingOccurrences(of: "-and-quit", with: "")
        let url = directory.appendingPathComponent("\(name)-report.txt")
        let baseline = try ManagedStateFile.read(url)
        // Reports include filenames. Keep them private and refuse a symlink
        // or a competing replacement rather than writing through it.
        try ManagedStateFile.replace(Data(text.utf8), at: url, expected: baseline)
    }
}
