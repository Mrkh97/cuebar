import AppKit
import QuartzCore

// MARK: - Default Script (Public Open-Source Demo)

let defaultScript = """
Welcome to **CueBar** — your floating teleprompter right beneath the camera.

Keep your eyes near the top of the screen while speaking at a natural pace. Press **Space** to play or pause, use **Up** and **Down** arrows to adjust your speed in words per second, and press **Left** or **Right** to jump back or ahead.

The **Word Highlighter** glides smoothly across each word as you speak while keeping the active line locked cleanly in the reading zone. Press **H** anytime to toggle it on or off.

Keep **Hidden on Share** enabled in the top bar so CueBar stays completely invisible during screen sharing on Google Meet, Zoom, or Teams.

Click **Edit** in the top-right corner to paste your own script. Wrap key phrases in **double asterisks** to highlight them in gold.
"""

// MARK: - Data Models

struct WordToken {
    let range: NSRange
    let isBold: Bool
    var rawWeight: CGFloat
    var startUnit: CGFloat = 0
    var endUnit: CGFloat = 1
    var rect: NSRect = .zero
    var lineMinY: CGFloat = 0
    var lineMidY: CGFloat = 0
    var lineIndex: Int = 0
}

// MARK: - Helper Views

final class PassThroughView: NSView {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

final class GradientFadeView: NSView {
    private let gradientLayer = CAGradientLayer()
    private let topDown: Bool

    init(topDown: Bool) {
        self.topDown = topDown
        super.init(frame: .zero)
        wantsLayer = true
        layer = gradientLayer
        updateColors()
    }

    required init?(coder: NSCoder) { fatalError() }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func updateColors() {
        let dark = NSColor(red: 0.06, green: 0.07, blue: 0.09, alpha: 0.94).cgColor
        let clear = NSColor(red: 0.06, green: 0.07, blue: 0.09, alpha: 0.0).cgColor
        gradientLayer.startPoint = CGPoint(x: 0.5, y: 1.0)
        gradientLayer.endPoint = CGPoint(x: 0.5, y: 0.0)
        gradientLayer.colors = topDown ? [dark, clear] : [clear, dark]
    }
}

final class PrompterTextView: NSTextView {
    var highlightPillRect: NSRect = .zero {
        didSet {
            if oldValue != highlightPillRect {
                let dirty = oldValue.isEmpty ? highlightPillRect : (highlightPillRect.isEmpty ? oldValue : oldValue.union(highlightPillRect))
                setNeedsDisplay(dirty.insetBy(dx: -8, dy: -8))
            }
        }
    }

    override func drawBackground(in rect: NSRect) {
        super.drawBackground(in: rect)
        guard !highlightPillRect.isEmpty, highlightPillRect.intersects(rect) else { return }

        NSGraphicsContext.saveGraphicsState()
        let pill = NSBezierPath(roundedRect: highlightPillRect, xRadius: 7, yRadius: 7)
        NSColor(red: 0.13, green: 0.53, blue: 0.94, alpha: 0.78).setFill()
        pill.fill()

        NSColor(red: 0.52, green: 0.85, blue: 1.0, alpha: 0.65).setStroke()
        pill.lineWidth = 1.0
        pill.stroke()
        NSGraphicsContext.restoreGraphicsState()
    }
}

final class PillButton: NSButton {
    var bgColor: NSColor = NSColor(white: 1.0, alpha: 0.11) {
        didSet { updateStyle() }
    }
    var hoverBgColor: NSColor = NSColor(white: 1.0, alpha: 0.20)
    var fgColor: NSColor = .white {
        didSet { updateStyle() }
    }
    var cornerRadiusValue: CGFloat = 7
    private var isHovering = false
    private var trackingAreaRef: NSTrackingArea?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        isBordered = false
        wantsLayer = true
        font = NSFont.systemFont(ofSize: 12, weight: .semibold)
        updateStyle()
    }

    required init?(coder: NSCoder) { fatalError() }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let old = trackingAreaRef { removeTrackingArea(old) }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingAreaRef = area
    }

    override func mouseEntered(with event: NSEvent) {
        isHovering = true
        updateStyle()
    }

    override func mouseExited(with event: NSEvent) {
        isHovering = false
        updateStyle()
    }

    override var title: String {
        didSet { updateStyle() }
    }

    func updateStyle() {
        layer?.cornerRadius = cornerRadiusValue
        layer?.backgroundColor = (isHovering ? hoverBgColor : bgColor).cgColor
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        attributedTitle = NSAttributedString(
            string: title,
            attributes: [
                .foregroundColor: fgColor,
                .font: font ?? NSFont.systemFont(ofSize: 12, weight: .semibold),
                .paragraphStyle: paragraph,
            ]
        )
    }
}

// MARK: - CueBar App Delegate

