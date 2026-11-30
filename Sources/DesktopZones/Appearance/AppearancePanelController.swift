import AppKit

@MainActor
final class AppearancePanelController: NSWindowController {
    private let store: AppearanceStore
    private let rendererControl = NSSegmentedControl()
    private let wallpaperToneLabel = NSTextField(labelWithString: L10n.text("Wallpaper Tone"))
    private let wallpaperToneControl = NSSegmentedControl()
    private let transparencySlider = NSSlider()
    private let transparencyValue = NSTextField(labelWithString: "")
    private let glassSlider = NSSlider()
    private let glassValue = NSTextField(labelWithString: "")
    private let blurLabel = NSTextField(labelWithString: L10n.text("Background Blur"))
    private let blurSlider = NSSlider()
    private let blurValue = NSTextField(labelWithString: "")

    init(store: AppearanceStore) {
        self.store = store

        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 420, height: 420),
            styleMask: [.titled, .closable, .utilityWindow],
            backing: .buffered,
            defer: false
        )
        panel.title = L10n.text("Zone Appearance")
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.level = .floating
        panel.collectionBehavior = [.moveToActiveSpace]

        super.init(window: panel)
        configureContent()
        refreshControls()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func show() {
        refreshControls()
        guard let window else { return }
        window.center()
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    private func configureContent() {
        guard let contentView = window?.contentView else { return }

        let transparencyLabel = NSTextField(labelWithString: L10n.text("Transparency"))
        let glassLabel = NSTextField(labelWithString: L10n.text("Glass Presence"))
        let rendererLabel = NSTextField(labelWithString: L10n.text("Renderer"))
        for label in [rendererLabel, wallpaperToneLabel, transparencyLabel, glassLabel, blurLabel] {
            label.font = .systemFont(ofSize: 13, weight: .medium)
        }

        rendererControl.segmentCount = GlassRenderer.allCases.count
        for (index, renderer) in GlassRenderer.allCases.enumerated() {
            rendererControl.setLabel(renderer.displayName, forSegment: index)
        }
        rendererControl.setAccessibilityLabel(rendererLabel.stringValue)
        rendererControl.trackingMode = .selectOne
        rendererControl.target = self
        rendererControl.action = #selector(rendererChanged)

        wallpaperToneControl.segmentCount = WallpaperTone.allCases.count
        for (index, tone) in WallpaperTone.allCases.enumerated() {
            wallpaperToneControl.setLabel(tone.displayName, forSegment: index)
        }
        wallpaperToneControl.setAccessibilityLabel(wallpaperToneLabel.stringValue)
        wallpaperToneControl.trackingMode = .selectOne
        wallpaperToneControl.target = self
        wallpaperToneControl.action = #selector(wallpaperToneChanged)

        configure(slider: transparencySlider, action: #selector(transparencyChanged))
        configure(slider: glassSlider, action: #selector(glassChanged))
        configure(slider: blurSlider, action: #selector(blurChanged))
        transparencySlider.setAccessibilityLabel(transparencyLabel.stringValue)
        glassSlider.setAccessibilityLabel(glassLabel.stringValue)
        blurSlider.setAccessibilityLabel(blurLabel.stringValue)

        for value in [transparencyValue, glassValue, blurValue] {
            value.alignment = .right
            value.font = .monospacedDigitSystemFont(ofSize: 12, weight: .regular)
            value.textColor = .secondaryLabelColor
        }

        let resetButton = NSButton(
            title: L10n.text("Restore Defaults"),
            target: self,
            action: #selector(restoreDefaults)
        )
        resetButton.bezelStyle = .rounded

        [
            rendererLabel,
            rendererControl,
            wallpaperToneLabel,
            wallpaperToneControl,
            transparencyLabel,
            transparencySlider,
            transparencyValue,
            glassLabel,
            glassSlider,
            glassValue,
            blurLabel,
            blurSlider,
            blurValue,
            resetButton,
        ].forEach {
            $0.translatesAutoresizingMaskIntoConstraints = false
            contentView.addSubview($0)
        }

        NSLayoutConstraint.activate([
            rendererLabel.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 20),
            rendererLabel.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 20),
            rendererControl.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 20),
            rendererControl.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -20),
            rendererControl.topAnchor.constraint(equalTo: rendererLabel.bottomAnchor, constant: 7),

            wallpaperToneLabel.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 20),
            wallpaperToneLabel.topAnchor.constraint(equalTo: rendererControl.bottomAnchor, constant: 20),
            wallpaperToneControl.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 20),
            wallpaperToneControl.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -20),
            wallpaperToneControl.topAnchor.constraint(equalTo: wallpaperToneLabel.bottomAnchor, constant: 7),

            transparencyLabel.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 20),
            transparencyLabel.topAnchor.constraint(equalTo: wallpaperToneControl.bottomAnchor, constant: 20),
            transparencyValue.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -20),
            transparencyValue.centerYAnchor.constraint(equalTo: transparencyLabel.centerYAnchor),
            transparencyValue.widthAnchor.constraint(equalToConstant: 44),

            transparencySlider.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 20),
            transparencySlider.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -20),
            transparencySlider.topAnchor.constraint(equalTo: transparencyLabel.bottomAnchor, constant: 7),

            glassLabel.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 20),
            glassLabel.topAnchor.constraint(equalTo: transparencySlider.bottomAnchor, constant: 18),
            glassValue.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -20),
            glassValue.centerYAnchor.constraint(equalTo: glassLabel.centerYAnchor),
            glassValue.widthAnchor.constraint(equalToConstant: 44),

            glassSlider.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 20),
            glassSlider.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -20),
            glassSlider.topAnchor.constraint(equalTo: glassLabel.bottomAnchor, constant: 7),

            blurLabel.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 20),
            blurLabel.topAnchor.constraint(equalTo: glassSlider.bottomAnchor, constant: 18),
            blurValue.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -20),
            blurValue.centerYAnchor.constraint(equalTo: blurLabel.centerYAnchor),
            blurValue.widthAnchor.constraint(equalToConstant: 44),

            blurSlider.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 20),
            blurSlider.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -20),
            blurSlider.topAnchor.constraint(equalTo: blurLabel.bottomAnchor, constant: 7),

            resetButton.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -20),
            resetButton.topAnchor.constraint(equalTo: blurSlider.bottomAnchor, constant: 16),
            resetButton.bottomAnchor.constraint(lessThanOrEqualTo: contentView.bottomAnchor, constant: -16),
        ])
    }

    private func configure(slider: NSSlider, action: Selector) {
        slider.minValue = 0
        slider.maxValue = 100
        // Core Image may regenerate all visible wallpaper crops after a change.
        // Commit on release instead of repeatedly rebuilding during a drag.
        slider.isContinuous = false
        slider.target = self
        slider.action = action
    }

    private func refreshControls() {
        let settings = store.settings
        rendererControl.selectedSegment = GlassRenderer.allCases.firstIndex(of: settings.renderer) ?? 0
        wallpaperToneControl.selectedSegment = WallpaperTone.allCases.firstIndex(of: settings.wallpaperTone) ?? 0
        transparencySlider.doubleValue = settings.transparency * 100
        glassSlider.doubleValue = settings.glassPresence * 100
        blurSlider.doubleValue = settings.backgroundBlur * 100
        refreshLabels()
        refreshEnabledState()
    }

    private func refreshLabels() {
        transparencyValue.stringValue = "\(Int(transparencySlider.doubleValue.rounded()))%"
        glassValue.stringValue = "\(Int(glassSlider.doubleValue.rounded()))%"
        blurValue.stringValue = "\(Int(blurSlider.doubleValue.rounded()))%"
    }

    private func refreshEnabledState() {
        let wallpaperSelected = GlassRenderer.resolved(saved: store.settings.renderer) == .wallpaperGlass
        blurLabel.textColor = wallpaperSelected ? .labelColor : .disabledControlTextColor
        wallpaperToneLabel.textColor = wallpaperSelected ? .labelColor : .disabledControlTextColor
        wallpaperToneControl.isEnabled = wallpaperSelected
        blurSlider.isEnabled = wallpaperSelected
        blurValue.textColor = wallpaperSelected ? .secondaryLabelColor : .disabledControlTextColor
    }

    @objc private func rendererChanged() {
        let index = rendererControl.selectedSegment
        guard GlassRenderer.allCases.indices.contains(index) else { return }
        store.update(renderer: GlassRenderer.allCases[index])
        refreshEnabledState()
    }

    @objc private func transparencyChanged() {
        store.update(transparency: transparencySlider.doubleValue / 100)
        refreshLabels()
    }

    @objc private func wallpaperToneChanged() {
        let index = wallpaperToneControl.selectedSegment
        guard WallpaperTone.allCases.indices.contains(index) else { return }
        store.update(wallpaperTone: WallpaperTone.allCases[index])
    }

    @objc private func glassChanged() {
        store.update(glassPresence: glassSlider.doubleValue / 100)
        refreshLabels()
    }

    @objc private func blurChanged() {
        store.update(backgroundBlur: blurSlider.doubleValue / 100)
        refreshLabels()
    }

    @objc private func restoreDefaults() {
        store.reset()
        refreshControls()
    }
}
