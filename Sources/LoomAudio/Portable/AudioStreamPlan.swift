import Foundation

struct LoomAudioInputs {
    private var free: [Int]
    private var count: Int

    init(count: Int) {
        free = Array(0..<count)
        self.count = count
    }

    var isFull: Bool { free.isEmpty }

    mutating func takeHighest() -> Int {
        if free.isEmpty {
            free = Array(count..<count * 2)
            count *= 2
        }
        return free.removeLast()
    }

    mutating func giveBack(_ input: Int) {
        free.append(input)
    }
}

struct LoomAudioReadHead {
    let frames: Int
    let loops: Bool
    private(set) var cursor: Int

    init(_ clip: LoomAudioClip, loop: Bool, from offset: Double) {
        self.init(frames: clip.sourceFrames, rate: clip.sourceRate, loop: loop, from: offset)
    }

    init(frames: Int, rate: Int, loop: Bool, from offset: Double) {
        self.frames = frames
        loops = loop
        cursor = min(frames, max(0, Int(offset * Double(rate))))
    }

    mutating func take(_ room: Int) -> Range<Int>? {
        guard room > 0, frames > 0 else { return nil }
        if cursor >= frames {
            guard loops else { return nil }
            cursor = 0
        }
        let start = cursor
        cursor += min(room, frames - start)
        return start..<cursor
    }
}

struct LoomAudioSlots {
    private(set) var ticket = 0
    private(set) var ended = true
    private var ends: [Int64] = []
    private var scheduledEnd: Int64 = 0

    var indices: Range<Int> { ends.indices }

    mutating func invalidate() { ticket += 1 }

    mutating func start(count: Int) {
        ended = false
        scheduledEnd = 0
        ends = [Int64](repeating: -1, count: count)
    }

    mutating func stop() {
        invalidate()
        ended = true
    }

    mutating func finish() { ended = true }

    func refills(after consumed: Int) -> Bool { consumed == ticket && !ended }

    mutating func queue(_ slot: Int, frames: Int) {
        scheduledEnd += Int64(frames)
        ends[slot] = scheduledEnd
    }

    mutating func takeFinished(_ slot: Int, played: Int64) -> Bool {
        guard !ended, ends[slot] >= 0, ends[slot] <= played else { return false }
        ends[slot] = -1
        scheduledEnd = max(scheduledEnd, played)
        return true
    }
}
