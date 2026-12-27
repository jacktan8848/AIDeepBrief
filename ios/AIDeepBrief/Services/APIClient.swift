import Foundation

enum APIError: LocalizedError {
    case notConfigured
    case invalidURL
    case unauthorized
    case httpError(Int, String)
    case serverError(String)

    var errorDescription: String? {
        switch self {
        case .notConfigured:
            return "请先在「设置」中填写云服务器地址和访问 Token。"
        case .invalidURL:
            return "服务器地址格式无效，请检查是否包含 https://。"
        case .unauthorized:
            return "访问 Token 无效，请核对后重试。"
        case .httpError(let code, let detail):
            return "服务器返回错误 (\(code))：\(detail)"
        case .serverError(let msg):
            return msg
        }
    }
}

struct APIClient {
    let baseURL: String
    let token: String

    private var normalizedBase: String {
        baseURL.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
    }

    private func makeURL(path: String, queryItems: [URLQueryItem] = []) throws -> URL {
        guard !normalizedBase.isEmpty else { throw APIError.notConfigured }
        guard var components = URLComponents(string: normalizedBase + path) else {
            throw APIError.invalidURL
        }
        if !queryItems.isEmpty {
            components.queryItems = queryItems
        }
        guard let url = components.url else { throw APIError.invalidURL }
        return url
    }

    private func makeContentURL(relativePath: String) throws -> URL {
        guard !normalizedBase.isEmpty else { throw APIError.notConfigured }
        let cleaned = relativePath.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let encodedSegments = cleaned
            .split(separator: "/")
            .map { seg in
                String(seg).addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? String(seg)
            }
            .joined(separator: "/")
        guard let url = URL(string: "\(normalizedBase)/api/content/\(encodedSegments)") else {
            throw APIError.invalidURL
        }
        return url
    }

