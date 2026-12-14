import SwiftUI
import AppKit

/// A compact preferences window with persistent navigation and a live desktop preview.
struct SettingsView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            Divider()
            settingsDetail
            Divider()
            DesktopPreview(model: model)
        }
        .frame(width: 930, height: 560)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 9) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable()
                    .frame(width: 28, height: 28)
                Text("Spotify Wallpaper")
                    .font(.system(size: 13, weight: .semibold))
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 12)

            ForEach(SettingsPage.allCases) { page in
                SidebarButton(
                    title: page.title,
                    systemImage: page.systemImage,
                    isSelected: model.selectedSettingsPage == page
                ) {
                    model.selectedSettingsPage = page
                }
            }

            Spacer()

            // The only way to quit when both the menu bar and Dock icons are hidden.
            SidebarButton(
                title: "Quit",
                systemImage: "power",
                isSelected: false
            ) {
                NSApp.terminate(nil)
            }
        }
        .padding(12)
        .frame(width: 178)
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.55))
    }

    @ViewBuilder
    private var settingsDetail: some View {
        switch model.selectedSettingsPage {
        case .display:
            displaySettings
        case .background:
            backgroundSettings
        case .songInfo:
            songInfoSettings
        case .lyrics:
            lyricsSettings
        case .playback:
            playbackSettings
        case .missionControl:
            missionControlSettings
        case .app:
            appSettings
        case .advanced:
            advancedSettings
        }
    }

    private var displaySettings: some View {
        SettingsPanel(
            title: "Display",
            subtitle: "Choose what appears at the center of your desktop.",
            systemImage: "rectangle.on.rectangle") {
            VStack(spacing: 13) {
                SettingChoice(
                    title: "Main artwork",
                    description: "Canvas falls back to album artwork when a video is unavailable.",
                    selection: Binding(
                        get: { model.mediaDisplayMode },
                        set: { model.setMediaDisplayMode($0) }),
                    choices: [
                        ("Canvas when available", .canvasWhenAvailable),
                        ("Album artwork only", .artworkOnly),
                    ])
                Divider()
                SettingChoice(
                    title: "Black desktop frame",
                    description: "Controls the black top strip and rounded corner masks.",
                    selection: Binding(
                        get: { model.desktopFrameMode },
                        set: { model.setDesktopFrameMode($0) }),
                    choices: [
                        ("Always", .always),
                        ("Never", .never),
                        ("When a song is playing", .whenPlaying),
                    ])
                Divider()
                SettingToggle(
                    title: "Show on secondary displays",
                    description: "Uses each display's actual menu-bar height.",
                    isOn: Binding(
                        get: {
                            model.showDesktopFrameOnSecondaryDisplays
                        },
                        set: {
                            model.setShowDesktopFrameOnSecondaryDisplays($0)
                        }),
                    isEnabled: model.desktopFrameMode != .never,
                    isNested: true)
            }
        }
    }

    private var backgroundSettings: some View {
        SettingsPanel(
            title: "Background",
            subtitle: "Choose what sits behind the main artwork.",
            systemImage: "photo") {
            VStack(spacing: 13) {
                SettingChoice(
                    title: "Source",
                    description: "Use album colors, your current wallpaper, or a separate image.",
                    selection: Binding(
                        get: { model.backgroundMode },
                        set: { model.setBackgroundMode($0) }),
                    choices: [
                        ("Album colors", .albumColors),
                        ("Current wallpaper", .desktopWallpaper),
                        ("Chosen image", .customImage),
                    ])

                if model.backgroundMode == .albumColors {
                    Divider()
                    SettingToggle(
                        title: "Boost album colors",
                        description: "Makes artwork backgrounds brighter and more saturated.",
                        isOn: Binding(
                            get: { model.useVibrantColors },
                            set: { model.setUseVibrantColors($0) }))
                } else {
                    if model.backgroundMode == .customImage {
                        Divider()
                        SettingAction(
                            title: "Chosen image",
                            description: model.customBackgroundImageName ??
                                "No image selected",
                            buttonTitle: "Choose…",
                            action: model.chooseBackgroundImageAction)
                    }
                    Divider()
                    SettingSlider(
                        title: "Blur",
                        description: "Softens the background behind the artwork.",
                        valueText: "\(Int(model.backgroundBlur.rounded()))",
                        value: Binding(
                            get: { model.backgroundBlur },
                            set: { model.setBackgroundBlur($0) }),
                        range: 0...30)
                    Divider()
                    SettingSlider(
                        title: "Brightness",
                        description: "Darken or brighten the background image.",
                        valueText:
                            "\(Int((model.backgroundBrightness * 100).rounded()))%",
                        value: Binding(
                            get: { model.backgroundBrightness },
                            set: { model.setBackgroundBrightness($0) }),
                        range: -0.8...0.5)
                }
            }
        }
    }

    private var songInfoSettings: some View {
        SettingsPanel(
            title: "Song Info",
            subtitle: "Control when and where the title and artist appear.",
            systemImage: "textformat") {
            VStack(spacing: 13) {
                SettingChoice(
                    title: "Visibility",
                    description: "Briefly shows it after play, pause, or a song change.",
                    selection: Binding(
                        get: { model.songInfoVisibility },
                        set: { model.setSongInfoVisibility($0) }),
                    choices: [
                        ("Briefly", .briefly),
                        ("Always", .always),
                        ("Never", .never),
                    ])
                Divider()
                SettingChoice(
                    title: "Position",
                    description: "Places the title and artist around the main display.",
                    selection: Binding(
                        get: { model.songInfoPosition },
                        set: { model.setSongInfoPosition($0) }),
                    choices: [
                        ("Bottom left", .bottomLeft),
                        ("Bottom right", .bottomRight),
                        ("Top left", .topLeft),
                        ("Top right", .topRight),
                        ("Center", .center),
                    ])
                Divider()
                SettingChoice(
                    title: "Text size",
                    description: "Adjusts both the song title and artist.",
                    selection: Binding(
                        get: { model.songInfoSize },
                        set: { model.setSongInfoSize($0) }),
                    choices: [
                        ("Small", .small),
                        ("Standard", .standard),
                        ("Large", .large),
                    ])
                Divider()
                SettingToggle(
                    title: "Progress bar",
                    description: "Shows the elapsed and remaining time under the artist.",
                    isOn: Binding(
                        get: { model.showProgress },
                        set: { model.setShowProgress($0) }),
                    isEnabled: model.songInfoVisibility != .never)
                Divider()
                SettingToggle(
                    title: "Reveal when desktop is clicked",
                    description: "Shows song info briefly without consuming the click.",
                    isOn: Binding(
                        get: { model.clickToRevealSongInfo },
                        set: { model.setClickToRevealSongInfo($0) }),
                    isEnabled: model.songInfoVisibility != .always)
            }
        }
    }

    private var lyricsSettings: some View {
        SettingsPanel(
            title: "Lyrics",
            subtitle: "Synced lyrics that scroll along with the song.",
            systemImage: "quote.bubble") {
            VStack(spacing: 13) {
                SettingToggle(
                    title: "Show lyrics",
                    description: "Uses Spotify's lyrics when connected, otherwise LRCLIB. Songs without synced lyrics keep the centered layout.",
                    isOn: Binding(
                        get: { model.showLyrics },
                        set: { model.setShowLyrics($0) }))
                Divider()
                SettingChoice(
                    title: "Side",
                    description: "The artwork moves to the other side.",
                    selection: Binding(
                        get: { model.lyricsPosition },
                        set: { model.setLyricsPosition($0) }),
                    choices: [
                        ("Right", .right),
                        ("Left", .left),
                    ])
                .opacity(model.showLyrics ? 1 : 0.45)
                .disabled(!model.showLyrics)
                Divider()
                SettingChoice(
                    title: "Text size",
                    description: "Adjusts the lyric lines.",
                    selection: Binding(
                        get: { model.lyricsSize },
                        set: { model.setLyricsSize($0) }),
                    choices: [
                        ("Small", .small),
                        ("Standard", .standard),
                        ("Large", .large),
                    ])
                .opacity(model.showLyrics ? 1 : 0.45)
                .disabled(!model.showLyrics)
                if model.showLyrics, !model.lyricsStatus.isEmpty {
                    Divider()
                    HStack(spacing: 6) {
                        Image(systemName: "info.circle")
                        Text(model.lyricsStatus)
                    }
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                }
            }
        }
    }

    private var playbackSettings: some View {
        SettingsPanel(
            title: "When Playback Stops",
            subtitle: "Choose what remains visible while Spotify is idle.",
            systemImage: "stop.circle") {
            VStack(spacing: 13) {
                SettingChoice(
                    title: "While Spotify is paused",
                    description: "Keeps the album cover in place, slightly smaller and softly blurred, until playback resumes.",
                    selection: Binding(
                        get: { model.idleBehavior },
                        set: { model.setIdleBehavior($0) }),
                    choices: [
                        ("Blurred artwork", .blurredArtwork),
                        ("My wallpaper", .wallpaper),
                    ])
                if model.idleBehavior == .blurredArtwork {
                    Divider()
                    SettingChoice(
                        title: "Return to wallpaper after",
                        description: "After this long without music, your wallpaper comes back.",
                        selection: Binding(
                            get: { model.idleArtworkDuration },
                            set: { model.setIdleArtworkDuration($0) }),
                        choices: [
                            ("5 min", .fiveMinutes),
                            ("10 min", .tenMinutes),
                            ("30 min", .thirtyMinutes),
                            ("Never", .forever),
                        ])
                }
                Divider()
                SettingToggle(
                    title: "Hide the now-playing artwork",
                    description: "Slides the artwork away when your wallpaper returns.",
                    isOn: Binding(
                        get: { model.hideOverlayWhenIdle },
                        set: { model.setHideOverlayWhenIdle($0) }))
            }
        }
    }

    private var missionControlSettings: some View {
        SettingsPanel(
            title: "Wallpaper",
            subtitle: "Optional help for macOS Space and Mission Control visual glitches.",
            systemImage: "rectangle.3.group") {
            SettingToggle(
                title: "Temporarily use the overlay as your wallpaper",
                description: "Helps prevent flicker when switching Spaces or using Mission Control. We do our best to restore your original wallpaper whenever playback stops or the app quits.",
                isOn: Binding(
                    get: { model.bakeInMissionControl },
                    set: { model.setBakeInMissionControl($0) }))
        }
    }

    private var appSettings: some View {
        SettingsPanel(
            title: "App",
            subtitle: "Choose how Spotify Wallpaper runs on your Mac.",
            systemImage: "gearshape") {
            VStack(spacing: 13) {
                SpotifyConnectionRow(model: model)
                Divider()
                SettingToggle(
                    title: "Open automatically at login",
                    description: "Starts Spotify Wallpaper when you sign in to your Mac.",
                    isOn: Binding(
                        get: { model.launchAtLogin },
                        set: { model.setLaunchAtLogin($0) }))
                Divider()
                SettingToggle(
                    title: "Keep an icon in the menu bar",
                    description: "Quick access to settings, refresh, and quit.",
                    isOn: Binding(
                        get: { model.showMenuBarIcon },
                        set: { model.setShowMenuBarIcon($0) }))
                Divider()
                SettingToggle(
                    title: "Show the app in the Dock",
                    description: "Keeps the app in the Dock and opens settings at launch. It always shows while this window is open.",
                    isOn: Binding(
                        get: { model.showDockIcon },
                        set: { model.setShowDockIcon($0) }))
            }
        }
    }
}

