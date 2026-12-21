import Foundation

enum HubAPIError: LocalizedError {
    case invalidURL
    case unauthorized
    case serverError(String)

    var errorDescription: String? {
        switch self {
        case .invalidURL: return "Địa chỉ máy chủ không hợp lệ."
        case .unauthorized: return "Cần nhập mã PIN để mở khóa."
        case .serverError(let msg): return msg
        }
    }
}

final class HubAPIClient {
    private let session: URLSession
    private let decoder: JSONDecoder

    var baseURLString: String {
        didSet {
            let trimmed = baseURLString.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed != baseURLString {
                baseURLString = trimmed
            }
        }
    }

    init(baseURLString: String = "https://home.namhung.site") {
        self.baseURLString = baseURLString
        let config = URLSessionConfiguration.default
        config.httpCookieAcceptPolicy = .always
        config.httpShouldSetCookies = true
        config.httpCookieStorage = .shared
        config.timeoutIntervalForRequest = 15
        config.timeoutIntervalForResource = 30
        self.session = URLSession(configuration: config)
        self.decoder = JSONDecoder()
    }

    func url(for path: String) -> URL? {
        let base = baseURLString.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let normalizedPath = path.hasPrefix("/") ? path : "/\(path)"
        return URL(string: base + normalizedPath)
    }

    func get<T: Decodable>(_ path: String) async throws -> T {
        guard let url = url(for: path) else { throw HubAPIError.invalidURL }
        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        let (data, resp) = try await session.data(for: req)
        return try handleResponse(data: data, response: resp)
    }

    func post<T: Decodable>(_ path: String, body: [String: Any]? = nil) async throws -> T {
        guard let url = url(for: path) else { throw HubAPIError.invalidURL }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        if let body {
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try JSONSerialization.data(withJSONObject: body)
        }
        let (data, resp) = try await session.data(for: req)
        return try handleResponse(data: data, response: resp)
    }

    func delete<T: Decodable>(_ path: String) async throws -> T {
        guard let url = url(for: path) else { throw HubAPIError.invalidURL }
        var req = URLRequest(url: url)
        req.httpMethod = "DELETE"
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        let (data, resp) = try await session.data(for: req)
        return try handleResponse(data: data, response: resp)
    }

    func postBinary<T: Decodable>(_ path: String, data payload: Data, contentType: String) async throws -> T {
        guard let url = url(for: path) else { throw HubAPIError.invalidURL }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue(contentType, forHTTPHeaderField: "Content-Type")
        req.httpBody = payload
        let (data, resp) = try await session.data(for: req)
        return try handleResponse(data: data, response: resp)
    }

    func fetchData(_ path: String) async throws -> Data {
        guard let url = url(for: path) else { throw HubAPIError.invalidURL }
        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        let (data, resp) = try await session.data(for: req)
        if let http = resp as? HTTPURLResponse {
            if http.statusCode == 401 { throw HubAPIError.unauthorized }
            if http.statusCode >= 400 {
                throw HubAPIError.serverError("HTTP \(http.statusCode)")
            }
        }
        return data
    }

    private func handleResponse<T: Decodable>(data: Data, response: URLResponse) throws -> T {
        if let http = response as? HTTPURLResponse {
            if http.statusCode == 401 {
                throw HubAPIError.unauthorized
            }
            if http.statusCode >= 400 {
                if let errObj = try? decoder.decode(BasicActionResponse.self, from: data),
                   let msg = errObj.error ?? errObj.message, !msg.isEmpty {
                    throw HubAPIError.serverError(msg)
                }
                throw HubAPIError.serverError("Lỗi máy chủ (\(http.statusCode))")
            }
        }
        return try decoder.decode(T.self, from: data)
    }
}
