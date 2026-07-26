//
//  MarkerMacros.swift
//  DatabaseKitMacros
//
//  @PrimaryKey / @Column / @Ignore —— 都是"标记宏"：
//  展开时输出零 peer 声明，只是把 attribute 挂在字段上供 @DatabaseTable 读取。
//

import SwiftSyntax
import SwiftSyntaxMacros

/// `@PrimaryKey` 展开为空。仅供 `@DatabaseTable` 扫描字段时识别。
public struct PrimaryKeyMacro: PeerMacro {
    public static func expansion(
        of node: AttributeSyntax,
        providingPeersOf declaration: some DeclSyntaxProtocol,
        in context: some MacroExpansionContext
    ) throws -> [DeclSyntax] {
        // 校验挂载对象必须是变量声明
        guard declaration.is(VariableDeclSyntax.self) else {
            context.diagnose(
                node: node,
                message: "@PrimaryKey can only be applied to a stored property"
            )
            return []
        }
        return []
    }
}

/// `@Column` 展开为空。仅供 `@DatabaseTable` 扫描字段时识别列名/SQL 类型/索引。
public struct ColumnMacro: PeerMacro {
    public static func expansion(
        of node: AttributeSyntax,
        providingPeersOf declaration: some DeclSyntaxProtocol,
        in context: some MacroExpansionContext
    ) throws -> [DeclSyntax] {
        guard declaration.is(VariableDeclSyntax.self) else {
            context.diagnose(
                node: node,
                message: "@Column can only be applied to a stored property"
            )
            return []
        }
        return []
    }
}

/// `@Ignore` 展开为空。仅供 `@DatabaseTable` 跳过该字段。
public struct IgnoreMacro: PeerMacro {
    public static func expansion(
        of node: AttributeSyntax,
        providingPeersOf declaration: some DeclSyntaxProtocol,
        in context: some MacroExpansionContext
    ) throws -> [DeclSyntax] {
        guard declaration.is(VariableDeclSyntax.self) else {
            context.diagnose(
                node: node,
                message: "@Ignore can only be applied to a stored property"
            )
            return []
        }
        return []
    }
}
