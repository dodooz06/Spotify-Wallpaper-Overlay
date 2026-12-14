import Foundation

enum MediaDisplayMode: String, CaseIterable, Identifiable {
    case canvasWhenAvailable
    case artworkOnly

    var id: Self { self }
}

enum SongInfoVisibility: String, CaseIterable, Identifiable {
    case briefly
    case always
    case never

    var id: Self { self }
}

enum SongInfoPosition: String, CaseIterable, Identifiable {
    case bottomLeft
    case bottomRight
    case topLeft
    case topRight
    case center

    var id: Self { self }
}

enum SongInfoSize: String, CaseIterable, Identifiable {
    case small
    case standard
    case large

    var id: Self { self }
}

/// Which side of the desktop the lyrics column takes; the artwork moves to the other.
enum LyricsPosition: String, CaseIterable, Identifiable {
    case right
    case left

    var id: Self { self }
}

enum DesktopFrameMode: String, CaseIterable, Identifiable {
    case always
    case never
    case whenPlaying

    var id: Self { self }
}

enum OverlayBackgroundMode: String, CaseIterable, Identifiable {
    case albumColors
    case desktopWallpaper
    case customImage

    var id: Self { self }
}

/// What stays on the desktop while Spotify is not playing.
enum IdleBehavior: String, CaseIterable, Identifiable {
    case blurredArtwork
    case wallpaper

    var id: Self { self }
}

/// How long the blurred artwork stays before the wallpaper returns.
enum IdleArtworkDuration: Int, CaseIterable, Identifiable {
    case fiveMinutes = 300
    case tenMinutes = 600
    case thirtyMinutes = 1800
    case forever = 0

    var id: Self { self }

    var seconds: TimeInterval? {
        self == .forever ? nil : TimeInterval(rawValue)
    }
}

/// Small persisted preferences (UserDefaults).
enum Settings {
    private static let menuBarKey = "showMenuBarIcon"
    private static let dockKey = "showDockIcon"
    private static let missionControlBakeKey = "bakeInMissionControl"
    private static let hideWhenIdleKey = "hideOverlayWhenIdle"
    private static let hideFrameWhenIdleKey = "hideFrameWhenIdle"
    private static let showDesktopFrameKey = "showDesktopFrame"
    private static let desktopFrameModeKey = "desktopFrameMode"
    private static let frameOnSecondaryDisplaysKey =
        "showDesktopFrameOnSecondaryDisplays"
    private static let vibrantColorsKey = "useVibrantColors"
    private static let mediaDisplayModeKey = "mediaDisplayMode"
    private static let songInfoVisibilityKey = "songInfoVisibility"
    private static let songInfoPositionKey = "songInfoPosition"
    private static let songInfoSizeKey = "songInfoSize"
    private static let clickToRevealSongInfoKey = "clickToRevealSongInfo"
    private static let showLyricsKey = "showLyrics"
    private static let showProgressKey = "showProgress"
    private static let lyricsPositionKey = "lyricsPosition"
    private static let lyricsSizeKey = "lyricsSize"
    private static let backgroundModeKey = "backgroundMode"
    private static let backgroundBlurKey = "backgroundBlur"
    private static let backgroundBrightnessKey = "backgroundBrightness"
    private static let customBackgroundImagePathKey = "customBackgroundImagePath"
    private static let customBackgroundImageNameKey = "customBackgroundImageName"
    private static let idleBehaviorKey = "idleBehavior"
    private static let idleArtworkDurationKey = "idleArtworkDurationSeconds"
    private static let mainBarAdjustmentKey = "mainDisplayBarAdjustmentPixels"
    private static let secondaryBarAdjustmentKey = "secondaryDisplayBarAdjustmentPixels"
    private static let secondaryCornerRadiusKey = "secondaryDisplayCornerRadius"

    /// The largest corner radius offered for secondary displays, in points. It matches
    /// the built-in panel; anything larger is rounder than macOS itself draws.
    static let maxSecondaryCornerRadius = 22.0

