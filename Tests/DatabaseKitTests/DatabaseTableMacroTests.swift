//
//  DatabaseTableMacroTests.swift
//  DatabaseKitTests
//

import SwiftSyntaxMacros
import SwiftSyntaxMacrosTestSupport
import XCTest

@testable import DatabaseKitMacros

private let testMacros: [String: Macro.Type] = [
    "DatabaseTable": DatabaseTableMacro.self,
    "PrimaryKey": PrimaryKeyMacro.self,
    "Column": ColumnMacro.self,
    "Ignore": IgnoreMacro.self,
]

final class DatabaseTableMacroTests: XCTestCase {

    func test_basic_struct() {
        assertMacroExpansion(
            #"""
            @DatabaseTable("message")
            struct Message {
                @PrimaryKey var id: String
                @Column var body: String
                @Column var createDate: Date
                @Column var read: Bool
            }
            """#,
            expandedSource: """
            struct Message {
                var id: String
                var body: String
                var createDate: Date
                var read: Bool

                static let databaseTableName = "message"

                enum Columns {
                    static let id = Column("id")
                    static let body = Column("body")
                    static let createDate = Column("createDate")
                    static let read = Column("read")
                }

                static let tableSchema = TableSchema(
                    tableName: "message",
                    primaryKey: "id",
                    columns: [
                        ColumnSchema(name: "id", sqlType: .text, isOptional: false, isIndexed: false),
                            ColumnSchema(name: "body", sqlType: .text, isOptional: false, isIndexed: false),
                            ColumnSchema(name: "createDate", sqlType: .datetime, isOptional: false, isIndexed: false),
                            ColumnSchema(name: "read", sqlType: .boolean, isOptional: false, isIndexed: false)
                    ]
                )

                static func createTable(_ db: Database) throws {
                    try db.create(table: "message") { t in
                        t.primaryKey("id", .text)
                        t.column("body", .text).notNull()
                        t.column("createDate", .datetime).notNull()
                        t.column("read", .boolean).notNull()
                    }
                }
            }

            extension Message: GRDB.FetchableRecord, GRDB.PersistableRecord, GRDB.TableRecord, DatabaseKit.DatabaseRegistrable {
            }
            """,
            macros: testMacros
        )
    }

    func test_optional_field_no_notNull() {
        assertMacroExpansion(
            #"""
            @DatabaseTable("t")
            struct Row {
                @PrimaryKey var id: String
                @Column var body: String?
            }
            """#,
            expandedSource: """
            struct Row {
                var id: String
                var body: String?

                static let databaseTableName = "t"

                enum Columns {
                    static let id = Column("id")
                    static let body = Column("body")
                }

                static let tableSchema = TableSchema(
                    tableName: "t",
                    primaryKey: "id",
                    columns: [
                        ColumnSchema(name: "id", sqlType: .text, isOptional: false, isIndexed: false),
                            ColumnSchema(name: "body", sqlType: .text, isOptional: true, isIndexed: false)
                    ]
                )

                static func createTable(_ db: Database) throws {
                    try db.create(table: "t") { t in
                        t.primaryKey("id", .text)
                        t.column("body", .text)
                    }
                }
            }

            extension Row: GRDB.FetchableRecord, GRDB.PersistableRecord, GRDB.TableRecord, DatabaseKit.DatabaseRegistrable {
            }
            """,
            macros: testMacros
        )
    }

    func test_indexed_column_generates_index() {
        assertMacroExpansion(
            #"""
            @DatabaseTable("t")
            struct Row {
                @PrimaryKey var id: String
                @Column(indexed: true) var createDate: Date
            }
            """#,
            expandedSource: """
            struct Row {
                var id: String
                var createDate: Date

                static let databaseTableName = "t"

                enum Columns {
                    static let id = Column("id")
                    static let createDate = Column("createDate")
                }

                static let tableSchema = TableSchema(
                    tableName: "t",
                    primaryKey: "id",
                    columns: [
                        ColumnSchema(name: "id", sqlType: .text, isOptional: false, isIndexed: false),
                            ColumnSchema(name: "createDate", sqlType: .datetime, isOptional: false, isIndexed: true)
                    ]
                )

                static func createTable(_ db: Database) throws {
                    try db.create(table: "t") { t in
                        t.primaryKey("id", .text)
                        t.column("createDate", .datetime).notNull()
                    }
                    try db.create(index: "idx_t_createDate", on: "t", columns: ["createDate"])
                }
            }

            extension Row: GRDB.FetchableRecord, GRDB.PersistableRecord, GRDB.TableRecord, DatabaseKit.DatabaseRegistrable {
            }
            """,
            macros: testMacros
        )
    }

    func test_explicit_sql_type_for_enum() {
        assertMacroExpansion(
            #"""
            @DatabaseTable("t")
            struct Row {
                @PrimaryKey var id: String
                @Column(.integer) var status: Status
            }
            """#,
            expandedSource: """
            struct Row {
                var id: String
                var status: Status

                static let databaseTableName = "t"

                enum Columns {
                    static let id = Column("id")
                    static let status = Column("status")
                }

                static let tableSchema = TableSchema(
                    tableName: "t",
                    primaryKey: "id",
                    columns: [
                        ColumnSchema(name: "id", sqlType: .text, isOptional: false, isIndexed: false),
                            ColumnSchema(name: "status", sqlType: .integer, isOptional: false, isIndexed: false)
                    ]
                )

                static func createTable(_ db: Database) throws {
                    try db.create(table: "t") { t in
                        t.primaryKey("id", .text)
                        t.column("status", .integer).notNull()
                    }
                }
            }

            extension Row: GRDB.FetchableRecord, GRDB.PersistableRecord, GRDB.TableRecord, DatabaseKit.DatabaseRegistrable {
            }
            """,
            macros: testMacros
        )
    }

    func test_column_name_mapping_generates_coding_keys() {
        assertMacroExpansion(
            #"""
            @DatabaseTable("t")
            struct Row {
                @PrimaryKey var id: String
                @Column("read_at") var readAt: Date?
            }
            """#,
            expandedSource: """
            struct Row {
                var id: String
                var readAt: Date?

                static let databaseTableName = "t"

                enum CodingKeys: String, CodingKey {
                    case id
                    case readAt = "read_at"
                }

                enum Columns {
                    static let id = Column(CodingKeys.id)
                    static let readAt = Column(CodingKeys.readAt)
                }

                static let tableSchema = TableSchema(
                    tableName: "t",
                    primaryKey: "id",
                    columns: [
                        ColumnSchema(name: "id", sqlType: .text, isOptional: false, isIndexed: false),
                            ColumnSchema(name: "read_at", sqlType: .datetime, isOptional: true, isIndexed: false)
                    ]
                )

                static func createTable(_ db: Database) throws {
                    try db.create(table: "t") { t in
                        t.primaryKey("id", .text)
                        t.column("read_at", .datetime)
                    }
                }
            }

            extension Row: GRDB.FetchableRecord, GRDB.PersistableRecord, GRDB.TableRecord, DatabaseKit.DatabaseRegistrable {
            }
            """,
            macros: testMacros
        )
    }

    func test_ignore_skips_field() {
        assertMacroExpansion(
            #"""
            @DatabaseTable("t")
            struct Row {
                @PrimaryKey var id: String
                @Column var body: String
                @Ignore var cache: String
            }
            """#,
            expandedSource: """
            struct Row {
                var id: String
                var body: String
                var cache: String

                static let databaseTableName = "t"

                enum Columns {
                    static let id = Column("id")
                    static let body = Column("body")
                }

                static let tableSchema = TableSchema(
                    tableName: "t",
                    primaryKey: "id",
                    columns: [
                        ColumnSchema(name: "id", sqlType: .text, isOptional: false, isIndexed: false),
                            ColumnSchema(name: "body", sqlType: .text, isOptional: false, isIndexed: false)
                    ]
                )

                static func createTable(_ db: Database) throws {
                    try db.create(table: "t") { t in
                        t.primaryKey("id", .text)
                        t.column("body", .text).notNull()
                    }
                }
            }

            extension Row: GRDB.FetchableRecord, GRDB.PersistableRecord, GRDB.TableRecord, DatabaseKit.DatabaseRegistrable {
            }
            """,
            macros: testMacros
        )
    }
}
