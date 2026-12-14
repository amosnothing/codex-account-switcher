import Foundation

#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

public protocol ModelListFetching: Sendable {
    func fetchModels(domain: String, key: String) async throws -> [String]
}

/// Whether an upstream actually speaks the Responses wire format. Codex no longer
/// supports `wire_api = "chat"`, so a direct connection is only possible when the
/// provider exposes `/responses`. A transport failure is reported as unknown so a
/// transient network problem never blocks a switch by itself.
public enum ResponsesEndpointSupport: Equatable, Sendable {
    case supported
    case unsupported
    case unknown
}

public protocol ResponsesCapabilityChecking: Sendable {
    func responsesSupport(domain: String, key: String) async -> ResponsesEndpointSupport
}

public extension ModelListFetching {
    /// Clients without a capability probe (for example test fixtures) stay compatible.
    func responsesSupport(domain: String, key: String) async -> ResponsesEndpointSupport {
        await (self as? ResponsesCapabilityChecking)?.responsesSupport(domain: domain, key: key) ?? .unknown
    }
}

public extension ModelListFetching {
    func fetchModelCatalog(domain: String, key: String) async throws -> [RoutedModel] {
        try await fetchModels(domain: domain, key: key).map { RoutedModel(id: $0) }
    }

    func fetchDetailedModelCatalog(domain: String, key: String) async throws -> [RoutedModel] {
        try await fetchModelCatalog(domain: domain, key: key)
    }

    /// Fetch with a manually entered model as fallback for services that expose
    /// no usable model list. Authentication and cancellation always propagate:
    /// a typed model cannot fix a rejected key or an aborted operation.
    func fetchModels(domain: String, key: String, fallbackModelID: String?) async throws -> [String] {
        try await fetchDetailedModelCatalog(domain: domain, key: key, fallbackModelID: fallbackModelID).map(\.id)
    }

    func fetchDetailedModelCatalog(domain: String, key: String, fallbackModelID: String?) async throws -> [RoutedModel] {
        do {
            return try await fetchDetailedModelCatalog(domain: domain, key: key)
        } catch is CancellationError {
            throw CancellationError()
        } catch let error as ModelListError where error == .authentication {
            throw error
        } catch {
            if Task.isCancelled { throw CancellationError() }
            let fallback = fallbackModelID?.trimmingCharacters(in: .whitespacesAndNewlines)
            guard let fallback, ManualAPIConfiguration.validModelID(fallback) else { throw error }
            return [RoutedModel(id: fallback)]
        }
    }
}

public enum ModelListError: Error, Equatable, Sendable, LocalizedError {
    case invalidInput
    case authentication
    case endpointUnavailable
    case empty
    case invalidResponse
    case responseTooLarge
    case redirected
    case timedOut
    case requestFailed
    case httpStatus(Int)

    public var messageKey: String {
        switch self {
        case .invalidInput: "models_invalid_input"
        case .authentication: "models_authentication"
        case .endpointUnavailable: "models_endpoint_unavailable"
        case .empty: "models_empty"
        case .invalidResponse: "models_invalid_response"
        case .responseTooLarge: "models_response_too_large"
        case .redirected: "models_redirected"
        case .timedOut: "models_timed_out"
        case .requestFailed: "models_request_failed"
        case .httpStatus: "models_http_status"
        }
    }

    public func message(language: AppLanguage) -> String {
        let text = L10n.string(messageKey, language: language)
        if case .httpStatus(let code) = self { return text.replacingOccurrences(of: "%@", with: String(code)) }
        return text
    }

    public var errorDescription: String? { message(language: .english) }
}

public struct ModelListClient: ModelListFetching, ResponsesCapabilityChecking {
    public typealias Transport = @Sendable (URLRequest) async throws -> (Data, HTTPURLResponse)
    private let transport: Transport
    private static let maximumResponseBytes = 1_048_576

    public init() {
        transport = { request in try await BoundedSubscriptionRequest.perform(request) }
    }

    public init(transport: @escaping Transport) { self.transport = transport }

    public func responsesSupport(domain: String, key: String) async -> ResponsesEndpointSupport {
        guard let input = try? ManualAPIConfiguration(name: "Probe", domain: domain, key: key),
            let url = URL(
                string: input.baseURL.trimmingCharacters(in: CharacterSet(charactersIn: "/")) + "/responses")
        else { return .unknown }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 4)
        request.httpMethod = "POST"
        request.setValue("Bearer \(input.key)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        // An intentionally invalid body makes a real Responses endpoint reject the
        // request before any inference, while still proving that the path exists.
        request.httpBody = Data("{}".utf8)
        do {
            let (_, response) = try await transport(request)
            switch response.statusCode {
            case 404, 405: return .unsupported
            case 200..<600: return .supported
            default: return .unknown
            }
        } catch {
            return .unknown
        }
    }

    public func fetchModels(domain: String, key: String) async throws -> [String] {
        try await fetchDetailedModelCatalog(domain: domain, key: key).map(\.id)
    }

    public func fetchModelCatalog(domain: String, key: String) async throws -> [RoutedModel] {
        try await fetchDetailedModelCatalog(domain: domain, key: key)
    }

