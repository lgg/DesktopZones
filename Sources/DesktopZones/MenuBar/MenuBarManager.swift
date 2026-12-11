import AppKit

@MainActor
final class MenuBarManager: NSObject, NSMenuDelegate {
    private let statusItem: NSStatusItem
    private let editItem: NSMenuItem
    private let lockItem: NSMenuItem
    private let presentationWarningItem = NSMenuItem(
        title: L10n.text("Zone presentation exceeds the resource budget — edit layout to reduce it."),
        action: nil, keyEquivalent: "")
    private let loginItem: NSMenuItem
    private let panelsItem: NSMenuItem
    private let quickItem: NSMenuItem
    private let gestureItem: NSMenuItem
    private let nativeHideRecoveryItem: NSMenuItem
    private let hotKeyItem: NSMenuItem
    private let displayMenu = NSMenu(title: L10n.text("Add Zone on Display"))
    private var displaySignature: [(id: String, name: String)] = []
    private var manualItems: [NSMenuItem] = []
    private weak var menuTarget: AnyObject?
    private let fileOrganizationToggleItem: NSMenuItem?
    private let typeGroupingItem: NSMenuItem?
    private let fileMembershipItem: NSMenuItem?
    private let arrangeFilesItem: NSMenuItem?
    private let resizeReflowItem: NSMenuItem?
    private let undoFileArrangementItem: NSMenuItem?
    private var captureGroupsItem: NSMenuItem?
    private var restoreGroupsItem: NSMenuItem?
    private var applyRulesItem: NSMenuItem?
    private var autoRulesItem: NSMenuItem?
    private var automaticProfilesItem: NSMenuItem?
    private var profileCommandItems: [NSMenuItem] = []
    private var multiFinderItem: NSMenuItem?
    private var recoveryItem: NSMenuItem?
    private var archiveRecoveryItem: NSMenuItem?
    private var dragTrackingItem: NSMenuItem?
    private var cancelOperationItem: NSMenuItem?
    var onMenuWillOpen: (() -> Void)?

