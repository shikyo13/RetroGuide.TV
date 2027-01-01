import Foundation
import Observation
import RetroGuideKit
import SwiftUI

/// Focus and scroll state of the program guide.
///
/// On Apple TV the grid is one focusable element; this model interprets remote
/// moves the way a cable box does: up/down change channel rows, left/right step
/// between programs, and the visible time window follows the focus. On iPhone
/// and iPad the viewer selects programs by tapping and pages through time.
@MainActor
@Observable
final class GuideModel {
    private(set) var channels: [Channel]
    private(set) var focusedRow: Int
    private(set) var firstVisibleRow: Int
    private(set) var windowStart: Date
    /// The instant used to pick the focused program within the focused row.
    private(set) var focusAnchor: Date
    /// How many guide slots fit across the grid.
    private(set) var visibleSlots = GuideLayout.Time.visibleSlots

    init(channels: [Channel], focusedChannelID: String?, now: Date = .now) {
        self.channels = channels
        let row = channels.firstIndex { $0.id == focusedChannelID } ?? .zero
        focusedRow = row
        firstVisibleRow = Self.centeredFirstRow(for: row, count: channels.count)
        windowStart = GuideLayout.slotStart(containing: now)
        focusAnchor = now
    }

    // MARK: - Derived

    var windowEnd: Date {
        windowStart.addingTimeInterval(TimeInterval(visibleSlots) * GuideLayout.Time.slot)
    }

    var window: DateInterval {
        DateInterval(start: windowStart, end: windowEnd)
    }

    var visibleRows: Range<Int> {
        firstVisibleRow..<min(firstVisibleRow + GuideLayout.visibleRows, channels.count)
    }

    var focusedChannel: Channel? {
        channels.indices.contains(focusedRow) ? channels[focusedRow] : nil
    }

    var focusedProgram: ScheduledProgram? {
        focusedChannel?.timeline.program(at: focusAnchor)
    }

    /// Whether the window starts at the current time (not earlier, as a
    /// guide left open becomes, nor later, when browsing ahead).
    var isShowingNow: Bool {
        windowStart == GuideLayout.slotStart(containing: .now)
    }

    /// Whether the guide moves along with the clock: until the viewer pages
    /// ahead, and again after returning to Now.
    private(set) var isFollowingLive = true

    /// Keeps a guide that's following live time on the current slot, and
    /// brings back one whose whole window has passed.
    func followLiveTime(now: Date = .now) {
        // While following live, the selection moves with the clock even within a slot,
        // so a show that just ended doesn't stay selected; one picked further ahead stays.
        if isFollowingLive { focusAnchor = max(focusAnchor, now) }
        let current = GuideLayout.slotStart(containing: now)
        guard windowStart != current, isFollowingLive || windowEnd <= now else { return }
        windowStart = current
        focusAnchor = max(focusAnchor, now)
        isFollowingLive = true
    }

    // MARK: - Navigation

    func moveDown() {
        guard focusedRow + 1 < channels.count else { return }
        setRow(focusedRow + 1)
    }

    /// Returns `false` when already on the first row so the caller can move focus to the header.
    @discardableResult
    func moveUp() -> Bool {
        guard focusedRow > .zero else { return false }
        setRow(focusedRow - 1)
        return true
    }

    func moveRight() {
        guard let timeline = focusedChannel?.timeline,
              let current = focusedProgram,
              let next = timeline.program(after: current),
              next.start < Date.now.addingTimeInterval(GuideLayout.Time.lookahead)
        else { return }
        let visibleSpan = min(GuideLayout.Time.minimumVisible, next.slotEnd.timeIntervalSince(next.start))
        while next.start.addingTimeInterval(visibleSpan) > windowEnd {
            windowStart = windowStart.addingTimeInterval(GuideLayout.Time.slot)
            isFollowingLive = false
        }
        focusAnchor = next.start.addingTimeInterval(GuideLayout.Time.epsilon)
    }

