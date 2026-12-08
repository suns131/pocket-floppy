// This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
// If a copy of the MPL was not distributed with this file, You can obtain one at
// https://mozilla.org/MPL/2.0/.
//
// Pocket Floppy: the drawing, movies and the engine's media calls are from Shiori's
// ArtemisGameViewController (github.com/OWCramer/shiori, App/Sources/Engines/Artemis/ArtemisGameView.swift,
// MPL-2.0); changed: put in the app's game screen (its menu button, tools, gamepad, fast forward, saves
// folder, engine log), touch as in the app's other novel players, tvOS and Shiori's own backlog left out.

#if canImport(ArtemisKit)
import ArtemisKit
import AVFoundation
import Metal
import SwiftUI
import UIKit

/// Runs an Artemis Engine game with ArtemisKit. A tap reads on or presses a button; a long press or two
/// fingers are the right button (the game's own menu); a drag moves sliders. The tools' keyboard, a keyboard
/// and a controller work as in every other game.
@MainActor
final class ArtemisGameController: UIViewController, ArtemisMediaDelegate, UIGestureRecognizerDelegate {
    private static weak var current: ArtemisGameController?
    /// For tests: leaves the game on screen, as the eject button does.
    static func debugClose() { current?.close() }
    let disk: Disk
    let onClose: () -> Void

    private var player: ArtemisPlayer?
    private let audio = ArtemisAudio()
    /// Holds the stage; the tools' zoom and filters work on it.
    private let gameView = UIView()
    /// The letterboxed stage, in stage pixels (taps convert through it); the Metal layer fills it.
    private let stageLayer = CALayer()
    private let metalLayer = CAMetalLayer()
    private let renderer = ArtemisMetalRenderer()
    /// The rendered stage without the text above it, kept between frames.
    private var stageTexture: MTLTexture?
    /// The outgoing frame while a transition dissolves it.
    private var oldTexture: MTLTexture?
    private var transition: (start: CFTimeInterval, duration: CFTimeInterval, rule: CGImage?, vague: Double)?
    private var lastTextState = ""
    private var lastLayeredState = ""
    private var hadTransition = false
    private var needsStage = true
    private var lastPresentation = -1
    private var lastTweenRevision = -1
    private var lastVideoRevision = -1
    private var displayLink: CADisplayLink?
    /// The game's clock in milliseconds; fast forward makes it run faster.
    private var clock: Double = 0
    private var lastTick: CFTimeInterval = 0
    private var speed: Double = 1
    private var muted = false

    private var videoLayer: AVPlayerLayer?
    private var videoFinished: (() -> Void)?
    private var videoObserver: NSObjectProtocol?
    private var videoStatusObserver: NSKeyValueObservation?
    private var videoAudioObservers: [NSObjectProtocol] = []
    private var softwareVideo: ArtemisVideo?
    private var softwareVideoLayer: CALayer?
    private var softwareVideoStart: CFTimeInterval = 0

    private let menuButton = UIButton(type: .system)
    private let placer = FloatingButtonPlacer()
    private var hud: HUDModel?
    private var filterView: UIView?
    private var fadeTimer: Timer?
    private var backgroundObserver: NSObjectProtocol?
    private var started = false
    private var closing = false
    private var failed = false
    /// Buttons the arrow keys and the controller's pad step through.
    private var focus: Int?

    init(disk: Disk, onClose: @escaping () -> Void) {
        self.disk = disk; self.onClose = onClose
        super.init(nibName: nil, bundle: nil); modalPresentationStyle = .fullScreen; overrideUserInterfaceStyle = .dark
    }
    required init?(coder: NSCoder) { fatalError() }

    @available(iOS 26.0, *)
    override var prefersInterfaceOrientationLocked: Bool { AppHost.shared.padLocked }
    override var supportedInterfaceOrientations: UIInterfaceOrientationMask {
        if let held = AppHost.shared.heldMask { return held }
        return disk.playOrientation.mask
    }
    override var preferredInterfaceOrientationForPresentation: UIInterfaceOrientation {
        switch disk.playOrientation {
        case .portrait: return .portrait
        case .landscape: return .landscapeRight
        case .any: return AppHost.shared.currentInterfaceOrientation
        }
    }
    override var prefersStatusBarHidden: Bool { true }
    override var prefersHomeIndicatorAutoHidden: Bool { true }
    override var preferredScreenEdgesDeferringSystemGestures: UIRectEdge { .all }
    override var canBecomeFirstResponder: Bool { true }

