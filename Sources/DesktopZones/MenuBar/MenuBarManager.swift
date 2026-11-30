import AppKit

@MainActor
final class MenuBarManager: NSObject, NSMenuDelegate {
    private let statusItem: NSStatusItem
    private let editItem: NSMenuItem
    private let lockItem: NSMenuItem
    private let loginItem: NSMenuItem
    private let panelsItem: NSMenuItem
    private let quickItem: NSMenuItem
    private let gestureItem: NSMenuItem
    private let hotKeyItem: NSMenuItem
    private let displayMenu = NSMenu(title: "Add Zone on Display")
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
    private var multiFinderItem: NSMenuItem?
    private var recoveryItem: NSMenuItem?
    private var dragTrackingItem: NSMenuItem?
    var onMenuWillOpen: (() -> Void)?

    init(target: AnyObject, fileOrganizationAvailable: Bool = false) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        editItem = NSMenuItem(
            title: "Edit Layout",
            action: #selector(AppDelegate.editLayout),
            keyEquivalent: "e"
        )
        lockItem = NSMenuItem(
            title: "Lock Layout",
            action: #selector(AppDelegate.lockLayout),
            keyEquivalent: "l"
        )
        panelsItem = NSMenuItem(title: "Hide Zone Panels", action: #selector(AppDelegate.togglePanelsHidden), keyEquivalent: "")
        quickItem = NSMenuItem(title: "Quick Hide Desktop (Experimental)", action: #selector(AppDelegate.toggleQuickHide), keyEquivalent: "")
        gestureItem = NSMenuItem(title: "Enable Double-click Quick Hide", action: #selector(AppDelegate.toggleQuickHideGesture), keyEquivalent: "")
        hotKeyItem = NSMenuItem(title: "Enable Quick Hide Shortcut (Control–Option–H)", action: #selector(AppDelegate.toggleQuickHideHotKey), keyEquivalent: "")
        loginItem = NSMenuItem(
            title: "Launch at Login",
            action: #selector(AppDelegate.toggleLaunchAtLogin),
            keyEquivalent: ""
        )
        if fileOrganizationAvailable {
            fileOrganizationToggleItem = NSMenuItem(
                title: "Enable Finder Integration",
                action: #selector(AppDelegate.toggleFileOrganization),
                keyEquivalent: ""
            )
            typeGroupingItem = NSMenuItem(
                title: "Group Similar File Types",
                action: #selector(AppDelegate.toggleTypeGrouping),
                keyEquivalent: ""
            )
            fileMembershipItem = NSMenuItem(
                title: "Preview Zone Membership…",
                action: #selector(AppDelegate.previewZoneMembership),
                keyEquivalent: ""
            )
            arrangeFilesItem = NSMenuItem(
                title: "Arrange Icons in Zones…",
                action: #selector(AppDelegate.arrangeDesktopIcons),
                keyEquivalent: ""
            )
            resizeReflowItem = NSMenuItem(
                title: "Resize Zones & Reflow Icons…",
                action: #selector(AppDelegate.toggleResizeReflow),
                keyEquivalent: ""
            )
            undoFileArrangementItem = NSMenuItem(
                title: "Undo Last Icon Arrangement",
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
        panelsItem.target = target
        menu.addItem(panelsItem)
        quickItem.target = target
        gestureItem.target = target
        menu.addItem(quickItem)
        menu.addItem(gestureItem)
        hotKeyItem.target = target
        menu.addItem(hotKeyItem)
        menu.addItem(.separator())

        let addItem = NSMenuItem(
            title: "Add Zone",
            action: #selector(AppDelegate.addZone),
            keyEquivalent: "n"
        )
        addItem.target = target
        addItem.keyEquivalentModifierMask = [.command, .option]
        menu.addItem(addItem)
        let displayRoot = NSMenuItem(title: "Add Zone on Display", action: nil, keyEquivalent: "")
        displayRoot.submenu = displayMenu
        menu.addItem(displayRoot)

        for (title, action) in [("Export Layout…", #selector(AppDelegate.exportLayout)),
                                ("Import Layout…", #selector(AppDelegate.importLayout))] {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
            item.target = target
            menu.addItem(item)
        }

        for (title, action) in [("Save Layout Profile…", #selector(AppDelegate.saveLayoutProfile)),
                                ("Restore / Remove Profile…", #selector(AppDelegate.restoreLayoutProfile))] {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
            item.target = target
            menu.addItem(item)
        }
        let autoProfiles = NSMenuItem(title: "Automatic Profiles (This Session)", action: #selector(AppDelegate.toggleAutomaticProfiles), keyEquivalent: "")
        autoProfiles.target = target
        menu.addItem(autoProfiles)
        automaticProfilesItem = autoProfiles

        let resetItem = NSMenuItem(
            title: "Reset Layout",
            action: #selector(AppDelegate.resetLayout),
            keyEquivalent: ""
        )
        resetItem.target = target
        menu.addItem(resetItem)
        menu.addItem(.separator())

        let appearanceItem = NSMenuItem(
            title: "Appearance…",
            action: #selector(AppDelegate.showAppearance),
            keyEquivalent: ","
        )
        appearanceItem.target = target
        appearanceItem.keyEquivalentModifierMask = [.command]
        menu.addItem(appearanceItem)
        let general = NSMenuItem(title: "General Settings…", action: #selector(AppDelegate.showGeneralSettings), keyEquivalent: "")
        general.target = target
        menu.addItem(general)

        let refreshWallpaperItem = NSMenuItem(
            title: "Refresh Wallpaper",
            action: #selector(AppDelegate.refreshWallpaper),
            keyEquivalent: "r"
        )
        refreshWallpaperItem.target = target
        refreshWallpaperItem.keyEquivalentModifierMask = [.command, .option]
        menu.addItem(refreshWallpaperItem)

        if let fileOrganizationToggleItem,
           let typeGroupingItem,
           let fileMembershipItem,
           let arrangeFilesItem,
           let resizeReflowItem,
           let undoFileArrangementItem {
            menu.addItem(.separator())
            let rootItem = NSMenuItem(
                title: "File Organization (Experimental)",
                action: nil,
                keyEquivalent: ""
            )
            let submenu = NSMenu(title: "File Organization (Experimental)")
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
            let capture = NSMenuItem(title: "Save Current Groups…", action: #selector(AppDelegate.capturePersistentGroups), keyEquivalent: "")
            let restore = NSMenuItem(title: "Restore Saved Groups…", action: #selector(AppDelegate.arrangePersistentGroups), keyEquivalent: "")
            for item in [capture, restore] {
                item.target = target
                item.isEnabled = false
                submenu.addItem(item)
            }
            let rules = NSMenuItem(title: "Apply Organization Rules…", action: #selector(AppDelegate.applyOrganizationRules), keyEquivalent: "")
            rules.target = target
            rules.isEnabled = false
            submenu.addItem(rules)
            applyRulesItem = rules
            let auto = NSMenuItem(title: "Automatic Organization (This Session)", action: #selector(AppDelegate.toggleAutoOrganization), keyEquivalent: "")
            auto.target = target
            auto.isEnabled = false
            submenu.addItem(auto)
            autoRulesItem = auto
            let multi = NSMenuItem(title: "Experimental Multi-display Finder", action: #selector(AppDelegate.toggleMultiDisplayFinder), keyEquivalent: "")
            multi.target = target
            submenu.addItem(multi)
            multiFinderItem = multi
            let recovery = NSMenuItem(title: "Recover Interrupted Arrangement…", action: #selector(AppDelegate.recoverInterruptedOperation), keyEquivalent: "")
            recovery.target = target
            recovery.isEnabled = false
            submenu.addItem(recovery)
            recoveryItem = recovery
            let drag = NSMenuItem(title: "Remember Native Desktop Drags (This Session)", action: #selector(AppDelegate.toggleNativeDragTracking), keyEquivalent: "")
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
            title: "Quit Desktop Zones",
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
            fileOrganizationEnabled: false,
            groupByType: false,
            canUndoFileOrganization: false,
            hasPendingResizeReflow: false
        )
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

    func update(recoveryPending: Bool, enabled: Bool) {
        recoveryItem?.isEnabled = recoveryPending && enabled
        recoveryItem?.state = recoveryPending ? .on : .off
    }

    func update(multiDisplayFinder: Bool) { multiFinderItem?.state = multiDisplayFinder ? .on : .off }

    func update(automaticProfiles: Bool) {
        automaticProfilesItem?.state = automaticProfiles ? .on : .off
    }

    func update(autoOrganization: Bool, available: Bool, error: String?) {
        autoRulesItem?.state = autoOrganization ? .on : .off
        autoRulesItem?.isEnabled = autoOrganization || available
        autoRulesItem?.toolTip = error
        autoRulesItem?.title = error == nil ? "Automatic Organization (This Session)" : "Automatic Organization (Stopped — Retry)"
    }

    func update(savedGroups: Bool, enabled: Bool) {
        applyRulesItem?.isEnabled = enabled
        captureGroupsItem?.isEnabled = enabled
        restoreGroupsItem?.isEnabled = enabled && savedGroups
    }

    func update(displays: [(id: String, name: String)]) {
        displayMenu.removeAllItems()
        for (index, display) in displays.enumerated() {
            let item = NSMenuItem(title: "\(index + 1). \(display.name)",
                action: #selector(AppDelegate.addZoneOnDisplay(_:)), keyEquivalent: "")
            item.representedObject = display.id
            item.target = menuTarget
            displayMenu.addItem(item)
        }
    }

    func update(quickHidden: Bool) {
        quickItem.title = quickHidden ? "Restore Desktop" : "Quick Hide Desktop (Experimental)"
        quickItem.state = quickHidden ? .on : .off
    }

    func update(quickHotKeyEnabled: Bool, shortcut: String) {
        hotKeyItem.state = quickHotKeyEnabled ? .on : .off
        hotKeyItem.title = "Enable Quick Hide Shortcut (" + shortcut + ")"
    }

    func update(quickGestureEnabled: Bool) {
        gestureItem.state = quickGestureEnabled ? .on : .off
    }

    func update(panelsHidden: Bool) {
        panelsItem.title = panelsHidden ? "Show Zone Panels" : "Hide Zone Panels"
        panelsItem.state = panelsHidden ? .on : .off
    }

    func update(loginItemState: LoginItemState) {
        switch loginItemState {
        case .disabled:
            loginItem.title = "Launch at Login"
            loginItem.state = .off
            loginItem.isEnabled = true
        case .enabled:
            loginItem.title = "Launch at Login"
            loginItem.state = .on
            loginItem.isEnabled = true
        case .requiresApproval:
            loginItem.title = "Launch at Login (Needs Approval)…"
            loginItem.state = .mixed
            loginItem.isEnabled = true
        case .unavailable:
            loginItem.title = "Launch at Login (Unavailable)"
            loginItem.state = .off
            loginItem.isEnabled = false
        }
    }

    func update(
        fileOrganizationEnabled: Bool,
        groupByType: Bool,
        canUndoFileOrganization: Bool,
        hasPendingResizeReflow: Bool
    ) {
        fileOrganizationToggleItem?.state = fileOrganizationEnabled ? .on : .off
        typeGroupingItem?.isEnabled = fileOrganizationEnabled
        typeGroupingItem?.state = groupByType ? .on : .off
        fileMembershipItem?.isEnabled = fileOrganizationEnabled
        arrangeFilesItem?.isEnabled = fileOrganizationEnabled
        resizeReflowItem?.isEnabled = fileOrganizationEnabled
        resizeReflowItem?.title = hasPendingResizeReflow
            ? "Cancel Pending Resize Reflow…"
            : "Resize Zones & Reflow Icons…"
        resizeReflowItem?.state = hasPendingResizeReflow ? .on : .off
        undoFileArrangementItem?.isEnabled = fileOrganizationEnabled && canUndoFileOrganization
    }

    func menuWillOpen(_ menu: NSMenu) {
        onMenuWillOpen?()
    }
}
