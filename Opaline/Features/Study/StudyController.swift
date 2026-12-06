import AVFoundation
import Combine
import SwiftUI
import UIKit

/// Bridges the study session to Opaline's player view.
@MainActor
final class OpalineStudyPlayback: StudyPlayback {
    weak var playerView: VideoPlayerView?
    var time: Double = 0
    var pauseAt: Double?
    private var player: AVPlayer? { playerView?.player }

    var paused: Bool { (player?.rate ?? 0) == 0 }
    var rate: Double { Double(player?.defaultRate ?? 1) }

    func play() { player?.play() }
    func pause() { player?.pause() }

    /// While a seek is in flight the player keeps reporting the old time; those ticks are ignored,
    /// otherwise the active line jumps back and an armed pause fires right after the jump.
    var seekTarget: Double?
    var seekDeadline = Date.distantPast

    func seek(_ t: Double) {
        pauseAt = nil
        time = t
        seekTarget = t
        seekDeadline = Date().addingTimeInterval(2)
        player?.seek(to: CMTime(seconds: t, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { self?.seekTarget = nil }
        }
    }

    func setRate(_ r: Double) {
        player?.defaultRate = Float(r)
        if !paused { player?.rate = Float(r) }
    }
}

/// The Japanese layer of the watch page: study panel under the content, the line over the video in
/// fullscreen, and the dictionary and breakdown sheets.
@MainActor
final class StudyController: ObservableObject {
    static var enabled: Bool {
        UserDefaults.standard.object(forKey: Settings.studyEnabled) as? Bool ?? true
    }

    let session = WatchSession()
    let playback = OpalineStudyPlayback()
    let router = Router()
    @Published var fullscreen = false
    private var panelHost: UIHostingController<AnyView>?
    private var overlayHost: UIHostingController<AnyView>?
    private weak var owner: UIViewController?
    private weak var scrollView: UIScrollView?
    private var lastPaused = true
    private var cancellables: Set<AnyCancellable> = []
    private var presentedRoute: String?

