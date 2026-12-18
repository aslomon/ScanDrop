import Foundation
import SQLite3

enum SearchIndexError: Error {
    case sqlite(Int32)
    case invalidDocument
    case invalidVectors
}

enum SearchBinding {
    case text(String)
    case integer(Int64)
    case blob(Data?)
}

final class SearchDatabase {
    private let connection: OpaquePointer

    init(url: URL, readOnly: Bool) throws {
        var handle: OpaquePointer?
        let flags = readOnly ? SQLITE_OPEN_READONLY : SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE
        let status = sqlite3_open_v2(url.path, &handle, flags | SQLITE_OPEN_PRIVATECACHE, nil)
        guard status == SQLITE_OK, let handle else {
            sqlite3_close(handle)
            throw SearchIndexError.sqlite(status)
        }
        connection = handle
        sqlite3_busy_timeout(connection, 2_000)
    }

    deinit { sqlite3_close(connection) }

    func execute(_ sql: String) throws {
        try check(sqlite3_exec(connection, sql, nil, nil, nil), expected: SQLITE_OK)
    }

    func statement(_ sql: String) throws -> SearchStatement {
        var handle: OpaquePointer?
        let status = sqlite3_prepare_v2(connection, sql, -1, &handle, nil)
        guard status == SQLITE_OK, let handle else {
            sqlite3_finalize(handle)
            throw SearchIndexError.sqlite(status)
        }
        return SearchStatement(handle)
    }

    func transaction<Value>(writing: Bool = true, _ work: () throws -> Value) throws -> Value {
        try execute(writing ? "BEGIN IMMEDIATE" : "BEGIN")
        do {
            let value = try work()
            try execute("COMMIT")
            return value
        } catch {
            if sqlite3_get_autocommit(connection) == 0 { try? execute("ROLLBACK") }
            throw error
        }
    }

    var lastRowID: Int64 { sqlite3_last_insert_rowid(connection) }
}

final class SearchStatement {
    private let handle: OpaquePointer
    private let copyValue = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

    init(_ handle: OpaquePointer) { self.handle = handle }
    deinit { sqlite3_finalize(handle) }

    func bind(_ bindings: [SearchBinding]) throws {
        try check(sqlite3_reset(handle), expected: SQLITE_OK)
        try check(sqlite3_clear_bindings(handle), expected: SQLITE_OK)
        for (offset, binding) in bindings.enumerated() {
            try bind(binding, at: Int32(offset + 1))
        }
    }

    private func bind(_ binding: SearchBinding, at index: Int32) throws {
        let status: Int32
        switch binding {
        case .text(let value):
            status = value.utf8CString.withUnsafeBufferPointer {
                sqlite3_bind_text64(handle, index, $0.baseAddress, UInt64($0.count - 1), copyValue, UInt8(SQLITE_UTF8))
            }
        case .integer(let value):
            status = sqlite3_bind_int64(handle, index, value)
        case .blob(let value):
            if let value {
                status = value.withUnsafeBytes {
                    sqlite3_bind_blob64(handle, index, $0.baseAddress, UInt64($0.count), copyValue)
                }
            } else {
                status = sqlite3_bind_null(handle, index)
            }
        }
        try check(status, expected: SQLITE_OK)
    }

    func next() throws -> Bool {
        let status = sqlite3_step(handle)
        if status == SQLITE_ROW { return true }
        try check(status, expected: SQLITE_DONE)
        return false
    }

    func write(_ bindings: [SearchBinding]) throws {
        try bind(bindings)
        try check(sqlite3_step(handle), expected: SQLITE_DONE)
    }

    func text(_ index: Int32) -> String {
        guard let bytes = sqlite3_column_text(handle, index) else { return "" }
        let count = Int(sqlite3_column_bytes(handle, index))
        return String(decoding: UnsafeBufferPointer(start: bytes, count: count), as: UTF8.self)
    }

    func integer(_ index: Int32) -> Int { Int(sqlite3_column_int64(handle, index)) }

    func blob(_ index: Int32) -> Data? {
        guard let bytes = sqlite3_column_blob(handle, index) else { return nil }
        return Data(bytes: bytes, count: Int(sqlite3_column_bytes(handle, index)))
    }
}

private func check(_ actual: Int32, expected: Int32) throws {
    guard actual == expected else { throw SearchIndexError.sqlite(actual) }
}
