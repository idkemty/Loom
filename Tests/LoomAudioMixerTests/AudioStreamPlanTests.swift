@testable import LoomAudio
import XCTest

final class AudioStreamPlanTests: XCTestCase {
    func testInputsHandOutTheHighestBusOfEachBlockFirst() {
        var inputs = LoomAudioInputs(count: 2)
        XCTAssertEqual([inputs.takeHighest(), inputs.takeHighest()], [1, 0])
        XCTAssertTrue(inputs.isFull)
        XCTAssertEqual([inputs.takeHighest(), inputs.takeHighest()], [3, 2])
        inputs.giveBack(1)
        XCTAssertFalse(inputs.isFull)
        XCTAssertEqual(inputs.takeHighest(), 1)
    }

    private func read(_ head: inout LoomAudioReadHead, _ room: Int, times: Int) -> [Range<Int>?] {
        (0..<times).map { _ in head.take(room) }
    }

    func testASoundIsReadToItsEndOnce() {
        var head = LoomAudioReadHead(frames: 10, rate: 10, loop: false, from: 0.2)
        XCTAssertNil(head.take(0))
        XCTAssertEqual(read(&head, 5, times: 3), [2..<7, 7..<10, nil])
    }

    func testALoopGoesBackToTheStart() {
        var head = LoomAudioReadHead(frames: 10, rate: 10, loop: true, from: 0.8)
        XCTAssertEqual(read(&head, 6, times: 4), [8..<10, 0..<6, 6..<10, 0..<6])
        var late = LoomAudioReadHead(frames: 10, rate: 10, loop: true, from: 5)
        XCTAssertEqual(late.take(4), 0..<4)
        var early = LoomAudioReadHead(frames: 10, rate: 10, loop: false, from: -1)
        XCTAssertEqual(early.take(4), 0..<4)
        var empty = LoomAudioReadHead(frames: 0, rate: 10, loop: true, from: 0)
        XCTAssertNil(empty.take(4))
    }

    func testBuffersReturnWhenTheyHavePlayed() {
        var slots = LoomAudioSlots()
        XCTAssertTrue(slots.ended)
        slots.start(count: 2)
        slots.queue(0, frames: 100)
        slots.queue(1, frames: 50)
        XCTAssertFalse(slots.takeFinished(0, played: 99))
        XCTAssertTrue(slots.takeFinished(0, played: 120))
        XCTAssertFalse(slots.takeFinished(0, played: 120))
        slots.queue(0, frames: 100)
        XCTAssertFalse(slots.takeFinished(1, played: 149))
        XCTAssertTrue(slots.takeFinished(1, played: 150))
        XCTAssertFalse(slots.takeFinished(0, played: 249))
        slots.finish()
        XCTAssertFalse(slots.takeFinished(0, played: 250))
    }

    func testAfterSilenceTheNextBufferCountsFromWhatHasPlayed() {
        var slots = LoomAudioSlots()
        slots.start(count: 1)
        slots.queue(0, frames: 100)
        XCTAssertTrue(slots.takeFinished(0, played: 400))
        slots.queue(0, frames: 100)
        XCTAssertFalse(slots.takeFinished(0, played: 499))
        XCTAssertTrue(slots.takeFinished(0, played: 500))
    }

    func testABufferOfAnEarlierSoundIsNotFilledAgain() {
        var slots = LoomAudioSlots()
        slots.invalidate()
        slots.start(count: 1)
        let first = slots.ticket
        XCTAssertTrue(slots.refills(after: first))
        slots.stop()
        slots.start(count: 1)
        XCTAssertFalse(slots.refills(after: first))
        XCTAssertTrue(slots.refills(after: slots.ticket))
        slots.finish()
        XCTAssertFalse(slots.refills(after: slots.ticket))
    }
}