private extension SettingsView {
    var advancedSettings: some View {
        SettingsPanel(
            title: "Advanced",
            subtitle: "Fine-tune the black desktop frame for each display.",
            systemImage: "slider.horizontal.3") {
            VStack(spacing: 13) {
                SettingSlider(
                    title: "Main display bar height",
                    description: "Adds to or trims the black top strip, in pixels.",
                    valueText: Self.signedPixels(model.mainDisplayBarAdjustment),
                    value: Binding(
                        get: { model.mainDisplayBarAdjustment },
                        set: { model.setMainDisplayBarAdjustment($0) }),
                    range: -10...10,
                    step: 1)
                Divider()
                SettingSlider(
                    title: "Secondary display bar height",
                    description: "Adds to or trims the black top strip, in pixels.",
                    valueText: Self.signedPixels(model.secondaryDisplayBarAdjustment),
                    value: Binding(
                        get: { model.secondaryDisplayBarAdjustment },
                        set: { model.setSecondaryDisplayBarAdjustment($0) }),
                    range: -10...10,
                    step: 1)
                Divider()
                SettingSlider(
                    title: "Secondary display corner radius",
                    description: "Capped at the built-in display's rounding.",
                    valueText: "\(Int(model.secondaryDisplayCornerRadius)) pt",
                    value: Binding(
                        get: { model.secondaryDisplayCornerRadius },
                        set: { model.setSecondaryDisplayCornerRadius($0) }),
                    range: 0...Settings.maxSecondaryCornerRadius,
                    step: 1)
                Text("Secondary display settings apply when the frame is shown on secondary displays.")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    static func signedPixels(_ value: Double) -> String {
        let pixels = Int(value)
        return pixels > 0 ? "+\(pixels) px" : "\(pixels) px"
    }
}

private extension SettingsPage {
    var systemImage: String {
        switch self {
        case .display: return "rectangle.on.rectangle"
        case .background: return "photo"
        case .songInfo: return "textformat"
        case .lyrics: return "quote.bubble"
        case .playback: return "stop.circle"
        case .missionControl: return "rectangle.3.group"
        case .app: return "gearshape"
        case .advanced: return "slider.horizontal.3"
        }
    }
}

private struct SidebarButton: View {
    let title: String
    let systemImage: String
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 9) {
                Image(systemName: systemImage)
                    .frame(width: 18)
                Text(title)
                Spacer()
            }
            .font(.system(size: 13, weight: isSelected ? .semibold : .regular))
            .foregroundStyle(isSelected ? Color.white : Color.primary)
            .padding(.horizontal, 10)
            .frame(maxWidth: .infinity, minHeight: 32)
            .contentShape(Rectangle())
            .background(
                isSelected ? Color.accentColor : Color.clear,
                in: RoundedRectangle(cornerRadius: 7))
        }
        .buttonStyle(.plain)
    }
}

