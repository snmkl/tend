//
//  BreakAudio.swift
//  Tend
//
//  Audio for break sessions. Nothing ships as an asset: the ambient pad and
//  both bells are synthesized into PCM buffers on first use.
//
//  Bells are scheduled on the player node's own sample timeline rather than
//  fired from a timer, so they land exactly on the minute no matter how busy
//  the main thread is. Wall-clock time stays the source of truth, so bells
//  missed while the machine slept are skipped instead of ringing late.
//

import AVFoundation

/// Bell cadence, kept apart from the engine so the schedule can be reasoned
/// about and exercised without rendering any audio.
struct BellSchedule {
    /// Seconds between bells.
    let interval: TimeInterval
    /// Every Nth bell is the accent (five-minute) bell.
    let accentEvery: Int

    init(interval: TimeInterval = 60, accentEvery: Int = 5) {
        self.interval = interval
        self.accentEvery = accentEvery
    }

    /// When bell `index` (1-based) is due, measured from the session start.
    func dueTime(forBell index: Int) -> TimeInterval {
        Double(index) * interval
    }

    /// First bell due strictly after `elapsed`.
    func nextBellIndex(after elapsed: TimeInterval) -> Int {
        max(1, Int(floor(elapsed / interval)) + 1)
    }

    /// True when the bell is the accent bell.
    func isAccent(_ index: Int) -> Bool {
        index % accentEvery == 0
    }
}

final class BreakAudio {
    private let schedule: BellSchedule
    private let sampleRate: Double = 44_100
    private let format: AVAudioFormat
    private let engine = AVAudioEngine()
    private let padNode = AVAudioPlayerNode()
    private let bellNode = AVAudioPlayerNode()

    // Guarded by `lock` — the scheduler runs off the main thread.
    private let lock = NSLock()
    private var scheduler: DispatchSourceTimer?
    private var sessionStart: Date?
    private var nextBellIndex = 1
    private var sessionToken: UUID?
    private var running = false
    private var started = false
    private var fadeGeneration = 0

    private var padBuffer: AVAudioPCMBuffer?
    private var minuteBellBuffer: AVAudioPCMBuffer?
    private var accentBellBuffer: AVAudioPCMBuffer?

    private static let padVolume: Float = 0.10
    private static let bellVolume: Float = 0.05
    private static let lookahead: TimeInterval = 1.0
    private static let tickInterval: TimeInterval = 0.25
    private static let fadeDuration: TimeInterval = 0.9

    init(schedule: BellSchedule = BellSchedule()) {
        self.schedule = schedule
        self.format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 2)!