    init(target: AnyObject, fileOrganizationAvailable: Bool = false) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        editItem = NSMenuItem(
            title: L10n.text("Edit Layout"),
            action: #selector(AppDelegate.editLayout),
            keyEquivalent: "e"
        )
        lockItem = NSMenuItem(
            title: L10n.text("Lock Layout"),
            action: #selector(AppDelegate.lockLayout),
            keyEquivalent: "l"
        )
        panelsItem = NSMenuItem(title: L10n.text("Hide Zone Panels"), action: #selector(AppDelegate.togglePanelsHidden), keyEquivalent: "")
        quickItem = NSMenuItem(title: L10n.text("Quick Hide Desktop (Experimental)"), action: #selector(AppDelegate.toggleQuickHide), keyEquivalent: "")
        nativeHideRecoveryItem = NSMenuItem(title: L10n.text("Review Native Hide Journal…"),
            action: #selector(AppDelegate.reviewNativeHideJournal), keyEquivalent: "")
        gestureItem = NSMenuItem(title: L10n.text("Enable Double-click Quick Hide"), action: #selector(AppDelegate.toggleQuickHideGesture), keyEquivalent: "")
        hotKeyItem = NSMenuItem(title: L10n.text("Enable Quick Hide Shortcut (Control–Option–H)"), action: #selector(AppDelegate.toggleQuickHideHotKey), keyEquivalent: "")
        loginItem = NSMenuItem(
            title: L10n.text("Launch at Login"),
            action: #selector(AppDelegate.toggleLaunchAtLogin),
            keyEquivalent: ""
        )
        if fileOrganizationAvailable {
            fileOrganizationToggleItem = NSMenuItem(
                title: L10n.text("Enable Finder Integration"),
                action: #selector(AppDelegate.toggleFileOrganization),
                keyEquivalent: ""
            )
            typeGroupingItem = NSMenuItem(
                title: L10n.text("Group Similar File Types"),
                action: #selector(AppDelegate.toggleTypeGrouping),
                keyEquivalent: ""
            )
            fileMembershipItem = NSMenuItem(
                title: L10n.text("Preview Zone Membership…"),
                action: #selector(AppDelegate.previewZoneMembership),
                keyEquivalent: ""
            )
            arrangeFilesItem = NSMenuItem(
                title: L10n.text("Arrange Icons in Zones…"),
                action: #selector(AppDelegate.arrangeDesktopIcons),
                keyEquivalent: ""
            )
            resizeReflowItem = NSMenuItem(
                title: L10n.text("Resize Zones & Reflow Icons…"),
                action: #selector(AppDelegate.toggleResizeReflow),
                keyEquivalent: ""
            )
            undoFileArrangementItem = NSMenuItem(
                title: L10n.text("Undo Last Icon Arrangement"),
                action: #selector(AppDelegate.undoDesktopIconArrangement),
                keyEquivalent: ""
            )
        } else {
            fileOrganizationToggleItem = nil
            typeGroupingItem = nil
            fileMembershipItem = nil
            arrangeFilesItem = nil
            resizeReflowItem = nil
            undoFileArrangementItem = nil
        }

        super.init()
        menuTarget = target

        if let button = statusItem.button {
            button.image = NSImage(
                systemSymbolName: "rectangle.3.group",
                accessibilityDescription: "Desktop Zones"
            )
            if button.image == nil {
                button.title = "DZ"
            }
        }

        let menu = NSMenu()
        menu.autoenablesItems = false
        let title = NSMenuItem(title: "Desktop Zones", action: nil, keyEquivalent: "")
        title.isEnabled = false
        menu.addItem(title)
        menu.addItem(.separator())

        editItem.target = target
        editItem.keyEquivalentModifierMask = [.command, .option]
        menu.addItem(editItem)

        lockItem.target = target
        lockItem.keyEquivalentModifierMask = [.command, .option]
        menu.addItem(lockItem)
        presentationWarningItem.isHidden = true
        presentationWarningItem.isEnabled = false
        menu.addItem(presentationWarningItem)
        panelsItem.target = target
        menu.addItem(panelsItem)
        quickItem.target = target
        gestureItem.target = target
        menu.addItem(quickItem)
        nativeHideRecoveryItem.target = target
        nativeHideRecoveryItem.isHidden = true
        nativeHideRecoveryItem.isEnabled = false
        menu.addItem(nativeHideRecoveryItem)
        menu.addItem(gestureItem)
        hotKeyItem.target = target
        menu.addItem(hotKeyItem)
        menu.addItem(.separator())

        let addItem = NSMenuItem(
            title: L10n.text("Add Zone"),
            action: #selector(AppDelegate.addZone),
            keyEquivalent: "n"
        )
        addItem.target = target
        addItem.keyEquivalentModifierMask = [.command, .option]
        menu.addItem(addItem)
        let displayRoot = NSMenuItem(title: L10n.text("Add Zone on Display"), action: nil, keyEquivalent: "")
        displayRoot.submenu = displayMenu
        menu.addItem(displayRoot)
        manualItems = [gestureItem, hotKeyItem, addItem, displayRoot]

        for (title, action) in [(L10n.text("Export Layout…"), #selector(AppDelegate.exportLayout)),
                                (L10n.text("Import Layout…"), #selector(AppDelegate.importLayout))] {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
            item.target = target
            menu.addItem(item)
            manualItems.append(item)
        }

        for (title, action) in [(L10n.text("Save Layout Profile…"), #selector(AppDelegate.saveLayoutProfile)),
                                (L10n.text("Restore / Remove Profile…"), #selector(AppDelegate.restoreLayoutProfile))] {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
            item.target = target
            menu.addItem(item)
            profileCommandItems.append(item)
        }
        let autoProfiles = NSMenuItem(title: L10n.text("Automatic Profiles (This Session)"), action: #selector(AppDelegate.toggleAutomaticProfiles), keyEquivalent: "")
        autoProfiles.target = target
        menu.addItem(autoProfiles)
        automaticProfilesItem = autoProfiles

        let resetItem = NSMenuItem(
            title: L10n.text("Reset Layout"),
            action: #selector(AppDelegate.resetLayout),
            keyEquivalent: ""
        )
        resetItem.target = target
        menu.addItem(resetItem)
        menu.addItem(.separator())

        let appearanceItem = NSMenuItem(
            title: L10n.text("Appearance…"),
            action: #selector(AppDelegate.showAppearance),
            keyEquivalent: ","
        )
        appearanceItem.target = target
        appearanceItem.keyEquivalentModifierMask = [.command]
        menu.addItem(appearanceItem)
        let general = NSMenuItem(title: L10n.text("General Settings…"), action: #selector(AppDelegate.showGeneralSettings), keyEquivalent: "")
        general.target = target
        menu.addItem(general)
        let diagnostics = NSMenuItem(title: L10n.text("Diagnostics…"), action: #selector(AppDelegate.showDiagnostics), keyEquivalent: "")
        diagnostics.target = target
        menu.addItem(diagnostics)

        let refreshWallpaperItem = NSMenuItem(
            title: L10n.text("Refresh Wallpaper"),
            action: #selector(AppDelegate.refreshWallpaper),
            keyEquivalent: "r"
        )
        refreshWallpaperItem.target = target
        refreshWallpaperItem.keyEquivalentModifierMask = [.command, .option]
        menu.addItem(refreshWallpaperItem)
        manualItems.append(contentsOf: [autoProfiles, resetItem, appearanceItem, general, diagnostics, refreshWallpaperItem])

        if let fileOrganizationToggleItem,
           let typeGroupingItem,
           let fileMembershipItem,
           let arrangeFilesItem,
           let resizeReflowItem,
           let undoFileArrangementItem {
            menu.addItem(.separator())
            let rootItem = NSMenuItem(
                title: L10n.text("File Organization (Experimental)"),
                action: nil,
                keyEquivalent: ""
            )
            let submenu = NSMenu(title: L10n.text("File Organization (Experimental)"))
            submenu.autoenablesItems = false
            for item in [
                fileOrganizationToggleItem,
                typeGroupingItem,
                fileMembershipItem,
                arrangeFilesItem,
                resizeReflowItem,
                undoFileArrangementItem,
            ] {
                item.target = target
                submenu.addItem(item)
            }
            submenu.addItem(.separator())
            let capture = NSMenuItem(title: L10n.text("Save Current Groups…"), action: #selector(AppDelegate.capturePersistentGroups), keyEquivalent: "")
            let restore = NSMenuItem(title: L10n.text("Restore Saved Groups…"), action: #selector(AppDelegate.arrangePersistentGroups), keyEquivalent: "")
            for item in [capture, restore] {
                item.target = target
                item.isEnabled = false
                submenu.addItem(item)
            }
            let rules = NSMenuItem(title: L10n.text("Apply Organization Rules…"), action: #selector(AppDelegate.applyOrganizationRules), keyEquivalent: "")
            rules.target = target
            rules.isEnabled = false
            submenu.addItem(rules)
            applyRulesItem = rules
            let auto = NSMenuItem(title: L10n.text("Automatic Organization (This Session)"), action: #selector(AppDelegate.toggleAutoOrganization), keyEquivalent: "")
            auto.target = target
            auto.isEnabled = false
            submenu.addItem(auto)
            autoRulesItem = auto
            let multi = NSMenuItem(title: L10n.text("Experimental Multi-display Finder"), action: #selector(AppDelegate.toggleMultiDisplayFinder), keyEquivalent: "")
            multi.target = target
            submenu.addItem(multi)
            multiFinderItem = multi
            let cancel = NSMenuItem(title: L10n.text("Cancel Finder Operation"), action: #selector(AppDelegate.cancelFinderOperation), keyEquivalent: "")
            cancel.target = target
            cancel.isEnabled = false
            cancel.isHidden = true
            submenu.addItem(cancel)
            cancelOperationItem = cancel
            let recovery = NSMenuItem(title: L10n.text("Recover Interrupted Arrangement…"), action: #selector(AppDelegate.recoverInterruptedOperation), keyEquivalent: "")
            recovery.target = target
            recovery.isEnabled = false
            submenu.addItem(recovery)
            recoveryItem = recovery
            let archive = NSMenuItem(title: L10n.text("Archive Unresolved Operation…"), action: #selector(AppDelegate.archiveInterruptedOperation), keyEquivalent: "")
            archive.target = target
            archive.isEnabled = false
            submenu.addItem(archive)
            archiveRecoveryItem = archive
            let drag = NSMenuItem(title: L10n.text("Remember Native Desktop Drags (This Session)"), action: #selector(AppDelegate.toggleNativeDragTracking), keyEquivalent: "")
            drag.target = target
            drag.isEnabled = false
            submenu.addItem(drag)
            dragTrackingItem = drag
            captureGroupsItem = capture
            restoreGroupsItem = restore
            submenu.insertItem(.separator(), at: 1)
            rootItem.submenu = submenu
            menu.addItem(rootItem)
        }
        menu.addItem(.separator())

        loginItem.target = target
        menu.addItem(loginItem)
        menu.addItem(.separator())

        let quitItem = NSMenuItem(
            title: L10n.text("Quit Desktop Zones"),
            action: #selector(AppDelegate.quitApplication),
            keyEquivalent: "q"
        )
        quitItem.target = target
        menu.addItem(quitItem)

        menu.delegate = self
        statusItem.menu = menu
        update(mode: .locked)
        update(loginItemState: .disabled)
        update(
            operationsAvailable: true,
            fileOrganizationEnabled: false,
            groupByType: false,
            canUndoFileOrganization: false,
            hasPendingResizeReflow: false
        )
    }

    func update(presentationBudgetExceeded: Bool) {
        presentationWarningItem.isHidden = !presentationBudgetExceeded
    }

    func update(mode: LayoutMode) {
        panelsItem.isEnabled = mode == .locked
        quickItem.isEnabled = mode == .locked
        editItem.isEnabled = mode != .editing
        editItem.state = mode == .editing ? .on : .off
        lockItem.isEnabled = mode != .locked
        lockItem.state = mode == .locked ? .on : .off
    }

    func update(nativeDragTracking: Bool, available: Bool) {
        dragTrackingItem?.state = nativeDragTracking ? .on : .off
        dragTrackingItem?.isEnabled = nativeDragTracking || available
    }

    func update(recoveryPending: Bool, enabled: Bool, operationActive: Bool) {
        recoveryItem?.isEnabled = recoveryPending && enabled && !operationActive
        recoveryItem?.state = recoveryPending ? .on : .off
        archiveRecoveryItem?.isEnabled = recoveryPending && !operationActive
    }

    func updateOperationState(active: Bool, cancelling: Bool, manualAllowed: Bool,
                              mode: LayoutMode, quickHidden: Bool, hasPendingResizeReflow: Bool) {
        panelsItem.isEnabled = manualAllowed && mode == .locked
        quickItem.isEnabled = quickHidden || (manualAllowed && mode == .locked)
        editItem.isEnabled = manualAllowed && mode != .editing
        // A cancelled or failed reflow can leave the layout locked while
        // preserving its captured session. Offer a direct retry when idle.
        lockItem.isEnabled = manualAllowed && (mode != .locked || hasPendingResizeReflow)
        lockItem.title = mode == .locked && hasPendingResizeReflow
            ? L10n.text("Reflow Icons") : L10n.text("Lock Layout")
        multiFinderItem?.isEnabled = manualAllowed
        for item in manualItems { item.isEnabled = manualAllowed }
        cancelOperationItem?.isHidden = !active
        cancelOperationItem?.isEnabled = active && !cancelling
        cancelOperationItem?.title = cancelling
            ? L10n.text("Waiting for Finder to Finish Reading…")
            : L10n.text("Cancel Finder Operation")
        cancelOperationItem?.toolTip = L10n.text("Cancellation discards the result; an already sent AppleEvent must finish. A published recovery journal is preserved.")
        fileOrganizationToggleItem?.isEnabled = manualAllowed
        if !manualAllowed {
            // Other update methods restore feature-specific eligibility on
            // the next refresh. Leave running watchers available to stop.
            loginItem.isEnabled = false
            recoveryItem?.isEnabled = false
            archiveRecoveryItem?.isEnabled = false
            if autoRulesItem?.state != .on { autoRulesItem?.isEnabled = false }
            if dragTrackingItem?.state != .on { dragTrackingItem?.isEnabled = false }
            typeGroupingItem?.isEnabled = false
            fileMembershipItem?.isEnabled = false
            resizeReflowItem?.isEnabled = false
            arrangeFilesItem?.isEnabled = false
            undoFileArrangementItem?.isEnabled = false
            captureGroupsItem?.isEnabled = false
            restoreGroupsItem?.isEnabled = false
            applyRulesItem?.isEnabled = false
        }
    }

    func update(multiDisplayFinder: Bool) { multiFinderItem?.state = multiDisplayFinder ? .on : .off }

    func update(profileCommandsAvailable: Bool) {
        for item in profileCommandItems { item.isEnabled = profileCommandsAvailable }
    }

    func update(automaticProfiles: Bool) {
        automaticProfilesItem?.state = automaticProfiles ? .on : .off
    }

    func update(autoOrganization: Bool, available: Bool, error: String?) {
        autoRulesItem?.state = autoOrganization ? .on : .off
        autoRulesItem?.isEnabled = autoOrganization || available
        autoRulesItem?.toolTip = error
        autoRulesItem?.title = error == nil ? L10n.text("Automatic Organization (This Session)") : L10n.text("Automatic Organization (Stopped — Retry)")
    }

    func update(savedGroups: Bool, enabled: Bool) {
        applyRulesItem?.isEnabled = enabled
        captureGroupsItem?.isEnabled = enabled
        restoreGroupsItem?.isEnabled = enabled && savedGroups
    }

    func update(displays: [(id: String, name: String)]) {
        guard !displaySignature.elementsEqual(displays, by: { $0.id == $1.id && $0.name == $1.name }) else { return }
        displaySignature = displays
        displayMenu.removeAllItems()
        for (index, display) in displays.enumerated() {
            let item = NSMenuItem(title: "\(index + 1). \(display.name)",
                action: #selector(AppDelegate.addZoneOnDisplay(_:)), keyEquivalent: "")
            item.representedObject = display.id
            item.target = menuTarget
            displayMenu.addItem(item)
        }
    }

    func update(nativeHideRecoveryPending: Bool, available: Bool) {
        nativeHideRecoveryItem.isHidden = !nativeHideRecoveryPending
        nativeHideRecoveryItem.isEnabled = nativeHideRecoveryPending && available
        nativeHideRecoveryItem.state = nativeHideRecoveryPending ? .mixed : .off
    }

    func update(quickHidden: Bool) {
        quickItem.title = quickHidden ? L10n.text("Restore Desktop") : L10n.text("Quick Hide Desktop (Experimental)")
        quickItem.state = quickHidden ? .on : .off
    }

    func update(quickHotKeyEnabled: Bool, shortcut: String) {
        hotKeyItem.state = quickHotKeyEnabled ? .on : .off
        hotKeyItem.title = L10n.text("Enable Quick Hide Shortcut (") + shortcut + ")"
    }

    func update(quickGestureEnabled: Bool) {
        gestureItem.state = quickGestureEnabled ? .on : .off
    }

    func update(panelsHidden: Bool) {
        panelsItem.title = panelsHidden ? L10n.text("Show Zone Panels") : L10n.text("Hide Zone Panels")
        panelsItem.state = panelsHidden ? .on : .off
    }

    func update(loginItemState: LoginItemState) {
        switch loginItemState {
        case .disabled:
            loginItem.title = L10n.text("Launch at Login")
            loginItem.state = .off
            loginItem.isEnabled = true
        case .enabled:
            loginItem.title = L10n.text("Launch at Login")
            loginItem.state = .on
            loginItem.isEnabled = true
        case .requiresApproval:
            loginItem.title = L10n.text("Launch at Login (Needs Approval)…")
            loginItem.state = .mixed
            loginItem.isEnabled = true
        case .legacyNeedsCleanup:
            loginItem.title = L10n.text("Launch at Login (Clean Up Legacy Registration)…")
            loginItem.state = .mixed
            loginItem.isEnabled = true
        case .unavailable:
            loginItem.title = L10n.text("Launch at Login (Unavailable)")
            loginItem.state = .off
            loginItem.isEnabled = false
        case .updating:
            loginItem.title = L10n.text("Updating Launch at Login…")
            loginItem.state = .mixed
            loginItem.isEnabled = false
        }
    }

    func update(
        operationsAvailable: Bool,
        fileOrganizationEnabled: Bool,
        groupByType: Bool,
        canUndoFileOrganization: Bool,
        hasPendingResizeReflow: Bool
    ) {
        fileOrganizationToggleItem?.state = fileOrganizationEnabled ? .on : .off
        typeGroupingItem?.isEnabled = fileOrganizationEnabled
        typeGroupingItem?.state = groupByType ? .on : .off
        fileMembershipItem?.isEnabled = fileOrganizationEnabled
        arrangeFilesItem?.isEnabled = fileOrganizationEnabled && operationsAvailable
        resizeReflowItem?.isEnabled = fileOrganizationEnabled && (operationsAvailable || hasPendingResizeReflow)
        resizeReflowItem?.title = hasPendingResizeReflow
            ? L10n.text("Cancel Pending Resize Reflow…")
            : L10n.text("Resize Zones & Reflow Icons…")
        resizeReflowItem?.state = hasPendingResizeReflow ? .on : .off
        undoFileArrangementItem?.isEnabled = fileOrganizationEnabled && canUndoFileOrganization && operationsAvailable
        if !operationsAvailable {
            applyRulesItem?.isEnabled = false
            restoreGroupsItem?.isEnabled = false
        }
    }

    func menuWillOpen(_ menu: NSMenu) {
        onMenuWillOpen?()
    }
}
