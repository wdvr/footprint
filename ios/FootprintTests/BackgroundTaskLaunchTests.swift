import XCTest
@testable import Footprint

/// Pins the Dec 5 2026 background crash: BGTaskScheduler calls launch and
/// expiration handlers on a background queue, and a handler that carries
/// main-actor isolation traps there (EXC_BREAKPOINT in
/// `dispatch_assert_queue`). If these handlers regress to main-actor
/// closures, this test crashes the test host instead of passing.
@MainActor
final class BackgroundTaskLaunchTests: XCTestCase {
    func testLaunchHandlerCalledFromBackgroundQueueRunsBodyOnMain() {
        let ran = expectation(description: "body ran")
        // Formed in a main-actor context, exactly like the registrations.
        let handler = BackgroundTaskLaunch.onMainActor { (value: Int) in
            XCTAssertTrue(Thread.isMainThread)
            XCTAssertEqual(value, 42)
            ran.fulfill()
        }
        DispatchQueue.global(qos: .background).async { handler(42) }
        wait(for: [ran], timeout: 5)
    }

    func testExpirationHandlerCalledFromBackgroundQueueRunsBodyOnMain() {
        let ran = expectation(description: "body ran")
        let handler = BackgroundTaskLaunch.onMainActor {
            XCTAssertTrue(Thread.isMainThread)
            ran.fulfill()
        }
        DispatchQueue.global(qos: .utility).async { handler() }
        wait(for: [ran], timeout: 5)
    }

    private var ranSynchronously = false

    func testHandlerCalledOnMainRunsBodySynchronously() {
        let handler = BackgroundTaskLaunch.onMainActor { [self] (_: Int) in ranSynchronously = true }
        handler(1)
        XCTAssertTrue(ranSynchronously)
    }

    func testTasksRegisterOnTheMainQueue() {
        XCTAssertTrue(BackgroundTaskLaunch.launchQueue === DispatchQueue.main)
    }
}
