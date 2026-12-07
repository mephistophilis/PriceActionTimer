import Foundation
import Testing
@testable import PriceActionTimer

@MainActor
struct LaunchAtLoginControllerTests {
    @Test func togglesRegistrationAndReportsFailures() {
        let service = MockLaunchAtLoginService()
        let controller = LaunchAtLoginController(service: service)

        #expect(!controller.isEnabled)
        #expect(controller.lastErrorMessage == nil)

        controller.setEnabled(true)
        #expect(controller.isEnabled)
        #expect(service.registerCalls == 1)
        #expect(controller.lastErrorMessage == nil)

        // Setting the same value is a no-op
        controller.setEnabled(true)
        #expect(service.registerCalls == 1)

        controller.setEnabled(false)
        #expect(!controller.isEnabled)
        #expect(service.unregisterCalls == 1)

        // Failed registration preserves actual service state and surfaces error message
        service.shouldThrow = true
        controller.setEnabled(true)
        #expect(!controller.isEnabled)
        #expect(controller.lastErrorMessage != nil)
    }
}

@MainActor
private final class MockLaunchAtLoginService: LaunchAtLoginService {
    private struct StubError: LocalizedError {
        var errorDescription: String? { "Registration unavailable" }
    }

    var isEnabled = false
    var shouldThrow = false
    var registerCalls = 0
    var unregisterCalls = 0

    func register() throws {
        registerCalls += 1
        if shouldThrow { throw StubError() }
        isEnabled = true
    }

    func unregister() throws {
        unregisterCalls += 1
        if shouldThrow { throw StubError() }
        isEnabled = false
    }
}
