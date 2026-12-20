// SPDX-License-Identifier: GPL-2.0-or-later

import Foundation

/// When Android in front of the person may rest: its processors go to the
/// device's efficiency cores while nobody touches it, its screen stands still
/// and it plays nothing. Pure: one reading a second, and the answer.
public struct RestPolicy: Sendable {
    public struct Reading: Sendable {
        /// In front, with the person's permission, and no sound or media.
        public var allowed: Bool
        /// Since the last touch, key, pointer or stylus.
        public var secondsSinceInput: Double
        /// What Android drew since the last reading, per second.
        public var framesPerSecond: Double
        /// The device is warm, or iOS is in Low Power Mode.
        public var saveSooner: Bool

        public init(allowed: Bool, secondsSinceInput: Double, framesPerSecond: Double, saveSooner: Bool) {
            self.allowed = allowed
            self.secondsSinceInput = secondsSinceInput
            self.framesPerSecond = framesPerSecond
            self.saveSooner = saveSooner
        }
    }

    /// A clock, a cursor or a small spinner is a screen that stands still.
    public static let stillBelow = 10.0
    /// A video or a game without touches is not, and ends a rest.
    public static let movingFrom = 20.0
    public static let inputWait = 15.0
    public static let inputWaitSooner = 5.0
    /// Readings in a row with a still screen before a rest begins.
    public static let stillReadings = 4

    public private(set) var isResting = false
    private var still = 0

    public init() {}

    public mutating func read(_ reading: Reading) -> Bool {
        let wait = reading.saveSooner ? Self.inputWaitSooner : Self.inputWait
        guard reading.allowed, reading.secondsSinceInput >= wait else {
            still = 0
            isResting = false
            return false
        }
        if isResting {
            if reading.framesPerSecond >= Self.movingFrom {
                still = 0
                isResting = false
            }
        } else {
            still = reading.framesPerSecond < Self.stillBelow ? still + 1 : 0
            isResting = still >= Self.stillReadings
        }
        return isResting
    }
}

/// How long one wait for Android's event log may last. A quiet log is asked
/// rarely, which lets Android sleep; but only once the log has shown that it
/// names every notification.
public struct NotificationWait: Sendable {
    public static let shortest = 20
    public static let longest = 240

    public private(set) var seconds = NotificationWait.shortest
    private var logMisses = false

    public init() {}

    /// `timedOut`: the log said nothing for the whole wait. `foundNew`: the
    /// list had a new notification. `rings`: a call waits for an answer.
    public mutating func answered(timedOut: Bool, foundNew: Bool, rings: Bool) {
        if timedOut, foundNew { logMisses = true }
        if logMisses || rings || !timedOut {
            seconds = Self.shortest
        } else {
            seconds = min(seconds * 2, Self.longest)
        }
    }
}
