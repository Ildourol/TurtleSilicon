import XCTest
@testable import WoWSiliconSwift

@MainActor
final class MainDashboardViewModelTests: XCTestCase {
    func testWineProcessPollingUsesAdaptiveIntervals() {
        XCTAssertEqual(
            MainDashboardViewModel.wineProcessPollingIntervalSeconds(
                processCount: 0,
                isLaunchOrShutdownActive: false
            ),
            15
        )
        XCTAssertEqual(
            MainDashboardViewModel.wineProcessPollingIntervalSeconds(
                processCount: 1,
                isLaunchOrShutdownActive: false
            ),
            5
        )
        XCTAssertEqual(
            MainDashboardViewModel.wineProcessPollingIntervalSeconds(
                processCount: 0,
                isLaunchOrShutdownActive: true
            ),
            1
        )
    }
}
