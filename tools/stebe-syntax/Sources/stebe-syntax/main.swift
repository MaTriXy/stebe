import Foundation
import SwiftParser
import SwiftSyntax

/// JSON wire structs matching `packages/swift/src/lift.blood` (`SyntaxSnapshotJson`).
struct SyntaxSnapshotJson: Encodable {
    let comments: [String]
    let views: [SyntaxViewJson]
}

struct SyntaxViewJson: Encodable {
    let name: String
    let conformance: String
    let properties: [SyntaxPropertyJson]
    let body: [SyntaxNodeJson]
}

struct SyntaxPropertyJson: Encodable {
    let name: String
    let type_name: String
    let attr: String
}

struct SyntaxArgJson: Encodable {
    let label: String
    let value: String
    let is_string: Bool
    let is_int: Bool
}

struct SyntaxModifierJson: Encodable {
    let name: String
    let args: [SyntaxArgJson]
    let children: [SyntaxNodeJson]
}

struct SyntaxNodeJson: Encodable {
    let name: String
    let args: [SyntaxArgJson]
    let children: [SyntaxNodeJson]
    let modifiers: [SyntaxModifierJson]
}

func extractLeadingComments(from trivia: Trivia) -> [String] {
    var out: [String] = []
    for piece in trivia {
        switch piece {
        case .lineComment(let text), .docLineComment(let text), .blockComment(let text), .docBlockComment(let text):
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                out.append(trimmed)
            }
        default:
            break
        }
    }
    return out
}

func decodeExprArg(label: String?, expr: ExprSyntax) -> SyntaxArgJson {
    if let strLit = expr.as(StringLiteralExprSyntax.self) {
        let raw = strLit.segments.trimmedDescription
        return SyntaxArgJson(label: label ?? "", value: raw, is_string: true, is_int: false)
    }
    if let intLit = expr.as(IntegerLiteralExprSyntax.self) {
        return SyntaxArgJson(label: label ?? "", value: intLit.literal.text, is_string: false, is_int: true)
    }
    return SyntaxArgJson(
        label: label ?? "",
        value: expr.trimmedDescription,
        is_string: false,
        is_int: false
    )
}

func parseViewExpr(_ expr: ExprSyntax) -> SyntaxNodeJson {
    // Unwrap modifier chain `base.mod1(a).mod2(b)` from outside in
    var modifiers: [SyntaxModifierJson] = []
    var current = expr

    while true {
        if let call = current.as(FunctionCallExprSyntax.self),
           let member = call.calledExpression.as(MemberAccessExprSyntax.self),
           let base = member.base
        {
            let mname = member.declName.baseName.text
            let margs = call.arguments.map { arg in
                decodeExprArg(label: arg.label?.text, expr: arg.expression)
            }
            var mchildren: [SyntaxNodeJson] = []
            if let trailing = call.trailingClosure {
                mchildren.append(contentsOf: parseCodeBlockItems(trailing.statements))
            }
            for extra in call.additionalTrailingClosures {
                mchildren.append(contentsOf: parseCodeBlockItems(extra.closure.statements))
            }
            modifiers.append(SyntaxModifierJson(name: mname, args: margs, children: mchildren))
            current = base
            continue
        }
        break
    }
    modifiers.reverse()

    if let call = current.as(FunctionCallExprSyntax.self) {
        let name = call.calledExpression.trimmedDescription
        let args = call.arguments.map { arg in
            decodeExprArg(label: arg.label?.text, expr: arg.expression)
        }
        var children: [SyntaxNodeJson] = []
        if let trailing = call.trailingClosure {
            children.append(contentsOf: parseCodeBlockItems(trailing.statements))
        }
        for extra in call.additionalTrailingClosures {
            children.append(contentsOf: parseCodeBlockItems(extra.closure.statements))
        }
        return SyntaxNodeJson(name: name, args: args, children: children, modifiers: modifiers)
    }

    return SyntaxNodeJson(
        name: current.trimmedDescription,
        args: [],
        children: [],
        modifiers: modifiers
    )
}

