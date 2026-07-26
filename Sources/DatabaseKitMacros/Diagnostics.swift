//
//  Diagnostics.swift
//  DatabaseKitMacros
//
//  Macro 展开期的错误报告辅助。
//

import SwiftDiagnostics
import SwiftSyntax
import SwiftSyntaxMacros

struct DatabaseKitDiagnostic: DiagnosticMessage {
    let message: String
    let diagnosticID: MessageID
    let severity: DiagnosticSeverity

    init(_ message: String, id: String = "DatabaseKit", severity: DiagnosticSeverity = .error) {
        self.message = message
        self.diagnosticID = MessageID(domain: "DatabaseKit", id: id)
        self.severity = severity
    }
}

extension MacroExpansionContext {
    func diagnose(node: some SyntaxProtocol, message: String, id: String = "DatabaseKit") {
        diagnose(Diagnostic(
            node: Syntax(node),
            message: DatabaseKitDiagnostic(message, id: id)
        ))
    }
}
