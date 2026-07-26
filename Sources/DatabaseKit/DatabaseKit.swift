//
//  DatabaseKit.swift
//  DatabaseKit
//
//  对外 API：Macro 声明 + 运行时辅助类型。
//  真正的展开逻辑在 DatabaseKitMacros。
//

@_exported import GRDB

// MARK: - @DatabaseTable

/// 附加到 struct 上，自动生成 GRDB 需要的 conformance、Columns、createTable、tableSchema。
///
/// 生成内容：
/// - `extension: FetchableRecord, PersistableRecord, TableRecord {}`
/// - `static let databaseTableName = "..."`
/// - `enum Columns { static let field = Column(CodingKeys.field) ... }`
/// - `static func createTable(_ db: Database) throws { ... }`
/// - `static let tableSchema: TableSchema`
/// - `enum CodingKeys: String, CodingKey { ... }` 仅在 `@Column("...")` 显式命名时生成
///
/// **注意**：struct 需要自行声明 `Codable`（或 `Encodable + Decodable`）—— Swift 只会为在
/// 类型主声明上声明的 conformance 合成 `init(from:)/encode(to:)`。GRDB 的默认 `encode(to:)`
/// 依赖这个合成结果。示例：
/// ```
/// @DatabaseTable("message")
/// struct Message: Codable {   // ← 手写 Codable
///     @PrimaryKey var id: String
///     ...
/// }
/// ```
@attached(member, names: named(databaseTableName), named(Columns), named(CodingKeys), named(createTable(_:)), named(tableSchema))
@attached(extension, conformances: FetchableRecord, PersistableRecord, TableRecord, DatabaseRegistrable)
public macro DatabaseTable(_ name: String) = #externalMacro(module: "DatabaseKitMacros", type: "DatabaseTableMacro")

// MARK: - @PrimaryKey

/// 标记单主键字段。字段类型必须是 `String` 或 `Int64`。
///
/// 展开时不生成任何代码 —— 只做标记，供上层 `@DatabaseTable` 读取。
@attached(peer)
public macro PrimaryKey() = #externalMacro(module: "DatabaseKitMacros", type: "PrimaryKeyMacro")

// MARK: - @Column

/// 声明字段参与建表和 CodingKeys 生成。
///
/// - Parameters:
///   - name: SQL 列名。默认为 Swift 字段名。传字符串时生成 `CodingKeys` 映射。
///   - sqlType: SQL 类型。默认从 Swift 类型推断（`String` / `Int` / `Double` / `Bool` / `Date` / `Data`
///     及其可选版本）。Enum、JSON 等无法推断的类型必须显式传入 `.text` / `.integer` / `.jsonText` 等。
///   - indexed: 是否在此列上建索引。默认 `false`。
///
/// 展开时不生成任何代码 —— 只做标记。
@attached(peer)
public macro Column(_ name: String? = nil, _ sqlType: SQLColumnType? = nil, indexed: Bool = false) = #externalMacro(module: "DatabaseKitMacros", type: "ColumnMacro")

// MARK: - @Ignore

/// 标记字段**不参与**入库、不进入 `Columns`、不进入 `CodingKeys`（会在 `enum CodingKeys` 里被省略）。
/// 用于客户端展示字段、缓存字段等。
@attached(peer)
public macro Ignore() = #externalMacro(module: "DatabaseKitMacros", type: "IgnoreMacro")

// MARK: - SQL 列类型

/// 建表时使用的 SQL 类型。对应 GRDB 的 `Database.ColumnType`。
public enum SQLColumnType: String, Sendable {
    case text
    case integer
    case double
    case numeric
    case boolean
    case blob
    case date
    case datetime
    /// GRDB 内部保留：用于把 Codable 值以 JSON 文本形式存储。
    case jsonText

    /// 转成 GRDB 的 `Database.ColumnType`。
    public var grdbType: Database.ColumnType {
        switch self {
        case .text:     return .text
        case .integer:  return .integer
        case .double:   return .double
        case .numeric:  return .numeric
        case .boolean:  return .boolean
        case .blob:     return .blob
        case .date:     return .date
        case .datetime: return .datetime
        case .jsonText: return .jsonText
        }
    }
}

// MARK: - TableSchema 元数据

/// 由 `@DatabaseTable` 生成的表描述数据。
/// 用途：将来做 migration diff / 反射式建表 / 调试打印。
public struct TableSchema: Sendable {
    public let tableName: String
    public let primaryKey: String
    public let columns: [ColumnSchema]

    public init(tableName: String, primaryKey: String, columns: [ColumnSchema]) {
        self.tableName = tableName
        self.primaryKey = primaryKey
        self.columns = columns
    }
}

public struct ColumnSchema: Sendable {
    public let name: String
    public let sqlType: SQLColumnType
    public let isOptional: Bool
    public let isIndexed: Bool

    public init(name: String, sqlType: SQLColumnType, isOptional: Bool, isIndexed: Bool) {
        self.name = name
        self.sqlType = sqlType
        self.isOptional = isOptional
        self.isIndexed = isIndexed
    }
}

// MARK: - 注册中心

/// 由 `@DatabaseTable` 生成的类型都会自动满足这个协议。
/// 用来给 `DatabaseRegistry.registerAll` 传一份类型清单。
public protocol DatabaseRegistrable {
    static var databaseTableName: String { get }
    static func createTable(_ db: Database) throws
}

/// 批量注册"初次建表" migration 到 GRDB migrator。
///
/// - 每张表的 migration 名固定为 `"create_<tableName>"`。已跑过的 migration 会被 GRDB 自动跳过，
///   所以每次启动只做一次。
/// - **只处理"建表"这一步**。历史演进（ALTER TABLE / DROP / RENAME）请继续手写 `migrator.registerMigration`。
///
/// ```swift
/// DatabaseRegistry.registerAll(in: &migrator, types: [
///     Message.self,
///     ChatGroup.self,
///     ChatMessage.self,
/// ])
/// migrator.registerMigration("add point to chatGroup") { db in
///     try db.alter(table: "chatGroup") { $0.add(column: "point", .datetime) }
/// }
/// try migrator.migrate(dbQueue)
/// ```
public enum DatabaseRegistry {
    public static func registerAll(
        in migrator: inout DatabaseMigrator,
        types: [any DatabaseRegistrable.Type]
    ) {
        for type in types {
            let name = "create_\(type.databaseTableName)"
            migrator.registerMigration(name) { db in
                try type.createTable(db)
            }
        }
    }
}
