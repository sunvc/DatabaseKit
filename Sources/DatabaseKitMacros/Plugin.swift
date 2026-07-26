//
//  DatabaseKitMacros.swift
//  DatabaseKitMacros
//
//  Compiler plugin 入口：注册所有导出的 macro 类型。
//

import SwiftCompilerPlugin
import SwiftSyntaxMacros

@main
struct DatabaseKitMacrosPlugin: CompilerPlugin {
    let providingMacros: [Macro.Type] = [
        DatabaseTableMacro.self,
        PrimaryKeyMacro.self,
        ColumnMacro.self,
        IgnoreMacro.self,
    ]
}
