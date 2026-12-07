import Combine
import Foundation
import ServiceManagement

@MainActor
protocol LaunchAtLoginService {
    var isEnabled: Bool { get }
    func register() throws
    func unregister() throws
}

@MainActor
struct SystemLaunchAtLoginService: LaunchAtLoginService {
    var isEnabled: Bool {
        SMAppService.mainApp.status == .enabled
    }

    func register() throws {
        try SMAppService.mainApp.register()
    }

    func unregister() throws {
        try SMAppService.mainApp.unregister()
    }
}

@MainActor
final class LaunchAtLoginController: ObservableObject {
    @Published private(set) var isEnabled: Bool
    @Published private(set) var lastErrorMessage: String?

    private let service: any LaunchAtLoginService

    init(service: (any LaunchAtLoginService)? = nil) {
        let resolved = service ?? SystemLaunchAtLoginService()
        self.service = resolved
        self.isEnabled = resolved.isEnabled
    }

    func refresh() {
        isEnabled = service.isEnabled
    }

    func setEnabled(_ enabled: Bool) {
        guard enabled != isEnabled else { return }
        do {
            if enabled {
                try service.register()
            } else {
                try service.unregister()
            }
            lastErrorMessage = nil
        } catch {
            lastErrorMessage = error.localizedDescription
        }
        isEnabled = service.isEnabled
    }
}