func parseCodeBlockItems(_ items: CodeBlockItemListSyntax) -> [SyntaxNodeJson] {
    var nodes: [SyntaxNodeJson] = []
    for item in items {
        switch item.item {
        case .expr(let expr):
            nodes.append(parseViewExpr(expr))
        case .stmt(let stmt):
            if let exprStmt = stmt.as(ExpressionStmtSyntax.self) {
                nodes.append(parseViewExpr(exprStmt.expression))
            } else {
                nodes.append(SyntaxNodeJson(
                    name: "?view",
                    args: [SyntaxArgJson(label: "", value: stmt.trimmedDescription, is_string: true, is_int: false)],
                    children: [],
                    modifiers: []
                ))
            }
        case .decl(let decl):
            if let ifCfg = decl.as(IfConfigDeclSyntax.self) {
                nodes.append(SyntaxNodeJson(
                    name: "?view",
                    args: [SyntaxArgJson(label: "", value: ifCfg.trimmedDescription, is_string: true, is_int: false)],
                    children: [],
                    modifiers: []
                ))
            }
        }
    }
    return nodes
}

func detectConformance(_ decl: StructDeclSyntax) -> String? {
    guard let inheritance = decl.inheritanceClause else { return nil }
    let known = ["View", "Shape", "Layout", "ButtonStyle", "ViewModifier"]
    for item in inheritance.inheritedTypes {
        let tname = item.type.trimmedDescription
        if known.contains(tname) {
            return tname
        }
    }
    return nil
}

func extractStructView(_ decl: StructDeclSyntax) -> SyntaxViewJson? {
    guard let conformance = detectConformance(decl) else { return nil }
    var props: [SyntaxPropertyJson] = []
    var bodyNodes: [SyntaxNodeJson] = []

    for member in decl.memberBlock.members {
        guard let varDecl = member.decl.as(VariableDeclSyntax.self) else { continue }
        var attrName = ""
        for attr in varDecl.attributes {
            if let simple = attr.as(AttributeSyntax.self) {
                attrName = simple.attributeName.trimmedDescription
                break
            }
        }
        for binding in varDecl.bindings {
            let pname = binding.pattern.trimmedDescription
            if pname == "body" {
                if let accessor = binding.accessorBlock {
                    switch accessor.accessors {
                    case .getter(let list):
                        bodyNodes.append(contentsOf: parseCodeBlockItems(list))
                    case .accessors(let list):
                        for acc in list where acc.accessorSpecifier.text == "get" {
                            if let body = acc.body {
                                bodyNodes.append(contentsOf: parseCodeBlockItems(body.statements))
                            }
                        }
                    }
                }
                continue
            }
            let typeName = binding.typeAnnotation?.type.trimmedDescription ?? "Any"
            props.append(SyntaxPropertyJson(name: pname, type_name: typeName, attr: attrName))
        }
    }

    return SyntaxViewJson(
        name: decl.name.text,
        conformance: conformance,
        properties: props,
        body: bodyNodes
    )
}

func main() {
    let args = CommandLine.arguments
    guard args.count >= 2 else {
        fputs("usage: stebe-syntax <file.swift>\n", stderr)
        exit(1)
    }
    let path = args[1]
    guard let source = try? String(contentsOfFile: path, encoding: .utf8) else {
        fputs("error: could not read \(path)\n", stderr)
        exit(1)
    }

    let tree = Parser.parse(source: source)
    var comments: [String] = []
    var seenComments: Set<String> = []
    var views: [SyntaxViewJson] = []

    for c in extractLeadingComments(from: tree.leadingTrivia) where seenComments.insert(c).inserted {
        comments.append(c)
    }
    for stmt in tree.statements {
        for c in extractLeadingComments(from: stmt.leadingTrivia) where seenComments.insert(c).inserted {
            comments.append(c)
        }
        if case .decl(let decl) = stmt.item,
           let structDecl = decl.as(StructDeclSyntax.self),
           let view = extractStructView(structDecl)
        {
            views.append(view)
        }
    }

    let snapshot = SyntaxSnapshotJson(comments: comments, views: views)
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
    guard let data = try? encoder.encode(snapshot), let text = String(data: data, encoding: .utf8) else {
        fputs("error: failed to encode snapshot JSON\n", stderr)
        exit(1)
    }
    print(text)
}

main()