    init() {
        Settings.register()
        session.player = playback
        router.$sheet
            .receive(on: RunLoop.main)
            .sink { [weak self] route in self?.present(route) }
            .store(in: &cancellables)
        session.$status
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.updateVisibility() }
            .store(in: &cancellables)
        Speech.shared.onSpeakingChanged = { [weak self] on in self?.applyVolume(ducked: on) }
        DubEngine.shared.onSpeakingChanged = { [weak self] on in self?.applyVolume(ducked: on) }
        NotificationCenter.default.publisher(for: .studyBreakdownRequested)
            .receive(on: RunLoop.main)
            .sink { [weak self] note in
                guard let self, self.owner?.view.window != nil, let text = note.object as? String else { return }
                self.router.sheet = .breakdown(text)
            }
            .store(in: &cancellables)
        NotificationCenter.default.publisher(for: .studyVolumeChanged)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.applyVolume(ducked: false) }
            .store(in: &cancellables)
    }

    /// Video volume from the settings, lowered while the dub voice talks over the video.
    func applyVolume(ducked: Bool) {
        let d = UserDefaults.standard
        let base = d.object(forKey: Settings.videoVolume) as? Double ?? 1
        let duck = d.object(forKey: Settings.duckLevel) as? Double ?? 0.25
        let over = d.bool(forKey: Settings.dub) && d.string(forKey: Settings.dubMode) == "over"
        playback.playerView?.player?.volume = Float(ducked && over ? base * duck : base)
    }

    func open(videoID: String, title: String) {
        guard Self.enabled else { return }
        session.open(videoID, title: title)
        updateVisibility()
    }

    func tick(_ t: Double) {
        guard session.isWatching else { return }
        if let target = playback.seekTarget {
            if abs(t - target) < 0.35 || Date() > playback.seekDeadline {
                playback.seekTarget = nil
            } else {
                return
            }
        }
        playback.time = t
        if let p = playback.pauseAt, !playback.paused, t >= p {
            playback.pauseAt = nil
            playback.pause()
            session.lineFinished()
        }
        session.timeChanged()
        let p = playback.paused
        if p != lastPaused {
            lastPaused = p
            session.playbackChanged()
            if p { DubEngine.shared.pause() } else { DubEngine.shared.resume() }
        }
        if let size = playback.playerView?.bounds.size, size != lastPlayerSize, dragStart == nil { applySavedOverlayPosition() }
        let fs = playback.playerView?.isFullscreen ?? false
        if fs != fullscreen {
            fullscreen = fs
            updateVisibility()
        }
    }

    // MARK: Views

    func attachPanel(to vc: UIViewController, scrollView: UIScrollView) {
        owner = vc
        self.scrollView = scrollView
        guard panelHost == nil else { return }
        let host = UIHostingController(rootView: AnyView(
            StudyPanelRoot(session: session).environmentObject(router).environmentObject(session)))
        host.view.backgroundColor = .clear
        host.sizingOptions = .intrinsicContentSize
        vc.addChild(host)
        vc.view.addSubview(host.view)
        host.didMove(toParent: vc)
        host.view.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            host.view.leadingAnchor.constraint(equalTo: vc.view.leadingAnchor),
            host.view.trailingAnchor.constraint(equalTo: vc.view.trailingAnchor),
            host.view.bottomAnchor.constraint(equalTo: vc.view.safeAreaLayoutGuide.bottomAnchor),
        ])
        panelHost = host
        updateVisibility()
    }

    func attachOverlay(to playerView: VideoPlayerView) {
        playback.playerView = playerView
        overlayHost?.view.removeFromSuperview()
        guide.removeFromSuperview()
        let root = StudyOverlayRoot(
            session: session,
            onMove: { [weak self] t, v, ended in self?.overlayMoved(translation: t, velocity: v, ended: ended) },
            onCenter: { [weak self] in self?.centerOverlay() })
        let host = UIHostingController(rootView: AnyView(root.environmentObject(router).environmentObject(session)))
        host.view.backgroundColor = .clear
        host.sizingOptions = .intrinsicContentSize
        playerView.insertSubview(host.view, aboveSubview: playerView.subtitleLabel)
        host.view.translatesAutoresizingMaskIntoConstraints = false
        let centerX = host.view.centerXAnchor.constraint(equalTo: playerView.centerXAnchor)
        let bottom = host.view.bottomAnchor.constraint(equalTo: playerView.bottomAnchor, constant: -54)
        NSLayoutConstraint.activate([
            centerX, bottom,
            host.view.widthAnchor.constraint(lessThanOrEqualTo: playerView.widthAnchor, constant: -16),
        ])
        overlayCenterX = centerX
        overlayBottom = bottom
        guide.backgroundColor = UIColor.white.withAlphaComponent(0.75)
        guide.isUserInteractionEnabled = false
        guide.alpha = 0
        guide.translatesAutoresizingMaskIntoConstraints = false
        playerView.insertSubview(guide, belowSubview: host.view)
        NSLayoutConstraint.activate([
            guide.centerXAnchor.constraint(equalTo: playerView.centerXAnchor),
            guide.topAnchor.constraint(equalTo: playerView.topAnchor),
            guide.bottomAnchor.constraint(equalTo: playerView.bottomAnchor),
            guide.widthAnchor.constraint(equalToConstant: 1.5),
        ])
        overlayHost = host
        lastPlayerSize = .zero
        let tap = UITapGestureRecognizer(target: tapTarget, action: #selector(TapTarget.fire(_:)))
        tap.cancelsTouchesInView = false
        tap.delegate = tapTarget
        tapTarget.handler = { [weak self] g in
            guard let self, let host = self.overlayHost else { return }
            let p = g.location(in: host.view)
            if !host.view.bounds.contains(p) { NotificationCenter.default.post(name: .studyDismissBubble, object: nil) }
        }
        playerView.addGestureRecognizer(tap)
        updateVisibility()
        applyVolume(ducked: false)
    }

    // MARK: Moving the fullscreen line

    private var overlayCenterX: NSLayoutConstraint?
    private var overlayBottom: NSLayoutConstraint?
    private let guide = UIView()
    private var dragStart: CGPoint?
    private var snapped = false
    private var lastPlayerSize: CGSize = .zero
    private let haptic = UIImpactFeedbackGenerator(style: .light)

    /// Saved as fractions of the player size, so the place survives rotation and other videos.
    private func applySavedOverlayPosition() {
        guard let pv = playback.playerView, pv.bounds.width > 0 else { return }
        let d = UserDefaults.standard
        let fx = d.object(forKey: "overlayX") as? Double ?? 0
        let fy = d.object(forKey: "overlayY") as? Double ?? -0.13
        overlayCenterX?.constant = CGFloat(fx) * pv.bounds.width
        overlayBottom?.constant = CGFloat(fy) * pv.bounds.height
        lastPlayerSize = pv.bounds.size
    }

    private func overlayMoved(translation: CGSize, velocity: CGSize, ended: Bool) {
        guard let pv = playback.playerView, let host = overlayHost, let cx = overlayCenterX, let bottom = overlayBottom else { return }
        if dragStart == nil {
            dragStart = CGPoint(x: cx.constant, y: bottom.constant)
            haptic.prepare()
        }
        guard let start = dragStart else { return }
        // Free movement, even past the screen edges; a strip of the plate always stays on screen
        // (the host has 10 points of transparent padding, hence 56) so it can be grabbed back.
        let keep: CGFloat = 56
        let halfW = host.view.bounds.width / 2
        let hostH = host.view.bounds.height
        let maxX = pv.bounds.width / 2 + halfW - keep
        var x = min(maxX, max(-maxX, start.x + translation.width))
        let minY = -(pv.bounds.height - keep)
        let maxY = hostH - keep
        let y = min(maxY, max(minY, start.y + translation.height))
        // A slow pass near the middle snaps to it, a fast swipe flies through.
        let slow = abs(velocity.width) < 650
        if abs(x) < 26, slow {
            if !snapped {
                snapped = true
                haptic.impactOccurred()
                UIView.animate(withDuration: 0.12) { self.guide.alpha = 1 }
            }
            x = 0
        } else if snapped {
            snapped = false
            UIView.animate(withDuration: 0.15) { self.guide.alpha = 0 }
        }
        cx.constant = x
        bottom.constant = y
        if ended {
            dragStart = nil
            UIView.animate(withDuration: 0.3, delay: 0.25) { self.guide.alpha = 0 }
            snapped = false
            let d = UserDefaults.standard
            d.set(Double(x / max(pv.bounds.width, 1)), forKey: "overlayX")
            d.set(Double(y / max(pv.bounds.height, 1)), forKey: "overlayY")
        }
    }

    private func centerOverlay() {
        guard let pv = playback.playerView else { return }
        haptic.impactOccurred()
        UIView.animate(withDuration: 0.25, delay: 0, usingSpringWithDamping: 0.8, initialSpringVelocity: 0) {
            self.overlayCenterX?.constant = 0
            pv.layoutIfNeeded()
        }
        UserDefaults.standard.set(0.0, forKey: "overlayX")
    }

    func layoutChanged() {
        guard let host = panelHost, let scrollView else { return }
        let h = host.view.isHidden ? 0 : host.view.bounds.height
        if abs(scrollView.contentInset.bottom - h) > 1 {
            scrollView.contentInset.bottom = h
            scrollView.verticalScrollIndicatorInsets.bottom = h
        }
    }

    private func updateVisibility() {
        let active = Self.enabled && session.isWatching
        panelHost?.view.isHidden = !active || fullscreen
        overlayHost?.view.isHidden = !active || !fullscreen
        playback.playerView?.subtitleLabel.alpha = active && session.status == .ready ? 0 : 1
        panelHost?.view.setNeedsLayout()
        DispatchQueue.main.async { [weak self] in self?.layoutChanged() }
    }

    // MARK: Sheets

    private func present(_ route: SheetRoute?) {
        guard let route else {
            if presentedRoute != nil { finishSheet() }
            return
        }
        guard presentedRoute != route.id, let owner else { return }
        var top: UIViewController = owner
        while let next = top.presentedViewController { top = next }
        presentedRoute = route.id
        let content = SheetHost(route: route)
            .environmentObject(router)
            .environmentObject(WordStore.shared)
            .environmentObject(session)
        let host = UIHostingController(rootView: AnyView(content))
        host.modalPresentationStyle = .pageSheet
        if let sheet = host.sheetPresentationController {
            switch route {
            case .word, .breakdown, .transcript: sheet.detents = [.medium(), .large()]
            default: sheet.detents = [.large()]
            }
            sheet.prefersGrabberVisible = true
            // Stay a sheet in landscape too, otherwise it turns into a full screen page that cannot be swiped away.
            sheet.prefersEdgeAttachedInCompactHeight = true
            sheet.widthFollowsPreferredContentSizeWhenEdgeAttached = true
            sheet.largestUndimmedDetentIdentifier = route.isTranscript ? .medium : nil
        }
        host.presentationController?.delegate = dismissDelegate
        dismissDelegate.onDismiss = { [weak self] in self?.sheetDismissed() }
        top.present(host, animated: true)
    }

    private lazy var dismissDelegate = SheetDismissDelegate()
    private let tapTarget = TapTarget()

    private func sheetDismissed() {
        router.sheet = nil
    }

    private func finishSheet() {
        presentedRoute = nil
        if router.resumeOnDismiss {
            router.resumeOnDismiss = false
            session.play()
        }
    }
}