        engine.attach(padNode)
        engine.attach(bellNode)
        engine.connect(padNode, to: engine.mainMixerNode, format: format)
        engine.connect(bellNode, to: engine.mainMixerNode, format: format)
        padNode.volume = Self.padVolume
        bellNode.volume = Self.bellVolume
    }

    // MARK: - Session control

    /// True once the engine is rendering. Lags `start(from:)` by the one-time
    /// buffer render on the first session of a process.
    var isPlaying: Bool {
        lock.lock()
        defer { lock.unlock() }
        return started
    }

    /// Starts the pad loop and rings bells relative to `start`.
    ///
    /// Rendering the buffers costs a few hundred milliseconds (seconds in an
    /// unoptimised build), so it runs off the main thread: pressing the break
    /// hotkey must never stall the UI, and playback begins as soon as the
    /// buffers are ready.
    func start(from start: Date) {
        lock.lock()
        guard !running else {
            lock.unlock()
            return
        }

        let token = UUID()
        sessionToken = token
        sessionStart = start
        nextBellIndex = schedule.nextBellIndex(after: Date().timeIntervalSince(start))
        running = true
        lock.unlock()

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self else { return }

            let pad = self.padBuffer ?? self.makePadBuffer()
            let minute = self.minuteBellBuffer ?? self.makeBellBuffer(fundamental: 261.63, decay: 3.0)
            let accent = self.accentBellBuffer ?? self.makeBellBuffer(fundamental: 196.00, decay: 4.5)

            self.lock.lock()
            // Keep the render for the next session even if this one was cancelled —
            // otherwise an accidental start/stop double-tap pays for it twice
            if self.padBuffer == nil { self.padBuffer = pad }
            if self.minuteBellBuffer == nil { self.minuteBellBuffer = minute }
            if self.accentBellBuffer == nil { self.accentBellBuffer = accent }
            defer { self.lock.unlock() }

            // A stop — or a fresh start — may have landed while we were rendering
            guard self.running, self.sessionToken == token else { return }

            do {
                try self.engine.start()
            } catch {
                print("❌ Break audio unavailable: \(error)")
                self.running = false
                self.sessionToken = nil
                return
            }

            if let pad {
                self.padNode.volume = 0
                self.padNode.scheduleBuffer(pad, at: nil, options: .loops)
                self.padNode.play()
                self.fade(self.padNode, to: Self.padVolume)
            }
            self.bellNode.play()
            self.started = true
            self.startScheduler()
        }
    }

    /// Suspends audio without ending the session — used when the machine sleeps.
    func pause() {
        lock.lock()
        defer { lock.unlock() }
        guard started else { return }

        scheduler?.cancel()
        scheduler = nil
        padNode.stop()
        bellNode.stop()
        engine.pause()
    }

    /// Resumes after `pause()`, skipping bells that fell during the gap.
    func resume(from start: Date) {
        lock.lock()
        defer { lock.unlock() }
        guard started else { return }

        sessionStart = start
        nextBellIndex = schedule.nextBellIndex(after: Date().timeIntervalSince(start))

        do {
            try engine.start()
        } catch {
            print("❌ Break audio unavailable: \(error)")
            return
        }

        if let padBuffer {
            padNode.scheduleBuffer(padBuffer, at: nil, options: .loops)
            padNode.play()
        }
        bellNode.play()
        startScheduler()
    }

    /// Fades out and ends the session.
    func stop() {
        lock.lock()
        defer { lock.unlock() }
        guard running else { return }

        running = false
        sessionToken = nil
        sessionStart = nil
        scheduler?.cancel()
        scheduler = nil

        // Still rendering — nothing is playing yet, so there is nothing to fade
        guard started else { return }
        started = false

        fade(padNode, to: 0, then: { [weak self] in
            guard let self else { return }
            self.lock.lock()
            defer { self.lock.unlock() }
            self.padNode.stop()
            self.bellNode.stop()
            self.engine.stop()
            self.padNode.volume = Self.padVolume
        })
    }

    // MARK: - Bell scheduling

    private func startScheduler() {
        let timer = DispatchSource.makeTimerSource(queue: DispatchQueue.global(qos: .utility))
        timer.schedule(deadline: .now() + Self.tickInterval, repeating: Self.tickInterval)
        timer.setEventHandler { [weak self] in self?.scheduleDueBells() }
        timer.resume()
        scheduler = timer
    }

    /// Schedules the next bell once it falls inside the lookahead window.
    private func scheduleDueBells() {
        lock.lock()
        defer { lock.unlock() }
        guard running, let sessionStart,
              let renderTime = bellNode.lastRenderTime,
              let playerTime = bellNode.playerTime(forNodeTime: renderTime) else { return }

        let elapsed = Date().timeIntervalSince(sessionStart)
        let lookahead = Self.lookahead

        // Drop bells whose moment has already passed (e.g. across a sleep)
        while schedule.dueTime(forBell: nextBellIndex) < elapsed - lookahead {
            nextBellIndex += 1
        }

        let dueIn = schedule.dueTime(forBell: nextBellIndex) - elapsed
        guard dueIn <= lookahead else { return }

        let isAccent = schedule.isAccent(nextBellIndex)
        nextBellIndex += 1

        guard let bell = isAccent ? accentBellBuffer : minuteBellBuffer else { return }
        let offset = AVAudioFramePosition(max(0, dueIn) * sampleRate)
        let at = AVAudioTime(sampleTime: playerTime.sampleTime + offset, atRate: sampleRate)
        bellNode.scheduleBuffer(bell, at: at)
    }

    /// Ramps a node's volume in steps — the engine has no built-in fader.
    /// A newer fade supersedes an in-flight one, so a stop during a start's
    /// fade-in still ends at silence.
    private func fade(_ node: AVAudioPlayerNode, to target: Float, then completion: (() -> Void)? = nil) {
        let steps = 20
        let stepInterval = Self.fadeDuration / Double(steps)
        let from = node.volume
        fadeGeneration += 1
        let generation = fadeGeneration

        for step in 1...steps {
            DispatchQueue.main.asyncAfter(deadline: .now() + stepInterval * Double(step)) { [weak self] in
                guard let self, self.currentFadeGeneration == generation else { return }
                node.volume = from + (target - from) * Float(step) / Float(steps)
                if step == steps { completion?() }
            }
        }
    }

    private var currentFadeGeneration: Int {
        lock.lock()
        defer { lock.unlock() }
        return fadeGeneration
    }

    // MARK: - Synthesis

    /// One seamless loop of ambient pad. Every partial and every LFO completes
    /// a whole number of cycles per loop, so `.loops` playback has no click at
    /// the seam.
    func makePadBuffer() -> AVAudioPCMBuffer? {
        let loopSeconds = 60.0
        let frames = AVAudioFrameCount(loopSeconds * sampleRate)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames),
              let channels = buffer.floatChannelData else { return nil }
        buffer.frameLength = frames

        struct Voice {
            let frequency: Double
            let amplitude: Double
            let lfoPeriod: Double
            let phase: Double
        }

        // Snapping frequencies to whole cycles per loop is what keeps the seam silent.
        func voice(_ hertz: Double, _ amplitude: Double, lfo: Double, phase: Double) -> Voice {
            Voice(frequency: (hertz * loopSeconds).rounded() / loopSeconds,
                  amplitude: amplitude,
                  lfoPeriod: lfo,
                  phase: phase)
        }

        let voices = [
            voice(110.00, 0.50, lfo: 60, phase: 0.00),   // A2 drone
            voice(110.60, 0.34, lfo: 30, phase: 0.20),   // detuned twin → slow beating
            voice(164.81, 0.26, lfo: 20, phase: 0.40),   // E3
            voice(220.00, 0.16, lfo: 30, phase: 0.65),   // A3
            voice(329.63, 0.08, lfo: 60, phase: 0.85),   // E4 shimmer
        ]

        for channel in 0..<Int(format.channelCount) {
            let spread = Double(channel) * 0.5   // decorrelated LFOs widen the image
            for frame in 0..<Int(frames) {
                let t = Double(frame) / sampleRate
                var sample = 0.0
                for v in voices {
                    let lfo = 0.5 + 0.5 * sin(2 * .pi * (t / v.lfoPeriod + v.phase + spread))
                    sample += v.amplitude * lfo * sin(2 * .pi * v.frequency * t)
                }
                channels[channel][frame] = Float(sample * 0.22)
            }
        }

        return buffer
    }

    /// A struck bowl rather than a beep: a slow mallet attack, low consonant
    /// partials, and a near-unison twin that beats slowly for shimmer. The
    /// partials are deliberately capped around 800 Hz — anything up in the
    /// 2–4 kHz band reads as an alarm instead of a chime.
    func makeBellBuffer(fundamental: Double, decay: Double) -> AVAudioPCMBuffer? {
        let duration = decay * 1.2
        let frames = AVAudioFrameCount(duration * sampleRate)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames),
              let channels = buffer.floatChannelData else { return nil }
        buffer.frameLength = frames

        let partials: [(ratio: Double, amplitude: Double, decayScale: Double)] = [
            (1.000, 1.00, 1.00),   // body
            (1.004, 0.32, 1.10),   // detuned twin → slow beating shimmer
            (2.000, 0.07, 0.45),   // a whisper of octave
        ]
        let attack = 0.07          // a soft mallet swell, not a strike
        let normalisation = 1.0 / partials.reduce(0) { $0 + $1.amplitude }
        let tailStart = duration * 0.8

        for frame in 0..<Int(frames) {
            let t = Double(frame) / sampleRate

            var sample = 0.0
            for p in partials {
                sample += p.amplitude * exp(-t / (decay * p.decayScale)) * sin(2 * .pi * fundamental * p.ratio * t)
            }

            let attackGain = 0.5 - 0.5 * cos(.pi * min(1.0, t / attack))
            let tailGain = t <= tailStart
                ? 1.0
                : 0.5 + 0.5 * cos(.pi * (t - tailStart) / (duration - tailStart))
            let value = Float(sample * normalisation * attackGain * tailGain)

            for channel in 0..<Int(format.channelCount) {
                channels[channel][frame] = value
            }
        }

        return buffer
    }
}