    private func makeRequest(url: URL, method: String = "GET", body: Data? = nil) throws -> URLRequest {
        guard !token.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw APIError.notConfigured
        }
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.timeoutInterval = 30
        req.setValue("Bearer \(token.trimmingCharacters(in: .whitespacesAndNewlines))", forHTTPHeaderField: "Authorization")
        if let body = body {
            req.httpBody = body
            req.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
        }
        return req
    }

    private func performJSON<T: Decodable>(_ req: URLRequest) async throws -> T {
        let (data, response) = try await URLSession.shared.data(for: req)
        try validateResponse(response, data: data)
        return try JSONDecoder().decode(T.self, from: data)
    }

    private func validateResponse(_ response: URLResponse, data: Data) throws {
        guard let http = response as? HTTPURLResponse else { return }
        if http.statusCode == 401 {
            throw APIError.unauthorized
        }
        if !(200...299).contains(http.statusCode) {
            let text = String(data: data, encoding: .utf8) ?? ""
            throw APIError.httpError(http.statusCode, String(text.prefix(200)))
        }
    }

    func verifyConnection() async throws -> AuthVerifyResponse {
        let url = try makeURL(path: "/api/auth/verify")
        let req = try makeRequest(url: url)
        return try await performJSON(req)
    }

    func fetchReports() async throws -> ReportsResponse {
        let url = try makeURL(path: "/api/reports")
        let req = try makeRequest(url: url)
        return try await performJSON(req)
    }

    func fetchRawContent(relativePath: String) async throws -> Data {
        let url = try makeContentURL(relativePath: relativePath)
        let req = try makeRequest(url: url)
        let (data, response) = try await URLSession.shared.data(for: req)
        try validateResponse(response, data: data)
        return data
    }

    func updateReportState(reportFile: String, isRead: Bool? = nil, isBookmarked: Bool? = nil) async throws -> ReportStateResponse {
        struct Body: Encodable {
            let reportFile: String
            let isRead: Bool?
            let isBookmarked: Bool?
        }
        let url = try makeURL(path: "/api/reports/state")
        let data = try JSONEncoder().encode(Body(reportFile: reportFile, isRead: isRead, isBookmarked: isBookmarked))
        let req = try makeRequest(url: url, method: "PUT", body: data)
        return try await performJSON(req)
    }

    func fetchNotes(reportFile: String? = nil) async throws -> [NoteItem] {
        let items = reportFile.map { [URLQueryItem(name: "reportFile", value: $0)] } ?? []
        let url = try makeURL(path: "/api/notes", queryItems: items)
        let req = try makeRequest(url: url)
        let res: NotesResponse = try await performJSON(req)
        return res.notes
    }

    func createNote(reportFile: String, quote: String, note: String, sectionTitle: String = "") async throws -> NoteItem {
        struct Body: Encodable {
            let reportFile: String
            let quote: String
            let note: String
            let sectionTitle: String
        }
        let url = try makeURL(path: "/api/notes")
        let data = try JSONEncoder().encode(Body(reportFile: reportFile, quote: quote, note: note, sectionTitle: sectionTitle))
        let req = try makeRequest(url: url, method: "POST", body: data)
        let res: NoteSingleResponse = try await performJSON(req)
        return res.note
    }

    func deleteNote(id: String) async throws {
        let url = try makeURL(path: "/api/notes/\(id)")
        let req = try makeRequest(url: url, method: "DELETE")
        let (data, response) = try await URLSession.shared.data(for: req)
        try validateResponse(response, data: data)
    }

    func fetchDiscussions(reportFile: String? = nil) async throws -> [DiscussionSummary] {
        let items = reportFile.map { [URLQueryItem(name: "reportFile", value: $0)] } ?? []
        let url = try makeURL(path: "/api/discussions", queryItems: items)
        let req = try makeRequest(url: url)
        let res: DiscussionsResponse = try await performJSON(req)
        return res.discussions
    }

    func fetchDiscussion(id: String) async throws -> DiscussionDetail {
        let url = try makeURL(path: "/api/discussions/\(id)")
        let req = try makeRequest(url: url)
        let res: DiscussionSingleResponse = try await performJSON(req)
        return res.discussion
    }

    func createDiscussion(context: DiscussContext) async throws -> DiscussionDetail {
        struct Body: Encodable {
            let reportFile: String
            let reportDate: String
            let reportTitle: String
            let sectionTitle: String
            let sectionSummary: String
        }
        let url = try makeURL(path: "/api/discussions")
        let data = try JSONEncoder().encode(
            Body(
                reportFile: context.reportFile,
                reportDate: context.reportDate,
                reportTitle: context.reportTitle,
                sectionTitle: context.sectionTitle,
                sectionSummary: context.sectionSummary
            )
        )
        let req = try makeRequest(url: url, method: "POST", body: data)
        let res: DiscussionSingleResponse = try await performJSON(req)
        return res.discussion
    }

    func deleteDiscussion(id: String) async throws {
        let url = try makeURL(path: "/api/discussions/\(id)")
        let req = try makeRequest(url: url, method: "DELETE")
        let (data, response) = try await URLSession.shared.data(for: req)
        try validateResponse(response, data: data)
    }

    func streamDiscussionMessage(discussionId: String, content: String) -> AsyncThrowingStream<String, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    struct Body: Encodable { let content: String }
                    let url = try makeURL(path: "/api/discussions/\(discussionId)/messages/stream")
                    let bodyData = try JSONEncoder().encode(Body(content: content))
                    var req = try makeRequest(url: url, method: "POST", body: bodyData)
                    req.timeoutInterval = 180
                    req.setValue("text/event-stream", forHTTPHeaderField: "Accept")

                    let (bytes, response) = try await URLSession.shared.bytes(for: req)
                    if let http = response as? HTTPURLResponse {
                        if http.statusCode == 401 {
                            throw APIError.unauthorized
                        }
                        if !(200...299).contains(http.statusCode) {
                            throw APIError.httpError(http.statusCode, "流式对话请求失败")
                        }
                    }

                    let decoder = JSONDecoder()
                    for try await line in bytes.lines {
                        if Task.isCancelled { break }
                        guard line.hasPrefix("data:") else { continue }
                        let rawJSON = String(line.dropFirst(5)).trimmingCharacters(in: .whitespaces)
                        guard !rawJSON.isEmpty, let data = rawJSON.data(using: .utf8) else { continue }
                        guard let event = try? decoder.decode(StreamChunkEvent.self, from: data) else { continue }
                        switch event.type {
                        case "delta":
                            if let text = event.content, !text.isEmpty {
                                continuation.yield(text)
                            }
                        case "error":
                            throw APIError.serverError(event.error ?? "AI 生成失败")
                        case "done":
                            continuation.finish()
                            return
                        default:
                            break
                        }
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in
                task.cancel()
            }
        }
    }
}
