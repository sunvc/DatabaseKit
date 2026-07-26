//
//  SQLTypeInference.swift
//  DatabaseKitMacros
//
//  从 Swift 类型的字面文本推断 SQL 列类型。
//
//  这是"语法层推断"—— SwiftSyntax 拿不到类型解析结果，只能靠字符串识别。
//  基本类型能覆盖大多数场景；enum / JSON blob / 自定义类型必须显式 @Column(.xxx)。
//

import Foundation
import SwiftSyntax

enum SQLTypeInference {
    /// 从 typeText 推断 SQL 列类型。返回的字符串对应 `SQLColumnType` case 名 (`"text"` / `"integer"` ...)。
    /// nil 表示无法从语法推断，需要用户显式标注。
    static func infer(from typeText: String) -> String? {
        // 去掉尾巴的 `?` / `!`
        let base = stripOptionality(typeText)

        // 数组类型 —— 无法用简单 CREATE TABLE 表达，除非用 JSON
        if base.hasPrefix("[") && base.hasSuffix("]") {
            return nil // 用户需要显式 .jsonText / .blob
        }
        // 字典类型
        if base.hasPrefix("[") && base.contains(":") {
            return nil
        }

        switch base {
        case "String":
            return "text"
        case "Int", "Int64", "Int32", "Int16", "Int8", "UInt", "UInt64", "UInt32", "UInt16", "UInt8":
            return "integer"
        case "Double", "Float", "CGFloat":
            return "double"
        case "Bool":
            return "boolean"
        case "Date":
            return "datetime"
        case "Data":
            return "blob"
        case "URL":
            return "text"
        case "UUID":
            return "text"
        default:
            return nil
        }
    }

    private static func stripOptionality(_ typeText: String) -> String {
        var s = typeText.trimmingCharacters(in: .whitespaces)
        while s.hasSuffix("?") || s.hasSuffix("!") {
            s.removeLast()
            s = s.trimmingCharacters(in: .whitespaces)
        }
        // 处理 `Optional<T>`
        if s.hasPrefix("Optional<") && s.hasSuffix(">") {
            let inner = s.dropFirst("Optional<".count).dropLast()
            return String(inner).trimmingCharacters(in: .whitespaces)
        }
        return s
    }
}
