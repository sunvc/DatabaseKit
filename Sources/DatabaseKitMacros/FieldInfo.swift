//
//  FieldInfo.swift
//  DatabaseKitMacros
//
//  从 struct 的字段列表里抽出 macro 需要的元数据。
//

import SwiftSyntax

/// Struct 中一个存储字段被 macro 关注的元数据。
struct FieldInfo {
    /// Swift 层字段名
    let swiftName: String

    /// SQL 列名。默认等于 `swiftName`；`@Column("col_name")` 可覆盖。
    let sqlName: String

    /// 字段类型（原样字符串，例如 `"String"` / `"Int?"` / `"[String: String]?"` / `"Status"`）
    let typeText: String

    /// 是否可选（`String?` 之类的语法层探测；不能判断 typealias 的 Optional）
    let isOptional: Bool

    /// SQL 类型：用户显式传入的，或 nil 表示需要从 typeText 推断
    let explicitSQLType: String?

    /// 是否建索引
    let isIndexed: Bool

    /// 是否是主键
    let isPrimaryKey: Bool

    /// 是否显式声明了 `@Column("name")` 做列名映射（决定是否需要生成 CodingKey）
    let hasExplicitColumnName: Bool
}

enum FieldParser {

    /// 从 struct 的 members 里扫描字段。
    ///
    /// 只关注同时满足以下条件的字段：
    /// - 是 `var` 存储属性（`let` 也接受，但 GRDB 需要可写字段才能通过 Codable init 回填 —— 用 `var` 更稳）
    /// - 不带 `@Ignore`
    /// - 不带计算属性（`{ get set }` / `{ get }`）
    static func parse(members: MemberBlockItemListSyntax) -> (fields: [FieldInfo], primaryKey: FieldInfo?, hasErrors: Bool) {
        var fields: [FieldInfo] = []
        var primaryKey: FieldInfo?
        var hasErrors = false

        for member in members {
            guard let variable = member.decl.as(VariableDeclSyntax.self) else { continue }

            // 跳过 static / class 属性
            if variable.modifiers.contains(where: {
                $0.name.tokenKind == .keyword(.static) || $0.name.tokenKind == .keyword(.class)
            }) {
                continue
            }

            // 跳过计算属性：binding 里有 accessor block
            let isComputed = variable.bindings.contains { binding in
                guard let accessorBlock = binding.accessorBlock else { return false }
                switch accessorBlock.accessors {
                case .accessors(let list):
                    // 有 get / set / willSet / didSet 才算 accessor
                    return list.contains { accessor in
                        let kind = accessor.accessorSpecifier.tokenKind
                        return kind == .keyword(.get) || kind == .keyword(.set)
                    }
                case .getter:
                    // `var x: Int { 42 }` 简写
                    return true
                }
            }
            if isComputed { continue }

            // 收集本字段的 attributes
            let attrs = variable.attributes.compactMap { $0.as(AttributeSyntax.self) }

            // @Ignore：跳过
            if attrs.contains(where: { attributeName($0) == "Ignore" }) {
                continue
            }

            let isPrimaryKey = attrs.contains(where: { attributeName($0) == "PrimaryKey" })
            let columnAttr = attrs.first(where: { attributeName($0) == "Column" })

            // 处理该 var 声明里的每个 binding —— 通常只有一个，形如 `var x: T`
            for binding in variable.bindings {
                guard let identifier = binding.pattern.as(IdentifierPatternSyntax.self)?.identifier else {
                    continue
                }
                let swiftName = identifier.text

                // 类型标注是必填的（Swift 一般都写了；没写就无法推断）
                guard let typeAnnotation = binding.typeAnnotation else {
                    continue
                }
                let typeSyntax = typeAnnotation.type
                let typeText = typeSyntax.trimmedDescription
                let isOptional = typeSyntax.is(OptionalTypeSyntax.self)
                    || typeSyntax.is(ImplicitlyUnwrappedOptionalTypeSyntax.self)

                // 解析 @Column 的参数
                let (explicitName, explicitSQLType, isIndexed) = parseColumnArguments(columnAttr)
                let sqlName = explicitName ?? swiftName

                let info = FieldInfo(
                    swiftName: swiftName,
                    sqlName: sqlName,
                    typeText: typeText,
                    isOptional: isOptional,
                    explicitSQLType: explicitSQLType,
                    isIndexed: isIndexed,
                    isPrimaryKey: isPrimaryKey,
                    hasExplicitColumnName: explicitName != nil
                )

                if isPrimaryKey {
                    if primaryKey != nil {
                        hasErrors = true // 多主键先标错，diagnose 在上层做
                    }
                    primaryKey = info
                    // 主键也算一个列
                    fields.append(info)
                } else {
                    fields.append(info)
                }
            }
        }

        return (fields, primaryKey, hasErrors)
    }

    /// 从 attribute 拿属性名（去掉可能的 `@`）
    private static func attributeName(_ attr: AttributeSyntax) -> String {
        attr.attributeName.trimmedDescription
    }

    /// 解析 `@Column("name", .text, indexed: true)`。
    /// - 位置参数 1 (若为字符串字面量): 列名映射
    /// - 位置参数 2 (若为 .xxx 成员访问): SQL 类型
    /// - 命名参数 `indexed`: 索引
    private static func parseColumnArguments(_ attr: AttributeSyntax?) -> (name: String?, sqlType: String?, indexed: Bool) {
        guard let attr = attr,
              case .argumentList(let args) = attr.arguments else {
            return (nil, nil, false)
        }

        var name: String?
        var sqlType: String?
        var indexed = false

        for arg in args {
            // 处理命名参数 indexed:
            if let label = arg.label?.text {
                if label == "indexed" {
                    // 期望 true / false
                    if let boolLit = arg.expression.as(BooleanLiteralExprSyntax.self) {
                        indexed = boolLit.literal.tokenKind == .keyword(.true)
                    }
                }
                continue
            }

            // 位置参数：字符串字面量 → name；成员访问 → sqlType
            if let strLit = arg.expression.as(StringLiteralExprSyntax.self) {
                name = stringLiteralValue(strLit)
            } else if let member = arg.expression.as(MemberAccessExprSyntax.self) {
                // `.text` / `.integer` / `.jsonText` ...
                sqlType = member.declName.baseName.text
            }
        }

        return (name, sqlType, indexed)
    }

    /// 从字符串字面量拿裸文本。只处理最简单的形态。
    private static func stringLiteralValue(_ literal: StringLiteralExprSyntax) -> String? {
        var result = ""
        for segment in literal.segments {
            guard let stringSegment = segment.as(StringSegmentSyntax.self) else {
                return nil // 遇到插值就放弃
            }
            result += stringSegment.content.text
        }
        return result
    }
}