final class CueBarAppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private var window: NSWindow!
    private var containerView: NSView!

    // Header controls
    private var titleLabel: NSTextField!
    private var timeLabel: NSTextField!
    private var highlightToggleButton: PillButton!
    private var shareHideButton: PillButton!
    private var opacitySlider: NSSlider!
    private var editButton: PillButton!
    private var restoreButton: PillButton!

    // Viewport
    private var viewportContainer: NSView!
    private var scrollView: NSScrollView!
    private var textView: PrompterTextView!
    private var topFade: GradientFadeView!
    private var bottomFade: GradientFadeView!
    private var guideBand: PassThroughView!
    private var guideBandHeightConstraint: NSLayoutConstraint!

    // Progress bar
    private var progressTrack: NSView!
    private var progressFill: NSView!
    private var progressFillWidthConstraint: NSLayoutConstraint!

    // Footer controls
    private var resetButton: PillButton!
    private var backButton: PillButton!
    private var playPauseButton: PillButton!
    private var forwardButton: PillButton!
    private var speedDownButton: PillButton!
    private var speedSlider: NSSlider!
    private var speedUpButton: PillButton!
    private var speedLabel: NSTextField!
    private var fontDownButton: PillButton!
    private var fontUpButton: PillButton!
    private var fontLabel: NSTextField!

    // Preferences
    private let defaults = UserDefaults.standard
    private let scriptKey = "CueBar.script"
    private let wpsKey = "CueBar.wordsPerSec"
    private let fontKey = "CueBar.fontSize"
    private let highlightKey = "CueBar.wordHighlight"

    // Layout constants
    private let guideTopOffset: CGFloat = 52.0
    private let textTopInset: CGFloat = 84.0

    // State
    private var rawScript: String = defaultScript
    private var isPlaying: Bool = false
    private var isEditing: Bool = false
    private var hideFromShare: Bool = true
    private var wordHighlightEnabled: Bool = true

    private var wordsPerSec: CGFloat = 2.4 // ~144 WPM natural speaking speed
    private var fontSize: CGFloat = 26.0
    private var currentWordUnit: CGFloat = 0.0
    private var totalWordUnits: CGFloat = 1.0

    private var displayedScrollY: CGFloat = 0.0
    private var targetScrollY: CGFloat = 0.0
    private var isProgrammaticScroll: Bool = false

    // Word Highlighter State
    private var words: [WordToken] = []
    private var lineMidYs: [CGFloat] = []
    private var lineStartUnits: [CGFloat] = []
    private var lineEndUnits: [CGFloat] = []
    private var activeWordIndex: Int = -1
    private var targetPillRect: NSRect = .zero
    private var displayedPillRect: NSRect = .zero
    private var lastLineIndex: Int = -1

    private var timer: Timer?
    private var lastTickTime: CFTimeInterval = 0
    private var keyMonitor: Any?

    // Colors
    private let upcomingRegularColor = NSColor(white: 0.92, alpha: 1.0)
    private let upcomingBoldColor = NSColor(red: 0.99, green: 0.84, blue: 0.35, alpha: 1.0)
    private let pastRegularColor = NSColor(white: 0.92, alpha: 0.36)
    private let pastBoldColor = NSColor(red: 0.99, green: 0.84, blue: 0.35, alpha: 0.45)
    private let activeWordColor = NSColor.white

    private var guideHeight: CGFloat {
        max(48, round(fontSize * 1.85))
    }

    private var focalCenterFromTop: CGFloat {
        guideTopOffset + guideHeight * 0.5
    }

    // MARK: - Lifecycle

    func applicationDidFinishLaunching(_ notification: Notification) {
        setupMainMenu()
        loadPreferences()
        setupWindow()
        setupUI()
        containerView.layoutSubtreeIfNeeded()
        renderPrompterText()
        setupKeyShortcuts()

        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    private func loadPreferences() {
        if let saved = defaults.string(forKey: scriptKey), !saved.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            rawScript = saved
        }
        let savedWps = defaults.double(forKey: wpsKey)
        if savedWps >= 0.8 && savedWps <= 6.0 {
            wordsPerSec = CGFloat(savedWps)
        }
        let savedFont = defaults.double(forKey: fontKey)
        if savedFont >= 18 && savedFont <= 44 {
            fontSize = CGFloat(savedFont)
        }
        if defaults.object(forKey: highlightKey) != nil {
            wordHighlightEnabled = defaults.bool(forKey: highlightKey)
        }
    }

    private func setupMainMenu() {
        let mainMenu = NSMenu()

        let appMenuItem = NSMenuItem()
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "About CueBar", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        appMenu.addItem(NSMenuItem.separator())
        appMenu.addItem(withTitle: "Quit CueBar", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appMenuItem.submenu = appMenu
        mainMenu.addItem(appMenuItem)

        let editMenuItem = NSMenuItem()
        let editMenu = NSMenu(title: "Edit")
        editMenu.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        editMenu.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        editMenu.addItem(NSMenuItem.separator())
        editMenu.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editMenuItem.submenu = editMenu
        mainMenu.addItem(editMenuItem)

        NSApp.mainMenu = mainMenu
    }

    private func setupWindow() {
        let width: CGFloat = 780
        let height: CGFloat = 304
        let screenFrame = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let originX = round(screenFrame.midX - width / 2)
        let originY = round(screenFrame.maxY - height - 6)

        window = NSWindow(
            contentRect: NSRect(x: originX, y: originY, width: width, height: height),
            styleMask: [.titled, .closable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.delegate = self
        window.title = "CueBar"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isMovableByWindowBackground = true
        window.minSize = NSSize(width: 600, height: 230)
        window.level = .floating
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        window.sharingType = .none
        window.isOpaque = false
        window.backgroundColor = .clear
        window.alphaValue = 0.94
        window.appearance = NSAppearance(named: .darkAqua)

        window.standardWindowButton(.miniaturizeButton)?.isHidden = true
        window.standardWindowButton(.zoomButton)?.isHidden = true
    }

    private func setupUI() {
        containerView = NSView()
        containerView.wantsLayer = true
        containerView.layer?.backgroundColor = NSColor(red: 0.06, green: 0.07, blue: 0.09, alpha: 0.96).cgColor
        containerView.layer?.cornerRadius = 14
        containerView.layer?.borderWidth = 1
        containerView.layer?.borderColor = NSColor(white: 1.0, alpha: 0.14).cgColor
        window.contentView = containerView

        // --- Header Bar ---
        let headerBar = NSView()
        headerBar.translatesAutoresizingMaskIntoConstraints = false
        containerView.addSubview(headerBar)

        titleLabel = NSTextField(labelWithString: "CUEBAR")
        titleLabel.font = NSFont.systemFont(ofSize: 11, weight: .bold)
        titleLabel.textColor = NSColor(white: 1.0, alpha: 0.58)
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        headerBar.addSubview(titleLabel)

        timeLabel = NSTextField(labelWithString: "0:00 / ~1:00")
        timeLabel.font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .semibold)
        timeLabel.textColor = NSColor(red: 0.49, green: 0.83, blue: 0.99, alpha: 1.0)
        timeLabel.translatesAutoresizingMaskIntoConstraints = false
        headerBar.addSubview(timeLabel)

        highlightToggleButton = PillButton()
        highlightToggleButton.font = NSFont.systemFont(ofSize: 11, weight: .semibold)
        highlightToggleButton.target = self
        highlightToggleButton.action = #selector(toggleWordHighlight)
        highlightToggleButton.toolTip = "Toggle Word Highlighter (H)"
        highlightToggleButton.translatesAutoresizingMaskIntoConstraints = false
        updateHighlightToggleStyle()

        shareHideButton = PillButton()
        shareHideButton.title = "Hidden on Share"
        shareHideButton.font = NSFont.systemFont(ofSize: 11, weight: .semibold)
        shareHideButton.bgColor = NSColor(red: 0.09, green: 0.45, blue: 0.30, alpha: 0.70)
        shareHideButton.hoverBgColor = NSColor(red: 0.12, green: 0.55, blue: 0.36, alpha: 0.85)
        shareHideButton.fgColor = NSColor(red: 0.72, green: 0.98, blue: 0.85, alpha: 1.0)
        shareHideButton.target = self
        shareHideButton.action = #selector(toggleShareHide)
        shareHideButton.toolTip = "When ON, this window is hidden from screen sharing & screenshots."
        shareHideButton.translatesAutoresizingMaskIntoConstraints = false

        let opacityIcon = NSTextField(labelWithString: "◐")
        opacityIcon.font = NSFont.systemFont(ofSize: 12)
        opacityIcon.textColor = NSColor(white: 1.0, alpha: 0.55)
        opacityIcon.translatesAutoresizingMaskIntoConstraints = false

        opacitySlider = NSSlider(value: 0.94, minValue: 0.45, maxValue: 1.0, target: self, action: #selector(opacityChanged))
        opacitySlider.controlSize = .mini
        opacitySlider.toolTip = "Window Opacity"
        opacitySlider.translatesAutoresizingMaskIntoConstraints = false

        restoreButton = PillButton()
        restoreButton.title = "Default"
        restoreButton.font = NSFont.systemFont(ofSize: 11, weight: .medium)
        restoreButton.target = self
        restoreButton.action = #selector(restoreDefaultScript)
        restoreButton.isHidden = true
        restoreButton.translatesAutoresizingMaskIntoConstraints = false

        editButton = PillButton()
        editButton.title = "Edit"
        editButton.font = NSFont.systemFont(ofSize: 11, weight: .semibold)
        editButton.target = self
        editButton.action = #selector(toggleEditMode)
        editButton.translatesAutoresizingMaskIntoConstraints = false

        let rightStack = NSStackView(views: [highlightToggleButton, shareHideButton, opacityIcon, opacitySlider, restoreButton, editButton])
        rightStack.orientation = .horizontal
        rightStack.alignment = .centerY
        rightStack.spacing = 7
        rightStack.detachesHiddenViews = true
        rightStack.translatesAutoresizingMaskIntoConstraints = false
        headerBar.addSubview(rightStack)

        let headerDivider = NSView()
        headerDivider.wantsLayer = true
        headerDivider.layer?.backgroundColor = NSColor(white: 1.0, alpha: 0.08).cgColor
        headerDivider.translatesAutoresizingMaskIntoConstraints = false
        containerView.addSubview(headerDivider)

        // --- Viewport ---
        viewportContainer = NSView()
        viewportContainer.wantsLayer = true
        viewportContainer.translatesAutoresizingMaskIntoConstraints = false
        containerView.addSubview(viewportContainer)

        scrollView = NSScrollView()
        scrollView.hasVerticalScroller = false
        scrollView.hasHorizontalScroller = false
        scrollView.drawsBackground = false
        scrollView.borderType = .noBorder
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        viewportContainer.addSubview(scrollView)

        textView = PrompterTextView()
        textView.drawsBackground = false
        textView.isEditable = false
        textView.isSelectable = false
        textView.isRichText = true
        textView.importsGraphics = false
        textView.isVerticallyResizable = false
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.textContainer?.widthTracksTextView = true
        textView.textContainer?.containerSize = NSSize(width: 680, height: CGFloat.greatestFiniteMagnitude)
        textView.textContainerInset = NSSize(width: 44, height: textTopInset)
        textView.insertionPointColor = .white
        scrollView.documentView = textView

        scrollView.contentView.postsBoundsChangedNotifications = true
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(scrollViewDidScroll),
            name: NSView.boundsDidChangeNotification,
            object: scrollView.contentView
        )

        guideBand = PassThroughView()
        guideBand.wantsLayer = true
        guideBand.layer?.backgroundColor = NSColor(white: 1.0, alpha: 0.05).cgColor
        guideBand.translatesAutoresizingMaskIntoConstraints = false
        viewportContainer.addSubview(guideBand)
        guideBandHeightConstraint = guideBand.heightAnchor.constraint(equalToConstant: guideHeight)

        let leftMarker = PassThroughView()
        leftMarker.wantsLayer = true
        leftMarker.layer?.backgroundColor = NSColor(red: 0.99, green: 0.83, blue: 0.30, alpha: 0.92).cgColor
        leftMarker.layer?.cornerRadius = 2
        leftMarker.translatesAutoresizingMaskIntoConstraints = false
        guideBand.addSubview(leftMarker)

        let rightMarker = PassThroughView()
        rightMarker.wantsLayer = true
        rightMarker.layer?.backgroundColor = NSColor(red: 0.99, green: 0.83, blue: 0.30, alpha: 0.92).cgColor
        rightMarker.layer?.cornerRadius = 2
        rightMarker.translatesAutoresizingMaskIntoConstraints = false
        guideBand.addSubview(rightMarker)

        topFade = GradientFadeView(topDown: true)
        topFade.translatesAutoresizingMaskIntoConstraints = false
        viewportContainer.addSubview(topFade)

        bottomFade = GradientFadeView(topDown: false)
        bottomFade.translatesAutoresizingMaskIntoConstraints = false
        viewportContainer.addSubview(bottomFade)

        // --- Progress Bar ---
        progressTrack = NSView()
        progressTrack.wantsLayer = true
        progressTrack.layer?.backgroundColor = NSColor(white: 1.0, alpha: 0.08).cgColor
        progressTrack.translatesAutoresizingMaskIntoConstraints = false
        containerView.addSubview(progressTrack)

        progressFill = NSView()
        progressFill.wantsLayer = true
        progressFill.layer?.backgroundColor = NSColor(red: 0.22, green: 0.74, blue: 0.97, alpha: 0.95).cgColor
        progressFill.translatesAutoresizingMaskIntoConstraints = false
        progressTrack.addSubview(progressFill)
        progressFillWidthConstraint = progressFill.widthAnchor.constraint(equalToConstant: 0)

        // --- Footer Control Bar ---
        let footerBar = NSView()
        footerBar.translatesAutoresizingMaskIntoConstraints = false
        containerView.addSubview(footerBar)

        resetButton = PillButton()
        resetButton.title = "↺ Reset"
        resetButton.toolTip = "Reset to Top (R)"
        resetButton.target = self
        resetButton.action = #selector(resetScroll)
        resetButton.translatesAutoresizingMaskIntoConstraints = false

        backButton = PillButton()
        backButton.title = "⏪ Back"
        backButton.toolTip = "Jump Back 5 Words (←)"
        backButton.target = self
        backButton.action = #selector(jumpBackward)
        backButton.translatesAutoresizingMaskIntoConstraints = false

        playPauseButton = PillButton()
        playPauseButton.title = "▶ Play"
        playPauseButton.toolTip = "Play / Pause (Space)"
        playPauseButton.bgColor = NSColor(red: 0.14, green: 0.56, blue: 0.92, alpha: 0.95)
        playPauseButton.hoverBgColor = NSColor(red: 0.20, green: 0.65, blue: 1.0, alpha: 1.0)
        playPauseButton.fgColor = .white
        playPauseButton.target = self
        playPauseButton.action = #selector(togglePlayPause)
        playPauseButton.translatesAutoresizingMaskIntoConstraints = false

        forwardButton = PillButton()
        forwardButton.title = "Fwd ⏩"
        forwardButton.toolTip = "Jump Forward 5 Words (→)"
        forwardButton.target = self
        forwardButton.action = #selector(jumpForward)
        forwardButton.translatesAutoresizingMaskIntoConstraints = false

        speedDownButton = PillButton()
        speedDownButton.title = "−"
        speedDownButton.toolTip = "Slower (↓)"
        speedDownButton.target = self
        speedDownButton.action = #selector(decreaseSpeed)
        speedDownButton.translatesAutoresizingMaskIntoConstraints = false

        speedSlider = NSSlider(value: Double(wordsPerSec), minValue: 0.8, maxValue: 5.5, target: self, action: #selector(speedSliderChanged))
        speedSlider.controlSize = .small
        speedSlider.toolTip = "Speaking Speed in Words/Sec (↑ / ↓)"
        speedSlider.translatesAutoresizingMaskIntoConstraints = false

        speedUpButton = PillButton()
        speedUpButton.title = "+"
        speedUpButton.toolTip = "Faster (↑)"
        speedUpButton.target = self
        speedUpButton.action = #selector(increaseSpeed)
        speedUpButton.translatesAutoresizingMaskIntoConstraints = false

        speedLabel = NSTextField(labelWithString: formatWps(wordsPerSec))
        speedLabel.font = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .semibold)
        speedLabel.textColor = NSColor(white: 1.0, alpha: 0.82)
        speedLabel.alignment = .center
        speedLabel.translatesAutoresizingMaskIntoConstraints = false

        fontDownButton = PillButton()
        fontDownButton.title = "A−"
        fontDownButton.toolTip = "Smaller Text (-)"
        fontDownButton.target = self
        fontDownButton.action = #selector(decreaseFont)
        fontDownButton.translatesAutoresizingMaskIntoConstraints = false

        fontUpButton = PillButton()
        fontUpButton.title = "A+"
        fontUpButton.toolTip = "Larger Text (+)"
        fontUpButton.target = self
        fontUpButton.action = #selector(increaseFont)
        fontUpButton.translatesAutoresizingMaskIntoConstraints = false

        fontLabel = NSTextField(labelWithString: "\(Int(fontSize))pt")
        fontLabel.font = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium)
        fontLabel.textColor = NSColor(white: 1.0, alpha: 0.65)
        fontLabel.alignment = .center
        fontLabel.translatesAutoresizingMaskIntoConstraints = false

        for v: NSView in [resetButton, backButton, playPauseButton, forwardButton,
                          speedDownButton, speedSlider, speedUpButton, speedLabel,
                          fontDownButton, fontLabel, fontUpButton] {
            footerBar.addSubview(v)
        }

        // --- Constraints ---
        NSLayoutConstraint.activate([
            headerBar.topAnchor.constraint(equalTo: containerView.topAnchor),
            headerBar.leadingAnchor.constraint(equalTo: containerView.leadingAnchor),
            headerBar.trailingAnchor.constraint(equalTo: containerView.trailingAnchor),
            headerBar.heightAnchor.constraint(equalToConstant: 36),

            titleLabel.leadingAnchor.constraint(equalTo: headerBar.leadingAnchor, constant: 42),
            titleLabel.centerYAnchor.constraint(equalTo: headerBar.centerYAnchor),

            timeLabel.leadingAnchor.constraint(equalTo: titleLabel.trailingAnchor, constant: 12),
            timeLabel.centerYAnchor.constraint(equalTo: headerBar.centerYAnchor),

            rightStack.trailingAnchor.constraint(equalTo: headerBar.trailingAnchor, constant: -12),
            rightStack.centerYAnchor.constraint(equalTo: headerBar.centerYAnchor),

            highlightToggleButton.widthAnchor.constraint(equalToConstant: 96),
            highlightToggleButton.heightAnchor.constraint(equalToConstant: 22),

            shareHideButton.widthAnchor.constraint(equalToConstant: 108),
            shareHideButton.heightAnchor.constraint(equalToConstant: 22),

            opacitySlider.widthAnchor.constraint(equalToConstant: 52),

            restoreButton.widthAnchor.constraint(equalToConstant: 56),
            restoreButton.heightAnchor.constraint(equalToConstant: 22),

            editButton.widthAnchor.constraint(equalToConstant: 50),
            editButton.heightAnchor.constraint(equalToConstant: 22),

            headerDivider.topAnchor.constraint(equalTo: headerBar.bottomAnchor),
            headerDivider.leadingAnchor.constraint(equalTo: containerView.leadingAnchor),
            headerDivider.trailingAnchor.constraint(equalTo: containerView.trailingAnchor),
            headerDivider.heightAnchor.constraint(equalToConstant: 1),

            viewportContainer.topAnchor.constraint(equalTo: headerDivider.bottomAnchor),
            viewportContainer.leadingAnchor.constraint(equalTo: containerView.leadingAnchor),
            viewportContainer.trailingAnchor.constraint(equalTo: containerView.trailingAnchor),
            viewportContainer.bottomAnchor.constraint(equalTo: progressTrack.topAnchor),

            scrollView.topAnchor.constraint(equalTo: viewportContainer.topAnchor),
            scrollView.leadingAnchor.constraint(equalTo: viewportContainer.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: viewportContainer.trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: viewportContainer.bottomAnchor),

            guideBand.topAnchor.constraint(equalTo: viewportContainer.topAnchor, constant: guideTopOffset),
            guideBand.leadingAnchor.constraint(equalTo: viewportContainer.leadingAnchor),
            guideBand.trailingAnchor.constraint(equalTo: viewportContainer.trailingAnchor),
            guideBandHeightConstraint,

            leftMarker.leadingAnchor.constraint(equalTo: guideBand.leadingAnchor, constant: 12),
            leftMarker.centerYAnchor.constraint(equalTo: guideBand.centerYAnchor),
            leftMarker.widthAnchor.constraint(equalToConstant: 4),
            leftMarker.heightAnchor.constraint(equalToConstant: 26),

            rightMarker.trailingAnchor.constraint(equalTo: guideBand.trailingAnchor, constant: -12),
            rightMarker.centerYAnchor.constraint(equalTo: guideBand.centerYAnchor),
            rightMarker.widthAnchor.constraint(equalToConstant: 4),
            rightMarker.heightAnchor.constraint(equalToConstant: 26),

            topFade.topAnchor.constraint(equalTo: viewportContainer.topAnchor),
            topFade.leadingAnchor.constraint(equalTo: viewportContainer.leadingAnchor),
            topFade.trailingAnchor.constraint(equalTo: viewportContainer.trailingAnchor),
            topFade.heightAnchor.constraint(equalToConstant: 24),

            bottomFade.bottomAnchor.constraint(equalTo: viewportContainer.bottomAnchor),
            bottomFade.leadingAnchor.constraint(equalTo: viewportContainer.leadingAnchor),
            bottomFade.trailingAnchor.constraint(equalTo: viewportContainer.trailingAnchor),
            bottomFade.heightAnchor.constraint(equalToConstant: 46),

            progressTrack.leadingAnchor.constraint(equalTo: containerView.leadingAnchor),
            progressTrack.trailingAnchor.constraint(equalTo: containerView.trailingAnchor),
            progressTrack.bottomAnchor.constraint(equalTo: footerBar.topAnchor),
            progressTrack.heightAnchor.constraint(equalToConstant: 3),

            progressFill.leadingAnchor.constraint(equalTo: progressTrack.leadingAnchor),
            progressFill.topAnchor.constraint(equalTo: progressTrack.topAnchor),
            progressFill.bottomAnchor.constraint(equalTo: progressTrack.bottomAnchor),
            progressFillWidthConstraint,

            footerBar.leadingAnchor.constraint(equalTo: containerView.leadingAnchor),
            footerBar.trailingAnchor.constraint(equalTo: containerView.trailingAnchor),
            footerBar.bottomAnchor.constraint(equalTo: containerView.bottomAnchor),
            footerBar.heightAnchor.constraint(equalToConstant: 48),

            resetButton.leadingAnchor.constraint(equalTo: footerBar.leadingAnchor, constant: 12),
            resetButton.centerYAnchor.constraint(equalTo: footerBar.centerYAnchor),
            resetButton.widthAnchor.constraint(equalToConstant: 66),
            resetButton.heightAnchor.constraint(equalToConstant: 30),

            backButton.leadingAnchor.constraint(equalTo: resetButton.trailingAnchor, constant: 6),
            backButton.centerYAnchor.constraint(equalTo: footerBar.centerYAnchor),
            backButton.widthAnchor.constraint(equalToConstant: 66),
            backButton.heightAnchor.constraint(equalToConstant: 30),

            playPauseButton.leadingAnchor.constraint(equalTo: backButton.trailingAnchor, constant: 6),
            playPauseButton.centerYAnchor.constraint(equalTo: footerBar.centerYAnchor),
            playPauseButton.widthAnchor.constraint(equalToConstant: 84),
            playPauseButton.heightAnchor.constraint(equalToConstant: 30),

            forwardButton.leadingAnchor.constraint(equalTo: playPauseButton.trailingAnchor, constant: 6),
            forwardButton.centerYAnchor.constraint(equalTo: footerBar.centerYAnchor),
            forwardButton.widthAnchor.constraint(equalToConstant: 66),
            forwardButton.heightAnchor.constraint(equalToConstant: 30),

            speedDownButton.leadingAnchor.constraint(equalTo: forwardButton.trailingAnchor, constant: 14),
            speedDownButton.centerYAnchor.constraint(equalTo: footerBar.centerYAnchor),
            speedDownButton.widthAnchor.constraint(equalToConstant: 26),
            speedDownButton.heightAnchor.constraint(equalToConstant: 26),

            speedSlider.leadingAnchor.constraint(equalTo: speedDownButton.trailingAnchor, constant: 6),
            speedSlider.centerYAnchor.constraint(equalTo: footerBar.centerYAnchor),
            speedSlider.widthAnchor.constraint(greaterThanOrEqualToConstant: 80),

            speedUpButton.leadingAnchor.constraint(equalTo: speedSlider.trailingAnchor, constant: 6),
            speedUpButton.centerYAnchor.constraint(equalTo: footerBar.centerYAnchor),
            speedUpButton.widthAnchor.constraint(equalToConstant: 26),
            speedUpButton.heightAnchor.constraint(equalToConstant: 26),

            speedLabel.leadingAnchor.constraint(equalTo: speedUpButton.trailingAnchor, constant: 6),
            speedLabel.centerYAnchor.constraint(equalTo: footerBar.centerYAnchor),
            speedLabel.widthAnchor.constraint(equalToConstant: 52),

            fontUpButton.trailingAnchor.constraint(equalTo: footerBar.trailingAnchor, constant: -12),
            fontUpButton.centerYAnchor.constraint(equalTo: footerBar.centerYAnchor),
            fontUpButton.widthAnchor.constraint(equalToConstant: 32),
            fontUpButton.heightAnchor.constraint(equalToConstant: 26),

            fontLabel.trailingAnchor.constraint(equalTo: fontUpButton.leadingAnchor, constant: -4),
            fontLabel.centerYAnchor.constraint(equalTo: footerBar.centerYAnchor),
            fontLabel.widthAnchor.constraint(equalToConstant: 32),

            fontDownButton.trailingAnchor.constraint(equalTo: fontLabel.leadingAnchor, constant: -4),
            fontDownButton.centerYAnchor.constraint(equalTo: footerBar.centerYAnchor),
            fontDownButton.widthAnchor.constraint(equalToConstant: 32),
            fontDownButton.heightAnchor.constraint(equalToConstant: 26),

            speedLabel.trailingAnchor.constraint(lessThanOrEqualTo: fontDownButton.leadingAnchor, constant: -12),
        ])
    }

    // MARK: - Rich Text & Word Timeline Tokenization

    private func buildPrompterAttributedString(from source: String) -> (NSAttributedString, [WordToken]) {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = round(fontSize * 0.38)
        paragraph.paragraphSpacing = round(fontSize * 0.72)
        paragraph.alignment = .left

        let regularFont = NSFont.systemFont(ofSize: fontSize, weight: .regular)
        let boldFont = NSFont.systemFont(ofSize: fontSize, weight: .bold)

        let regularAttrs: [NSAttributedString.Key: Any] = [
            .font: regularFont,
            .foregroundColor: upcomingRegularColor,
            .paragraphStyle: paragraph,
        ]
        let boldAttrs: [NSAttributedString.Key: Any] = [
            .font: boldFont,
            .foregroundColor: upcomingBoldColor,
            .paragraphStyle: paragraph,
        ]

        let result = NSMutableAttributedString()
        var boldSpans: [NSRange] = []

        let parts = source.components(separatedBy: "**")
        for (idx, part) in parts.enumerated() {
            let isBold = (idx % 2 == 1)
            let startLoc = result.length
            result.append(NSAttributedString(string: part, attributes: isBold ? boldAttrs : regularAttrs))
            if isBold && result.length > startLoc {
                boldSpans.append(NSRange(location: startLoc, length: result.length - startLoc))
            }
        }

        var tokens: [WordToken] = []
        let fullStr = result.string as NSString
        if let regex = try? NSRegularExpression(pattern: "\\S+", options: []) {
            let matches = regex.matches(in: result.string, options: [], range: NSRange(location: 0, length: fullStr.length))
            for m in matches {
                let rawWord = fullStr.substring(with: m.range)
                let lettersAndDigits = rawWord.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }.count
                if lettersAndDigits == 0 {
                    // Add pause beat to preceding word for standalone em-dash "—"
                    if !tokens.isEmpty {
                        tokens[tokens.count - 1].rawWeight += 0.35
                    }
                    continue
                }

                var weight = CGFloat(max(2, lettersAndDigits)) * 0.16 + 0.55
                if let lastChar = rawWord.last {
                    if ".!?".contains(lastChar) { weight += 0.65 }
                    else if ",;:".contains(lastChar) { weight += 0.35 }
                }

                // Detect paragraph break right after this token
                let afterLoc = m.range.location + m.range.length
                if afterLoc < fullStr.length {
                    let lookLen = min(4, fullStr.length - afterLoc)
                    let trailing = fullStr.substring(with: NSRange(location: afterLoc, length: lookLen))
                    if trailing.contains("\n") {
                        weight += 0.75
                    }
                }

                let mid = m.range.location + m.range.length / 2
                let isBold = boldSpans.contains { NSLocationInRange(mid, $0) }
                tokens.append(WordToken(range: m.range, isBold: isBold, rawWeight: weight))
            }
        }

        // Normalize weights so totalWordUnits == tokens.count (exact words/sec accuracy!)
        if !tokens.isEmpty {
            let rawSum = max(0.001, tokens.reduce(CGFloat(0)) { $0 + $1.rawWeight })
            let scale = CGFloat(tokens.count) / rawSum
            var cursor: CGFloat = 0
            for i in 0..<tokens.count {
                let dur = tokens[i].rawWeight * scale
                tokens[i].startUnit = cursor
                tokens[i].endUnit = cursor + dur
                cursor += dur
            }
            totalWordUnits = cursor
        } else {
            totalWordUnits = 1.0
        }

        return (result, tokens)
    }

    private func renderPrompterText() {
        let (styled, tokens) = buildPrompterAttributedString(from: rawScript)
        words = tokens
        activeWordIndex = -1
        displayedPillRect = .zero
        targetPillRect = .zero
        lastLineIndex = -1
        textView.highlightPillRect = .zero
        textView.textStorage?.setAttributedString(styled)
        relayoutTextAndMetrics(snapScroll: true)
    }

    private func computeWordLayoutMetrics() {
        guard let container = textView.textContainer,
              let layoutManager = textView.layoutManager,
              !words.isEmpty else { return }

        let origin = textView.textContainerOrigin

        for i in 0..<words.count {
            let glyphRange = layoutManager.glyphRange(forCharacterRange: words[i].range, actualCharacterRange: nil)
            guard glyphRange.length > 0 else { continue }

            var firstRect: NSRect = .zero
            layoutManager.enumerateEnclosingRects(
                forGlyphRange: glyphRange,
                withinSelectedGlyphRange: NSRange(location: NSNotFound, length: 0),
                in: container
            ) { rect, stop in
                if firstRect.isEmpty {
                    firstRect = rect
                    stop.pointee = true
                }
            }
            if firstRect.isEmpty {
                firstRect = layoutManager.boundingRect(forGlyphRange: glyphRange, in: container)
            }

            let lineFrag = layoutManager.lineFragmentUsedRect(forGlyphAt: glyphRange.location, effectiveRange: nil)
            let viewRect = firstRect.offsetBy(dx: origin.x, dy: origin.y)
            words[i].rect = viewRect.insetBy(dx: -5, dy: -2)
            words[i].lineMinY = round(lineFrag.minY + origin.y)
            words[i].lineMidY = lineFrag.midY + origin.y
        }

        // Group into visual lines so scroll & continuous fallback know exact line centers
        lineMidYs.removeAll()
        lineStartUnits.removeAll()
        lineEndUnits.removeAll()

        var currentLineIdx = -1
        var prevLineY: CGFloat = -9999

        for i in 0..<words.count {
            if abs(words[i].lineMinY - prevLineY) >= 4 {
                currentLineIdx += 1
                prevLineY = words[i].lineMinY
                lineMidYs.append(words[i].lineMidY)
                lineStartUnits.append(words[i].startUnit)
                lineEndUnits.append(words[i].endUnit)
            } else if currentLineIdx >= 0 {
                lineEndUnits[currentLineIdx] = words[i].endUnit
            }
            words[i].lineIndex = max(0, currentLineIdx)
        }
    }

    private func relayoutTextAndMetrics(snapScroll: Bool) {
        guard let container = textView.textContainer, let layoutManager = textView.layoutManager else { return }
        guideBandHeightConstraint.constant = guideHeight

        let scrollWidth = max(200, scrollView.contentSize.width)
        let viewportHeight = max(120, scrollView.contentSize.height)

        textView.isVerticallyResizable = false
        textView.frame.size.width = scrollWidth
        container.containerSize = NSSize(width: scrollWidth - textView.textContainerInset.width * 2, height: CGFloat.greatestFiniteMagnitude)
        layoutManager.ensureLayout(for: container)

        let usedTextHeight = layoutManager.usedRect(for: container).height
        // Extra bottom room guarantees even the final line centers cleanly in the guide band
        let desiredHeight = max(viewportHeight, ceil(usedTextHeight + viewportHeight + textTopInset + 40))
        textView.frame.size.height = desiredHeight

        computeWordLayoutMetrics()
        currentWordUnit = min(max(0, currentWordUnit), totalWordUnits)
        syncDisplayToCurrentWordUnit(snap: snapScroll)
    }

    private var maxScrollY: CGFloat {
        max(0, textView.frame.height - scrollView.contentView.bounds.height)
    }

    private func applyScrollPosition(_ y: CGFloat) {
        let clamped = min(max(0, y), maxScrollY)
        displayedScrollY = clamped
        isProgrammaticScroll = true
        scrollView.contentView.scroll(to: NSPoint(x: 0, y: clamped))
        scrollView.reflectScrolledClipView(scrollView.contentView)
        isProgrammaticScroll = false
    }

    // MARK: - Word Timeline & Center-Locked Scroll Sync

    private func wordIndex(for unit: CGFloat) -> Int {
        guard !words.isEmpty else { return -1 }
        if unit <= 0 { return 0 }
        if unit >= totalWordUnits { return words.count - 1 }
        // Binary search on sorted word intervals
        var lo = 0
        var hi = words.count - 1
        while lo <= hi {
            let mid = (lo + hi) / 2
            if unit < words[mid].startUnit {
                hi = mid - 1
            } else if unit >= words[mid].endUnit {
                lo = mid + 1
            } else {
                return mid
            }
        }
        return min(max(0, lo), words.count - 1)
    }

    private func desiredScrollY(for wordIdx: Int) -> CGFloat {
        guard wordIdx >= 0 && wordIdx < words.count else { return 0 }
        let token = words[wordIdx]

        if wordHighlightEnabled {
            // Center-lock the active line right inside the reading guide band — zero clipping!
            let rawY = token.lineMidY - focalCenterFromTop
            return min(max(0, rawY), maxScrollY)
        } else {
            // When Word Highlighter is OFF, glide continuously across lines at exact words/sec pace
            let li = token.lineIndex
            guard li >= 0 && li < lineMidYs.count else { return 0 }
            let startY = lineMidYs[li] - focalCenterFromTop
            let nextY: CGFloat = (li + 1 < lineMidYs.count) ? (lineMidYs[li + 1] - focalCenterFromTop) : startY
            let span = max(0.001, lineEndUnits[li] - lineStartUnits[li])
            let t = min(max((currentWordUnit - lineStartUnits[li]) / span, 0), 1)
            let rawY = startY + (nextY - startY) * t
            return min(max(0, rawY), maxScrollY)
        }
    }

    private func syncDisplayToCurrentWordUnit(snap: Bool) {
        guard !isEditing else { return }

        let idx = wordIndex(for: currentWordUnit)
        targetScrollY = desiredScrollY(for: idx)
        if snap {
            applyScrollPosition(targetScrollY)
        }

        if !wordHighlightEnabled || words.isEmpty {
            if activeWordIndex != -1 || !textView.highlightPillRect.isEmpty {
                activeWordIndex = -1
                targetPillRect = .zero
                displayedPillRect = .zero
                textView.highlightPillRect = .zero
                resetAllWordColors()
            }
        } else if idx >= 0 && idx < words.count {
            if idx != activeWordIndex {
                let oldIdx = activeWordIndex
                activeWordIndex = idx
                applyWordColors(oldIndex: oldIdx, newIndex: idx)

                let token = words[idx]
                targetPillRect = token.rect
                let sameLine = (token.lineIndex == lastLineIndex)
                lastLineIndex = token.lineIndex

                if snap || !sameLine || displayedPillRect.isEmpty {
                    displayedPillRect = targetPillRect
                    textView.highlightPillRect = displayedPillRect
                }
            } else if snap && !targetPillRect.isEmpty {
                displayedPillRect = targetPillRect
                textView.highlightPillRect = displayedPillRect
            }
        }

        updateTimeAndProgress()
    }

    private func stepSmoothAnimations(dt: CGFloat) {
        guard !isEditing else { return }

        // 1. Smoothly glide scroll toward targetScrollY (keeps active line dead-center)
        let scrollDelta = targetScrollY - displayedScrollY
        if abs(scrollDelta) > 0.25 {
            let factor = min(1.0, dt * 11.0)
            applyScrollPosition(displayedScrollY + scrollDelta * factor)
        } else if abs(scrollDelta) > 0.01 {
            applyScrollPosition(targetScrollY)
        }

        // 2. Smoothly glide word pill across words on the same line
        guard wordHighlightEnabled, !targetPillRect.isEmpty else { return }
        if displayedPillRect.isEmpty {
            displayedPillRect = targetPillRect
            textView.highlightPillRect = displayedPillRect
            return
        }

        let dx = targetPillRect.origin.x - displayedPillRect.origin.x
        let dy = targetPillRect.origin.y - displayedPillRect.origin.y
        let dw = targetPillRect.size.width - displayedPillRect.size.width
        let dh = targetPillRect.size.height - displayedPillRect.size.height

        if abs(dx) < 0.4 && abs(dy) < 0.4 && abs(dw) < 0.4 && abs(dh) < 0.4 {
            if displayedPillRect != targetPillRect {
                displayedPillRect = targetPillRect
                textView.highlightPillRect = displayedPillRect
            }
            return
        }

        let alpha = min(1.0, dt * 22.0)
        displayedPillRect = NSRect(
            x: displayedPillRect.origin.x + dx * alpha,
            y: displayedPillRect.origin.y + dy * alpha,
            width: displayedPillRect.size.width + dw * alpha,
            height: displayedPillRect.size.height + dh * alpha
        )
        textView.highlightPillRect = displayedPillRect
    }

    private func applyWordColors(oldIndex: Int, newIndex: Int) {
        guard let storage = textView.textStorage, !words.isEmpty else { return }
        storage.beginEditing()

        let rangeStart: Int
        let rangeEnd: Int
        if oldIndex < 0 {
            rangeStart = 0
            rangeEnd = words.count - 1
        } else {
            rangeStart = max(0, min(oldIndex, newIndex))
            rangeEnd = min(words.count - 1, max(oldIndex, newIndex))
        }

        for i in rangeStart...rangeEnd {
            let w = words[i]
            let color: NSColor
            if i < newIndex {
                color = w.isBold ? pastBoldColor : pastRegularColor
            } else if i == newIndex {
                color = activeWordColor
            } else {
                color = w.isBold ? upcomingBoldColor : upcomingRegularColor
            }
            storage.addAttribute(.foregroundColor, value: color, range: w.range)
        }
        storage.endEditing()
    }

    private func resetAllWordColors() {
        guard let storage = textView.textStorage, !words.isEmpty else { return }
        storage.beginEditing()
        for w in words {
            storage.addAttribute(.foregroundColor, value: w.isBold ? upcomingBoldColor : upcomingRegularColor, range: w.range)
        }
        storage.endEditing()
    }

    private func updateHighlightToggleStyle() {
        if wordHighlightEnabled {
            highlightToggleButton.title = "✦ Word HL"
            highlightToggleButton.bgColor = NSColor(red: 0.13, green: 0.45, blue: 0.82, alpha: 0.80)
            highlightToggleButton.hoverBgColor = NSColor(red: 0.18, green: 0.55, blue: 0.94, alpha: 0.95)
            highlightToggleButton.fgColor = NSColor(red: 0.85, green: 0.96, blue: 1.0, alpha: 1.0)
        } else {
            highlightToggleButton.title = "Word HL: Off"
            highlightToggleButton.bgColor = NSColor(white: 1.0, alpha: 0.10)
            highlightToggleButton.hoverBgColor = NSColor(white: 1.0, alpha: 0.18)
            highlightToggleButton.fgColor = NSColor(white: 1.0, alpha: 0.65)
        }
    }

    private func updateTimeAndProgress() {
        let ratio: CGFloat = totalWordUnits > 0 ? min(max(currentWordUnit / totalWordUnits, 0), 1) : 0
        progressFillWidthConstraint.constant = progressTrack.bounds.width * ratio

        let totalSec = Int(round(totalWordUnits / max(wordsPerSec, 0.1)))
        let elapsedSec = Int(round(currentWordUnit / max(wordsPerSec, 0.1)))
        timeLabel.stringValue = "\(formatTime(elapsedSec)) / ~\(formatTime(totalSec))"
    }

    private func formatTime(_ seconds: Int) -> String {
        let s = max(0, seconds)
        return String(format: "%d:%02d", s / 60, s % 60)
    }

    private func formatWps(_ wps: CGFloat) -> String {
        String(format: "%.1f w/s", wps)
    }

    // MARK: - Playback Engine

    private func startScrolling() {
        guard !isEditing, !words.isEmpty else { return }
        if currentWordUnit >= totalWordUnits - 0.05 {
            currentWordUnit = 0
            syncDisplayToCurrentWordUnit(snap: true)
        }
        isPlaying = true
        updatePlayButtonAppearance()
        lastTickTime = CACurrentMediaTime()

        timer?.invalidate()
        let t = Timer(timeInterval: 1.0 / 60.0, target: self, selector: #selector(tickScroll), userInfo: nil, repeats: true)
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func pauseScrolling() {
        isPlaying = false
        timer?.invalidate()
        timer = nil
        updatePlayButtonAppearance()
        if !isEditing {
            applyScrollPosition(targetScrollY)
            if wordHighlightEnabled && !targetPillRect.isEmpty {
                displayedPillRect = targetPillRect
                textView.highlightPillRect = displayedPillRect
            }
        }
    }

    private func updatePlayButtonAppearance() {
        if isPlaying {
            playPauseButton.title = "⏸ Pause"
            playPauseButton.bgColor = NSColor(red: 0.86, green: 0.36, blue: 0.16, alpha: 0.95)
            playPauseButton.hoverBgColor = NSColor(red: 0.95, green: 0.43, blue: 0.22, alpha: 1.0)
        } else {
            playPauseButton.title = "▶ Play"
            playPauseButton.bgColor = NSColor(red: 0.14, green: 0.56, blue: 0.92, alpha: 0.95)
            playPauseButton.hoverBgColor = NSColor(red: 0.20, green: 0.65, blue: 1.0, alpha: 1.0)
        }
    }

    @objc private func tickScroll() {
        let now = CACurrentMediaTime()
        let dt = CGFloat(min(now - lastTickTime, 0.1))
        lastTickTime = now

        guard !words.isEmpty else {
            pauseScrolling()
            return
        }

        currentWordUnit += wordsPerSec * dt
        if currentWordUnit >= totalWordUnits {
            currentWordUnit = totalWordUnits
            syncDisplayToCurrentWordUnit(snap: true)
            pauseScrolling()
            return
        }

        syncDisplayToCurrentWordUnit(snap: false)
        stepSmoothAnimations(dt: dt)
    }

    // MARK: - Actions

    @objc private func togglePlayPause() {
        if isEditing { return }
        if isPlaying {
            pauseScrolling()
        } else {
            startScrolling()
        }
    }

    @objc private func resetScroll() {
        if isEditing { return }
        pauseScrolling()
        currentWordUnit = 0
        syncDisplayToCurrentWordUnit(snap: true)
    }

    @objc private func jumpBackward() {
        if isEditing || words.isEmpty { return }
        let idx = max(0, wordIndex(for: currentWordUnit) - 5)
        currentWordUnit = words[idx].startUnit
        syncDisplayToCurrentWordUnit(snap: true)
    }

    @objc private func jumpForward() {
        if isEditing || words.isEmpty { return }
        let idx = min(words.count - 1, wordIndex(for: currentWordUnit) + 5)
        currentWordUnit = words[idx].startUnit
        syncDisplayToCurrentWordUnit(snap: true)
    }

    @objc private func speedSliderChanged() {
        let rounded = round(speedSlider.doubleValue * 10.0) / 10.0
        setSpeed(CGFloat(rounded))
    }

    @objc private func increaseSpeed() {
        setSpeed(wordsPerSec + 0.2)
    }

    @objc private func decreaseSpeed() {
        setSpeed(wordsPerSec - 0.2)
    }

    private func setSpeed(_ newWps: CGFloat) {
        let clamped = min(max(round(newWps * 10.0) / 10.0, 0.8), 5.5)
        wordsPerSec = clamped
        speedSlider.doubleValue = Double(wordsPerSec)
        speedLabel.stringValue = formatWps(wordsPerSec)
        defaults.set(Double(wordsPerSec), forKey: wpsKey)
        updateTimeAndProgress()
    }

    @objc private func increaseFont() {
        setFontSize(fontSize + 2)
    }

    @objc private func decreaseFont() {
        setFontSize(fontSize - 2)
    }

    private func setFontSize(_ newSize: CGFloat) {
        let clamped = min(max(newSize, 18), 44)
        guard clamped != fontSize else { return }
        fontSize = clamped
        fontLabel.stringValue = "\(Int(fontSize))pt"
        defaults.set(Double(fontSize), forKey: fontKey)
        if !isEditing {
            renderPrompterText()
        }
    }

    @objc private func toggleWordHighlight() {
        wordHighlightEnabled.toggle()
        defaults.set(wordHighlightEnabled, forKey: highlightKey)
        updateHighlightToggleStyle()
        activeWordIndex = -1
        syncDisplayToCurrentWordUnit(snap: true)
    }

    @objc private func opacityChanged() {
        window.alphaValue = CGFloat(opacitySlider.doubleValue)
    }

    @objc private func toggleShareHide() {
        hideFromShare.toggle()
        window.sharingType = hideFromShare ? .none : .readOnly
        if hideFromShare {
            shareHideButton.title = "Hidden on Share"
            shareHideButton.bgColor = NSColor(red: 0.09, green: 0.45, blue: 0.30, alpha: 0.70)
            shareHideButton.hoverBgColor = NSColor(red: 0.12, green: 0.55, blue: 0.36, alpha: 0.85)
            shareHideButton.fgColor = NSColor(red: 0.72, green: 0.98, blue: 0.85, alpha: 1.0)
        } else {
            shareHideButton.title = "Visible on Share"
            shareHideButton.bgColor = NSColor(red: 0.58, green: 0.22, blue: 0.16, alpha: 0.75)
            shareHideButton.hoverBgColor = NSColor(red: 0.70, green: 0.28, blue: 0.20, alpha: 0.90)
            shareHideButton.fgColor = NSColor(red: 1.0, green: 0.82, blue: 0.78, alpha: 1.0)
        }
    }

    @objc private func toggleEditMode() {
        if !isEditing {
            pauseScrolling()
            isEditing = true
            editButton.title = "Done"
            editButton.bgColor = NSColor(red: 0.14, green: 0.56, blue: 0.92, alpha: 0.95)
            restoreButton.isHidden = false

            textView.highlightPillRect = .zero
            guideBand.isHidden = true
            topFade.isHidden = true
            bottomFade.isHidden = true

            scrollView.hasVerticalScroller = true
            textView.isVerticallyResizable = true
            textView.isEditable = true
            textView.isSelectable = true
            textView.textContainerInset = NSSize(width: 24, height: 18)

            let editAttrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 15, weight: .regular),
                .foregroundColor: NSColor.white,
            ]
            textView.textStorage?.setAttributedString(NSAttributedString(string: rawScript, attributes: editAttrs))
            textView.typingAttributes = editAttrs
            applyScrollPosition(0)
            window.makeFirstResponder(textView)
        } else {
            let trimmed = textView.string.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                rawScript = trimmed
                defaults.set(rawScript, forKey: scriptKey)
            }
            isEditing = false
            editButton.title = "Edit"
            editButton.bgColor = NSColor(white: 1.0, alpha: 0.11)
            restoreButton.isHidden = true

            guideBand.isHidden = false
            topFade.isHidden = false
            bottomFade.isHidden = false

            scrollView.hasVerticalScroller = false
            textView.isEditable = false
            textView.isSelectable = false
            textView.textContainerInset = NSSize(width: 44, height: textTopInset)
            window.makeFirstResponder(nil)

            currentWordUnit = 0
            renderPrompterText()
        }
    }

    @objc private func restoreDefaultScript() {
        guard isEditing else { return }
        rawScript = defaultScript
        defaults.set(rawScript, forKey: scriptKey)
        let editAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 15, weight: .regular),
            .foregroundColor: NSColor.white,
        ]
        textView.textStorage?.setAttributedString(NSAttributedString(string: rawScript, attributes: editAttrs))
    }

    @objc private func scrollViewDidScroll() {
        guard !isProgrammaticScroll, !isEditing, !words.isEmpty else { return }
        let userScrollY = min(max(0, scrollView.contentView.bounds.origin.y), maxScrollY)
        displayedScrollY = userScrollY
        targetScrollY = userScrollY

        // Sync word timeline to the line sitting nearest the center of the reading guide band
        let targetDocY = userScrollY + focalCenterFromTop
        var bestIdx = 0
        var bestDist = CGFloat.greatestFiniteMagnitude
        for i in 0..<words.count {
            let d = abs(words[i].lineMidY - targetDocY)
            if d < bestDist {
                bestDist = d
                bestIdx = i
            }
        }
        currentWordUnit = words[bestIdx].startUnit
        targetScrollY = desiredScrollY(for: bestIdx)
        if wordHighlightEnabled {
            let oldIdx = activeWordIndex
            activeWordIndex = bestIdx
            lastLineIndex = words[bestIdx].lineIndex
            applyWordColors(oldIndex: oldIdx, newIndex: bestIdx)
            targetPillRect = words[bestIdx].rect
            displayedPillRect = targetPillRect
            textView.highlightPillRect = displayedPillRect
        }
        updateTimeAndProgress()
    }

    // MARK: - Window Resize

    func windowDidResize(_ notification: Notification) {
        if !isEditing {
            relayoutTextAndMetrics(snapScroll: true)
        }
    }

    // MARK: - Keyboard Shortcuts

    private func setupKeyShortcuts() {
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self = self else { return event }
            if self.isEditing { return event }
            if event.modifierFlags.contains(.command) { return event }

            switch event.keyCode {
            case 49: // Space
                self.togglePlayPause()
                return nil
            case 123: // Left Arrow
                self.jumpBackward()
                return nil
            case 124: // Right Arrow
                self.jumpForward()
                return nil
            case 126: // Up Arrow
                self.increaseSpeed()
                return nil
            case 125: // Down Arrow
                self.decreaseSpeed()
                return nil
            case 15: // R
                self.resetScroll()
                return nil
            case 4: // H
                self.toggleWordHighlight()
                return nil
            case 24, 69: // + / =
                self.increaseFont()
                return nil
            case 27, 78: // -
                self.decreaseFont()
                return nil
            case 53: // Esc
                self.pauseScrolling()
                return nil
            default:
                return event
            }
        }
    }
}
