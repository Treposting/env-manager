import XCTest
@testable import EnvManager

final class ReleaseNotesTests: XCTestCase {
    private let body = """
    ### Added
    - **Holiday sound.** A quiet music box that loops.
    - **Crop** (C) in the editor.

    ### Fixed
    - The time no longer stays in the menu bar.

    ### Install
    1. Download **EnvManager-0.5.25.dmg** below.

    **Full Changelog**: https://github.com/Treposting/env-manager/compare/v0.5.24...v0.5.25
    """

    func testKeepsWhatsNewAndDropsInstallSteps() {
        XCTAssertEqual(ReleaseNotes(body).blocks, [
            .heading("Added"),
            .bullet("**Holiday sound.** A quiet music box that loops."),
            .bullet("**Crop** (C) in the editor."),
            .heading("Fixed"),
            .bullet("The time no longer stays in the menu bar."),
        ])
    }

    func testHeadlineIsTheFirstBoldTitle() {
        XCTAssertEqual(ReleaseNotes(body).headline, "Holiday sound")
        XCTAssertNil(ReleaseNotes("### Fixed\n- A plain fix.").headline)
    }

    func testOnlyInstallStepsMeansEmpty() {
        XCTAssertTrue(ReleaseNotes("### Install\n1. Download it.").isEmpty)
    }
}