    /// Whether the menu-bar icon is shown. Defaults to true on first run.
    static var showMenuBarIcon: Bool {
        get { boolOrTrue(menuBarKey) }
        set { UserDefaults.standard.set(newValue, forKey: menuBarKey) }
    }

    /// Whether the app shows a Dock icon (vs. running as a background agent).
    static var showDockIcon: Bool {
        get { boolOrTrue(dockKey) }
        set { UserDefaults.standard.set(newValue, forKey: dockKey) }
    }

    /// Opt-in because this temporarily changes the system wallpaper store.
    static var bakeInMissionControl: Bool {
        get { UserDefaults.standard.bool(forKey: missionControlBakeKey) }
        set { UserDefaults.standard.set(newValue, forKey: missionControlBakeKey) }
    }

    /// Whether the entire overlay disappears when Spotify is not playing.
    static var hideOverlayWhenIdle: Bool {
        get { UserDefaults.standard.bool(forKey: hideWhenIdleKey) }
        set { UserDefaults.standard.set(newValue, forKey: hideWhenIdleKey) }
    }

    static var desktopFrameMode: DesktopFrameMode {
        get {
            if let saved = UserDefaults.standard.string(
                forKey: desktopFrameModeKey),
               let mode = DesktopFrameMode(rawValue: saved) {
                return mode
            }

            // Preserve the intent of the two older frame switches.
            if UserDefaults.standard.object(forKey: showDesktopFrameKey) != nil,
               !UserDefaults.standard.bool(forKey: showDesktopFrameKey) {
                return .never
            }
            if UserDefaults.standard.bool(forKey: hideFrameWhenIdleKey) {
                return .whenPlaying
            }
            return .always
        }
        set {
            UserDefaults.standard.set(
                newValue.rawValue,
                forKey: desktopFrameModeKey)
        }
    }

    /// Secondary displays usually do not need the built-in panel treatment.
    static var showDesktopFrameOnSecondaryDisplays: Bool {
        get {
            UserDefaults.standard.bool(
                forKey: frameOnSecondaryDisplaysKey)
        }
        set {
            UserDefaults.standard.set(
                newValue,
                forKey: frameOnSecondaryDisplaysKey)
        }
    }

    static var useVibrantColors: Bool {
        get { UserDefaults.standard.bool(forKey: vibrantColorsKey) }
        set { UserDefaults.standard.set(newValue, forKey: vibrantColorsKey) }
    }

