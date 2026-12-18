import Foundation

struct ChatRequest: Encodable {
    struct Message: Encodable {
        let role: String
        let content: String
    }

    let model: String
    let messages: [Message]
    let temperature = 0.0
    let max_tokens = 1_024
    let stream = false
    private let response_format: ResponseFormat

    init(model: String, messages: [Message], direct: Bool) {
        self.model = model
        self.messages = messages
        response_format = ResponseFormat(json_schema: .init(schema: .init(direct: direct)))
    }
}

struct ResponseFormat: Encodable {
    struct Definition: Encodable {
        struct Schema: Encodable {
            struct Property: Encodable {
                let type: String
                var items: [String: String]? = nil
                var maxLength: Int? = nil
                var maxItems: Int? = nil
            }

            let type = "object"
            let additionalProperties = false
            let required: [String]
            let properties: [String: Property]

            init(direct: Bool) {
                var fields: [String: Property] = [
                    "summary": .init(type: "string", maxLength: direct ? 360 : nil),
                    "title": .init(type: "string", maxLength: direct ? 120 : nil),
                    "facts": .init(type: "array", items: ["type": direct ? "integer" : "string"], maxItems: direct ? 3 : nil),
                    "evidencePage": .init(type: "integer"),
                ]
                if !direct { fields["evidenceQuote"] = .init(type: "string") }
                properties = fields
                required = fields.keys.sorted()
            }
        }

        let name = "document_analysis"
        let strict = true
        let schema: Schema
    }

    let type = "json_schema"
    let json_schema: Definition
}

struct ChatReply: Decodable {
    struct Choice: Decodable {
        struct Message: Decodable {
            let content: String?
        }

        let finish_reason: String
        let message: Message
    }

    let choices: [Choice]
}
