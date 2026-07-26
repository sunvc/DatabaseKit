//
//  DatabaseTableMacro.swift
//  DatabaseKitMacros
//
//  @DatabaseTable("name") 的主体实现。
//
//  展开分两步：
//    1. ExtensionMacro：加 conformance `Codable, FetchableRecord, PersistableRecord, TableRecord`
//    2. MemberMacro：生成表名常量 / Columns / CodingKeys（若需要）/ createTable / tableSchema
//

import SwiftSyntax
import SwiftSyntaxBuilder
import SwiftSyntaxMacros

public struct DatabaseTableMacro: MemberMacro, ExtensionMacro {

    // MARK: - ExtensionMacro：conformance 声明

    public static func expansion(
        of node: AttributeSyntax,
        attachedTo declaration: some DeclGroupSyntax,
        providingExtensionsOf type: some TypeSyntaxProtocol,
        conformingTo protocols: [TypeSyntax],
        in context: some MacroExpansionContext
    ) throws -> [ExtensionDeclSyntax] {

        // 已有的 conformance 不重复声明（由 @attached(extension, conformances:) 里 Swift 自动过滤掉）
        // 直接生成一个空 extension 携带 conformance list —— Swift 编译器会去重。
        //
        // 加 `nonisolated` 是必要的：宿主工程若开启了 `SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor`
        // (Swift 6 approachable concurrency)，本 extension 的 conformance 会被推断为 MainActor 隔离；
        // 而 GRDB 的 `FetchableRecord` / `PersistableRecord` 使用点要求 `Sendable` (nonisolated) —— 会编译失败。
        // nonisolated extension 显式声明 conformance 与 actor 无关，两边都能通过。
        let ext = try ExtensionDeclSyntax("""
        nonisolated extension \(type.trimmed): GRDB.FetchableRecord, GRDB.PersistableRecord, GRDB.TableRecord, DatabaseKit.DatabaseRegistrable {}
        """)
        return [ext]
    }

    // MARK: - MemberMacro：成员生成