private struct SettingsPanel<Content: View>: View {
    let title: String
    let subtitle: String
    let systemImage: String
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .top, spacing: 11) {
                Image(systemName: systemImage)
                    .font(.system(size: 19))
                    .foregroundStyle(.secondary)
                    .frame(width: 24)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title)
                        .font(.system(size: 20, weight: .semibold))
                    Text(subtitle)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
            }
            Card {
                content
            }
            Spacer()
        }
        .padding(24)
        .frame(width: 392, alignment: .top)
    }
}

private struct SpotifyConnectionRow: View {
    @ObservedObject var model: AppModel

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Spotify connection")
                    .font(.system(size: 13, weight: .medium))
                HStack(spacing: 5) {
                    Circle()
                        .fill(model.isLoggedIn ? Color.green : Color.secondary)
                        .frame(width: 7, height: 7)
                    Text(model.isLoggedIn
                         ? "Connected — Canvas videos enabled"
                         : "Connect to enable Canvas videos")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
            }
            Spacer()
            Button(model.isLoggedIn ? "Reconnect…" : "Connect…") {
                model.loginAction()
            }
        }
    }
}

private struct SettingToggle: View {
    let title: String
    let description: String
    @Binding var isOn: Bool
    var isEnabled = true
    var isNested = false

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(size: 13, weight: .medium))
                Text(description)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 10)
            Toggle("", isOn: $isOn)
                .labelsHidden()
                .toggleStyle(.switch)
        }
        .padding(.leading, isNested ? 16 : 0)
        .opacity(isEnabled ? 1 : 0.45)
        .disabled(!isEnabled)
    }
}

