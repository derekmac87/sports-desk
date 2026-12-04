import Foundation
import Testing
@testable import SportsDeskCore

struct DashboardRefreshCadenceTests {
    @Test func firstCompletedBoardSelectsLiveCadenceInsteadOfIdleCadence() {
        let now = Date(timeIntervalSince1970: 1_797_000_000)
        let live = game(phase: .live)
        #expect(DashboardRefreshCadence.delay(after: now, games: [], now: now) == 600)
        #expect(DashboardRefreshCadence.delay(after: now, games: [live], now: now) == 30)
    }

    @Test func resumingAnActiveGameUsesTheRemainingDelay() {
        let lastUpdated = Date(timeIntervalSince1970: 1_797_000_000)
        let live = game(phase: .live)
        #expect(DashboardRefreshCadence.delay(after: lastUpdated, games: [live], now: lastUpdated.addingTimeInterval(12)) == 18)
        #expect(DashboardRefreshCadence.delay(after: lastUpdated, games: [live], now: lastUpdated.addingTimeInterval(45)) == 0)
    }

    @Test func cadenceReturnsToIdleAfterLiveGameFinishes() {
        let now = Date(timeIntervalSince1970: 1_797_000_000)
        let upcoming = game(phase: .upcoming, start: now.addingTimeInterval(60))
        let later = game(phase: .upcoming, start: now.addingTimeInterval(3_600))
        #expect(DashboardRefreshCadence.delay(after: now, games: [upcoming], now: now) == 60)
        #expect(DashboardRefreshCadence.delay(after: now, games: [game(phase: .final), later], now: now) == 600)
    }

    private func game(phase: GamePhase, start: Date? = nil) -> GameSnapshot {
        GameSnapshot(
            id: "test", phase: phase, start: start, opponentName: "Opponent", opponentCode: "OPP",
            isHome: true, homeCode: "HOME", awayCode: "OPP", detailHeadline: ""
        )
    }
}