    public static func expansion(
        of node: AttributeSyntax,
        providingMembersOf declaration: some DeclGroupSyntax,
        conformingTo protocols: [TypeSyntax],
        in context: some MacroExpansionContext
    ) throws -> [DeclSyntax] {

        // 1. 必须挂在 struct 上
        guard declaration.is(StructDeclSyntax.self) else {
            context.diagnose(
                node: node,
                message: "@DatabaseTable can only be applied to a struct"
            )
            return []
        }

        // 2. 拿表名参数（必填）
        guard let tableName = extractTableName(from: node) else {
            context.diagnose(
                node: node,
                message: "@DatabaseTable requires a table name argument, e.g. @DatabaseTable(\"message\")"
            )
            return []
        }

        // 3. 扫描字段
        let (fields, primaryKey, parseHasErrors) = FieldParser.parse(members: declaration.memberBlock.members)

        if parseHasErrors {
            context.diagnose(
                node: node,
                message: "@DatabaseTable found multiple @PrimaryKey properties (only one is allowed)"
            )
            return []
        }

        // 4. 必须有主键
        guard let pk = primaryKey else {
            context.diagnose(
                node: node,
                message: "@DatabaseTable requires exactly one property marked with @PrimaryKey"
            )
            return []
        }

        // 5. 主键类型限制：只允许 String / Int64
        let pkBase = stripOptional(pk.typeText)
        guard pkBase == "String" || pkBase == "Int64" else {
            context.diagnose(
                node: node,
                message: "@PrimaryKey property must be of type String or Int64 (got \(pk.typeText))"
            )
            return []
        }
        if pk.isOptional {
            context.diagnose(
                node: node,
                message: "@PrimaryKey property cannot be Optional"
            )
            return []
        }

        // 6. 校验每列的 SQL 类型能推断出来（否则强制要求显式标注）
        var resolvedTypes: [String: String] = [:]
        for f in fields {
            if let explicit = f.explicitSQLType {
                resolvedTypes[f.swiftName] = explicit
                continue
            }
            if let inferred = SQLTypeInference.infer(from: f.typeText) {
                resolvedTypes[f.swiftName] = inferred
                continue
            }
            context.diagnose(
                node: node,
                message: "Cannot infer SQL type for property '\(f.swiftName)' of type '\(f.typeText)'. Add an explicit @Column(.text) / .integer / .jsonText / etc."
            )
            return []
        }

        // 7. 生成各成员
        var members: [DeclSyntax] = []

        // 7a. databaseTableName
        members.append("static let databaseTableName = \"\(raw: tableName)\"")

        // 7b. CodingKeys —— 仅当有字段做了 @Column("other_name") 映射
        let needsCodingKeys = fields.contains(where: { $0.hasExplicitColumnName })
        if needsCodingKeys {
            let cases = fields.map { f -> String in
                if f.hasExplicitColumnName {
                    return "case \(f.swiftName) = \"\(f.sqlName)\""
                } else {
                    return "case \(f.swiftName)"
                }
            }.joined(separator: "\n    ")
            members.append("""
            enum CodingKeys: String, CodingKey {
                \(raw: cases)
            }
            """)
        }

        // 7c. Columns enum
        // 未显式指定 CodingKeys 时用字符串字面量，避免依赖生成的 CodingKeys 大小写解析
        let columnDecls = fields.map { f -> String in
            if needsCodingKeys {
                return "static let \(f.swiftName) = Column(CodingKeys.\(f.swiftName))"
            } else {
                return "static let \(f.swiftName) = Column(\"\(f.sqlName)\")"
            }
        }.joined(separator: "\n    ")
        members.append("""
        enum Columns {
            \(raw: columnDecls)
        }
        """)

        // 7d. tableSchema
        let columnSchemas = fields.map { f -> String in
            let sqlType = resolvedTypes[f.swiftName] ?? "text"
            return "ColumnSchema(name: \"\(f.sqlName)\", sqlType: .\(sqlType), isOptional: \(f.isOptional), isIndexed: \(f.isIndexed))"
        }.joined(separator: ",\n            ")
        members.append("""
        static let tableSchema = TableSchema(
            tableName: "\(raw: tableName)",
            primaryKey: "\(raw: pk.sqlName)",
            columns: [
                \(raw: columnSchemas)
            ]
        )
        """)

        // 7e. createTable(_:)
        let createTableBody = buildCreateTableBody(
            tableName: tableName,
            fields: fields,
            primaryKey: pk,
            resolvedTypes: resolvedTypes
        )
        members.append("""
        static func createTable(_ db: Database) throws {
        \(raw: createTableBody)
        }
        """)

        return members
    }

    // MARK: - Helpers

    private static func extractTableName(from node: AttributeSyntax) -> String? {
        guard case .argumentList(let args) = node.arguments else { return nil }
        guard let first = args.first else { return nil }
        guard let str = first.expression.as(StringLiteralExprSyntax.self) else { return nil }

        var result = ""
        for segment in str.segments {
            guard let s = segment.as(StringSegmentSyntax.self) else { return nil }
            result += s.content.text
        }
        return result.isEmpty ? nil : result
    }

    private static func stripOptional(_ text: String) -> String {
        var s = text.trimmingCharacters(in: .whitespaces)
        while s.hasSuffix("?") || s.hasSuffix("!") {
            s.removeLast()
            s = s.trimmingCharacters(in: .whitespaces)
        }
        return s
    }

    private static func buildCreateTableBody(
        tableName: String,
        fields: [FieldInfo],
        primaryKey: FieldInfo,
        resolvedTypes: [String: String]
    ) -> String {
        var lines: [String] = []
        lines.append("    try db.create(table: \"\(tableName)\") { t in")

        // 主键行
        let pkGrdbType = resolvedTypes[primaryKey.swiftName] ?? "text"
        lines.append("        t.primaryKey(\"\(primaryKey.sqlName)\", .\(pkGrdbType))")

        // 其它列
        for f in fields where !f.isPrimaryKey {
            let grdbType = resolvedTypes[f.swiftName] ?? "text"
            var line = "        t.column(\"\(f.sqlName)\", .\(grdbType))"
            if !f.isOptional {
                line += ".notNull()"
            }
            lines.append(line)
        }
        lines.append("    }")

        // 索引
        for f in fields where f.isIndexed {
            let indexName = "idx_\(tableName)_\(f.sqlName)"
            lines.append("    try db.create(index: \"\(indexName)\", on: \"\(tableName)\", columns: [\"\(f.sqlName)\"])")
        }

        return lines.joined(separator: "\n")
    }
}
