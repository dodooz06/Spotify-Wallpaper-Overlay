import AppKit
import SwiftUI
import ServiceManagement
import Darwin
import UniformTypeIdentifiers

final class AppDelegate: NSObject, NSApplicationDelegate {
    /// Posted by a second launch so the running copy opens its window instead.
    static let showSettingsNotification = Notification.Name(
        "com.samfinchett.spotifywallpaper.showSettings")

    private let spotify = SpotifyClient()
    private let overlay = OverlayController()
    private let canvas = CanvasClient()
    private lazy var lyricsClient = LyricsClient { [canvas] completion in
        canvas.withAccessToken(completion)
    }
    private let wallpaperBaker = WallpaperBaker()
    private let session = URLSession(configuration: .default)
    private var timer: Timer?
    private var pendingWallpaperBake: DispatchWorkItem?
    private var pendingIdleRetreat: DispatchWorkItem?
    private var pendingPausedTimeout: DispatchWorkItem?
    /// What the baked wallpaper currently shows ("<track>|playing" / "<track>|paused");
    /// nil when nothing is baked or the composition changed since.
    private var bakedKey: String?
    private var standInGeneration = 0
    private var signalSources: [DispatchSourceSignal] = []
    private var desktopClickMonitor: Any?
    private var isShuttingDown = false
    private var isPollInFlight = false
    /// Bumped by each Spotify notification so a probe that started before it can't
    /// overturn the newer state when it finishes.
    private var playbackEventGeneration = 0
    private let artworkCache = NSCache<NSString, NSImage>()
    private var pendingCanvas: (trackID: String, url: URL)?

    // Lyrics: the latest lookup (lyrics nil = the song has none), which track the
    // overlay is showing them for, and where playback was at a known moment.
    private var lyricsResult: (trackID: String, lyrics: Lyrics?)?
    private var lyricsInFlight: String?
    private var appliedLyricsTrackID: String?
    private var positionAnchor: (trackID: String, position: PlaybackPosition)?
    private var lyricsTimer: Timer?
    /// Lines switch this much early so the glide lands as the singer starts the line.
    private let lyricsLead: Double = 0.2

    // A lightweight state/id probe. Metadata, artwork and Canvas only load on change.
    private let pollInterval: TimeInterval = 0.5

    /// Track id currently shown, so we only reload media on change.
    private var currentTrackID: String?

    // Last shown state, so a screen reconfiguration can be re-pushed to fresh windows.
    private var lastTrack: NowPlaying?
    private var lastCover: NSImage?
    private var lastCanvasURL: URL?
    /// True while idle (`isIdle` stays true too).
    private var isIdle = false
    /// Idle with the blurred cover still on screen instead of the wallpaper.
    private var isPaused = false
    private var pausedSince: Date?

    private let model = AppModel()
    private var loginController: SpotifyLoginController?
    private var settingsWindow: NSWindow?
    private var statusItem: NSStatusItem?
    private var nowPlayingItem: NSMenuItem?

