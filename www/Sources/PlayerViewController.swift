import UIKit
import MobileVLCKit

/// The app's own full-screen video player, built on VLC.
/// Plays live TV (MPEG-TS and HLS), movies and episodes (MP4, MKV, TS, HLS), including AC3 audio.
final class PlayerViewController: UIViewController {

    private let request: PlayRequest
    private let onDone: (PlayResult) -> Void
    private let player = VLCMediaPlayer()

    private var index = 0
    private var retries = 0
    private var reconnecting = false
    private var endedHandled = false
    private var aspectApplied = false
    private var aspectMode = 0
    private var seeking = false
    private var lastTime: Int32 = 0
    private var timer: Timer?
    private var hideWork: DispatchWorkItem?

    private let videoView = UIView()
    private let overlay = UIView()
    private let titleLabel = UILabel()
    private let subLabel = UILabel()
    private let curLabel = UILabel()
    private let durLabel = UILabel()
    private let noteLabel = UILabel()
    private let slider = UISlider()
    private let spinner = UIActivityIndicatorView(style: .large)
    private var playBtn = UIButton(type: .system)
    private var prevBtn = UIButton(type: .system)
    private var nextBtn = UIButton(type: .system)
    private var rewBtn = UIButton(type: .system)
    private var fwdBtn = UIButton(type: .system)
    private var backBtn = UIButton(type: .system)
    private var audioBtn = UIButton(type: .system)
    private var subsBtn = UIButton(type: .system)
    private let aspectBtn = UIButton(type: .system)
    private let modeNames = ["Fit", "Fill", "Stretch"]

    init(request: PlayRequest, onDone: @escaping (PlayResult) -> Void) {
        self.request = request
        self.onDone = onDone
        super.init(nibName: nil, bundle: nil)
        modalPresentationStyle = .fullScreen
        index = min(max(request.index ?? 0, 0), max(request.items.count - 1, 0))
        aspectMode = min(max(request.aspect ?? 0, 0), 2)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override var supportedInterfaceOrientations: UIInterfaceOrientationMask { .landscape }
    override var preferredInterfaceOrientationForPresentation: UIInterfaceOrientation { .landscapeRight }
    override var prefersStatusBarHidden: Bool { true }
    override var prefersHomeIndicatorAutoHidden: Bool { true }

    private var currentItem: PlayItem { request.items[index] }
    private var isLive: Bool { currentItem.live ?? false }

    // MARK: Lifecycle

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        videoView.backgroundColor = .black
        videoView.frame = view.bounds
        videoView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(videoView)
        player.drawable = videoView

        buildUI()
        let tap = UITapGestureRecognizer(target: self, action: #selector(toggleControls))
        view.addGestureRecognizer(tap)

        load(index, startMs: request.start ?? 0)
        timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in self?.tick() }
        showControls()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        if #available(iOS 16.0, *) { setNeedsUpdateOfSupportedInterfaceOrientations() }
        UIApplication.shared.isIdleTimerDisabled = true
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        UIApplication.shared.isIdleTimerDisabled = false
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        if aspectApplied { applyAspect() }
    }

    deinit {
        timer?.invalidate()
        player.stop()
    }

    // MARK: Playback

    private func load(_ i: Int, startMs: Double) {
        guard i >= 0, i < request.items.count else { return }
        index = i
        reconnecting = false
        endedHandled = false
        aspectApplied = false
        noteLabel.isHidden = true
        let item = request.items[i]
        titleLabel.text = item.title ?? ""
        subLabel.text = item.sub ?? ""
        guard let url = URL(string: item.url) else { showNote("This link is not valid"); return }

        let media = VLCMedia(url: url)
        let ua = (request.ua?.isEmpty == false) ? request.ua! : "VLC/3.0.20 LibVLC/3.0.20"
        media.addOption(":http-user-agent=\(ua)")
        media.addOption(":http-reconnect")
        let cache = min(10000, max(1500, (request.bufferSec ?? 60) * 50))
        media.addOption(":network-caching=\(cache)")
        if startMs > 1000 && !(item.live ?? false) {
            media.addOption(":start-time=\(Int(startMs / 1000))")
        }
        player.media = media
        player.play()

        let multi = request.items.count > 1
        prevBtn.isHidden = !multi
        nextBtn.isHidden = !multi
        let live = item.live ?? false
        rewBtn.isHidden = live
        fwdBtn.isHidden = live
        slider.isHidden = live
        curLabel.isHidden = live
        durLabel.text = live ? "Live" : "0:00"
        showControls()
    }

