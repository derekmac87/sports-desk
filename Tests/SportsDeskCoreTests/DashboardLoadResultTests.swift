import Testing
@testable import SportsDeskCore

@Suite("Dashboard results reconcile with current favourites")
struct DashboardLoadResultTests {
    @Test func delayedRefreshHonoursRemovedAndReorderedFavourites() throws {
        let oldFavourites = ["TOR", "CGY", "EDM", "MTL", "OTT", "VAN"].map {
            FavouriteTeam(league: .nhl, code: $0)
        }
        let boards = try oldFavourites.prefix(3).map { favourite in
            let team = try #require(TeamCatalog.shared.team(for: favourite.teamID))
            return TeamDashboard(
                team: team,
                standings: StandingsSnapshot(league: team.league, leagueRows: [], conferenceRows: [], divisionRows: []),
                teamStats: TeamStatBlock(headline: "", items: [])
            )
        }
        let failures = oldFavourites.suffix(3).map {
            DashboardFailure(favourite: $0, teamName: $0.code, message: "Feed unavailable")
        }
        let result = DashboardLoadResult(boards: boards, failures: failures)
        let currentFavourites = [oldFavourites[5], oldFavourites[2], oldFavourites[3], oldFavourites[0]]
        let reconciled = result.matchingFavourites(currentFavourites)

        #expect(reconciled.boards.map(\.id) == [oldFavourites[2].id, oldFavourites[0].id])
        #expect(reconciled.failures.map(\.id) == [oldFavourites[5].id, oldFavourites[3].id])
    }

    @Test func clearingFavouritesDiscardsExistingFailures() {
        let failure = DashboardFailure(
            favourite: FavouriteTeam(league: .nhl, code: "TOR"),
            teamName: "Toronto Maple Leafs",
            message: "Feed unavailable"
        )
        let result = DashboardLoadResult(failures: [failure]).matchingFavourites([])
        #expect(result.boards.isEmpty)
        #expect(result.failures.isEmpty)
    }
}