    func applicationDidFinishLaunching(_ notification: Notification) {
        model.isLoggedIn = Credentials.hasStoredCookie()
        model.launchAtLogin = (SMAppService.mainApp.status == .enabled)
        model.showMenuBarIcon = Settings.showMenuBarIcon
        model.showDockIcon = Settings.showDockIcon
        model.bakeInMissionControl = Settings.bakeInMissionControl
        model.hideOverlayWhenIdle = Settings.hideOverlayWhenIdle
        model.idleBehavior = Settings.idleBehavior
        model.idleArtworkDuration = Settings.idleArtworkDuration
        model.desktopFrameMode = Settings.desktopFrameMode
        model.showDesktopFrameOnSecondaryDisplays =
            Settings.showDesktopFrameOnSecondaryDisplays
        model.useVibrantColors = Settings.useVibrantColors
        model.mediaDisplayMode = Settings.mediaDisplayMode
        model.songInfoVisibility = Settings.songInfoVisibility
        model.songInfoPosition = Settings.songInfoPosition
        model.songInfoSize = Settings.songInfoSize
        model.clickToRevealSongInfo = Settings.clickToRevealSongInfo
        model.showProgress = Settings.showProgress
        model.showLyrics = Settings.showLyrics
        model.lyricsPosition = Settings.lyricsPosition
        model.lyricsSize = Settings.lyricsSize
        model.backgroundMode = Settings.backgroundMode
        model.backgroundBlur = Settings.backgroundBlur
        model.backgroundBrightness = Settings.backgroundBrightness
        model.customBackgroundImage =
            Settings.customBackgroundImageURL.flatMap {
                NSImage(contentsOf: $0)
            }
        model.customBackgroundImageName = Settings.customBackgroundImageName
        model.mainDisplayBarAdjustment = Settings.mainDisplayBarAdjustment
        model.secondaryDisplayBarAdjustment = Settings.secondaryDisplayBarAdjustment
        model.secondaryDisplayCornerRadius = Settings.secondaryDisplayCornerRadius
        refreshDesktopBackgroundPreview()
        model.loginAction = { [weak self] in self?.presentLogin() }
        model.setLaunchAtLogin = { [weak self] on in self?.applyLaunchAtLogin(on) }
        model.setShowMenuBarIcon = { [weak self] on in self?.applyMenuBarVisibility(on) }
        model.setShowDockIcon = { [weak self] on in self?.applyDockVisibility(on) }
        model.setBakeInMissionControl = { [weak self] on in
            self?.applyMissionControlBaking(on)
        }
        model.setHideOverlayWhenIdle = { [weak self] on in
            self?.applyHideOverlayWhenIdle(on)
        }
        model.setIdleBehavior = { [weak self] behavior in
            self?.applyIdleBehavior(behavior)
        }
        model.setIdleArtworkDuration = { [weak self] duration in
            self?.applyIdleArtworkDuration(duration)
        }
        model.setDesktopFrameMode = { [weak self] mode in
            self?.applyDesktopFrameMode(mode)
        }
        model.setShowDesktopFrameOnSecondaryDisplays = { [weak self] on in
            self?.applyDesktopFrameOnSecondaryDisplays(on)
        }
        model.setUseVibrantColors = { [weak self] on in
            self?.applyUseVibrantColors(on)
        }
        model.setMediaDisplayMode = { [weak self] mode in
            self?.applyMediaDisplayMode(mode)
        }
        model.setSongInfoVisibility = { [weak self] visibility in
            self?.applySongInfoVisibility(visibility)
        }
        model.setSongInfoPosition = { [weak self] position in
            self?.applySongInfoPosition(position)
        }
        model.setSongInfoSize = { [weak self] size in
            self?.applySongInfoSize(size)
        }
        model.setClickToRevealSongInfo = { [weak self] on in
            self?.applyClickToRevealSongInfo(on)
        }
        model.setShowProgress = { [weak self] on in
            self?.applyShowProgress(on)
        }
        model.setShowLyrics = { [weak self] on in
            self?.applyShowLyrics(on)
        }
        model.setLyricsPosition = { [weak self] position in
            self?.applyLyricsPosition(position)
        }
        model.setLyricsSize = { [weak self] size in
            self?.applyLyricsSize(size)
        }
        model.setBackgroundMode = { [weak self] mode in
            self?.applyBackgroundMode(mode)
        }
        model.setBackgroundBlur = { [weak self] blur in
            self?.applyBackgroundBlur(blur)
        }
        model.setBackgroundBrightness = { [weak self] brightness in
            self?.applyBackgroundBrightness(brightness)
        }
        model.chooseBackgroundImageAction = { [weak self] in
            self?.chooseBackgroundImage()
        }
        model.setMainDisplayBarAdjustment = { [weak self] pixels in
            self?.applyMainDisplayBarAdjustment(pixels)
        }
        model.setSecondaryDisplayBarAdjustment = { [weak self] pixels in
            self?.applySecondaryDisplayBarAdjustment(pixels)
        }
        model.setSecondaryDisplayCornerRadius = { [weak self] radius in
            self?.applySecondaryDisplayCornerRadius(radius)
        }

        setupMenuBar(enabled: model.showMenuBarIcon)
        // Show the window on launch only when there's a Dock icon; in background-agent mode
        // (Dock hidden, e.g. launched at login) stay quiet — reopen via the menu bar.
        if Settings.showDockIcon { showSettingsWindow() }

        overlay.isBakedWallpaper = { [wallpaperBaker] in wallpaperBaker.isBakeImage($0) }
        overlay.setHideWhenIdle(model.hideOverlayWhenIdle)
        overlay.setDesktopFrameMode(model.desktopFrameMode)
        overlay.setDesktopFrameOnSecondaryDisplays(
            model.showDesktopFrameOnSecondaryDisplays)
        overlay.setUseVibrantColors(model.useVibrantColors)
        overlay.setFrameGeometry(
            mainBarAdjustment: model.mainDisplayBarAdjustment,
            secondaryBarAdjustment: model.secondaryDisplayBarAdjustment,
            secondaryCornerRadius: model.secondaryDisplayCornerRadius)
        overlay.setSongInfoVisibility(model.songInfoVisibility)
        overlay.setSongInfoPosition(model.songInfoPosition)
        overlay.setSongInfoSize(model.songInfoSize)
        overlay.setShowProgress(model.showProgress)
        overlay.setLyricsOptions(
            show: model.showLyrics,
            position: model.lyricsPosition,
            size: model.lyricsSize)
        overlay.setCustomBackgroundImage(model.customBackgroundImage)
        overlay.setBackgroundEffects(
            blur: model.backgroundBlur,
            brightness: model.backgroundBrightness)
        overlay.setBackgroundMode(model.backgroundMode)
        overlay.rebuildForScreens()
        // A bake interrupted by a crash was just restored; capture the real wallpaper
        // once WallpaperAgent is drawing it again.
        refreshDesktopBackgroundWhenRestored()
        NotificationCenter.default.addObserver(
            self, selector: #selector(screensChanged),
            name: NSApplication.didChangeScreenParametersNotification, object: nil)
        // Re-assert the overlay on Space changes to reduce wallpaper flicker during the swipe.
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(activeSpaceChanged),
            name: NSWorkspace.activeSpaceDidChangeNotification, object: nil)
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(systemWillPowerOff),
            name: NSWorkspace.willPowerOffNotification, object: nil)
        DistributedNotificationCenter.default().addObserver(
            self, selector: #selector(openSettings),
            name: Self.showSettingsNotification, object: nil)
        DistributedNotificationCenter.default().addObserver(
            self, selector: #selector(spotifyPlaybackChanged(_:)),
            name: SpotifyClient.playbackStateChanged, object: nil)

        installSignalHandlers()
        installDesktopClickMonitor()
        startPolling()
    }

    func applicationWillTerminate(_ notification: Notification) {
        restoreWallpaperBeforeExit()
    }

    private func restoreWallpaperBeforeExit() {
        guard !isShuttingDown else { return }
        isShuttingDown = true
        timer?.invalidate()
        lyricsTimer?.invalidate()
        pendingWallpaperBake?.cancel()
        pendingIdleRetreat?.cancel()
        pendingPausedTimeout?.cancel()
        if let desktopClickMonitor {
            NSEvent.removeMonitor(desktopClickMonitor)
            self.desktopClickMonitor = nil
        }
        wallpaperBaker.restore()
    }

    private func installSignalHandlers() {
        for number in [SIGTERM, SIGINT, SIGHUP, SIGQUIT] {
            Darwin.signal(number, SIG_IGN)
            let source = DispatchSource.makeSignalSource(
                signal: number, queue: .main)
            source.setEventHandler { [weak self] in
                self?.terminate(afterReceiving: number)
            }
            source.resume()
            signalSources.append(source)
        }
    }

    private func terminate(afterReceiving number: Int32) {
        restoreWallpaperBeforeExit()
        Darwin.signal(number, SIG_DFL)
        Darwin.raise(number)
        Darwin._exit(128 + number)
    }

    @objc private func systemWillPowerOff() {
        restoreWallpaperBeforeExit()
    }

    // Keep running (as the desktop overlay) when the window closes; reopen via the dock.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showSettingsWindow()
        return true
    }

    // MARK: - Settings window

    private func showSettingsWindow() {
        // The Dock icon always accompanies the open window; windowWillClose hides it
        // again when the preference is off.
        NSApp.setActivationPolicy(.regular)
        if let settingsWindow {
            NSApp.activate(ignoringOtherApps: true)
            settingsWindow.makeKeyAndOrderFront(nil)
            return
        }
        let hosting = NSHostingController(rootView: SettingsView(model: model))
        let window = NSWindow(contentViewController: hosting)
        window.title = "Spotify Wallpaper"
        window.styleMask = [.titled, .closable, .miniaturizable]
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.center()
        settingsWindow = window

        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    // MARK: - Menu bar (optional)

    private func setupMenuBar(enabled: Bool) {
        if enabled {
            guard statusItem == nil else { return }
            let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
            item.button?.image = NSImage(systemSymbolName: "music.note",
                                         accessibilityDescription: "Spotify Wallpaper")
            let menu = NSMenu()
            let nowPlaying = NSMenuItem(title: model.nowPlaying, action: nil, keyEquivalent: "")
            nowPlaying.isEnabled = false
            menu.addItem(nowPlaying)
            nowPlayingItem = nowPlaying
            menu.addItem(.separator())
            menu.addItem(NSMenuItem(title: "Open Spotify Wallpaper", action: #selector(openSettings), keyEquivalent: ""))
            menu.addItem(NSMenuItem(title: "Refresh Now", action: #selector(refreshNow), keyEquivalent: "r"))
            menu.addItem(.separator())
            menu.addItem(NSMenuItem(title: "Quit", action: #selector(quit), keyEquivalent: "q"))
            menu.items.forEach { $0.target = self }
            item.menu = menu
            statusItem = item
        } else if let statusItem {
            NSStatusBar.system.removeStatusItem(statusItem)
            self.statusItem = nil
            nowPlayingItem = nil
        }
    }

    private func applyMenuBarVisibility(_ on: Bool) {
        Settings.showMenuBarIcon = on
        model.showMenuBarIcon = on
        setupMenuBar(enabled: on)
    }

    private func applyDockVisibility(_ on: Bool) {
        Settings.showDockIcon = on
        model.showDockIcon = on
        // Turning it off from the open window takes effect when that window closes.
        guard on || settingsWindow == nil else { return }
        NSApp.setActivationPolicy(on ? .regular : .accessory)
        if on { NSApp.activate(ignoringOtherApps: true) }
    }

    private func applyMissionControlBaking(_ on: Bool) {
        Settings.bakeInMissionControl = on
        model.bakeInMissionControl = on
        if on {
            scheduleWallpaperBake()
        } else {
            pendingWallpaperBake?.cancel()
            pendingWallpaperBake = nil
            pendingIdleRetreat?.cancel()
            pendingIdleRetreat = nil
            wallpaperBaker.restore()
            bakedKey = nil
            // Paused artwork stays on screen; only the baked copy goes.
            if isIdle, !isPaused {
                overlay.showIdle()
            }
        }
    }

    private func applyHideOverlayWhenIdle(_ on: Bool) {
        Settings.hideOverlayWhenIdle = on
        model.hideOverlayWhenIdle = on
        overlay.setHideWhenIdle(on)
    }

    private func applyIdleBehavior(_ behavior: IdleBehavior) {
        Settings.idleBehavior = behavior
        model.idleBehavior = behavior
        // Blurred artwork while already idle with the wallpaper waits for the next stop.
        if behavior == .wallpaper, isPaused {
            endPausedState()
            beginIdleTransition()
        }
    }

    private func applyIdleArtworkDuration(_ duration: IdleArtworkDuration) {
        Settings.idleArtworkDuration = duration
        model.idleArtworkDuration = duration
        if isPaused { schedulePausedTimeout() }
    }

    private func applyDesktopFrameMode(_ mode: DesktopFrameMode) {
        Settings.desktopFrameMode = mode
        model.desktopFrameMode = mode
        overlay.setDesktopFrameMode(mode)
        bakedKey = nil
        scheduleWallpaperBake()
    }

    private func applyDesktopFrameOnSecondaryDisplays(_ on: Bool) {
        Settings.showDesktopFrameOnSecondaryDisplays = on
        model.showDesktopFrameOnSecondaryDisplays = on
        overlay.setDesktopFrameOnSecondaryDisplays(on)
        bakedKey = nil
        scheduleWallpaperBake()
    }

    private func applyUseVibrantColors(_ on: Bool) {
        Settings.useVibrantColors = on
        model.useVibrantColors = on
        overlay.setUseVibrantColors(on)
        bakedKey = nil
        scheduleWallpaperBake()
    }

    private func applyMainDisplayBarAdjustment(_ pixels: Double) {
        let value = min(10, max(-10, pixels.rounded()))
        Settings.mainDisplayBarAdjustment = value
        model.mainDisplayBarAdjustment = value
        applyFrameGeometry()
    }

    private func applySecondaryDisplayBarAdjustment(_ pixels: Double) {
        let value = min(10, max(-10, pixels.rounded()))
        Settings.secondaryDisplayBarAdjustment = value
        model.secondaryDisplayBarAdjustment = value
        applyFrameGeometry()
    }

    private func applySecondaryDisplayCornerRadius(_ radius: Double) {
        let value = min(Settings.maxSecondaryCornerRadius, max(0, radius.rounded()))
        Settings.secondaryDisplayCornerRadius = value
        model.secondaryDisplayCornerRadius = value
        applyFrameGeometry()
    }

    private func applyFrameGeometry() {
        overlay.setFrameGeometry(
            mainBarAdjustment: model.mainDisplayBarAdjustment,
            secondaryBarAdjustment: model.secondaryDisplayBarAdjustment,
            secondaryCornerRadius: model.secondaryDisplayCornerRadius)
        bakedKey = nil
        scheduleWallpaperBake()
    }

    private func applyMediaDisplayMode(_ mode: MediaDisplayMode) {
        Settings.mediaDisplayMode = mode
        model.mediaDisplayMode = mode
        bakedKey = nil
        guard !isIdle, let track = lastTrack, let cover = lastCover else { return }
        overlay.update(
            track: track,
            cover: cover,
            canvasURL: mode == .canvasWhenAvailable ? lastCanvasURL : nil)
        scheduleWallpaperBake()
    }

    private func applySongInfoVisibility(_ visibility: SongInfoVisibility) {
        Settings.songInfoVisibility = visibility
        model.songInfoVisibility = visibility
        overlay.setSongInfoVisibility(visibility)
    }

    private func applySongInfoPosition(_ position: SongInfoPosition) {
        Settings.songInfoPosition = position
        model.songInfoPosition = position
        overlay.setSongInfoPosition(position)
    }

    private func applySongInfoSize(_ size: SongInfoSize) {
        Settings.songInfoSize = size
        model.songInfoSize = size
        overlay.setSongInfoSize(size)
    }

    private func applyClickToRevealSongInfo(_ on: Bool) {
        Settings.clickToRevealSongInfo = on
        model.clickToRevealSongInfo = on
    }

    private func applyShowProgress(_ on: Bool) {
        Settings.showProgress = on
        model.showProgress = on
        overlay.setShowProgress(on)
        tickProgress()
    }

    private func applyShowLyrics(_ on: Bool) {
        Settings.showLyrics = on
        model.showLyrics = on
        overlay.setLyricsOptions(
            show: on, position: model.lyricsPosition, size: model.lyricsSize)
        if on, !isIdle, let track = lastTrack, track.id == currentTrackID {
            ensureLyrics(for: track)
        }
    }

    private func applyLyricsPosition(_ position: LyricsPosition) {
        Settings.lyricsPosition = position
        model.lyricsPosition = position
        overlay.setLyricsOptions(
            show: model.showLyrics, position: position, size: model.lyricsSize)
        scheduleWallpaperBake()
    }

    private func applyLyricsSize(_ size: SongInfoSize) {
        Settings.lyricsSize = size
        model.lyricsSize = size
        overlay.setLyricsOptions(
            show: model.showLyrics, position: model.lyricsPosition, size: size)
    }

    private func applyBackgroundMode(_ mode: OverlayBackgroundMode) {
        Settings.backgroundMode = mode
        model.backgroundMode = mode

        if mode == .desktopWallpaper {
            if wallpaperBaker.isBaked {
                wallpaperBaker.restore()
            }
            bakedKey = nil
            overlay.refreshDesktopWallpapers()
            refreshDesktopBackgroundPreview()
            refreshDesktopBackgroundWhenRestored()
        }

        overlay.setBackgroundMode(mode)
        scheduleWallpaperBake()
    }

    private func applyBackgroundBlur(_ blur: Double) {
        let value = min(30, max(0, blur))
        Settings.backgroundBlur = value
        model.backgroundBlur = value
        overlay.setBackgroundEffects(
            blur: value,
            brightness: model.backgroundBrightness)
        bakedKey = nil
        scheduleWallpaperBake()
    }

    private func applyBackgroundBrightness(_ brightness: Double) {
        let value = min(0.5, max(-0.8, brightness))
        Settings.backgroundBrightness = value
        model.backgroundBrightness = value
        overlay.setBackgroundEffects(
            blur: model.backgroundBlur,
            brightness: value)
        bakedKey = nil
        scheduleWallpaperBake()
    }

    private func chooseBackgroundImage() {
        let panel = NSOpenPanel()
        panel.title = "Choose a Background Image"
        panel.prompt = "Choose Image"
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.begin { [weak self] response in
            guard response == .OK,
                  let self,
                  let sourceURL = panel.url,
                  let storedURL = self.storeBackgroundImage(sourceURL),
                  let image = NSImage(contentsOf: storedURL) else {
                return
            }
            Settings.customBackgroundImageURL = storedURL
            Settings.customBackgroundImageName = sourceURL.lastPathComponent
            self.model.customBackgroundImage = image
            self.model.customBackgroundImageName = sourceURL.lastPathComponent
            self.overlay.setCustomBackgroundImage(image)
            self.applyBackgroundMode(.customImage)
        }
    }

    private func storeBackgroundImage(_ sourceURL: URL) -> URL? {
        let directory = FileManager.default.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask)[0]
            .appendingPathComponent("SpotifyWallpaper", isDirectory: true)
        do {
            try FileManager.default.createDirectory(
                at: directory,
                withIntermediateDirectories: true)
            let fileExtension = sourceURL.pathExtension.isEmpty
                ? "image" : sourceURL.pathExtension
            let destination = directory.appendingPathComponent(
                "custom-background-\(UUID().uuidString).\(fileExtension)")
            try FileManager.default.copyItem(
                at: sourceURL,
                to: destination)

            if let previous = Settings.customBackgroundImageURL,
               previous.deletingLastPathComponent() == directory,
               previous != destination {
                try? FileManager.default.removeItem(at: previous)
            }
            return destination
        } catch {
            return nil
        }
    }

    /// Re-captures the desktop wallpaper after WallpaperAgent restarts, since it reports
    /// the baked (or no) image until then.
    private func refreshDesktopBackgroundWhenRestored() {
        wallpaperBaker.whenOriginalWallpaperIsShowing { [weak self] in
            guard let self,
                  self.model.backgroundMode == .desktopWallpaper,
                  !self.wallpaperBaker.isBaked else { return }
            self.overlay.refreshDesktopWallpapers()
            self.refreshDesktopBackgroundPreview()
        }
    }

    private func refreshDesktopBackgroundPreview() {
        guard let screen = NSScreen.main,
              let url = NSWorkspace.shared.desktopImageURL(for: screen),
              !wallpaperBaker.isBakeImage(url) else {
            model.desktopBackgroundPreview = nil
            return
        }
        model.desktopBackgroundPreview = NSImage(contentsOf: url)
    }

    private func installDesktopClickMonitor() {
        desktopClickMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: .leftMouseDown
        ) { [weak self] _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.04) {
                guard let self,
                      self.model.clickToRevealSongInfo,
                      !self.isIdle,
                      NSWorkspace.shared.frontmostApplication?.bundleIdentifier ==
                        "com.apple.finder",
                      !self.pointerIsInsideFinderWindow() else { return }
                self.overlay.revealSongInfo()
            }
        }
    }

    /// Finder owns both ordinary windows and the desktop. A desktop click brings Finder
    /// forward; excluding its layer-zero windows leaves the desktop and its icons.
    private func pointerIsInsideFinderWindow() -> Bool {
        let cocoaPoint = NSEvent.mouseLocation
        let mainHeight = CGDisplayBounds(CGMainDisplayID()).height
        let quartzPoint = CGPoint(
            x: cocoaPoint.x,
            y: mainHeight - cocoaPoint.y)
        guard let windows = CGWindowListCopyWindowInfo(
            .optionOnScreenOnly,
            kCGNullWindowID) as? [[String: Any]] else {
            return false
        }
        return windows.contains { info in
            guard (info[kCGWindowOwnerName as String] as? String) == "Finder",
                  let layer = info[kCGWindowLayer as String] as? Int,
                  layer >= 0,
                  let boundsValue = info[kCGWindowBounds as String],
                  let bounds = CGRect(
                    dictionaryRepresentation: boundsValue as! CFDictionary)
            else { return false }
            return bounds.contains(quartzPoint)
        }
    }

    @objc private func openSettings() { showSettingsWindow() }

    // MARK: - Launch at login

    private func applyLaunchAtLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() }
            else { try SMAppService.mainApp.unregister() }
        } catch {
            NSApp.activate(ignoringOtherApps: true)
            let alert = NSAlert()
            alert.messageText = "Couldn't change Launch at Login"
            alert.informativeText = "\(error.localizedDescription)\n\nThis needs the app to be signed and in /Applications."
            alert.runModal()
        }
        model.launchAtLogin = (SMAppService.mainApp.status == .enabled)
    }

    // MARK: - Login

    private func presentLogin() {
        let controller = SpotifyLoginController()
        loginController = controller   // retain while the window is open
        controller.present { [weak self] success in
            guard let self else { return }
            self.loginController = nil
            self.model.isLoggedIn = Credentials.hasStoredCookie()
            guard success else { return }
            self.canvas.resetToken()   // re-authenticate with the new cookie
            // Spotify's own lyrics need the login, so look again.
            if self.lyricsResult?.lyrics == nil {
                self.lyricsResult = nil
                if let track = self.lastTrack, !self.isIdle {
                    self.ensureLyrics(for: track)
                }
            }
            self.currentTrackID = nil  // force the current track to reload its Canvas
            self.poll()
        }
    }

    // MARK: - Polling

    private func startPolling() {
        let timer = Timer(timeInterval: pollInterval, repeats: true) { [weak self] _ in
            self?.poll()
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer

        let lyricsTimer = Timer(timeInterval: 1.0 / 20, repeats: true) { [weak self] _ in
            self?.tickPlayback()
        }
        RunLoop.main.add(lyricsTimer, forMode: .common)
        self.lyricsTimer = lyricsTimer
        poll()
    }

    @objc private func refreshNow() {
        currentTrackID = nil   // force a reload even if the same track is playing
        poll()
    }

    @objc private func quit() { NSApp.terminate(nil) }

    @objc private func screensChanged() {
        // Writing the baked wallpaper makes macOS post this even though the screens are
        // unchanged; rebuilding then would replay the pause animation.
        guard !overlay.windowsMatchCurrentScreens() else { return }
        pendingWallpaperBake?.cancel()
        bakedKey = nil
        if model.backgroundMode == .desktopWallpaper,
           wallpaperBaker.isBaked {
            wallpaperBaker.restore()
        }
        overlay.rebuildForScreens()
        if model.backgroundMode == .desktopWallpaper {
            overlay.refreshDesktopWallpapers()
            refreshDesktopBackgroundPreview()
            refreshDesktopBackgroundWhenRestored()
        }
        if isPaused, let track = lastTrack, let cover = lastCover {
            overlay.update(track: track, cover: cover, canvasURL: nil)
            overlay.showPausedArtwork(animated: false)
            scheduleWallpaperBake(delay: remainingPausedBakeDelay())
        } else if isIdle {
            overlay.showIdle()
        } else if let track = lastTrack, let cover = lastCover {
            overlay.update(
                track: track,
                cover: cover,
                canvasURL: model.mediaDisplayMode == .canvasWhenAvailable
                    ? lastCanvasURL : nil)
            scheduleWallpaperBake()
        }
    }

    @objc private func activeSpaceChanged() {
        overlay.reassert()
    }

    private func setStatus(_ text: String) {
        model.nowPlaying = text
        nowPlayingItem?.title = text
    }

    /// Wallpaper changes are tied to playback/content changes, never Mission Control.
    /// The short delay lets the overlay finish its reveal before it is snapshotted.
    private func scheduleWallpaperBake(delay: TimeInterval = 1.0) {
        pendingWallpaperBake?.cancel()
        guard model.bakeInMissionControl, !isIdle || isPaused else { return }

        let work = DispatchWorkItem { [weak self] in
            guard let self,
                  self.model.bakeInMissionControl,
                  !self.isIdle || self.isPaused else { return }
            self.pendingWallpaperBake = nil
            let key = "\(self.lastTrack?.id ?? "")|\(self.isPaused ? "paused" : "playing")"
            if key == self.bakedKey, self.wallpaperBaker.isBaked { return }
            // Last chance to capture the real wallpaper for the idle stand-in.
            if !self.wallpaperBaker.isBaked {
                self.overlay.refreshDesktopWallpapers()
            }
            self.wallpaperBaker.bake(self.overlay.snapshots())
            self.bakedKey = self.wallpaperBaker.isBaked ? key : nil
        }
        pendingWallpaperBake = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    /// WallpaperAgent takes a moment to redraw the original after a restore, so a
    /// captured copy of it stands in beneath the overlay and the idle animation starts
    /// at once. Without a copy, the reveal waits for the agent instead, since revealing
    /// sooner shows the baked image swap over.
    private func beginIdleTransition() {
        pendingIdleRetreat?.cancel()
        pendingIdleRetreat = nil

        guard model.bakeInMissionControl, wallpaperBaker.isBaked else {
            if model.bakeInMissionControl {
                wallpaperBaker.restore()   // clears any leftover recovery file
                bakedKey = nil
            }
            overlay.showIdle()
            return
        }

        standInGeneration += 1
        let generation = standInGeneration
        guard overlay.showWallpaperStandIns() else {
            restoreWallpaper(afterIdleWithStandIn: false, generation: generation)
            return
        }
        overlay.showIdle()
        // Restoring blocks the main thread while WallpaperAgent is killed; let this
        // run-loop turn commit the animation first so it starts immediately.
        DispatchQueue.main.async { [weak self] in
            self?.restoreWallpaper(afterIdleWithStandIn: true, generation: generation)
        }
    }

    private func restoreWallpaper(afterIdleWithStandIn hasStandIn: Bool, generation: Int) {
        wallpaperBaker.restore()
        if !wallpaperBaker.isBaked { bakedKey = nil }
        guard !wallpaperBaker.isBaked else {
            // Restore failed; nothing will replace the stand-in, so drop it now.
            overlay.hideWallpaperStandIns()
            if !hasStandIn, isIdle { overlay.showIdle() }
            return
        }

        let work = DispatchWorkItem { [weak self] in
            guard let self, self.isIdle, !self.isPaused else { return }
            if self.model.backgroundMode == .desktopWallpaper {
                self.overlay.refreshDesktopWallpapers()
                self.refreshDesktopBackgroundPreview()
            }
            if !hasStandIn {
                self.overlay.showIdle()
            }
            self.pendingIdleRetreat = nil
        }
        pendingIdleRetreat = work
        // Nothing waits on the stand-in, so give the agent generous time to draw.
        wallpaperBaker.whenOriginalWallpaperIsShowing(
            settle: hasStandIn ? 1.0 : 0.4
        ) { [weak self] in
            guard let self else { return }
            // Playback resuming cancels the work, but the stand-in must still go.
            if self.standInGeneration == generation {
                self.overlay.hideWallpaperStandIns()
            }
            guard !work.isCancelled else { return }
            work.perform()
        }
    }

    @objc private func spotifyPlaybackChanged(_ notification: Notification) {
        guard !isShuttingDown,
              let result = SpotifyClient.probe(from: notification) else { return }
        playbackEventGeneration += 1
        handle(result)
    }

    private func poll() {
        guard !isPollInFlight, !isShuttingDown else { return }
        isPollInFlight = true
        let generation = playbackEventGeneration
        spotify.probe { [weak self] result in
            guard let self else { return }
            self.isPollInFlight = false
            guard generation == self.playbackEventGeneration else { return }
            self.handle(result)
        }
    }

    private func handle(_ result: SpotifyPlaybackProbe) {
        switch result {
        case .playing(let trackID, let position):
            // The clock first, so a song that appears now shows its real progress.
            if let position {
                updatePosition(position, trackID: trackID)
            }
            handlePlaying(trackID: trackID)
        case .stopped:
            handleStopped()
        case .unavailable:
            // A transient AppleScript failure is not a playback stop.
            break
        }
    }

    private func handleStopped() {
        if isIdle {
            if isPaused, let track = lastTrack {
                setStatus("Paused — \(track.title)")
            } else {
                setStatus("Spotify not playing")
            }
            return
        }
        // Starts at once, so the effect follows the pause button immediately.
        enterIdle()
    }

    private func enterIdle() {
        guard !isIdle else { return }
        setStatus("Spotify not playing")
        isIdle = true
        currentTrackID = nil     // so playback resumes with a fresh reveal
        positionAnchor = nil
        pendingCanvas = nil
        pendingWallpaperBake?.cancel()
        pendingWallpaperBake = nil
        if model.idleBehavior == .blurredArtwork, lastCover != nil {
            beginPausedState()
        } else {
            beginIdleTransition()
        }
    }

    /// Keeps the blurred cover on screen instead of restoring the wallpaper. Falls back
    /// to the normal idle behaviour when the overlay has no cover to show.
    private func beginPausedState() {
        pendingIdleRetreat?.cancel()
        pendingIdleRetreat = nil
        overlay.showPausedArtwork()
        guard overlay.isShowingPausedArtwork else {
            beginIdleTransition()
            return
        }
        isPaused = true
        pausedSince = Date()
        if let track = lastTrack { setStatus("Paused — \(track.title)") }
        // Mission Control shows the blurred image too, but only for a lasting pause.
        scheduleWallpaperBake(delay: Self.pausedBakeDelay)
        schedulePausedTimeout()
    }

    private static let pausedBakeDelay: TimeInterval = 10

    /// Time left until the pause has lasted long enough to be baked.
    private func remainingPausedBakeDelay() -> TimeInterval {
        let elapsed = pausedSince.map { Date().timeIntervalSince($0) } ?? 0
        return max(1.5, Self.pausedBakeDelay - elapsed)
    }

    private func endPausedState() {
        pendingPausedTimeout?.cancel()
        pendingPausedTimeout = nil
        isPaused = false
        pausedSince = nil
    }

    /// Ends the paused artwork after the chosen time (never for "forever"); counts from
    /// when playback stopped, so changing the duration while paused adjusts the rest.
    private func schedulePausedTimeout() {
        pendingPausedTimeout?.cancel()
        pendingPausedTimeout = nil
        guard isPaused, let seconds = model.idleArtworkDuration.seconds else { return }
        let elapsed = pausedSince.map { Date().timeIntervalSince($0) } ?? 0
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.isPaused else { return }
            self.pendingPausedTimeout = nil
            self.endPausedState()
            self.beginIdleTransition()
        }
        pendingPausedTimeout = work
        DispatchQueue.main.asyncAfter(
            deadline: .now() + max(0, seconds - elapsed), execute: work)
    }

    private func handlePlaying(trackID: String) {
        pendingIdleRetreat?.cancel()
        pendingIdleRetreat = nil
        endPausedState()
        isIdle = false

        guard trackID != currentTrackID else { return }
        currentTrackID = trackID
        pendingCanvas = nil

        // Resuming the same track should not wait for metadata or artwork again.
        if let track = lastTrack, track.id == trackID, let cover = lastCover {
            setStatus("\(track.title) — \(track.artist)")
            overlay.update(
                track: track,
                cover: cover,
                canvasURL: model.mediaDisplayMode == .canvasWhenAvailable
                    ? lastCanvasURL : nil)
            ensureLyrics(for: track)
            applyLyrics()
            tickProgress()
            scheduleWallpaperBake()
            return
        }

        spotify.fetchMetadata { [weak self] np in
            guard let self else { return }
            guard let np, np.id == trackID else {
                if self.currentTrackID == trackID {
                    self.currentTrackID = nil
                }
                return
            }
            guard self.currentTrackID == trackID else { return }
            self.setStatus("\(np.title) — \(np.artist)")
            self.loadMedia(for: np)
        }
    }

    private func loadMedia(for np: NowPlaying) {
        ensureLyrics(for: np)
        guard let art = URL(string: np.artworkURL) else {
            currentTrackID = nil
            return
        }

        if let cover = artworkCache.object(forKey: np.id as NSString) {
            show(track: np, cover: cover)
        } else {
            session.dataTask(with: art) { [weak self] data, _, _ in
                guard let self, let data, let cover = NSImage(data: data) else { return }
                DispatchQueue.main.async {
                    guard np.id == self.currentTrackID else { return }
                    self.artworkCache.setObject(cover, forKey: np.id as NSString)
                    self.show(track: np, cover: cover)
                }
            }.resume()
        }

        canvas.fetchCanvasURL(trackURI: np.id) { [weak self] canvasURL in
            guard let self, let canvasURL else { return }
            DispatchQueue.main.async {
                guard np.id == self.currentTrackID else { return }
                self.pendingCanvas = (np.id, canvasURL)
                guard self.lastTrack?.id == np.id, let cover = self.lastCover else { return }
                self.lastCanvasURL = canvasURL
                guard self.model.mediaDisplayMode == .canvasWhenAvailable else {
                    return
                }
                self.overlay.update(track: np, cover: cover, canvasURL: canvasURL)
            }
        }
    }

    private func show(track: NowPlaying, cover: NSImage) {
        guard track.id == currentTrackID else { return }
        let canvasURL = pendingCanvas?.trackID == track.id ? pendingCanvas?.url : nil
        lastTrack = track
        lastCover = cover
        lastCanvasURL = canvasURL
        overlay.update(
            track: track,
            cover: cover,
            canvasURL: model.mediaDisplayMode == .canvasWhenAvailable
                ? canvasURL : nil)
        applyLyrics()
        tickProgress()
        scheduleWallpaperBake()
    }

    // MARK: - Lyrics

    /// Looks up the track's lyrics unless that lookup already happened or is running.
    private func ensureLyrics(for track: NowPlaying) {
        guard model.showLyrics,
              lyricsResult?.trackID != track.id,
              lyricsInFlight != track.id else { return }
        lyricsInFlight = track.id
        model.lyricsStatus = "Looking for lyrics…"
        lyricsClient.fetch(for: track) { [weak self] lyrics in
            guard let self else { return }
            if self.lyricsInFlight == track.id { self.lyricsInFlight = nil }
            guard track.id == self.currentTrackID || track.id == self.lastTrack?.id else {
                return
            }
            self.lyricsResult = (track.id, lyrics)
            self.appliedLyricsTrackID = nil
            switch lyrics?.source {
            case .spotify: self.model.lyricsStatus = "Showing lyrics from Spotify"
            case .lrclib: self.model.lyricsStatus = "Showing lyrics from LRCLIB"
            case nil: self.model.lyricsStatus = "No synced lyrics for this song"
            }
            self.applyLyrics()
        }
    }

    /// Hands the lookup to the overlay once the same track is on screen, so lyrics
    /// never appear over the previous song's artwork.
    private func applyLyrics() {
        guard let result = lyricsResult,
              result.trackID == currentTrackID,
              result.trackID == lastTrack?.id,
              appliedLyricsTrackID != result.trackID else { return }
        appliedLyricsTrackID = result.trackID
        overlay.setLyrics(result.lyrics)
        tickLyrics(animated: false)
    }

    /// Small differences are drift from reading latency and are eased in; a big one is a
    /// seek and is taken as is.
    private func updatePosition(_ reading: PlaybackPosition, trackID: String) {
        guard let anchor = positionAnchor, anchor.trackID == trackID else {
            positionAnchor = (trackID, reading)
            return
        }
        let predicted = anchor.position.seconds +
            (reading.hostTime - anchor.position.hostTime)
        let drift = reading.seconds - predicted
        let seconds = abs(drift) > 0.4 ? reading.seconds : predicted + drift * 0.3
        positionAnchor = (trackID, PlaybackPosition(
            seconds: seconds, hostTime: reading.hostTime))
    }

    private func tickPlayback() {
        tickLyrics(animated: true)
        tickProgress()
    }

    /// Moves the progress bar on the same extrapolated clock as the lyrics.
    private func tickProgress() {
        guard model.showProgress, !isIdle,
              let track = lastTrack, track.id == currentTrackID, track.durationMs > 0,
              let anchor = positionAnchor, anchor.trackID == track.id else { return }
        let position = anchor.position.seconds +
            (CACurrentMediaTime() - anchor.position.hostTime)
        overlay.setPlaybackProgress(
            elapsed: position, duration: Double(track.durationMs) / 1000)
    }

    private func tickLyrics(animated: Bool) {
        guard model.showLyrics, !isIdle,
              let trackID = currentTrackID,
              appliedLyricsTrackID == trackID,
              let lyrics = lyricsResult?.lyrics, lyrics.trackID == trackID,
              let anchor = positionAnchor, anchor.trackID == trackID else { return }
        let position = anchor.position.seconds +
            (CACurrentMediaTime() - anchor.position.hostTime) + lyricsLead
        overlay.setLyricsLine(lyrics.lineIndex(at: position), animated: animated)
    }
}

extension AppDelegate: NSWindowDelegate {
    func windowWillClose(_ notification: Notification) {
        if (notification.object as? NSWindow) === settingsWindow {
            settingsWindow = nil
            if !Settings.showDockIcon {
                NSApp.setActivationPolicy(.accessory)
            }
        }
    }
}
