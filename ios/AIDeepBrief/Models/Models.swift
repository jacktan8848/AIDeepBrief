import Foundation

struct ReportItem: Identifiable, Codable, Hashable {
    var id: String { file }
    let issue: Int
    let date: String
    let title: String
    let dimension: String
    let tags: [String]
    let summary: String
    let file: String
    var isRead: Bool
    var isBookmarked: Bool
    var noteCount: Int
    var discussionCount: Int

    var issueLabel: String {
        String(format: "NO.%03d", issue)
    }
}

struct ReportsResponse: Codable {
    let dimensionsRotation: [String]
    let assetsVersion: String
    let reports: [ReportItem]
}

struct AuthVerifyResponse: Codable {
    let ok: Bool
    let aiConfigured: Bool
    let model: String
}

struct ReportStateResponse: Codable {
    let reportFile: String
    let isRead: Bool
    let isBookmarked: Bool
    let readAt: String?
    let updatedAt: String
}

struct NoteItem: Identifiable, Codable, Hashable {
    let id: String
    let reportFile: String
    let quote: String
    let note: String
    let sectionTitle: String
    let color: String
    let createdAt: String
    let updatedAt: String
}

struct NotesResponse: Codable {
    let notes: [NoteItem]
}

struct NoteSingleResponse: Codable {
    let note: NoteItem
}

struct ChatMessage: Identifiable, Codable, Hashable {
    let id: String
    let discussionId: String?
    let role: String
    var content: String
    let createdAt: String

    var isUser: Bool { role == "user" }
}

struct DiscussionSummary: Identifiable, Codable, Hashable {
    let id: String
    let reportFile: String
    let reportDate: String
    let reportTitle: String
    let sectionTitle: String
    let sectionSummary: String
    let title: String
    let messageCount: Int
    let createdAt: String
    let updatedAt: String
}

struct DiscussionDetail: Identifiable, Codable, Hashable {
    let id: String
    let reportFile: String
    let reportDate: String
    let reportTitle: String
    let sectionTitle: String
    let sectionSummary: String
    let title: String
    let messageCount: Int
    let createdAt: String
    let updatedAt: String
    var messages: [ChatMessage]
}

struct DiscussionsResponse: Codable {
    let discussions: [DiscussionSummary]
}

struct DiscussionSingleResponse: Codable {
    let discussion: DiscussionDetail
}

struct DiscussContext: Identifiable, Hashable {
    let id = UUID()
    let reportDate: String
    let reportTitle: String
    let reportFile: String
    let sectionTitle: String
    let sectionSummary: String
    let userQuestion: String
}

struct StreamChunkEvent: Codable {
    let type: String
    let content: String?
    let messageId: String?
    let error: String?
}
