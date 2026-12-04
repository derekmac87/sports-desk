import Foundation
import Testing
@testable import SportsDeskCore

struct ScoreboardRegressionTests {
    @Test func nhlLiveScoreSurvivesStandingsOutage() async throws {
        let week = Data(#"{"games":[{"id":2026020176,"gameState":"LIVE","awayTeam":{"abbrev":"TOR","score":3},"homeTeam":{"abbrev":"EDM","score":2}}]}"#.utf8)
        let transport = FixtureHTTPSession(
            responses: ["api-web.nhle.com/v1/club-schedule/TOR/week/now": week],
            statusByHostPath: ["api-web.nhle.com/v1/standings/now": 503]
        )
        let provider = NHLProvider(client: HTTPClient(transport: transport), lineProvider: UnavailableLineProvider(reason: "test"))
        let team = try TeamCatalog.shared.required(TeamID(league: .nhl, code: "TOR"))
        let board = try await provider.dashboard(for: team)
        #expect(board.game?.phase == .live)
        #expect(board.game?.awayScore == 3)
        #expect(board.game?.homeScore == 2)
        #expect(board.standings.leagueRows.isEmpty)
        #expect(board.standings.isUnavailable)
        #expect(board.standings.divisionName == "Atlantic")
    }

    @Test func lossOfBothNHLFeedsStillReportsFailure() async throws {
        let team = try TeamCatalog.shared.required(TeamID(league: .nhl, code: "TOR"))
        let provider = NHLProvider(client: HTTPClient(transport: FixtureHTTPSession()), lineProvider: UnavailableLineProvider(reason: "test"))
        await #expect(throws: SportsDeskError.self) {
            try await provider.dashboard(for: team)
        }
    }

    @Test func nhlStandingsUseTheRankForEachScope() throws {
        let response = try FixtureLoader.decode(NHLStandingsResponse.self, "nhl_standings.json")
        let team = try TeamCatalog.shared.required(TeamID(league: .nhl, code: "TOR"))
        let standings = NHLProvider.standingsSnapshot(response, favourite: team, catalog: .shared)
        #expect(standings.leagueRows.first { $0.isFavourite }?.rank == 11)
        #expect(standings.conferenceRows.first { $0.isFavourite }?.rank == 6)
        #expect(standings.divisionRows.first { $0.isFavourite }?.rank == 4)
    }

    @Test func nflLiveScoreSurvivesStandingsOutageAndHydratesTheNewerGame() async throws {
        let preview = eventJSON(state: "pre", homeScore: 0)
        let live = eventJSON(state: "in", homeScore: 14)
        let summary = eventJSON(state: "in", homeScore: 21)
        let transport = FixtureHTTPSession(
            responses: [
                "site.api.espn.com/apis/site/v2/sports/football/nfl/teams/gb":
                    Data(#"{"team":{"id":"9","nextEvent":[\#(preview)]}}"#.utf8),
                "site.api.espn.com/apis/site/v2/sports/football/nfl/teams/gb/schedule":
                    Data(#"{"events":[\#(live)]}"#.utf8),
                "site.api.espn.com/apis/site/v2/sports/football/nfl/summary?event=123":
                    Data(#"{"header":\#(summary)}"#.utf8)
            ],
            statusByHostPath: [
                "site.api.espn.com/apis/v2/sports/football/nfl/standings?level=3": 503
            ]
        )
        let team = try TeamCatalog.shared.required(TeamID(league: .nfl, code: "GB"))
        let provider = NFLProvider(client: HTTPClient(transport: transport), injuryProvider: UnavailableInjuryProvider(reason: "test"))
        let board = try await provider.dashboard(for: team)
        #expect(board.standings.leagueRows.isEmpty)
        #expect(board.standings.isUnavailable)
        #expect(board.standings.divisionName == team.division)
        #expect(board.game?.phase == .live)
        #expect(board.game?.homeScore == 21)
    }

    @Test func mostAdvancedNFLDuplicateWinsRegardlessOfSource() throws {
        let decoder = JSONDecoder()
        let preview = try decoder.decode(ESPNEvent.self, from: Data(eventJSON(state: "pre").utf8))
        let live = try decoder.decode(ESPNEvent.self, from: Data(eventJSON(state: "in").utf8))
        let final = try decoder.decode(ESPNEvent.self, from: Data(eventJSON(state: "post").utf8))
        let now = try #require(DateParser.parse("2026-10-25T22:00Z"))
        let inProgress = NFLProvider.pickEvent(nextEvents: [live], schedule: [preview], now: now)
        let completed = NFLProvider.pickEvent(nextEvents: [live], schedule: [final], now: now)
        #expect(inProgress?.competitions?.first?.status?.type?.state == "in")
        #expect(completed?.competitions?.first?.status?.type?.state == "post")
    }

    private func eventJSON(state: String, homeScore: Int = 0) -> String {
        """
        {
          "id": "123",
          "date": "2026-10-25T20:25Z",
          "competitions": [{
            "status": {"type": {"state": "\(state)"}},
            "competitors": [
              {"homeAway": "home", "score": "\(homeScore)", "team": {"abbreviation": "GB"}},
              {"homeAway": "away", "score": "7", "team": {"abbreviation": "DET"}}
            ]
          }]
        }
        """
    }
}