    private func tick() {
        let state = player.state
        let busy = (state == .opening || state == .buffering) && !player.isPlaying
        if busy { spinner.startAnimating() } else { spinner.stopAnimating() }

        if state == .error {
            handleError()
            return
        }
        if state == .ended && !endedHandled {
            endedHandled = true
            if isLive {
                handleError()
            } else if index < request.items.count - 1 {
                load(index + 1, startMs: 0)
            } else {
                close()
            }
            return
        }

        let play = player.isPlaying
        playBtn.setImage(symbol(play ? "pause.fill" : "play.fill", 40), for: .normal)
        if play && !aspectApplied {
            aspectApplied = true
            applyAspect()
        }

        let t = player.time.intValue
        if t != lastTime && t > 0 {
            lastTime = t
            retries = 0
        }
        let len = player.media?.length.intValue ?? 0
        if !isLive {
            curLabel.text = fmt(t)
            if len > 0 {
                durLabel.text = fmt(len)
                if !seeking { slider.value = Float(t) / Float(len) }
            }
        }
    }

    private func handleError() {
        if reconnecting { return }
        let max = isLive ? 6 : 3
        if retries < max {
            retries += 1
            reconnecting = true
            showNote("Reconnecting… (\(retries)/\(max))")
            let resumeAt = isLive ? 0 : Double(lastTime)
            let i = index
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5 * Double(retries)) { [weak self] in
                self?.load(i, startMs: resumeAt)
            }
        } else {
            reconnecting = true
            showNote("Can't play this stream. It may be offline, or your connection limit is reached.")
        }
    }

    private func applyAspect() {
        let b = view.bounds.size
        let ratio = "\(Int(b.width)):\(Int(b.height))"
        switch aspectMode {
        case 1:
            player.videoAspectRatio = nil
            player.videoCropGeometry = strdup(ratio)
        case 2:
            player.videoCropGeometry = nil
            player.videoAspectRatio = strdup(ratio)
        default:
            player.videoAspectRatio = nil
            player.videoCropGeometry = nil
        }
        aspectBtn.setTitle(modeNames[aspectMode], for: .normal)
    }

    // MARK: Actions

    @objc private func togglePlay() {
        if player.isPlaying { player.pause() } else { player.play() }
        showControls()
    }

    @objc private func rewind() { player.jumpBackward(10); showControls() }
    @objc private func forward() { player.jumpForward(10); showControls() }
    @objc private func goPrevious() { if index > 0 { load(index - 1, startMs: 0) } }
    @objc private func goNext() { if index < request.items.count - 1 { load(index + 1, startMs: 0) } }

    @objc private func cycleAspect() {
        aspectMode = (aspectMode + 1) % modeNames.count
        applyAspect()
        showControls()
    }

    @objc private func seekStart() { seeking = true; showControls() }
    @objc private func seekMove() {
        let len = player.media?.length.intValue ?? 0
        if len > 0 { curLabel.text = fmt(Int32(Float(len) * slider.value)) }
    }
    @objc private func seekEnd() {
        player.position = slider.value
        seeking = false
        showControls()
    }

    @objc private func audioMenu(_ sender: UIButton) {
        let names = (player.audioTrackNames as? [String]) ?? []
        let ids = (player.audioTrackIndexes as? [NSNumber]) ?? []
        trackMenu(title: "Audio", names: names, ids: ids, current: player.currentAudioTrackIndex, from: sender) { [weak self] id in
            self?.player.currentAudioTrackIndex = id
        }
    }

    @objc private func subsMenu(_ sender: UIButton) {
        let names = (player.videoSubTitlesNames as? [String]) ?? []
        let ids = (player.videoSubTitlesIndexes as? [NSNumber]) ?? []
        trackMenu(title: "Subtitles", names: names, ids: ids, current: player.currentVideoSubTitleIndex, from: sender) { [weak self] id in
            self?.player.currentVideoSubTitleIndex = id
        }
    }

    private func trackMenu(title: String, names: [String], ids: [NSNumber], current: Int32,
                           from sender: UIButton, pick: @escaping (Int32) -> Void) {
        let sheet = UIAlertController(title: title, message: names.isEmpty ? "No other tracks in this stream" : nil,
                                      preferredStyle: .actionSheet)
        for (n, name) in names.enumerated() where n < ids.count {
            let id = ids[n].int32Value
            let label = (id == current ? "✓ " : "") + name
            sheet.addAction(UIAlertAction(title: label, style: .default) { _ in pick(id) })
        }
        sheet.addAction(UIAlertAction(title: "Close", style: .cancel))
        if let pop = sheet.popoverPresentationController {
            pop.sourceView = sender
            pop.sourceRect = sender.bounds
        }
        present(sheet, animated: true)
        hideWork?.cancel()
    }

    @objc private func close() {
        timer?.invalidate()
        timer = nil
        let item = currentItem
        let t = Double(player.time.intValue)
        let len = Double(player.media?.length.intValue ?? 0)
        player.stop()
        let result = PlayResult(key: item.key ?? "", pos: max(0, t), dur: len > 0 ? len : -1, index: index)
        dismiss(animated: true) { [onDone] in onDone(result) }
    }

    // MARK: Controls

    @objc private func toggleControls() {
        if overlay.alpha > 0.5 { hideControls() } else { showControls() }
    }

    private func showControls() {
        UIView.animate(withDuration: 0.2) { self.overlay.alpha = 1 }
        hideWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self = self, self.player.isPlaying, !self.seeking else { return }
            self.hideControls()
        }
        hideWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 4, execute: work)
    }

    private func hideControls() {
        UIView.animate(withDuration: 0.25) { self.overlay.alpha = 0 }
    }

    private func showNote(_ text: String) {
        noteLabel.text = "  \(text)  "
        noteLabel.isHidden = false
    }

    // MARK: UI building

    private func symbol(_ name: String, _ size: CGFloat) -> UIImage? {
        UIImage(systemName: name, withConfiguration: UIImage.SymbolConfiguration(pointSize: size, weight: .semibold))
    }

    private func makeButton(_ name: String, _ size: CGFloat, _ action: Selector) -> UIButton {
        let b = UIButton(type: .system)
        b.setImage(symbol(name, size), for: .normal)
        b.tintColor = .white
        b.addTarget(self, action: action, for: .touchUpInside)
        b.translatesAutoresizingMaskIntoConstraints = false
        b.widthAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
        b.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
        return b
    }

    private func buildUI() {
        overlay.backgroundColor = UIColor.black.withAlphaComponent(0.35)
        overlay.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(overlay)

        backBtn = makeButton("chevron.left", 22, #selector(close))
        audioBtn = makeButton("speaker.wave.2", 20, #selector(audioMenu(_:)))
        subsBtn = makeButton("captions.bubble", 20, #selector(subsMenu(_:)))
        prevBtn = makeButton("backward.end.fill", 26, #selector(goPrevious))
        rewBtn = makeButton("gobackward.10", 28, #selector(rewind))
        playBtn = makeButton("pause.fill", 40, #selector(togglePlay))
        fwdBtn = makeButton("goforward.10", 28, #selector(forward))
        nextBtn = makeButton("forward.end.fill", 26, #selector(goNext))

        aspectBtn.setTitle(modeNames[aspectMode], for: .normal)
        aspectBtn.setTitleColor(.white, for: .normal)
        aspectBtn.titleLabel?.font = .systemFont(ofSize: 15, weight: .semibold)
        aspectBtn.backgroundColor = UIColor.white.withAlphaComponent(0.18)
        aspectBtn.layer.cornerRadius = 17
        aspectBtn.contentEdgeInsets = UIEdgeInsets(top: 7, left: 16, bottom: 7, right: 16)
        aspectBtn.addTarget(self, action: #selector(cycleAspect), for: .touchUpInside)

        titleLabel.font = .systemFont(ofSize: 18, weight: .bold)
        titleLabel.textColor = .white
        subLabel.font = .systemFont(ofSize: 13)
        subLabel.textColor = UIColor(white: 0.8, alpha: 1)
        let texts = UIStackView(arrangedSubviews: [titleLabel, subLabel])
        texts.axis = .vertical
        texts.spacing = 2

        let topBar = UIStackView(arrangedSubviews: [backBtn, texts, aspectBtn, subsBtn, audioBtn])
        topBar.axis = .horizontal
        topBar.alignment = .center
        topBar.spacing = 10
        topBar.translatesAutoresizingMaskIntoConstraints = false
        texts.setContentHuggingPriority(.defaultLow, for: .horizontal)
        texts.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        let center = UIStackView(arrangedSubviews: [prevBtn, rewBtn, playBtn, fwdBtn, nextBtn])
        center.axis = .horizontal
        center.alignment = .center
        center.spacing = 34
        center.translatesAutoresizingMaskIntoConstraints = false

        for l in [curLabel, durLabel] {
            l.font = .monospacedDigitSystemFont(ofSize: 14, weight: .medium)
            l.textColor = .white
            l.setContentHuggingPriority(.required, for: .horizontal)
        }
        curLabel.text = "0:00"
        durLabel.text = "0:00"
        slider.minimumTrackTintColor = UIColor(red: 0.9, green: 0.04, blue: 0.08, alpha: 1)
        slider.maximumTrackTintColor = UIColor.white.withAlphaComponent(0.35)
        slider.addTarget(self, action: #selector(seekStart), for: .touchDown)
        slider.addTarget(self, action: #selector(seekMove), for: .valueChanged)
        slider.addTarget(self, action: #selector(seekEnd), for: [.touchUpInside, .touchUpOutside, .touchCancel])
        let bottom = UIStackView(arrangedSubviews: [curLabel, slider, durLabel])
        bottom.axis = .horizontal
        bottom.alignment = .center
        bottom.spacing = 12
        bottom.translatesAutoresizingMaskIntoConstraints = false

        overlay.addSubview(topBar)
        overlay.addSubview(center)
        overlay.addSubview(bottom)

        spinner.color = .white
        spinner.hidesWhenStopped = true
        spinner.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(spinner)

        noteLabel.font = .systemFont(ofSize: 15, weight: .semibold)
        noteLabel.textColor = .white
        noteLabel.backgroundColor = UIColor.black.withAlphaComponent(0.75)
        noteLabel.layer.cornerRadius = 10
        noteLabel.clipsToBounds = true
        noteLabel.numberOfLines = 0
        noteLabel.textAlignment = .center
        noteLabel.isHidden = true
        noteLabel.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(noteLabel)

        let g = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            overlay.topAnchor.constraint(equalTo: view.topAnchor),
            overlay.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            overlay.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            overlay.trailingAnchor.constraint(equalTo: view.trailingAnchor),

            topBar.topAnchor.constraint(equalTo: g.topAnchor, constant: 8),
            topBar.leadingAnchor.constraint(equalTo: g.leadingAnchor, constant: 8),
            topBar.trailingAnchor.constraint(equalTo: g.trailingAnchor, constant: -12),

            center.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            center.centerYAnchor.constraint(equalTo: view.centerYAnchor),

            bottom.leadingAnchor.constraint(equalTo: g.leadingAnchor, constant: 16),
            bottom.trailingAnchor.constraint(equalTo: g.trailingAnchor, constant: -16),
            bottom.bottomAnchor.constraint(equalTo: g.bottomAnchor, constant: -12),

            spinner.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            spinner.centerYAnchor.constraint(equalTo: view.centerYAnchor, constant: 70),

            noteLabel.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            noteLabel.topAnchor.constraint(equalTo: g.topAnchor, constant: 70),
            noteLabel.widthAnchor.constraint(lessThanOrEqualTo: view.widthAnchor, multiplier: 0.8)
        ])
    }

    private func fmt(_ ms: Int32) -> String {
        let s = max(0, Int(ms) / 1000)
        let h = s / 3600, m = (s % 3600) / 60, x = s % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, x) : String(format: "%d:%02d", m, x)
    }
}
