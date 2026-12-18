import FoundationModels
import Foundation

@MainActor
enum AIProviderFactory {
    /// `guardrails` reaches only the on-device model, the one route that filters locally.
    static func make(
        selection: AIModelSelection,
        settings: AISettingsStore,
        subscription: ChatGPTSubscriptionManager,
        installedAI: InstalledAIManager,
        keyStore: KeychainSecretStore = .aiAPIKeys,
        guardrails: SystemLanguageModel.Guardrails = .default,
        toolServers: AIToolServerSession? = nil,
        toolSession: AIToolSession? = nil
    ) throws -> any AIProvider {
        switch selection {
        case .appleIntelligence:
            guard settings.isRouteEnabled(.appleIntelligence) else {
                throw AIProviderError.unavailable(
                    String(localized: "Apple Intelligence is disabled in AI Settings."))
            }
            if let message = AppleIntelligenceProvider.status().message {
                throw AIProviderError.unavailable(message)
            }
            return AppleIntelligenceProvider(guardrails: guardrails)
        case .codex(let model, let effort):
            guard settings.enabledInstalledProviders.contains(.codex) else {
                throw AIProviderError.unavailable(String(localized: "Codex is disabled in AI Settings."))
            }
            return CodexInstalledProvider(
                turns: subscription.turns, model: model, effort: effort,
                toolServers: toolServers)
        case .claude(let model, let effort):
            guard settings.enabledInstalledProviders.contains(.claude) else {
                throw AIProviderError.unavailable(String(localized: "Claude is disabled in AI Settings."))
            }
            return try installedAI.provider(
                kind: .claude, model: model, effort: effort, toolServers: toolServers)
        case .grok(let model, let effort):
            guard settings.enabledInstalledProviders.contains(.grok) else {
                throw AIProviderError.unavailable(String(localized: "Grok is disabled in AI Settings."))
            }
            return try installedAI.provider(kind: .grok, model: model, effort: effort)
        case .openCode(let model, let effort):
            guard settings.enabledInstalledProviders.contains(.openCode) else {
                throw AIProviderError.unavailable(String(localized: "OpenCode is disabled in AI Settings."))
            }
            return try installedAI.provider(
                kind: .openCode, model: model, effort: effort, toolSession: toolSession)
        case .cursor(let model, let effort):
            guard settings.enabledInstalledProviders.contains(.cursor) else {
                throw AIProviderError.unavailable(String(localized: "Cursor is disabled in AI Settings."))
            }
            return try installedAI.provider(kind: .cursor, model: model, effort: effort)
        case .api(let connectionID, let model, let savedEffort):
            guard let connection = settings.connection(id: connectionID) else {
                throw AIProviderError.unavailable(String(localized: "Choose an API connection in Settings."))
            }
            guard settings.isRouteEnabled(.api(connectionID)) else {
                throw AIProviderError.unavailable(
                    String(localized: "\(connection.title) is disabled in AI Settings."))
            }
            let baseURL: URL
            do {
                baseURL = try AIEndpointPolicy.validate(connection.baseURL)
            } catch let error as AIEndpointPolicy.ValidationError {
                throw AIProviderError.unavailable(error.localizedDescription)
            }
            let key: String
            do {
                key = try keyStore.secret(for: connection.id.uuidString) ?? ""
            } catch {
                throw AIProviderError.unavailable(
                    String(localized: "The API key could not be read from Keychain."))
            }
            let headers: [String: String]
            do {
                headers = try KeychainSecretStore.aiRequestHeaders.values(for: connection.id.uuidString)
            } catch {
                throw AIProviderError.unavailable(
                    String(localized: "The request headers could not be read from Keychain."))
            }
            guard AIEndpointPolicy.isLoopback(connection.baseURL) || !key.isEmpty || !headers.isEmpty
            else {
                throw AIProviderError.unavailable(String(localized: "Add an API key in Settings."))
            }
            let effort = connection.offeredEffort(savedEffort, for: model)
            return HTTPAIProvider(
                configuration: AIHTTPConfiguration(
                    provider: connection.provider, baseURL: baseURL, model: model, effort: effort,
                    disablesThinking: effort == AIConnection.ReasoningOptions.noEffort
                        && connection.takesThinkingField,
                    maxOutputTokens: connection.outputLimits?[model], headers: headers),
                apiKey: key)
        }
    }
}
