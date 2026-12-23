import CoreGraphics
import Foundation
import Testing
@testable import FreefallClient
import FreefallCore

@MainActor @Suite struct CaptionTests {
    @Test func pausedLabelAutoResetsButWaitingForYouDoesNot() {
        let m = BuddyModel()
        m.clock = { 100 }
        m.injectedReason = { nil }
        m.set(state: .paused, text: "Paused")
        let afterPaused = BuddyModel.now
        m.advance(pointer: .zero, now: afterPaused + 3.0)
        #expect(m.state == .idle)

        let w = BuddyModel()
        w.set(state: .waiting, text: "Waiting for you")
        let afterWaiting = BuddyModel.now
        w.advance(pointer: .zero, now: afterWaiting + 10.0)
        #expect(w.state == .waiting)
    }

    @Test func transcriptBubbleExpiresAfterEightSeconds() {
        let b = BuddyModel.Bubble(text: "open safari", style: .transcript, start: 10)
        #expect(!b.expired(at: 17.9))
        #expect(b.expired(at: 18.1))
    }

    @Test func captionStackOrdersHeardDoingAnswerAndClears() {
        let m = BuddyModel()
        m.heard("open apple mus", final: false)
        #expect(m.heardCaption?.text == "open apple mus" && m.heardCaption?.final == false)
        m.doing("Opening Apple Music…")
        #expect(m.doingCaption?.text == "Opening Apple Music…")
        m.heard("open apple music", final: true)
        #expect(m.heardCaption?.final == true && m.heardCaption?.seconds != nil)
        m.answer("Opened Apple Music.")
        #expect(m.heardCaption == nil && m.doingCaption == nil)
        #expect(m.answerCaption?.text == "Opened Apple Music.")
        // Answer types on then stays readable, expires after its seconds.
        let start = m.answerCaption!.start
        #expect(m.answerCaption!.visible(at: start) == 0)
        #expect(m.answerCaption!.visible(at: start + 2) == m.answerCaption!.text.count)
        #expect(m.answerCaption!.expired(at: start + 30))
        m.clearCaptions()
        #expect(!m.hasCaptions)
    }

    @Test func livePartialCaptionsCanBeTurnedOffAndCaptionsOffShowsNothing() {
        let m = BuddyModel()
        m.liveCaptionsEnabled = false
        m.heard("partial", final: false)
        #expect(m.heardCaption == nil)
        m.heard("final words", final: true)
        #expect(m.heardCaption?.text == "final words")
        m.captionsEnabled = false
        m.doing("Typing…")
        m.answer("Done")
        #expect(m.doingCaption == nil && m.answerCaption == nil)
    }

    @Test func outcomeLineShowsRemainingClearAndExpires() {
        let m = BuddyModel()
        m.doing("Clicking…")
        m.outcome("Stopped: the same actions kept repeating")
        #expect(m.doingCaption == nil && m.answerCaption?.text == "Stopped: the same actions kept repeating")
        let start = m.answerCaption!.start
        #expect(!m.answerCaption!.expired(at: start + 6))
        #expect(m.answerCaption!.expired(at: start + 30))
    }

    @Test func captionsFlipAboveNearTheBottom() {
        #expect(!OverlayRootView.flipsAbove(centerY: 200, height: 900))
        #expect(OverlayRootView.flipsAbove(centerY: 800, height: 900))
    }
}