    public func fetchDetailedModelCatalog(domain: String, key: String) async throws -> [RoutedModel] {
        let input: ManualAPIConfiguration
        do { input = try ManualAPIConfiguration(name: "Models", domain: domain, key: key) } catch {
            throw ModelListError.invalidInput
        }
        for url in try Self.candidateURLs(baseURL: input.baseURL) {
            try Task.checkCancellation()
            var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
            request.httpMethod = "GET"
            request.setValue("Bearer \(input.key)", forHTTPHeaderField: "Authorization")
            request.setValue("application/json", forHTTPHeaderField: "Accept")
            request.setValue("codex-account-switcher/\(SwitcherVersion.current)", forHTTPHeaderField: "User-Agent")
            let data: Data
            let response: HTTPURLResponse
            do {
                (data, response) = try await transport(request)
                try Task.checkCancellation()
            } catch is CancellationError {
                throw CancellationError()
            } catch let error as LiveSubscriptionError {
                switch error {
                case .redirected: throw ModelListError.redirected
                case .responseTooLarge: throw ModelListError.responseTooLarge
                default: throw ModelListError.requestFailed
                }
            } catch let error as URLError {
                if Task.isCancelled || error.code == .cancelled { throw CancellationError() }
                throw error.code == .timedOut ? ModelListError.timedOut : ModelListError.requestFailed
            } catch {
                if Task.isCancelled { throw CancellationError() }
                // Server/transport diagnostics can contain credentials. Return controlled errors only.
                throw ModelListError.requestFailed
            }
            guard response.url == url else { throw ModelListError.redirected }
            switch response.statusCode {
            case 200..<300: break
            case 404, 405: continue
            case 401, 403: throw ModelListError.authentication
            case 300..<400: throw ModelListError.redirected
            default: throw ModelListError.httpStatus(response.statusCode)
            }
            guard data.count <= Self.maximumResponseBytes else { throw ModelListError.responseTooLarge }
            return try Self.decodeModelCatalog(data)
        }
        throw ModelListError.endpointUnavailable
    }

    /// Matches cc-switch's OpenAI-compatible base-URL candidate order. Only 404/405 try the next URL.
    static func candidateURLs(baseURL: String) throws -> [URL] {
        let base = baseURL.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let segment = base.split(separator: "/").last.map(String.init) ?? ""
        let version =
            segment.hasPrefix("v") && segment.count > 1 && segment.dropFirst().utf8.allSatisfy { $0 >= 48 && $0 <= 57 }
        var candidates = version ? [base + "/models"] : [base + "/v1/models"]
        if version && segment != "v1" { candidates.append(base + "/v1/models") }
        let suffixes = [
            "/api/claudecode", "/api/anthropic", "/apps/anthropic", "/api/coding",
            "/claudecode", "/anthropic", "/step_plan", "/coding", "/claude",
        ]
        if let suffix = suffixes.first(where: { base.hasSuffix($0) }) {
            let root = String(base.dropLast(suffix.count))
            candidates += [root + "/v1/models", root + "/models"]
            if suffix == "/apps/anthropic" { candidates.append(root + "/compatible-mode/v1/models") }
        }
        var urls: [URL] = []
        for candidate in candidates {
            guard let url = URL(string: candidate), let host = url.host, !host.isEmpty else {
                throw ModelListError.invalidInput
            }
            if !urls.contains(url) { urls.append(url) }
        }
        return urls
    }

    private static func decodeModelCatalog(_ data: Data) throws -> [RoutedModel] {
        let object: [String: Any]
        do {
            guard let decoded = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                throw ModelListError.invalidResponse
            }
            object = decoded
        } catch { throw ModelListError.invalidResponse }
        let entries: [Any]
        if let dataEntries = object["data"] as? [Any] {
            entries = dataEntries
        } else if let modelEntries = object["models"] as? [Any] {
            entries = modelEntries
        } else {
            throw ModelListError.invalidResponse
        }
        var seen = Set<String>()
        let models: [RoutedModel] = entries.compactMap { rawEntry in
            guard let entry = rawEntry as? [String: Any] else { return nil }
            let identifier: String?
            if object["data"] != nil {
                identifier = entry["id"] as? String
            } else if let slug = entry["slug"] as? String, ManualAPIConfiguration.validModelID(slug) {
                identifier = slug
            } else if let id = entry["id"] as? String, ManualAPIConfiguration.validModelID(id) {
                identifier = id
            } else if let name = entry["name"] as? String, name.hasPrefix("models/") {
                identifier = String(name.dropFirst(7))
            } else {
                identifier = nil
            }
            guard let identifier, ManualAPIConfiguration.validModelID(identifier), seen.insert(identifier).inserted else {
                return nil
            }
            let rawLevels = entry["supported_reasoning_levels"] as? [Any]
                ?? entry["supportedReasoningLevels"] as? [Any]
                ?? []
            var seenLevels = Set<ReasoningEffort>()
            let levels = rawLevels.compactMap { raw -> ReasoningEffort? in
                guard let name = raw as? String, let level = ReasoningEffort(rawValue: name),
                      seenLevels.insert(level).inserted else { return nil }
                return level
            }
            return RoutedModel(id: identifier, reasoningLevels: levels)
        }
        guard !models.isEmpty else { throw ModelListError.empty }
        return models
    }
}
