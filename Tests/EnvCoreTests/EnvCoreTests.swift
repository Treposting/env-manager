import XCTest
@testable import EnvCore

final class EnvCoreTests: XCTestCase {
    func testParsesCommonLines() {
        let text = "# comment\r\nNODE_ENV=production\r\n\r\nexport API_URL = https://a.test/?q=1 # note\nCOLOR=a#b\nEMPTY=\nnot a pair"
        XCTAssertEqual(EnvFile.parse(text), [
            EnvEntry(key: "NODE_ENV", value: "production"),
            EnvEntry(key: "API_URL", value: "https://a.test/?q=1"),
            EnvEntry(key: "COLOR", value: "a#b"),
            EnvEntry(key: "EMPTY", value: ""),
        ])
    }

    func testParsesQuotesAndMultilineValues() {
        let text = "A=\"one # two\"\nB='raw\\n'\nPEM=\"first\nsecond\"\nC=3"
        XCTAssertEqual(EnvFile.parse(text).map(\.value), ["one # two", "raw\\n", "first\nsecond", "3"])
    }

    func testUnclosedQuoteDoesNotSwallowLaterKeys() {
        XCTAssertEqual(EnvFile.parse("A=\"open\nB=2").map(\.key), ["A", "B"])
    }

    func testRepeatedKeyKeepsLastValue() {
        XCTAssertEqual(EnvFile.parse("A=1\nB=2\nA=3"), [EnvEntry(key: "A", value: "3"), EnvEntry(key: "B", value: "2")])
    }

    func testExportRoundTrips() {
        let entries = [
            EnvEntry(key: "PLAIN", value: "abc"),
            EnvEntry(key: "HARD", value: "say \"hi\" # \\n\nnext\tline"),
        ]
        XCTAssertEqual(EnvFile.parse(EnvFile.export(entries)), entries)
    }

    func testGuessesEnvironment() {
        func guess(_ text: String) -> String? { EnvironmentGuess.guess(from: EnvFile.parse(text)) }
        XCTAssertEqual(guess("NODE_ENV=development"), "development")
        XCTAssertEqual(guess("NODE_ENV=production"), "production")
        XCTAssertNil(guess("PORT=3000"))
        XCTAssertNil(guess("NODE_ENV=production\nAPP_ENV=staging"))
    }

    func testMissingKeys() {
        var project = Project(name: "Project X")
        project.addKeys(["A", "B", "C", "A"])
        XCTAssertEqual(project.keys, ["A", "B", "C"])
        XCTAssertEqual(project.missingKeys(in: ["A": "1", "B": ""]), ["B", "C"])
    }
}
