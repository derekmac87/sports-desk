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
        #expect(!board.isScheduleUnavailable)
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

    @Test func nhlScheduleOutageDiffersFromAnEmptyWeek() async throws {
        let standings = try FixtureLoader.data("nhl_standings.json")
        let weekPath = "api-web.nhle.com/v1/club-schedule/TOR/week/now"
        let standingsPath = "api-web.nhle.com/v1/standings/now"
        let emptyWeek = Data(#"{"games":[]}"#.utf8)
        let missingGames = Data(#"{"unexpected":"shape"}"#.utf8)
        let team = try TeamCatalog.shared.required(TeamID(league: .nhl, code: "TOR"))

        let offline = FixtureHTTPSession(responses: [standingsPath: standings], statusByHostPath: [weekPath: 503])
        let malformed = FixtureHTTPSession(responses: [standingsPath: standings, weekPath: missingGames])
        let empty = FixtureHTTPSession(responses: [standingsPath: standings, weekPath: emptyWeek])

        for (transport, unavailable) in [(offline, true), (malformed, true), (empty, false)] {
            let provider = NHLProvider(client: HTTPClient(transport: transport), lineProvider: UnavailableLineProvider(reason: "test"))
            let board = try await provider.dashboard(for: team)
            #expect(board.game == nil)
            #expect(board.isScheduleUnavailable == unavailable)
            #expect(!board.standings.leagueRows.isEmpty)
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
        #expect(!board.isScheduleUnavailable)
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

    @Test func staleNFLSummaryCannotReplaceNewerPhaseOrScore() throws {
        let team = try TeamCatalog.shared.required(TeamID(league: .nfl, code: "GB"))
        let decoder = JSONDecoder()
        for (scheduleState, summaryState) in [("in", "pre"), ("post", "in"), ("in", "invalid")] {
            let scheduleData = Data(eventJSON(state: scheduleState, homeScore: 24).utf8)
            let event = try decoder.decode(ESPNEvent.self, from: scheduleData)
            let scheduledGame = NFLProvider.gameSnapshot(event: event, team: team, catalog: .shared)
            let header = eventJSON(state: summaryState, homeScore: 14)
            let summary = try decoder.decode(ESPNSummaryResponse.self, from: Data(#"{"header":\#(header)}"#.utf8))
            let merged = NFLProvider.merge(game: scheduledGame, summary: summary, team: team)
            #expect(merged == scheduledGame)
        }
    }

    @Test func nflSummaryCanAdvanceLiveGameToFinal() throws {
        let team = try TeamCatalog.shared.required(TeamID(league: .nfl, code: "GB"))
        let decoder = JSONDecoder()
        let event = try decoder.decode(ESPNEvent.self, from: Data(eventJSON(state: "in", homeScore: 21).utf8))
        let scheduledGame = NFLProvider.gameSnapshot(event: event, team: team, catalog: .shared)
        let header = eventJSON(state: "post", homeScore: 24)
        let summary = try decoder.decode(ESPNSummaryResponse.self, from: Data(#"{"header":\#(header)}"#.utf8))
        let merged = NFLProvider.merge(game: scheduledGame, summary: summary, team: team)
        #expect(merged?.phase == .final)
        #expect(merged?.homeScore == 24)
    }

    @Test func nflScheduleOutageDiffersFromEmptyScheduleOrTeamFallback() async throws {
        let standings = try FixtureLoader.data("espn_nfl_standings.json")
        let team = try TeamCatalog.shared.required(TeamID(league: .nfl, code: "GB"))
        let root = "site.api.espn.com/apis/site/v2/sports/football/nfl/teams/gb"
        let standingsPath = "site.api.espn.com/apis/v2/sports/football/nfl/standings?level=3"
        let liveEvent = eventJSON(state: "in", homeScore: 14)
        let teamJSON = Data(#"{"team":{"id":"9","nextEvent":[\#(liveEvent)]}}"#.utf8)
        let emptySchedule = Data(#"{"events":[]}"#.utf8)

        let offline = FixtureHTTPSession(responses: [standingsPath: standings], statusByHostPath: [root + "/schedule": 503])
        let empty = FixtureHTTPSession(responses: [standingsPath: standings, root + "/schedule": emptySchedule])
        let fallback = FixtureHTTPSession(responses: [standingsPath: standings, root: teamJSON])

        for (transport, unavailable, phase) in [(offline, true, nil as GamePhase?), (empty, false, nil), (fallback, false, .live)] {
            let provider = NFLProvider(client: HTTPClient(transport: transport), injuryProvider: UnavailableInjuryProvider(reason: "test"))
            let board = try await provider.dashboard(for: team)
            #expect(board.game?.phase == phase)
            #expect(board.isScheduleUnavailable == unavailable)
        }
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
