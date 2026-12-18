import AppKit
import Foundation
import PDFKit

public struct GraniteVision {
    /// Extracts review suggestions from a single one-based page of a local PDF.
    public static func extract(pdf: URL, page: Int) async throws -> [String: String] {
        try Task.checkCancellation()
        let image = try render(pdf: pdf, page: page)
        try Task.checkCancellation()

        let schema = Schema()
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let descriptions = schema.properties.mapValues { ["type": "string", "description": $0.description] }
        let serializedSchema = String(decoding: try encoder.encode(PromptSchema(properties: descriptions)), as: UTF8.self)
        let prompt = """
            Extract structured data from this document.
            Return a JSON object matching this schema:

            \(serializedSchema)
            Return null for fields you cannot find.
            Return only valid JSON with the values copied from the page. Omit the schema.
            """
        let reply: ChatReply = try await LocalDirectRuntime.shared.run(.graniteVision) { transport, modelID in
            let request = Request(model: modelID, image: image, prompt: prompt, schema: schema)
            return try await transport.post("/v1/chat/completions", body: request, limit: 16_384)
        }
        try Task.checkCancellation()
        return try validate(reply, schema: schema)
    }

    private static func render(pdf: URL, page: Int) throws -> String {
        guard pdf.isFileURL,
            let resource = try? pdf.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
            resource.isRegularFile == true, let size = resource.fileSize, (1...1_073_741_824).contains(size)
        else { throw PDFEngineError.invalidDocument }
        return try autoreleasepool {
            guard let document = PDFDocument(url: pdf) else { throw PDFEngineError.invalidDocument }
            guard !document.isEncrypted, !document.isLocked else { throw PDFEngineError.encryptedDocument }
            guard (1...1_000).contains(document.pageCount) else { throw PDFEngineError.pageLimit }
            guard page > 0, page <= document.pageCount, let source = document.page(at: page - 1)?.pageRef else {
                throw PDFEngineError.invalidPage(page)
            }

            let image = try PDFPageGeometry(page: source, index: page).raster(mode: .documents)
            let bitmap = NSBitmapImageRep(cgImage: image)
            guard let png = bitmap.representation(using: .png, properties: [:]), png.count <= 40 * 1_048_576 else {
                throw RenderError.unavailable
            }
            return "data:image/png;base64,\(png.base64EncodedString())"
        }
    }

    private static func validate(_ reply: ChatReply, schema: Schema) throws -> [String: String] {
        guard reply.choices.count == 1, let choice = reply.choices.first, choice.finish_reason == "stop",
            let content = choice.message.content, content.utf8.count <= 8_192,
            let fields = try? JSONDecoder().decode([String: String?].self, from: Data(content.utf8)),
            fields.keys.allSatisfy({ schema.properties[$0] != nil })
        else { throw LocalAIError.invalidReply }

        var suggestions: [String: String] = [:]
        for (key, value) in fields {
            guard let value, let property = schema.properties[key],
                let suggestion = validatedValue(value, key: key, maximumLength: property.maxLength)
            else { continue }
            suggestions[key] = suggestion
        }
        return suggestions
    }

    private static func validatedValue(_ value: String, key: String, maximumLength: Int) -> String? {
        let cleaned = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty, cleaned.count <= maximumLength, cleaned.utf8.count <= 1_024,
            cleaned.rangeOfCharacter(from: .controlCharacters) == nil,
            cleaned.rangeOfCharacter(from: .newlines) == nil,
            cleaned.rangeOfCharacter(from: .alphanumerics) != nil,
            !["null", "none", "n/a", "unknown", "unbekannt", "inconnu", "未知"].contains(cleaned.lowercased())
        else { return nil }
        if key == "date" || key == "amount", !cleaned.contains(where: \.isNumber) { return nil }
        return cleaned
    }

    private enum RenderError: LocalizedError {
        case unavailable

        var errorDescription: String? {
            L("Das Seitenbild für die lokale KI konnte nicht erstellt werden oder ist zu groß.")
        }
    }

    private struct PromptSchema: Encodable {
        let type = "object"
        let properties: [String: [String: String]]
    }

    private struct Schema: Encodable, Sendable {
        let required: [String]
        init() {
            required = properties.keys.sorted()
        }

        struct Property: Encodable, Sendable {
            let type = ["string", "null"]
            let description: String
            let maxLength: Int
        }

        let type = "object"
        let additionalProperties = false
        let properties: [String: Property] = [
            "date": .init(
                description: "Date issued (Rechnungsdatum, Datum, date de facture), never the due date.", maxLength: 48),
            "sender": .init(
                description: "Name of the document issuer, seller or sender. Exclude postal addresses.", maxLength: 160),
            "recipient": .init(
                description: "Name of the recipient or customer (Rechnungsempfänger, destinataire).", maxLength: 160),
            "subject": .init(
                description: "Single subject line (Betreff, objet) without the label.", maxLength: 220),
            "documentNumber": .init(
                description: "Invoice or document ID (Rechnungsnummer, numéro de facture).", maxLength: 80),
            "amount": .init(
                description: "Final total amount including taxes, with the printed currency if present. Exclude subtotals.",
                maxLength: 64),
            "documentType": .init(
                description: "Printed document type, such as invoice, receipt or form, in its original language.", maxLength: 80),
        ]
    }

    private struct Request: Encodable {
        struct Message: Encodable {
            struct Part: Encodable {
                struct ImageURL: Encodable {
                    let url: String
                }

                let type: String
                var image_url: ImageURL? = nil
                var text: String? = nil
            }

            let role = "user"
            let content: [Part]
        }

        struct Format: Encodable {
            struct Definition: Encodable {
                let name = "document_fields"
                let schema: Schema
            }

            let type = "json_schema"
            let json_schema: Definition
        }

        let model: String
        let messages: [Message]
        let temperature = 0.0
        let max_tokens = 640
        let stream = false
        let response_format: Format

        init(model: String, image: String, prompt: String, schema: Schema) {
            self.model = model
            messages = [
                Message(content: [
                    .init(type: "image_url", image_url: .init(url: image)),
                    .init(type: "text", text: prompt),
                ])
            ]
            response_format = .init(json_schema: .init(schema: schema))
        }
    }
}