    /// Width over height of the game's stage (16:9 until it is known).
    private var aspect: CGFloat {
        guard let player, player.stage.height > 0 else { return 16.0 / 9.0 }
        return player.stage.width / player.stage.height
    }

    // MARK: Setting up

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        gameView.frame = view.bounds
        gameView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        gameView.backgroundColor = .black
        gameView.clipsToBounds = true
        view.addSubview(gameView)
        stageLayer.masksToBounds = true
        stageLayer.backgroundColor = UIColor.black.cgColor
        stageLayer.anchorPoint = .zero
        gameView.layer.addSublayer(stageLayer)
        metalLayer.device = renderer?.device
        metalLayer.pixelFormat = ArtemisMetalRenderer.pixelFormat
        metalLayer.framebufferOnly = false
        metalLayer.isOpaque = true
        metalLayer.anchorPoint = .zero
        stageLayer.addSublayer(metalLayer)

        // On the game's own view: the app's tools above it keep their touches.
        let tap = UITapGestureRecognizer(target: self, action: #selector(tapped(_:)))
        gameView.addGestureRecognizer(tap)
        let twoFingers = UITapGestureRecognizer(target: self, action: #selector(rightClicked(_:)))
        twoFingers.numberOfTouchesRequired = 2
        gameView.addGestureRecognizer(twoFingers)
        tap.require(toFail: twoFingers)
        let hold = UILongPressGestureRecognizer(target: self, action: #selector(held(_:)))
        hold.minimumPressDuration = 0.6
        gameView.addGestureRecognizer(hold)
        let drag = UIPanGestureRecognizer(target: self, action: #selector(dragged(_:)))
        drag.maximumNumberOfTouches = 1
        drag.delegate = self
        gameView.addGestureRecognizer(drag)
        let hover = UIHoverGestureRecognizer(target: self, action: #selector(hovered(_:)))
        gameView.addGestureRecognizer(hover)

        GameMenuButton.style(menuButton)
        menuButton.addTarget(self, action: #selector(menuTapped), for: .touchUpInside)
        view.addSubview(menuButton)
        placer.attach(menuButton, in: view)
        placer.onInteraction = { [weak self] in self?.scheduleFade() }

        let disk = disk
        var surface = GameSurface(
            disk: { disk },
            pointer: { [weak self] point, pressed, button in
                guard let self else { return }
                let spot = CGPoint(x: point.x * self.gameView.bounds.width, y: point.y * self.gameView.bounds.height)
                self.pointer(at: spot, pressed: pressed, right: button == 3)
            },
            key: { [weak self] key, pressed in self?.send(key, pressed: pressed) },
            wheel: { [weak self] _, notches in if notches > 0 { _ = self?.player?.requestBacklog() } },
            gameView: { [weak self] in self?.gameView },
            applyFilters: { [weak self] layers in self?.setFilters(layers) },
            presenter: { [weak self] in self },
            exportSaves: { [weak self] in self?.exportSaves() },
            importSaves: { [weak self] in self?.importSaves() },
            contentAspect: { [weak self] in self?.aspect ?? 16.0 / 9.0 }
        )
        surface.capture = { [weak self] done in done(self?.snapshot()) }
        surface.muteSound = { [weak self] on in self?.muted = on }
        hud = GameHUD.install(in: self, below: menuButton, surface: surface)
        // Fast forward: the engine's own skip (as Ctrl held on a computer); the speed button runs its clock faster.
        FastForward.shared.attach(to: view, warp: { [weak self] times in self?.speed = Double(max(1, times)) }) { [weak self] on in
            self?.player?.setSkipMode(on, force: on)
        }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        placer.layout()
        layoutStage()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        guard !started else { return }
        started = true
        becomeFirstResponder()
        scheduleFade()
        Self.current = self
        start()
    }

    private func start() {
        GameAudio.prepare()
        EngineLog.shared.begin(disk)
        try? FileManager.default.createDirectory(at: disk.savesFolder, withIntermediateDirectories: true)
        do {
            let player = try ArtemisPlayer(gameRoot: disk.payload)
            player.media = self
            player.savePath = disk.savesFolder
            player.onLog = { message in
                // The scripts' own debug lines and Lua chatter stay out of the floppy's log.
                guard !message.hasPrefix("debug:"), !message.hasPrefix("lua:") else { return }
                WebDebugLog.write("Artemis " + message)
                EngineLog.shared.write(message)
            }
            // The game's master volumes (0...1000), followed live (its own settings), under the tools' mute.
            audio.masterVolume = { @MainActor [weak self, weak player] id in
                guard let self, let player, !self.muted else { return 0 }
                let names = id.map { ["s.sevol", "s.segain.\($0)"] } ?? ["s.bgmvol"]
                return names.reduce(Float(1)) { volume, name in
                    volume * Float(player.interpreter.value(of: name).flatMap(Double.init) ?? 1000) / 1000
                }
            }
            self.player = player
            stageLayer.bounds = CGRect(x: 0, y: 0, width: player.stage.width, height: player.stage.height)
            metalLayer.frame = stageLayer.bounds
            layoutStage()
            WebDebugLog.write("Artemis 《\(disk.title)》 stage \(Int(player.stage.width))x\(Int(player.stage.height)), \(player.fileSystem.archives.count) archives, \(player.fileSystem.files.count) files")
            try player.start()
        } catch {
            WebDebugLog.write("Artemis could not start: \(error)")
            EngineLog.shared.write("could not start: \(error)")
            fail(L("Artemis 播放器没能打开这个游戏。") + "\n" + String(describing: error))
            return
        }
        let input = GamepadInput.shared
        input.use(disk)
        input.sink = { [weak self] point, pressed in
            guard let self else { return }
            self.pointer(at: CGPoint(x: point.x * self.gameView.bounds.width, y: point.y * self.gameView.bounds.height), pressed: pressed, right: false)
        }
        input.keySink = { [weak self] key, pressed in self?.send(key, pressed: pressed) }
        input.menuSink = { [weak self] in self?.menuTapped() }
        input.start()
        backgroundObserver = NotificationCenter.default.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { [weak self] _ in
            // The game's slots are its own (saved from its screens); what it keeps between slots is written now.
            MainActor.assumeIsolated { self?.player?.saveGlobals() }
        }
        lastTick = CACurrentMediaTime()
        let link = CADisplayLink(target: self, selector: #selector(frame))
        link.add(to: .main, forMode: .common)
        displayLink = link
    }

    /// Fits the stage in the game view, centred, and draws at the screen's pixels.
    private func layoutStage() {
        guard let player, player.stage.width > 0, player.stage.height > 0 else { return }
        let size = gameView.bounds.size
        guard size.width > 0, size.height > 0 else { return }
        let scale = min(size.width / player.stage.width, size.height / player.stage.height)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        stageLayer.setAffineTransform(CGAffineTransform(scaleX: scale, y: scale))
        stageLayer.position = CGPoint(x: (size.width - player.stage.width * scale) / 2, y: (size.height - player.stage.height * scale) / 2)
        videoLayer?.frame = view.bounds
        softwareVideoLayer?.frame = view.bounds
        CATransaction.commit()
        let pixels = scale * (view.window?.screen.scale ?? UIScreen.main.scale)
        let width = Int((player.stage.width * pixels).rounded()), height = Int((player.stage.height * pixels).rounded())
        guard width > 0, height > 0 else { return }
        if metalLayer.drawableSize != CGSize(width: width, height: height) || stageTexture == nil {
            metalLayer.drawableSize = CGSize(width: width, height: height)
            stageTexture = renderer?.makeTarget(width: width, height: height)
            oldTexture = renderer?.makeTarget(width: width, height: height)
            needsStage = true
            lastTextState = ""
        }
    }

    // MARK: Frames

    @objc private func frame() {
        guard let player, !closing else { return }
        let now = CACurrentMediaTime()
        // A long pause (the app in the background) does not count as game time.
        clock += min(now - lastTick, 0.25) * 1000 * speed
        lastTick = now
        player.update(time: clock)
        audio.tick()
        if player.interpreter.state == .finished {
            WebDebugLog.write("Artemis 《\(disk.title)》 ended by its script")
            close()
            return
        }
        if let failure = player.failure, !failed {
            WebDebugLog.write("Artemis stopped: \(failure)")
            EngineLog.shared.write("stopped: \(failure)")
            fail(L("Artemis 播放器没能继续运行这个游戏。") + "\n" + failure)
            return
        }
        if player.stage.presentationCount != lastPresentation {
            lastPresentation = player.stage.presentationCount
            if let last = player.stage.lastTransition, last.duration > 0, !player.skipMode {
                // Keep the outgoing frame to dissolve: plainly, or through a rule image.
                let rule = last.type == "2" ? last.rule.flatMap { player.stage.image($0) } : nil
                transition = (now, max(0.01, last.duration / 1000 / speed), rule, last.vague)
                if let renderer, let stageTexture, let oldTexture, let buffer = renderer.queue.makeCommandBuffer() {
                    renderer.copy(stageTexture, to: oldTexture, commandBuffer: buffer)
                    buffer.commit()
                }
            }
            needsStage = true
        } else if player.stage.tweenRevision != lastTweenRevision || player.stage.videoRevision != lastVideoRevision
                    || player.stage.shadersActive {
            needsStage = true
        }
        lastTweenRevision = player.stage.tweenRevision
        lastVideoRevision = player.stage.videoRevision
        stepSoftwareVideo()
        draw(player)
    }

    /// Renders the frame when something on screen changed: the stage (when it did) into its texture, then on the
    /// drawable the stage, a transition's outgoing frame, and the text.
    private func draw(_ player: ArtemisPlayer) {
        guard let renderer, let stageTexture, let oldTexture else { return }
        let pixels = Double(stageTexture.width) / player.stage.width
        let texts = player.metalTexts(scale: pixels)
        let textState = texts.map { "\($0.id):\(ObjectIdentifier($0.image).hashValue):\($0.reveal?.count ?? -1):\($0.reveal?.last.map { "\($0)" } ?? "")" }
            .joined(separator: "|") + "|\(player.messageTextVisible)"
        let layeredState = texts.filter(\.layered).map { "\($0.id):\(ObjectIdentifier($0.image).hashValue):\($0.reveal?.last.map { "\($0)" } ?? "")" }.joined()
        if layeredState != lastLayeredState {
            lastLayeredState = layeredState
            needsStage = true
        }
        var progress: Double?
        if let transition {
            let value = (CACurrentMediaTime() - transition.start) / transition.duration
            var waitEnded = true
            if case .time = player.wait { waitEnded = false }
            if value >= 1 || waitEnded || player.skipMode { self.transition = nil } else { progress = value }
        }
        let transitionEnded = hadTransition && progress == nil
        hadTransition = progress != nil
        guard needsStage || textState != lastTextState || progress != nil || transitionEnded else { return }
        lastTextState = textState
        guard let drawable = metalLayer.nextDrawable(), let buffer = renderer.queue.makeCommandBuffer() else { return }
        if needsStage {
            needsStage = false
            renderer.prefetch(player.stage.animeFrameImages)
            renderer.render(stage: player.stage, texts: texts, textsVisible: false, into: stageTexture, commandBuffer: buffer)
        }
        renderer.draw(stageTexture, into: drawable.texture, commandBuffer: buffer)
        if let progress, let transition {
            renderer.dissolve(old: oldTexture, over: drawable.texture, progress: progress, rule: transition.rule,
                              vague: transition.vague, commandBuffer: buffer)
        }
        if player.messageTextVisible {
            renderer.renderTexts(texts, stageSize: CGSize(width: player.stage.width, height: player.stage.height),
                                 into: drawable.texture, commandBuffer: buffer)
        }
        buffer.present(drawable)
        buffer.commit()
    }

    // MARK: Touch

    private func stagePoint(_ point: CGPoint) -> CGPoint { stageLayer.convert(point, from: gameView.layer) }

    @objc private func tapped(_ recognizer: UITapGestureRecognizer) {
        if videoFinished != nil { endVideo(); return }
        focus = nil
        player?.tap(at: stagePoint(recognizer.location(in: gameView)))
    }

    @objc private func rightClicked(_ recognizer: UITapGestureRecognizer) {
        player?.rightClick()
    }

    @objc private func held(_ recognizer: UILongPressGestureRecognizer) {
        guard recognizer.state == .began, let player else { return }
        // Held on something that takes a drag (a slider): that is a drag, not the menu.
        guard !player.canDrag(at: stagePoint(recognizer.location(in: gameView))) else { return }
        Haptics.tap(.medium)
        player.rightClick()
    }

    func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
        guard recognizer is UIPanGestureRecognizer, let player else { return true }
        return player.canDrag(at: stagePoint(recognizer.location(in: gameView)))
    }

    @objc private func dragged(_ recognizer: UIPanGestureRecognizer) {
        let point = stagePoint(recognizer.location(in: gameView))
        switch recognizer.state {
        case .began:
            player?.touch(0, at: point)
            player?.drag(.began, at: point)
        case .changed:
            player?.touch(0, at: point)
            player?.drag(.moved, at: point)
        case .ended, .cancelled, .failed:
            player?.drag(.ended, at: point)
            player?.touch(0, at: nil)
        default: break
        }
    }

    @objc private func hovered(_ recognizer: UIHoverGestureRecognizer) {
        guard recognizer.state == .began || recognizer.state == .changed else { return }
        player?.hover(at: stagePoint(recognizer.location(in: gameView)))
    }

    /// The tools' pointer (the virtual mouse, a controller's stick): it rolls over buttons, and lifting it clicks.
    private func pointer(at point: CGPoint, pressed: Bool, right: Bool) {
        guard let player else { return }
        let spot = stagePoint(point)
        if right { if !pressed { player.rightClick() }; return }
        player.hover(at: spot)
        if !pressed { player.tap(at: spot) }
    }

    // MARK: Keys

    private func send(_ key: GameKey, pressed: Bool) {
        guard let player else { return }
        if key == .ctrl { player.setSkipMode(pressed, force: pressed); return }
        guard pressed else { return }
        if videoFinished != nil, key == .enter || key == .space || key == .escape { endVideo(); return }
        switch key {
        case .enter, .space:
            // The button the arrows stepped to, else a click on nothing (reads on).
            let targets = player.focusTargets()
            if let focus, focus < targets.count { player.tap(at: CGPoint(x: targets[focus].midX, y: targets[focus].midY)) } else { player.decide() }
        case .escape, .backspace: player.rightClick()
        case .pageUp: _ = player.requestBacklog()
        case .up: arrow(dx: 0, dy: -1, code: "38")
        case .down: arrow(dx: 0, dy: 1, code: "40")
        case .left: arrow(dx: -1, dy: 0, code: "37")
        case .right: arrow(dx: 1, dy: 0, code: "39")
        default: break
        }
    }

    /// An arrow: the game's own key handler when it has one, else the pointer steps to the next button that way.
    private func arrow(dx: Int, dy: Int, code: String) {
        guard let player else { return }
        if player.press(key: code) { return }
        let targets = player.focusTargets()
        guard !targets.isEmpty else { return }
        let centres = targets.map { CGPoint(x: $0.midX, y: $0.midY) }
        guard let current = focus, current < centres.count else {
            focus = dx + dy > 0 ? 0 : centres.count - 1
            player.hover(at: centres[focus!])
            return
        }
        let from = centres[current]
        var best: (index: Int, score: CGFloat)?
        for (index, point) in centres.enumerated() where index != current {
            let along = (point.x - from.x) * CGFloat(dx) + (point.y - from.y) * CGFloat(dy)
            guard along > 1 else { continue }
            let across = dx != 0 ? abs(point.y - from.y) : abs(point.x - from.x)
            let score = along + across * 2
            if best == nil || score < best!.score { best = (index, score) }
        }
        if let best { focus = best.index; player.hover(at: centres[best.index]) }
    }

    /// A key on a connected keyboard, as the app's own key.
    private static func gameKey(for key: UIKey) -> GameKey? {
        switch key.keyCode {
        case .keyboardReturnOrEnter, .keypadEnter: return .enter
        case .keyboardEscape: return .escape
        case .keyboardSpacebar: return .space
        case .keyboardDeleteOrBackspace: return .backspace
        case .keyboardLeftControl, .keyboardRightControl: return .ctrl
        case .keyboardUpArrow: return .up
        case .keyboardDownArrow: return .down
        case .keyboardLeftArrow: return .left
        case .keyboardRightArrow: return .right
        case .keyboardPageUp: return .pageUp
        case .keyboardPageDown: return .pageDown
        default: return nil
        }
    }

    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        var rest = Set<UIPress>()
        for press in presses {
            if !HardwareKeys.isShortcut(press), let key = press.key, let game = Self.gameKey(for: key) { send(game, pressed: true) } else { rest.insert(press) }
        }
        if !rest.isEmpty { super.pressesBegan(rest, with: event) }
    }
    override func pressesEnded(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        var rest = Set<UIPress>()
        for press in presses {
            if let key = press.key, let game = Self.gameKey(for: key) { send(game, pressed: false) } else { rest.insert(press) }
        }
        if !rest.isEmpty { super.pressesEnded(rest, with: event) }
    }
    override func pressesCancelled(_ presses: Set<UIPress>, with event: UIPressesEvent?) { pressesEnded(presses, with: event) }

    override var keyCommands: [UIKeyCommand]? {
        let menu = UIKeyCommand(title: L("软盘菜单"), action: #selector(menuTapped), input: "m", modifierFlags: .command)
        menu.wantsPriorityOverSystemBehavior = true
        return [menu]
    }

    // MARK: Menu and tools

    private func scheduleFade() {
        fadeTimer?.invalidate()
        menuButton.alpha = 1
        fadeTimer = Timer.scheduledTimer(withTimeInterval: 3, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { UIView.animate(withDuration: 0.5) { self?.menuButton.alpha = 0.22 } }
        }
    }

    @objc private func menuTapped() {
        scheduleFade()
        let sheet = GameMenuButton.menu(
            for: disk,
            onScreenshot: { [weak self] in self?.takeScreenshot() },
            onTools: { [weak self] in self?.hud?.panel = true },
            onKeyboard: { [weak self] in self?.hud?.keyboard = true },
            onMouse: { [weak self] in self?.hud?.mouse = true },
            onZoom: { [weak self] in self?.hud?.zoomMode = true },
            backKeyShown: hud?.hasBackKey ?? true,
            onBackKey: { [weak self] in self?.hud?.pin(.back) },
            onKeymap: { [weak self] in self?.showKeymap() },
            onEject: { [weak self] in self?.close() },
            presenter: self, source: menuButton,
            more: [
                (L("导出诊断日志"), { [weak self] in
                    guard let self, FileManager.default.fileExists(atPath: WebDebugLog.url.path) else { return }
                    let share = UIActivityViewController(activityItems: [WebDebugLog.url], applicationActivities: nil)
                    share.popoverPresentationController?.sourceView = self.menuButton
                    GameMenuButton.presentWhenFree(share, from: self)
                }),
            ]
        )
        sheet.hud = hud
        sheet.capture = { [weak self] done in done(self?.snapshot()) }
        present(sheet, animated: true)
    }

    private func showKeymap() {
        var host: UIViewController?
        let editor = KeymapEditor(disk: disk, overGame: true) { host?.dismiss(animated: true) }
        let hosting = UIHostingController(rootView: editor)
        hosting.view.backgroundColor = .clear
        hosting.modalPresentationStyle = .overFullScreen
        host = hosting
        GameMenuButton.presentWhenFree(hosting, from: self)
    }

    private func setFilters(_ layers: [(GameFilter, Double)]) {
        filterView?.removeFromSuperview()
        filterView = nil
        guard !layers.isEmpty else { return }
        let overlay = FilterOverlayView(layers: layers)
        overlay.frame = view.bounds
        overlay.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        overlay.isUserInteractionEnabled = false
        view.insertSubview(overlay, aboveSubview: gameView)
        filterView = overlay
    }

    private func exportSaves() {
        player?.saveGlobals()
        do { DocumentPick.share(try SaveArchive.export(disk), from: self) }
        catch { DocumentPick.notice(L("没有可导出的存档"), message: L("先在游戏里存一次档。"), from: self) }
    }

    private func importSaves() {
        SaveImportFlow.start(disk: disk, from: self)
    }

    /// The picture as shown: the stage with its text.
    private func snapshot() -> UIImage? {
        guard let image = player?.renderSnapshot(scale: 1) else { return nil }
        return UIImage(cgImage: image)
    }

    private func takeScreenshot() {
        guard let image = snapshot(), let url = GameExtras.save(image, for: disk) else { Haptics.warning(); return }
        GameMenuButton.captured(url, disk: disk, in: view)
    }

    private func fail(_ message: String) {
        failed = true
        displayLink?.isPaused = true
        audio.stopAll()
        let alert = UIAlertController(title: L("无法启动游戏"), message: message + "\n\n" + CompatHelp.failureFooter, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: L("导出诊断日志"), style: .default) { [weak self] _ in
            guard let self else { return }
            if (try? FixReport.mailDiagnostics(self.disk, from: self)) == nil { self.close() }
        })
        alert.addAction(UIAlertAction(title: L("返回"), style: .default) { [weak self] _ in self?.close() })
        GameMenuButton.presentWhenFree(alert, from: self)
    }

    private func close() {
        FastForward.shared.detach()
        guard !closing else { return }
        closing = true
        player?.saveGlobals()
        displayLink?.invalidate(); displayLink = nil
        fadeTimer?.invalidate()
        stopVideo()
        audio.stopAll()
        if let backgroundObserver { NotificationCenter.default.removeObserver(backgroundObserver) }
        GamepadInput.shared.sink = nil; GamepadInput.shared.keySink = nil; GamepadInput.shared.menuSink = nil
        if Self.current === self { Self.current = nil }
        dismiss(animated: true, completion: onClose)
    }

    // MARK: ArtemisMediaDelegate

    func soundTag(_ tag: ArtemisTag, data: (String) -> Data?) { audio.handle(tag, data: data) }
    func isSoundPlaying(_ id: String) -> Bool { audio.isPlaying(id) }
    func soundInfo(_ id: String?) -> (playing: Bool, gain: Double, pan: Double)? { audio.info(id) }
    var soundChannels: [String] { audio.effectIDs }

    func openURL(_ url: URL) {
        guard ["http", "https"].contains(url.scheme?.lowercased() ?? "") else { return }
        UIApplication.shared.open(url)
    }
    func vibrate() { Haptics.tap(.medium) }
    func copyToClipboard(_ text: String) { UIPasteboard.general.string = text }

    func presentDialog(title: String, message: String, cancellable: Bool, textField: Bool, answer: @escaping (Bool, String?) -> Void) {
        let alert = UIAlertController(title: title.isEmpty ? nil : title, message: message, preferredStyle: .alert)
        if textField { alert.addTextField() }
        if cancellable { alert.addAction(UIAlertAction(title: L("取消"), style: .cancel) { _ in answer(false, nil) }) }
        alert.addAction(UIAlertAction(title: L("好"), style: .default) { [weak alert] _ in answer(true, alert?.textFields?.first?.text) })
        GameMenuButton.presentWhenFree(alert, from: self)
    }

    func playVideo(_ source: ArtemisVideoSource, finished: @escaping () -> Void) -> Bool {
        switch source.fileExtension {
        case "mp4", "m4v", "mov": return playSystemVideo(source, finished: finished)
        default: return playSoftwareVideo(source, finished: finished)
        }
    }

    /// MPEG-4 and friends through AVPlayer. A movie that fails to load ends at once, so the game never waits on
    /// a picture that won't come.
    private func playSystemVideo(_ source: ArtemisVideoSource, finished: @escaping () -> Void) -> Bool {
        let url: URL
        switch source {
        case let .file(file): url = file
        case let .data(data, ext):
            url = FileManager.default.temporaryDirectory.appendingPathComponent("artemis-video.\(ext)")
            guard (try? data.write(to: url)) != nil else { return false }
        }
        let item = AVPlayerItem(url: url)
        let avPlayer = AVPlayer(playerItem: item)
        let layer = AVPlayerLayer(player: avPlayer)
        layer.frame = view.bounds
        layer.videoGravity = .resizeAspect
        layer.backgroundColor = UIColor.black.cgColor
        view.layer.insertSublayer(layer, above: gameView.layer)
        videoLayer = layer
        videoFinished = finished
        videoObserver = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.endVideo() }
        }
        videoStatusObserver = item.observe(\.status) { [weak self] item, _ in
            guard item.status == .failed else { return }
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    WebDebugLog.write("Artemis movie failed: \(item.error?.localizedDescription ?? "unknown")")
                    self?.endVideo()
                }
            }
        }
        // AVPlayer pauses when its output goes away or a call interrupts; the game can't pause a movie.
        let session = AVAudioSession.sharedInstance()
        for name in [AVAudioSession.routeChangeNotification, AVAudioSession.interruptionNotification,
                     AVAudioSession.mediaServicesWereResetNotification, UIApplication.didBecomeActiveNotification] {
            videoAudioObservers.append(NotificationCenter.default.addObserver(forName: name, object: name == UIApplication.didBecomeActiveNotification ? nil : session, queue: .main) { [weak self] note in
                let began = (note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt) == AVAudioSession.InterruptionType.began.rawValue
                MainActor.assumeIsolated {
                    guard !began, let self, self.videoFinished != nil, let player = self.videoLayer?.player, player.rate == 0,
                          UIApplication.shared.applicationState == .active else { return }
                    GameAudio.prepare()
                    player.play()
                }
            })
        }
        avPlayer.play()
        return true
    }