private struct SettingChoice<Value: Hashable>: View {
    let title: String
    let description: String
    @Binding var selection: Value
    let choices: [(String, Value)]

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(size: 13, weight: .medium))
                Text(description)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 10)
            Picker("", selection: $selection) {
                ForEach(choices.indices, id: \.self) { index in
                    Text(choices[index].0).tag(choices[index].1)
                }
            }
            .labelsHidden()
            .frame(maxWidth: 154)
        }
    }
}

private struct SettingAction: View {
    let title: String
    let description: String
    let buttonTitle: String
    let action: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(size: 13, weight: .medium))
                Text(description)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 10)
            Button(buttonTitle, action: action)
        }
    }
}

private struct SettingSlider: View {
    let title: String
    let description: String
    let valueText: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    var step: Double?

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text(title)
                        .font(.system(size: 13, weight: .medium))
                    Text(description)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Text(valueText)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.secondary)
            }
            if let step {
                Slider(value: $value, in: range, step: step)
            } else {
                Slider(value: $value, in: range)
            }
        }
    }
}

private struct DesktopPreview: View {
    @ObservedObject var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Desktop Preview")
                    .font(.system(size: 13, weight: .semibold))
                Spacer()
                Text(previewStateLabel)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(.secondary.opacity(0.10), in: Capsule())
            }

            desktop
                .aspectRatio(16 / 10, contentMode: .fit)

            Text(previewCaption)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            Spacer()
        }
        .padding(24)
        .frame(width: 359)
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.30))
    }

    private var isStoppedPreview: Bool {
        model.selectedSettingsPage == .playback
    }

    /// Paused artwork keeps the desktop looking like playback.
    private var showsPausedArtwork: Bool {
        isStoppedPreview && model.idleBehavior == .blurredArtwork
    }

    private var frameVisible: Bool {
        switch model.desktopFrameMode {
        case .always:
            return true
        case .never:
            return false
        case .whenPlaying:
            return !isStoppedPreview || showsPausedArtwork
        }
    }

    private var previewStateLabel: String {
        isStoppedPreview ? "STOPPED" : "PLAYING"
    }

    private var previewCaption: String {
        switch model.selectedSettingsPage {
        case .display:
            switch model.desktopFrameMode {
            case .always:
                return "The black top strip and rounded corners remain at all times."
            case .never:
                return "The black top strip and rounded corner masks are disabled."
            case .whenPlaying:
                return "The black frame appears during playback and hides when Spotify stops."
            }
        case .background:
            switch model.backgroundMode {
            case .albumColors:
                return "The background follows the current album artwork."
            case .desktopWallpaper:
                return "Your current desktop wallpaper sits behind the artwork."
            case .customImage:
                return model.customBackgroundImage == nil
                    ? "Choose an image to use behind the artwork."
                    : "Your chosen image sits behind the artwork."
            }
        case .songInfo:
            return model.songInfoVisibility == .never
                ? "Song information is hidden."
                : "The sample title shows the selected position and text size."
        case .lyrics:
            return model.showLyrics
                ? "The line being sung is highlighted and the lyrics glide up as the song plays."
                : "Lyrics are off; the artwork stays centered."
        case .playback:
            if model.idleBehavior == .blurredArtwork {
                return "The album cover shrinks slightly and softens until music plays again."
            }
            switch model.desktopFrameMode {
            case .always:
                return "The black desktop frame remains after the artwork retreats."
            case .whenPlaying:
                return "The artwork and black desktop frame retreat together."
            case .never:
                return "The black desktop frame is disabled."
            }
        case .missionControl:
            return model.bakeInMissionControl
                ? "The app temporarily uses this composition as each Space's wallpaper."
                : "The wallpaper workaround is off; only the live overlay is used."
        case .app:
            return "App controls do not change the desktop composition."
        case .advanced:
            return "Fine-tunes the black frame to line up with each display's menu bar."
        }
    }

    private var desktop: some View {
        GeometryReader { proxy in
            let size = proxy.size
            ZStack {
                previewBackground

                if showsPausedArtwork {
                    artworkArrangement(in: size, showsLyricsText: false)
                        .scaleEffect(0.92)
                        .blur(radius: 2)
                } else if !isStoppedPreview {
                    artworkArrangement(in: size, showsLyricsText: true)
                    if model.songInfoVisibility != .never {
                        songInfo(in: size)
                    }
                }

                if frameVisible {
                    VStack(spacing: 0) {
                        Color.black.frame(height: max(13, size.height * 0.075))
                        Spacer()
                    }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 18))
            .overlay(
                RoundedRectangle(cornerRadius: 18)
                    .strokeBorder(.black.opacity(0.18), lineWidth: 1))
            .shadow(color: .black.opacity(0.18), radius: 12, y: 5)
        }
    }

    @ViewBuilder
    private var previewBackground: some View {
        if showsPausedArtwork {
            playingBackground
                .overlay(Color.black.opacity(0.25))
        } else if isStoppedPreview {
            LinearGradient(
                colors: [
                    Color(red: 0.12, green: 0.22, blue: 0.38),
                    Color(red: 0.04, green: 0.08, blue: 0.15),
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing)
        } else {
            playingBackground
        }
    }

    @ViewBuilder
    private var playingBackground: some View {
        switch model.backgroundMode {
        case .albumColors:
            if model.useVibrantColors {
                LinearGradient(
                    colors: [
                        Color(red: 0.72, green: 0.18, blue: 0.48),
                        Color(red: 0.15, green: 0.08, blue: 0.30),
                    ],
                    startPoint: .top,
                    endPoint: .bottom)
            } else {
                LinearGradient(
                    colors: [
                        Color(red: 0.34, green: 0.20, blue: 0.31),
                        Color(red: 0.10, green: 0.07, blue: 0.13),
                    ],
                    startPoint: .top,
                    endPoint: .bottom)
            }
        case .desktopWallpaper:
            imageBackground(model.desktopBackgroundPreview)
        case .customImage:
            imageBackground(model.customBackgroundImage)
        }
    }

    @ViewBuilder
    private func imageBackground(_ image: NSImage?) -> some View {
        if let image {
            Image(nsImage: image)
                .resizable()
                .scaledToFill()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .scaleEffect(1 + model.backgroundBlur / 300)
                .blur(radius: model.backgroundBlur * 0.18)
                .brightness(model.backgroundBrightness)
                .clipped()
        } else {
            ZStack {
                LinearGradient(
                    colors: [
                        Color(red: 0.14, green: 0.22, blue: 0.32),
                        Color(red: 0.05, green: 0.08, blue: 0.13),
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing)
                Image(systemName: "photo")
                    .font(.system(size: 26))
                    .foregroundStyle(.white.opacity(0.35))
            }
        }
    }

    /// The sample cover drawn by the media card.
    private func artworkGradient(canvas: Bool) -> LinearGradient {
        LinearGradient(
            colors: canvas
                ? [Color.pink, Color.purple, Color.indigo]
                : [Color.orange, Color.pink, Color.purple],
            startPoint: .topLeading,
            endPoint: .bottomTrailing)
    }

    private func mediaCard(in size: CGSize) -> some View {
        let canvas = model.mediaDisplayMode == .canvasWhenAvailable
        let cardWidth = canvas ? size.width * 0.20 : size.width * 0.27
        let cardHeight = canvas ? cardWidth * 1.72 : cardWidth

        return ZStack {
            artworkGradient(canvas: canvas)
            Image(systemName: canvas ? "video.fill" : "music.note")
                .font(.system(size: canvas ? 18 : 22, weight: .semibold))
                .foregroundStyle(.white.opacity(0.82))
        }
        .frame(width: cardWidth, height: cardHeight)
        .clipShape(RoundedRectangle(cornerRadius: 7))
        .shadow(color: .black.opacity(0.45), radius: 10, y: 5)
    }

    private func songInfo(in size: CGSize) -> some View {
        let scale: CGFloat
        switch model.songInfoSize {
        case .small: scale = 0.75
        case .standard: scale = 1.0
        case .large: scale = 1.30
        }

        return VStack(
            alignment: textHorizontalAlignment,
            spacing: 1
        ) {
            Text("Midnight Drive")
                .font(.system(size: 12 * scale, weight: .bold))
                .lineLimit(1)
            Text("The Satellites")
                .font(.system(size: 9 * scale, weight: .medium))
                .foregroundStyle(.white.opacity(0.70))
                .lineLimit(1)
            if model.showProgress {
                progressPreview(width: size.width * 0.20 * scale, scale: scale)
                    .padding(.top, 3 * scale)
            }
        }
        .foregroundStyle(.white)
        .shadow(color: .black.opacity(0.55), radius: 3, y: 1)
        .frame(maxWidth: size.width * 0.42, alignment: textFrameAlignment)
        .frame(
            maxWidth: .infinity,
            maxHeight: .infinity,
            alignment: songInfoAlignment)
        .padding(songInfoPadding(in: size))
    }

    private func progressPreview(width: CGFloat, scale: CGFloat) -> some View {
        VStack(spacing: 2 * scale) {
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.28))
                Capsule().fill(.white).frame(width: width * 0.38)
            }
            .frame(width: width, height: max(1.5, 2 * scale))
            HStack(spacing: 0) {
                Text("1:24")
                Spacer(minLength: 0)
                Text("\u{2212}2:13")
            }
            .font(.system(size: 6 * scale, weight: .semibold).monospacedDigit())
            .foregroundStyle(.white.opacity(0.65))
            .frame(width: width)
        }
    }

    /// The card alone, or beside the lyrics column when lyrics are on. While paused the
    /// lyrics text fades but keeps its space, as on the desktop.
    @ViewBuilder
    private func artworkArrangement(in size: CGSize, showsLyricsText: Bool) -> some View {
        if model.showLyrics {
            HStack(spacing: size.width * 0.06) {
                if model.lyricsPosition == .right {
                    mediaCard(in: size)
                    lyricsPreview(in: size).opacity(showsLyricsText ? 1 : 0)
                } else {
                    lyricsPreview(in: size).opacity(showsLyricsText ? 1 : 0)
                    mediaCard(in: size)
                }
            }
            .padding(.top, size.height * 0.06)
        } else {
            mediaCard(in: size)
        }
    }

    private func lyricsPreview(in size: CGSize) -> some View {
        let scale: CGFloat
        switch model.lyricsSize {
        case .small: scale = 0.80
        case .standard: scale = 1.0
        case .large: scale = 1.20
        }
        let lines: [(String, Double)] = [
            ("City lights are fading", 0.30),
            ("We keep driving on", 1.0),
            ("Into the quiet dawn", 0.45),
            ("Hold the wheel, hold on", 0.45),
        ]
        let alignment: HorizontalAlignment = model.lyricsPosition == .right ? .leading : .trailing
        return VStack(alignment: alignment, spacing: 4 * scale) {
            ForEach(lines.indices, id: \.self) { index in
                Text(lines[index].0)
                    .font(.system(size: 9.5 * scale, weight: .bold))
                    .foregroundStyle(.white.opacity(lines[index].1))
                    .lineLimit(1)
            }
        }
        .shadow(color: .black.opacity(0.4), radius: 2, y: 1)
        .frame(width: size.width * 0.36,
               alignment: model.lyricsPosition == .right ? .leading : .trailing)
    }

    private var textHorizontalAlignment: HorizontalAlignment {
        switch model.songInfoPosition {
        case .bottomRight, .topRight: return .trailing
        case .center: return .center
        default: return .leading
        }
    }

    private var textFrameAlignment: Alignment {
        switch model.songInfoPosition {
        case .bottomRight, .topRight: return .trailing
        case .center: return .center
        default: return .leading
        }
    }

    private var songInfoAlignment: Alignment {
        switch model.songInfoPosition {
        case .bottomLeft: return .bottomLeading
        case .bottomRight: return .bottomTrailing
        case .topLeft: return .topLeading
        case .topRight: return .topTrailing
        case .center: return .center
        }
    }

    private func songInfoPadding(in size: CGSize) -> EdgeInsets {
        let side = size.width * 0.045
        let bottom = size.height * 0.055
        let top = size.height * 0.13
        switch model.songInfoPosition {
        case .bottomLeft:
            return EdgeInsets(top: 0, leading: side, bottom: bottom, trailing: 0)
        case .bottomRight:
            return EdgeInsets(top: 0, leading: 0, bottom: bottom, trailing: side)
        case .topLeft:
            return EdgeInsets(top: top, leading: side, bottom: 0, trailing: 0)
        case .topRight:
            return EdgeInsets(top: top, leading: 0, bottom: 0, trailing: side)
        case .center:
            return EdgeInsets()
        }
    }
}

/// A rounded, subtly-bordered container used for a group of related controls.
private struct Card<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        content
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .background(
                Color(nsColor: .controlBackgroundColor),
                in: RoundedRectangle(cornerRadius: 10))
            .overlay(
                RoundedRectangle(cornerRadius: 10)
                    .strokeBorder(.primary.opacity(0.06)))
    }
}
