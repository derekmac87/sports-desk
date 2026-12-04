import Foundation

public enum DashboardRefreshCadence {
    /// 30 s during live games, 60 s near kickoff/puck drop, 10 min otherwise.
    /// Count from the last completed refresh so resuming doesn't delay a poll that's already due.
    public static func delay(after lastUpdated: Date, games: [GameSnapshot], now: Date = Date()) -> TimeInterval {
        let interval: TimeInterval
        if games.contains(where: { $0.phase == .live }) {
            interval = 30
        } else {
            let startingSoon = games.contains { game in
                guard game.phase == .upcoming, let start = game.start else { return false }
                return start.timeIntervalSince(now) < 15 * 60
            }
            interval = startingSoon ? 60 : 600
        }
        return max(0, interval - max(0, now.timeIntervalSince(lastUpdated)))
    }
}