    static var mediaDisplayMode: MediaDisplayMode {
        get {
            rawValue(
                mediaDisplayModeKey,
                default: MediaDisplayMode.canvasWhenAvailable)
        }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: mediaDisplayModeKey) }
    }

    static var songInfoVisibility: SongInfoVisibility {
        get {
            rawValue(
                songInfoVisibilityKey,
                default: SongInfoVisibility.briefly)
        }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: songInfoVisibilityKey) }
    }

    static var songInfoPosition: SongInfoPosition {
        get {
            rawValue(
                songInfoPositionKey,
                default: SongInfoPosition.bottomLeft)
        }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: songInfoPositionKey) }
    }

    static var songInfoSize: SongInfoSize {
        get {
            rawValue(songInfoSizeKey, default: SongInfoSize.standard)
        }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: songInfoSizeKey) }
    }

    static var clickToRevealSongInfo: Bool {
        get { UserDefaults.standard.bool(forKey: clickToRevealSongInfoKey) }
        set { UserDefaults.standard.set(newValue, forKey: clickToRevealSongInfoKey) }
    }

    /// Synced lyrics beside the artwork. On by default; tracks without synced lyrics
    /// keep the centered layout.
    static var showLyrics: Bool {
        get { boolOrTrue(showLyricsKey) }
        set { UserDefaults.standard.set(newValue, forKey: showLyricsKey) }
    }

    /// Thin bar with the elapsed and remaining time under the song info.
    static var showProgress: Bool {
        get { boolOrTrue(showProgressKey) }
        set { UserDefaults.standard.set(newValue, forKey: showProgressKey) }
    }

    static var lyricsPosition: LyricsPosition {
        get { rawValue(lyricsPositionKey, default: LyricsPosition.right) }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: lyricsPositionKey) }
    }

    static var lyricsSize: SongInfoSize {
        get { rawValue(lyricsSizeKey, default: SongInfoSize.standard) }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: lyricsSizeKey) }
    }

    static var backgroundMode: OverlayBackgroundMode {
        get {
            rawValue(
                backgroundModeKey,
                default: OverlayBackgroundMode.albumColors)
        }
        set {
            UserDefaults.standard.set(
                newValue.rawValue,
                forKey: backgroundModeKey)
        }
    }

    static var backgroundBlur: Double {
        get { UserDefaults.standard.double(forKey: backgroundBlurKey) }
        set { UserDefaults.standard.set(newValue, forKey: backgroundBlurKey) }
    }

    static var backgroundBrightness: Double {
        get { UserDefaults.standard.double(forKey: backgroundBrightnessKey) }
        set {
            UserDefaults.standard.set(
                newValue,
                forKey: backgroundBrightnessKey)
        }
    }

    static var customBackgroundImageURL: URL? {
        get {
            guard let path = UserDefaults.standard.string(
                forKey: customBackgroundImagePathKey) else {
                return nil
            }
            return URL(fileURLWithPath: path)
        }
        set {
            UserDefaults.standard.set(
                newValue?.path,
                forKey: customBackgroundImagePathKey)
        }
    }

    static var customBackgroundImageName: String? {
        get {
            UserDefaults.standard.string(
                forKey: customBackgroundImageNameKey)
        }
        set {
            UserDefaults.standard.set(
                newValue,
                forKey: customBackgroundImageNameKey)
        }
    }

    /// What stays on the desktop while playback is stopped.
    static var idleBehavior: IdleBehavior {
        get { rawValue(idleBehaviorKey, default: IdleBehavior.blurredArtwork) }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: idleBehaviorKey) }
    }

    /// How long the blurred artwork stays before the wallpaper returns.
    static var idleArtworkDuration: IdleArtworkDuration {
        get {
            guard UserDefaults.standard.object(forKey: idleArtworkDurationKey) != nil,
                  let value = IdleArtworkDuration(
                    rawValue: UserDefaults.standard.integer(
                        forKey: idleArtworkDurationKey)) else {
                return .tenMinutes
            }
            return value
        }
        set {
            UserDefaults.standard.set(newValue.rawValue, forKey: idleArtworkDurationKey)
        }
    }

    /// Extra black-bar height on the main display, in device pixels (may be negative).
    static var mainDisplayBarAdjustment: Double {
        get { UserDefaults.standard.double(forKey: mainBarAdjustmentKey) }
        set { UserDefaults.standard.set(newValue, forKey: mainBarAdjustmentKey) }
    }

    /// Extra black-bar height on secondary displays, in device pixels (may be negative).
    static var secondaryDisplayBarAdjustment: Double {
        get { UserDefaults.standard.double(forKey: secondaryBarAdjustmentKey) }
        set { UserDefaults.standard.set(newValue, forKey: secondaryBarAdjustmentKey) }
    }

    /// Corner radius on secondary displays, in points.
    static var secondaryDisplayCornerRadius: Double {
        get {
            UserDefaults.standard.object(forKey: secondaryCornerRadiusKey) == nil
                ? maxSecondaryCornerRadius
                : UserDefaults.standard.double(forKey: secondaryCornerRadiusKey)
        }
        set { UserDefaults.standard.set(newValue, forKey: secondaryCornerRadiusKey) }
    }

    private static func boolOrTrue(_ key: String) -> Bool {
        UserDefaults.standard.object(forKey: key) == nil ? true : UserDefaults.standard.bool(forKey: key)
    }

    private static func rawValue<Value: RawRepresentable>(
        _ key: String,
        default defaultValue: Value
    ) -> Value where Value.RawValue == String {
        guard let value = UserDefaults.standard.string(forKey: key),
              let result = Value(rawValue: value) else {
            return defaultValue
        }
        return result
    }
}
