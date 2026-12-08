import AppKit
import AVFoundation
import ServiceManagement

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let camera = PostureCamera()
    private var tracker = SlouchTracker()
    private let defaults = UserDefaults.standard

    private let statusLine = NSMenuItem(title: "Starting…", action: nil, keyEquivalent: "")
    private let detailLine = NSMenuItem(title: "", action: nil, keyEquivalent: "")
    private var calibrateItem: NSMenuItem!
    private var pauseItem: NSMenuItem!
    private var soundItem: NSMenuItem!
    private var notifyItem: NSMenuItem!
    private let banner = SlouchBanner()
    // Nail biting.
    private let biteBanner = SlouchBanner(slot: 1, symbol: "hand.raised.fill")
    private var biteTracker = BiteTracker()
    private var biteItem: NSMenuItem!
    private var biteStatsItem: NSMenuItem!
    private var biteLog = BiteLog(day: "")
    private var lastBiteLog = Date.distantPast
    private var biteWatch: Bool {
        get { defaults.object(forKey: "biteWatch") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "biteWatch") }
    }
    /// While a "Try it now" test banner is up, posture updates leave it alone.
    private var bannerTestUntil = Date.distantPast
    private var loginItem: NSMenuItem!
    private var sensitivityItems: [Sensitivity: NSMenuItem] = [:]

    private var baselines: [Mode: Sample] = [:]
    private var baseline: Sample? {
        get { baselines[mode] }
        set { baselines[mode] = newValue }
    }
    private var modeItems: [Mode: NSMenuItem] = [:]
    private var autoSwitchItem: NSMenuItem!
    /// Samples collected just after you sit down, to work out desk or couch.
    private var detectSamples: [Sample]?
    private var recentNags: [Date] = []
    private var voicePlayer: AVAudioPlayer?
    private var lastClip: URL?
    private var paused = false
    private var calibrationStart: Date?
    private var calibrationSamples: [Sample] = []
    private var lastSeen = Date.distantPast
    /// Diagnostics: numbers only, written to ~/Library/Logs/SitUp.log.
    /// Turn on with `defaults write local.situp.menubar log -bool true`.
    private let logging = CommandLine.arguments.contains("--log") || UserDefaults.standard.bool(forKey: "log")
    private var lastLog = Date.distantPast
    /// Since when the readings have not fitted the calibration.
    private var misfitSince: Date?
    /// Nags since you last sat up, so it can stop after a few.
    private var episodeNags = 0
    /// Background watching: tells the laptop moving from you moving.
    private var sceneRefs: [Mode: Scene] = [:]
    private var sceneWatcher = SceneWatcher()
    private var latestScene: Scene?
    private var settleSamples: [Sample] = []
    private var recalibratedAt = Date.distantPast

    private var sensitivity: Sensitivity {
        get { Sensitivity(rawValue: defaults.string(forKey: "sensitivity") ?? "") ?? .normal }
        set { defaults.set(newValue.rawValue, forKey: "sensitivity") }
    }
    private var mode: Mode {
        get { Mode(rawValue: defaults.string(forKey: "mode") ?? "") ?? .desk }
        set { defaults.set(newValue.rawValue, forKey: "mode"); refreshModeMenu() }
    }
    private var autoSwitch: Bool {
        get { defaults.object(forKey: "autoSwitch") as? Bool ?? false }
        set { defaults.set(newValue, forKey: "autoSwitch") }
    }
    private var soundOn: Bool {
        get { defaults.object(forKey: "sound") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "sound") }
    }
    private var notifyOn: Bool {
        get { defaults.object(forKey: "notify") as? Bool ?? false }
        set { defaults.set(newValue, forKey: "notify") }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        banner.onClick = { [weak self] in self?.statusItem.button?.performClick(nil) }
        // How long to slouch before the first nag; `defaults write local.situp.menubar
        // holdSeconds 3` shortens it, e.g. for recording a demo.
        let hold = defaults.double(forKey: "holdSeconds")
        if hold > 0 { tracker.holdSeconds = hold }
        // `--try-alert` plays the chosen alerts once at launch, for testing.
        if CommandLine.arguments.contains("--try-alert") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in self?.tryAlert() }
        }
        for mode in Mode.allCases {
            // "baseline" is where the desk posture was saved before modes existed.
            let data = defaults.data(forKey: "baseline.\(mode.rawValue)")
                ?? (mode == .desk ? defaults.data(forKey: "baseline") : nil)
            if let data, let sample = try? JSONDecoder().decode(Sample.self, from: data) {
                baselines[mode] = sample
            }
            if let data = defaults.data(forKey: "scene.\(mode.rawValue)"),
               let scene = try? JSONDecoder().decode(Scene.self, from: data) {
                sceneRefs[mode] = scene
            }
        }
        buildMenu()
        show(symbol: "figure.stand", title: "Starting…")

        let storedLog = defaults.data(forKey: "biteLog").flatMap { try? JSONDecoder().decode(BiteLog.self, from: $0) }
        biteLog = BiteLog.current(stored: storedLog, at: Date())
        camera.onSample = { [weak self] sample, scene, gap in
            self?.handleBiting(gap: gap)
            self?.handle(sample, scene: scene)
        }
        biteBanner.onClick = { [weak self] in self?.statusItem.button?.performClick(nil) }
        camera.onFailure = { [weak self] failure in
            switch failure {
            case .denied:
                self?.show(symbol: "video.slash", title: "Camera access is off",
                           detail: "Turn it on in System Settings › Privacy & Security › Camera")
            case .noCamera:
                self?.show(symbol: "video.slash", title: "No camera found")
            }
        }
        camera.start()
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
            self?.log("centerStage wasOn=\(self?.camera.centerStageWasOn ?? false) nowOn=\(AVCaptureDevice.isCenterStageEnabled)")
        }
    }

    // MARK: Menu

    private func buildMenu() {
        let menu = NSMenu()
        menu.autoenablesItems = false
        statusLine.isEnabled = false
        detailLine.isEnabled = false
        detailLine.isHidden = true
        menu.addItem(statusLine)
        menu.addItem(detailLine)
        menu.addItem(.separator())

        calibrateItem = NSMenuItem(title: "Calibrate: sit up straight, then click",
                                   action: #selector(calibrate), keyEquivalent: "c")
        calibrateItem.target = self
        menu.addItem(calibrateItem)

        menu.addItem(.separator())
        for mode in Mode.allCases {
            let item = NSMenuItem(title: "", action: #selector(pickMode(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = mode.rawValue
            modeItems[mode] = item
            menu.addItem(item)
        }
        autoSwitchItem = NSMenuItem(title: "Switch desk/couch automatically",
                                    action: #selector(toggleAutoSwitch), keyEquivalent: "")
        autoSwitchItem.target = self
        autoSwitchItem.state = autoSwitch ? .on : .off
        menu.addItem(autoSwitchItem)
        menu.addItem(.separator())
        refreshModeMenu()

        pauseItem = NSMenuItem(title: "Pause", action: #selector(togglePause), keyEquivalent: "p")
        pauseItem.target = self
        menu.addItem(pauseItem)

        let sensitivityMenu = NSMenu()
        for level in Sensitivity.allCases {
            let item = NSMenuItem(title: level.label, action: #selector(pickSensitivity(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = level.rawValue
            item.state = level == sensitivity ? .on : .off
            sensitivityItems[level] = item
            sensitivityMenu.addItem(item)
        }
        let sensitivityItem = NSMenuItem(title: "Sensitivity", action: nil, keyEquivalent: "")
        sensitivityItem.submenu = sensitivityMenu
        menu.addItem(sensitivityItem)

        let alertMenu = NSMenu()
        soundItem = NSMenuItem(title: "Say it out loud", action: #selector(toggleSound), keyEquivalent: "")
        soundItem.target = self
        soundItem.state = soundOn ? .on : .off
        alertMenu.addItem(soundItem)
        notifyItem = NSMenuItem(title: "Show a notification", action: #selector(toggleNotify), keyEquivalent: "")
        notifyItem.target = self
        notifyItem.state = notifyOn ? .on : .off
        alertMenu.addItem(notifyItem)
        alertMenu.addItem(.separator())
        let tryItem = NSMenuItem(title: "Try it now", action: #selector(tryAlert), keyEquivalent: "")
        tryItem.target = self
        alertMenu.addItem(tryItem)
        let alertItem = NSMenuItem(title: "When I slouch or bite my nails", action: nil, keyEquivalent: "")
        alertItem.submenu = alertMenu
        menu.addItem(alertItem)

        menu.addItem(.separator())
        biteItem = NSMenuItem(title: "Watch for nail biting", action: #selector(toggleBiteWatch), keyEquivalent: "")
        biteItem.target = self
        biteItem.state = biteWatch ? .on : .off
        menu.addItem(biteItem)
        biteStatsItem = NSMenuItem(title: "", action: nil, keyEquivalent: "")
        biteStatsItem.isEnabled = false
        menu.addItem(biteStatsItem)
        menu.addItem(.separator())

        loginItem = NSMenuItem(title: "Start at login", action: #selector(toggleLogin), keyEquivalent: "")
        loginItem.target = self
        loginItem.state = SMAppService.mainApp.status == .enabled ? .on : .off
        menu.addItem(loginItem)

        menu.addItem(.separator())
        let quit = NSMenuItem(title: "Quit SitUp", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        menu.addItem(quit)
        statusItem.menu = menu
    }

    private func show(symbol: String, title: String, detail: String? = nil,
                      alert: Bool = false, barText: String = "") {
        if let button = statusItem.button {
            var image = NSImage(systemSymbolName: symbol, accessibilityDescription: title)
            if alert {
                image = image?.withSymbolConfiguration(.init(paletteColors: [.systemRed]))
                image?.isTemplate = false
            } else {
                image?.isTemplate = true
            }
            button.image = image
            button.title = barText
            button.imagePosition = barText.isEmpty ? .imageOnly : .imageLeading
        }
        statusLine.title = title
        detailLine.title = detail ?? ""
        detailLine.isHidden = detail == nil
    }

    // MARK: Actions

    private func refreshModeMenu() {
        for (key, item) in modeItems {
            item.title = "\(key.label) mode" + (baselines[key] == nil ? " (not calibrated)" : "")
            item.state = key == mode ? .on : .off
        }
        calibrateItem.title = "Calibrate \(mode.label) posture: sit well, then click"
    }

    @objc private func pickMode(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let picked = Mode(rawValue: raw) else { return }
        mode = picked
        detectSamples = nil
        tracker.reset()
    }

    @objc private func toggleAutoSwitch() {
        autoSwitch.toggle()
        autoSwitchItem.state = autoSwitch ? .on : .off
    }

    /// When you come back to the laptop, compare the first few seconds with each
    /// calibrated posture and switch to the mode you are closest to.
    private func detectMode(with sample: Sample) {
        guard autoSwitch, detectSamples != nil else { detectSamples = nil; return }
        detectSamples!.append(sample)
        guard detectSamples!.count >= 8, let average = Sample.average(detectSamples!) else { return }
        detectSamples = nil
        // Only switch when one calibration is a reasonable match; if neither fits,
        // a guess would be worse than staying put.
        guard baselines.count > 1, let best = Posture.closestMode(to: average, among: baselines),
              Posture.distance(average, from: baselines[best]!) < 1.5 else { return }
        log("detected mode=\(best.rawValue)")
        if best != mode {
            mode = best
            tracker.reset()
        }
    }

    @objc private func calibrate() {
        if paused { togglePause() }
        calibrationStart = Date()
        calibrationSamples = []
    }

    @objc private func togglePause() {
        paused.toggle()
        pauseItem.title = paused ? "Resume" : "Pause"
        if paused {
            camera.stop()
            calibrationStart = nil
            tracker.reset()
            show(symbol: "pause.circle", title: "Paused: camera is off")
        } else {
            show(symbol: "figure.stand", title: "Starting…")
            lastSeen = .distantPast
            camera.start()
        }
    }

    @objc private func pickSensitivity(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let level = Sensitivity(rawValue: raw) else { return }
        sensitivity = level
        for (key, item) in sensitivityItems { item.state = key == level ? .on : .off }
    }

    @objc private func toggleSound() {
        soundOn.toggle()
        soundItem.state = soundOn ? .on : .off
    }

    @objc private func toggleNotify() {
        notifyOn.toggle()
        notifyItem.state = notifyOn ? .on : .off
        if !notifyOn { clearSlouchNotification() }
    }

    /// Plays the alerts you have chosen, without slouching first.
    @objc private func tryAlert() {
        if notifyOn {
            showSlouchNotification(reason: "testing the alert", level: 1)
            // Clear the test banner after a few seconds, as sitting up would.
            bannerTestUntil = Date().addingTimeInterval(6)
            DispatchQueue.main.asyncAfter(deadline: .now() + 6) { [weak self] in
                guard let self, !self.tracker.isSlouching else { return }
                self.clearSlouchNotification()
            }
        }
        if soundOn {
            if let clip = pickClip(level: 1), let player = try? AVAudioPlayer(contentsOf: clip) {
                voicePlayer = player
                player.play()
            } else {
                NSSound(named: "Funk")?.play()
            }
        }
    }

    // MARK: Nail biting

    @objc private func toggleBiteWatch() {
        biteWatch.toggle()
        biteItem.state = biteWatch ? .on : .off
        if !biteWatch {
            biteTracker.reset()
            biteBanner.hide()
        }
    }

    private func refreshBiteStats() {
        guard let biteStatsItem else { return }
        biteLog = BiteLog.current(stored: biteLog, at: Date())
        let total = biteLog.seconds + biteTracker.ongoing(at: Date())
        let times = biteLog.count + (biteTracker.isBiting ? 1 : 0)
        biteStatsItem.title = times == 0
            ? "No nail biting today"
            : "Nail biting today: \(times) time\(times == 1 ? "" : "s"), \(BiteLog.format(total))"
    }

    private func handleBiting(gap: Double?) {
        refreshBiteStats()
        guard biteWatch, !paused, calibrationStart == nil else { return }
        let now = Date()
        switch biteTracker.update(gap: gap, at: now) {
        case .started:
            log("BITE started gap=\(gap ?? -1)")
            if soundOn { NSSound(named: "Funk")?.play() }
        case .ended(let seconds):
            biteLog = BiteLog.current(stored: biteLog, at: now)
            biteLog.count += 1
            biteLog.seconds += seconds
            defaults.set(try? JSONEncoder().encode(biteLog), forKey: "biteLog")
            biteBanner.hide()
            log("BITE ended seconds=\(seconds) today=\(biteLog.count)x \(biteLog.seconds)s")
        case .none:
            break
        }
        // The pop-up stays up while you bite, with the clock running.
        if biteTracker.isBiting && notifyOn {
            let now = biteTracker.ongoing(at: Date())
            biteBanner.show(title: "Hands away from your mouth",
                            body: "Biting for \(BiteLog.format(now)). Today: \(BiteLog.format(biteLog.seconds + now)).",
                            urgent: true, reopen: false)
        }
        refreshBiteStats()
        if now.timeIntervalSince(lastBiteLog) >= 2, let gap, gap < 1.5 {
            lastBiteLog = now
            log("bite gap=\(String(format: "%.2f", gap)) biting=\(biteTracker.isBiting)")
        }
    }

    // MARK: Notifications

    /// Shows the pop-up. A repeat nag updates it in place, and it goes away once
    /// you sit up (or click it).
    private func showSlouchNotification(reason: String, level: Int) {
        let title = ["Sit up straight", "Sit up. Now.", "SIT UP!"][level - 1]
        banner.show(title: title, body: "\(mode.label) mode: you're \(reason).", urgent: level > 1)
    }

    private func clearSlouchNotification() {
        banner.hide()
    }


    @objc private func toggleLogin() {
        let service = SMAppService.mainApp
        do {
            if service.status == .enabled { try service.unregister() } else { try service.register() }
        } catch {
            NSLog("SitUp: could not change login item: \(error)")
        }
        loginItem.state = service.status == .enabled ? .on : .off
    }

    // MARK: Posture

    private func setSceneRef(_ scene: Scene) {
        sceneRefs[mode] = scene
        defaults.set(try? JSONEncoder().encode(scene), forKey: "scene.\(mode.rawValue)")
        sceneWatcher.reset()
    }

    private func handle(_ sample: Sample?, scene: Scene?) {
        latestScene = scene
        guard !paused else { return }
        let now = Date()

        if let start = calibrationStart {
            runCalibration(sample, elapsed: now.timeIntervalSince(start))
            return
        }

        guard let sample else {
            // A couple of missed frames is normal; only say so after a few seconds.
            if now.timeIntervalSince(lastSeen) > 3 {
                tracker.reset()
                show(symbol: "eye.slash", title: "Can't see you")
            }
            return
        }
        if now.timeIntervalSince(lastSeen) > 15 { detectSamples = [] }
        lastSeen = now
        detectMode(with: sample)

        guard let baseline else {
            show(symbol: "figure.stand", title: "\(mode.label) posture not calibrated yet",
                 detail: "Sit up straight and choose Calibrate", barText: "?")
            return
        }

        // Background watching. If the background behind you shifts, the laptop
        // moved, so the calibration no longer applies: wait for it to come to rest,
        // then take your posture there as the new good one.
        if let scene {
            if sceneRefs[mode] == nil { setSceneRef(scene) }
            switch sceneWatcher.update(scene: scene, reference: sceneRefs[mode]!, at: now) {
            case .moved:
                settleSamples = []
                tracker.reset()
                episodeNags = 0
                log("laptop moved mode=\(mode.rawValue) match=\(sceneWatcher.lastMatch ?? -9)")
            case .settled:
                if settleSamples.count >= 5, let average = Sample.average(Array(settleSamples.suffix(12))) {
                    self.baseline = average
                    defaults.set(try? JSONEncoder().encode(average), forKey: "baseline.\(mode.rawValue)")
                    setSceneRef(scene)
                    refreshModeMenu()
                    tracker.reset()
                    misfitSince = nil
                    recalibratedAt = now
                    log("auto-calibrated mode=\(mode.rawValue) faceH=\(average.faceH) faceY=\(average.faceY) pitch=\(String(describing: average.pitch))")
                    return
                }
            case .none:
                break
            }
            if sceneWatcher.isUnsettled {
                settleSamples.append(sample)
                show(symbol: "figure.stand", title: "\(mode.label): laptop moved, finding your new position…", barText: "•")
                if now.timeIntervalSince(lastLog) >= 2 {
                    lastLog = now
                    log("unsettled mode=\(mode.rawValue) step=\(sceneWatcher.lastStep ?? -9) match=\(sceneWatcher.lastMatch ?? -9) faceH=\(sample.faceH)")
                }
                return
            }
        }

        let deviation = Posture.deviation(sample, from: baseline, sensitivity: sensitivity, mode: mode)
        let shouldNag = tracker.update(score: deviation.score, at: now)
        let percent = Int((tracker.smoothed * 100).rounded())

        // Sitting much further back or higher than the calibrated posture is not a
        // slouch; it means you or the laptop moved, so the calibration is stale.
        if Posture.fitsCalibration(sample, base: baseline) {
            misfitSince = nil
        } else if misfitSince == nil {
            misfitSince = now
        }
        let moved = misfitSince.map { now.timeIntervalSince($0) >= 20 } ?? false

        // The camera cannot tell "my head moved closer" from "the laptop moved
        // closer". So after four ignored nags in a row, stop nagging and ask.
        if !tracker.isSlouching {
            episodeNags = 0
            if now > bannerTestUntil { clearSlouchNotification() }
        }
        let gaveUp = episodeNags >= 4

        if tracker.isSlouching && gaveUp {
            show(symbol: "figure.stand", title: "\(mode.label): still slouching, or have you moved?",
                 detail: "If you're sitting well, choose Calibrate", barText: "?")
        } else if tracker.isSlouching {
            show(symbol: "exclamationmark.triangle.fill", title: "\(mode.label): slouching, \(deviation.reason)",
                 detail: "Drift \(percent)% of your limit", alert: true)
        } else if now.timeIntervalSince(recalibratedAt) < 8 {
            show(symbol: "figure.stand", title: "\(mode.label): laptop moved, recalibrated",
                 detail: "Drift \(percent)% of your limit")
        } else if moved {
            show(symbol: "figure.stand", title: "\(mode.label): you've moved since calibrating",
                 detail: "Sit well and choose Calibrate again", barText: "?")
        } else {
            show(symbol: "figure.stand", title: "\(mode.label): posture is good",
                 detail: "Drift \(percent)% of your limit")
        }
        if shouldNag && !gaveUp {
            episodeNags += 1
            nag(reason: deviation.reason)
        }
        if now.timeIntervalSince(lastLog) >= 2 {
            lastLog = now
            func f(_ value: Double?) -> String { value.map { String(format: "%.2f", $0) } ?? "-" }
            log("mode=\(mode.rawValue) score=\(f(deviation.score)) smoothed=\(f(tracker.smoothed)) slouching=\(tracker.isSlouching) reason=\(deviation.reason) faceH=\(f(sample.faceH)) faceY=\(f(sample.faceY)) pitch=\(f(sample.pitch)) roll=\(f(sample.roll)) neck=\(f(sample.neck)) shoulderW=\(f(sample.shoulderW)) shoulderConf=\(f(camera.shoulderConfidence)) moved=\(moved) scene=\(f(sceneWatcher.lastMatch)) step=\(f(sceneWatcher.lastStep)) texture=\(f(scene?.texture))")
        }
    }

    private func runCalibration(_ sample: Sample?, elapsed: TimeInterval) {
        let countdown = 3.0, capture = 2.0
        if elapsed < countdown {
            let left = Int((countdown - elapsed).rounded(.up))
            show(symbol: "figure.stand", title: "Sit up straight… \(left)", barText: "\(left)")
            return
        }
        if let sample { calibrationSamples.append(sample) }
        show(symbol: "figure.stand", title: "Hold still…", barText: "•")
        guard elapsed >= countdown + capture else { return }

        calibrationStart = nil
        guard calibrationSamples.count >= 3, let average = Sample.average(calibrationSamples) else {
            show(symbol: "eye.slash", title: "Couldn't see you: try Calibrate again")
            return
        }
        baseline = average
        defaults.set(try? JSONEncoder().encode(average), forKey: "baseline.\(mode.rawValue)")
        if let latestScene { setSceneRef(latestScene) }
        refreshModeMenu()
        tracker.reset()
        log("calibrated mode=\(mode.rawValue) faceH=\(average.faceH) faceY=\(average.faceY) pitch=\(String(describing: average.pitch)) roll=\(String(describing: average.roll)) shoulderW=\(String(describing: average.shoulderW)) neck=\(String(describing: average.neck))")
        show(symbol: "figure.stand", title: "\(mode.label) posture calibrated")
    }

    /// The telling-off. Plays a voice clip from
    /// ~/Library/Application Support/SitUp/Voice/<level>/, where level 1 is gentle,
    /// 2 annoyed and 3 furious. The level rises with each nag in a ten-minute window.
    /// With no clips, it falls back to the alert sound.
    private func nag(reason: String) {
        let now = Date()
        recentNags = recentNags.filter { now.timeIntervalSince($0) < 600 } + [now]
        let level = min(3, recentNags.count)
        log("NAG \(reason) level=\(level)")
        if notifyOn { showSlouchNotification(reason: reason, level: level) }
        guard soundOn else { return }
        if let clip = pickClip(level: level), let player = try? AVAudioPlayer(contentsOf: clip) {
            lastClip = clip
            voicePlayer = player
            player.play()
        } else {
            NSSound(named: "Funk")?.play()
        }
    }

    /// A random clip at this level, or the nearest lower level that has any.
    private func pickClip(level: Int) -> URL? {
        let root = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("SitUp/Voice")
        for candidate in stride(from: level, through: 1, by: -1) {
            let folder = root.appendingPathComponent("\(candidate)")
            let clips = ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [])
                .filter { ["mp3", "m4a", "wav"].contains($0.pathExtension.lowercased()) }
            let fresh = clips.filter { $0 != lastClip }
            if let pick = (fresh.isEmpty ? clips : fresh).randomElement() { return pick }
        }
        return nil
    }

    private func log(_ line: String) {
        guard logging else { return }
        let url = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/SitUp.log")
        let text = "\(ISO8601DateFormatter().string(from: Date())) \(line)\n"
        if let handle = try? FileHandle(forWritingTo: url) {
            handle.seekToEndOfFile()
            handle.write(text.data(using: .utf8)!)
            try? handle.close()
        } else {
            try? text.write(to: url, atomically: true, encoding: .utf8)
        }
    }
}

// `SitUp --set-login on|off` turns start-at-login on or off and exits.
if let flag = CommandLine.arguments.firstIndex(of: "--set-login"), CommandLine.arguments.count > flag + 1 {
    let service = SMAppService.mainApp
    do {
        if CommandLine.arguments[flag + 1] == "on" { try service.register() } else { try service.unregister() }
    } catch {
        print("error: \(error)")
    }
    let names = ["not registered", "enabled", "requires approval", "not found"]
    print("start at login: \(names[service.status.rawValue])")
    exit(service.status == .enabled ? 0 : 1)
}

// New menu bar icons are added at the far left, where a crowded menu bar hides
// them behind the notch. Ask for a spot near the right-hand side instead.
let positionKey = "NSStatusItem Preferred Position Item-0"
if !UserDefaults.standard.bool(forKey: "positionSet") {
    UserDefaults.standard.set(250.0, forKey: positionKey)
    UserDefaults.standard.set(true, forKey: "positionSet")
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