    func moveLeft() {
        guard let timeline = focusedChannel?.timeline, let current = focusedProgram else { return }
        let earliest = GuideLayout.slotStart(containing: .now)
        if current.start <= windowStart {
            // The focused program is clipped on the left: reveal more of it first.
            guard windowStart > earliest else { return }
            windowStart = windowStart.addingTimeInterval(-GuideLayout.Time.slot)
            isFollowingLive = windowStart == earliest
            return
        }
        guard let previous = timeline.program(at: current.start.addingTimeInterval(-GuideLayout.Time.epsilon)),
              previous.slotEnd > Date.now
        else { return }
        while previous.start < windowStart, windowStart > earliest {
            windowStart = windowStart.addingTimeInterval(-GuideLayout.Time.slot)
        }
        isFollowingLive = windowStart == earliest
        focusAnchor = anchor(for: previous)
    }

    /// Returns the grid to the current time.
    func jumpToNow() {
        windowStart = GuideLayout.slotStart(containing: .now)
        focusAnchor = .now
        isFollowingLive = true
    }

    // MARK: - Touch

    /// Focuses `program` on `row`, as when it is tapped.
    func select(row: Int, program: ScheduledProgram) {
        guard channels.indices.contains(row) else { return }
        focusedRow = row
        focusAnchor = anchor(for: program)
    }

    /// Moves the visible window by whole slots, between now and the lookahead
    /// limit, keeping focus on the same row at the start of the new window.
    func shiftWindow(bySlots slots: Int) {
        let earliest = GuideLayout.slotStart(containing: .now)
        let latest = GuideLayout.slotStart(containing: Date.now.addingTimeInterval(GuideLayout.Time.lookahead))
        let shifted = windowStart.addingTimeInterval(TimeInterval(slots) * GuideLayout.Time.slot)
        windowStart = min(max(shifted, earliest), latest)
        isFollowingLive = windowStart == earliest
        // Land on what's playing a little into the window, not a sliver at its edge.
        focusAnchor = max(windowStart.addingTimeInterval(GuideLayout.Time.minimumVisible), .now)
    }

    /// Takes a rebuilt lineup, staying on the same channel (or the nearest
    /// row if it's gone) and time window.
    func replaceChannels(_ newChannels: [Channel]) {
        let focusedID = focusedChannel?.id
        channels = newChannels
        let row = newChannels.firstIndex { $0.id == focusedID } ?? min(focusedRow, max(newChannels.count - 1, .zero))
        focusedRow = row
        firstVisibleRow = min(firstVisibleRow, max(newChannels.count - GuideLayout.visibleRows, .zero))
        setRow(row)
    }

    /// Adapts the window to the screen width (for example on rotation).
    func setVisibleSlots(_ slots: Int) {
        visibleSlots = slots
    }

    // MARK: - Helpers

    private func setRow(_ row: Int) {
        focusedRow = row
        if row < firstVisibleRow {
            firstVisibleRow = row
        } else if row >= firstVisibleRow + GuideLayout.visibleRows {
            firstVisibleRow = row - GuideLayout.visibleRows + 1
        }
        // The anchor time is kept as-is so moving through rows stays in the
        // same time slot, like a cable box guide; it never falls behind "now".
        focusAnchor = max(focusAnchor, .now)
    }

    /// The anchor for a program is the latest of its start and now, so focus
    /// never lands on something that has already finished.
    private func anchor(for program: ScheduledProgram) -> Date {
        max(program.start, .now).addingTimeInterval(GuideLayout.Time.epsilon)
    }

    private static func centeredFirstRow(for row: Int, count: Int) -> Int {
        let half = GuideLayout.visibleRows / 2
        let maxFirst = max(count - GuideLayout.visibleRows, .zero)
        return min(max(row - half, .zero), maxFirst)
    }
}

extension View {
    /// Moves the guide along with the clock while this view is on screen.
    func followsLiveTime(_ model: GuideModel) -> some View {
        task {
            while !Task.isCancelled {
                try? await Task.sleep(for: GuideLayout.Time.followInterval)
                model.followLiveTime()
            }
        }
    }
}
