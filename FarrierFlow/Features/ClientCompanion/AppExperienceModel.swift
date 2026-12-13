import Foundation
import Observation
import SwiftUI

nonisolated enum AppExperience: String, CaseIterable { case farrier, horseOwner }

@MainActor @Observable
final class AppExperienceModel {
    private let preferences: UserDefaults
    private(set) var role: AppExperience?
    init(preferences: UserDefaults) {
        self.preferences = preferences
        role = preferences.string(forKey: "app.experience").flatMap(AppExperience.init(rawValue:))
    }
    func resolve(hasBusiness: Bool) {
        if role == nil, hasBusiness { choose(.farrier) }
    }
    func choose(_ role: AppExperience) {
        self.role = role
        preferences.set(role.rawValue, forKey: "app.experience")
    }
}

private struct AppExperienceKey: EnvironmentKey { static let defaultValue: AppExperienceModel? = nil }
private struct ClientCompanionKey: EnvironmentKey { static let defaultValue: ClientCompanionModel? = nil }
extension EnvironmentValues {
    var appExperience: AppExperienceModel? {
        get { self[AppExperienceKey.self] } set { self[AppExperienceKey.self] = newValue }
    }
    var clientCompanion: ClientCompanionModel? {
        get { self[ClientCompanionKey.self] } set { self[ClientCompanionKey.self] = newValue }
    }
}