extension Notification.Name {
    static let studyBreakdownRequested = Notification.Name("studyBreakdownRequested")
}

final class TapTarget: NSObject, UIGestureRecognizerDelegate {
    var handler: ((UITapGestureRecognizer) -> Void)?
    @objc func fire(_ g: UITapGestureRecognizer) { handler?(g) }
    func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }
}

final class SheetDismissDelegate: NSObject, UIAdaptivePresentationControllerDelegate {
    var onDismiss: (() -> Void)?
    func presentationControllerDidDismiss(_ presentationController: UIPresentationController) { onDismiss?() }
}

private struct StudyPanelRoot: View {
    @ObservedObject var session: WatchSession

    var body: some View {
        if session.isWatching {
            LearnPanel(session: session)
                .padding(.bottom, 4)
        }
    }
}

private struct StudyOverlayRoot: View {
    @ObservedObject var session: WatchSession
    let onMove: (CGSize, CGSize, Bool) -> Void
    let onCenter: () -> Void
    @EnvironmentObject private var router: Router

    var body: some View {
        SubtitleOverlay(
            session: session,
            onWord: { g, cue in
                router.resumeOnDismiss = !session.paused
                session.pause()
                router.sheet = .word(WordQuery(text: g.surface, reading: g.reading, context: cue.text,
                                               contextTranslation: session.translation(for: cue.id), videoID: session.videoID, time: cue.start,
                                               lang: session.language.id))
            },
            onMove: onMove,
            onCenter: onCenter,
            onBreakdown: { text in
                router.resumeOnDismiss = !session.paused
                session.pause()
                router.sheet = .breakdown(text)
            },
            onOpenWord: { g, cue, wasPlaying in
                router.resumeOnDismiss = wasPlaying
                router.sheet = .word(WordQuery(text: g.surface, reading: g.reading, context: cue.text,
                                               contextTranslation: session.translation(for: cue.id), videoID: session.videoID, time: cue.start,
                                               lang: session.language.id))
            })
    }
}
