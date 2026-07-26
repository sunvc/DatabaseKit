# DatabaseKit

Swift macro (`@DatabaseTable`) + GRDB, packaged together. One dependency, one import.

## Requirements

- Swift 6.0+
- iOS 16+ / macOS 14+

## Install

```swift
// Package.swift
dependencies: [
    .package(url: "https://github.com/sunvc/DatabaseKit.git", from: "1.0.0"),
]

// target
.target(
    name: "YourApp",
    dependencies: [
        .product(name: "DatabaseKit", package: "DatabaseKit"),
    ]
)
```

That's it — GRDB comes along automatically. You do **not** need to add `groue/GRDB.swift` yourself.

## Use

```swift
import DatabaseKit   // ← also gives you all GRDB symbols (Database, DatabaseQueue, …)

@DatabaseTable("message")
struct Message: Codable {
    @PrimaryKey var id: String
    @Column("chat_id", indexed: true) var chatID: String
    @Column var body: String
    @Column var createdAt: Date
    @Ignore var isSelected: Bool = false     // UI-only, not persisted
}
```

The macro generates:

- `extension Message: FetchableRecord, PersistableRecord, TableRecord, DatabaseRegistrable {}`
- `static let databaseTableName = "message"`
- `enum Columns { … }`
- `static func createTable(_ db: Database) throws { … }` — column types inferred from Swift types
- `static let tableSchema: TableSchema` — reflection metadata
- `enum CodingKeys` — only when `@Column("…")` renames a field

Register all your tables in one shot:

```swift
var migrator = DatabaseMigrator()
DatabaseRegistry.registerAll(in: &migrator, types: [
    Message.self,
    ChatGroup.self,
])
// Any hand-written schema evolution goes AFTER registerAll:
migrator.registerMigration("add point to chatGroup") { db in
    try db.alter(table: "chatGroup") { $0.add(column: "point", .datetime) }
}
try migrator.migrate(dbQueue)
```

## Supported column macros

| Macro | Purpose |
|---|---|
| `@DatabaseTable("name")` | Emit conformances, columns, `createTable`, schema |
| `@PrimaryKey` | Mark single-column primary key (String or Int64) |
| `@Column("sqlName"?, .type?, indexed: Bool)` | Persisted column; type inferred from Swift type when omitted |
| `@Ignore` | Skip field entirely (also removed from CodingKeys) |

Types that infer automatically: `String`, `Int`, `Int64`, `Double`, `Bool`, `Date`, `Data`, and their optional forms.
For enums / JSON-encoded types, pass an explicit SQL type: `@Column(.text)`, `@Column(.jsonText)`, etc.

## License

MIT