    /// MPEG-1 and Ogg Theora, decoded in software on the display clock, with the soundtrack streamed to the audio engine.
    private func playSoftwareVideo(_ source: ArtemisVideoSource, finished: @escaping () -> Void) -> Bool {
        let video: ArtemisVideo?
        switch source {
        case let .file(url): video = ArtemisVideo(url: url)
        case let .data(data, ext): video = ArtemisVideo(data: data, fileExtension: ext)
        }
        guard let video else {
            WebDebugLog.write("Artemis movie format not supported; skipped")
            return false
        }
        let layer = CALayer()
        layer.frame = view.bounds
        layer.contentsGravity = .resizeAspect
        layer.backgroundColor = UIColor.black.cgColor
        view.layer.insertSublayer(layer, above: gameView.layer)
        softwareVideo = video
        softwareVideoLayer = layer
        softwareVideoStart = CACurrentMediaTime()
        videoFinished = finished
        if video.hasAudio { audio.startStream(sampleRate: video.audioSampleRate) }
        stepSoftwareVideo()
        return true
    }

    private func stepSoftwareVideo() {
        guard let video = softwareVideo, let layer = softwareVideoLayer else { return }
        let seconds = CACurrentMediaTime() - softwareVideoStart
        if video.update(time: seconds * 1000) { layer.contents = video.image }
        if video.hasAudio { audio.enqueue(video.audio(upTo: seconds + 0.5)) }
        if video.isFinished { endVideo() }
    }

    private func endVideo() {
        guard let finished = videoFinished else { return }
        stopVideo()
        finished()
    }

    private func stopVideo() {
        videoLayer?.player?.pause()
        videoLayer?.removeFromSuperlayer()
        videoLayer = nil
        videoFinished = nil
        if let videoObserver { NotificationCenter.default.removeObserver(videoObserver) }
        videoObserver = nil
        videoStatusObserver = nil
        for observer in videoAudioObservers { NotificationCenter.default.removeObserver(observer) }
        videoAudioObservers.removeAll()
        softwareVideoLayer?.removeFromSuperlayer()
        softwareVideoLayer = nil
        if softwareVideo?.hasAudio == true { audio.stopStream() }
        softwareVideo = nil
    }
}
#endif
