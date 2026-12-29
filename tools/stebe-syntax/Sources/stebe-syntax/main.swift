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
    let is_closure: Bool
}

struct SyntaxArgJson: Encodable {
    let label: String
    let value: String
    let is_string: Bool
    let is_int: Bool
    let is_float: Bool
    let is_closure: Bool
}

struct SyntaxModifierJson: Encodable {
    let name: String
    let args: [SyntaxArgJson]
    let has_parens: Bool
    let children: [SyntaxNodeJson]
}

struct SyntaxSwitchCaseJson: Encodable {
    let pattern: String
    let body: [SyntaxNodeJson]
}

struct SyntaxNamedClosureJson: Encodable {
    let label: String
    let children: [SyntaxNodeJson]
}

struct SyntaxNodeJson: Encodable {
    let kind: String
    let name: String
    let args: [SyntaxArgJson]
    let has_parens: Bool
    let closure_param: String
    let closure_params: [String]
    let action_body: String
    let binding_name: String
    let condition: String
    let leading_comments: [String]
    let children: [SyntaxNodeJson]
    let else_children: [SyntaxNodeJson]
    let extra_closures: [SyntaxNamedClosureJson]
    let switch_cases: [SyntaxSwitchCaseJson]
    let modifiers: [SyntaxModifierJson]
}

func makeHoleNode(_ holeName: String, _ payload: String, comments: [String] = []) -> SyntaxNodeJson {
    SyntaxNodeJson(
        kind: "Hole",
        name: holeName,
        args: [SyntaxArgJson(label: "", value: payload, is_string: true, is_int: false, is_float: false, is_closure: false)],
        has_parens: false,
        closure_param: "",
        closure_params: [],
        action_body: "",
        binding_name: "",
        condition: "",
        leading_comments: comments,
        children: [],
        else_children: [],
        extra_closures: [],
        switch_cases: [],
        modifiers: []
    )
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

func extractClosureParams(_ closure: ClosureExprSyntax) -> [String] {
    guard let sig = closure.signature, let clause = sig.parameterClause else { return [] }
    switch clause {
    case .simpleInput(let list):
        return list.map { $0.name.text }
    case .parameterClause(let params):
        return params.parameters.map { $0.secondName?.text ?? $0.firstName.text }
    }
}

func extractClosureFirstParam(_ closure: ClosureExprSyntax) -> String {
    extractClosureParams(closure).first ?? ""
}

func decodeExprArg(label: String?, expr: ExprSyntax) -> SyntaxArgJson {
    if let strLit = expr.as(StringLiteralExprSyntax.self) {
        let raw = strLit.segments.trimmedDescription
        return SyntaxArgJson(label: label ?? "", value: raw, is_string: true, is_int: false, is_float: false, is_closure: false)
    }
    if let intLit = expr.as(IntegerLiteralExprSyntax.self) {
        return SyntaxArgJson(label: label ?? "", value: intLit.literal.text, is_string: false, is_int: true, is_float: false, is_closure: false)
    }
    if let floatLit = expr.as(FloatLiteralExprSyntax.self) {
        return SyntaxArgJson(label: label ?? "", value: floatLit.literal.text, is_string: false, is_int: false, is_float: true, is_closure: false)
    }
    if let closure = expr.as(ClosureExprSyntax.self) {
        return SyntaxArgJson(
            label: label ?? "",
            value: closure.statements.trimmedDescription,
            is_string: false,
            is_int: false,
            is_float: false,
            is_closure: true
        )
    }
    return SyntaxArgJson(
        label: label ?? "",
        value: expr.trimmedDescription,
        is_string: false,
        is_int: false,
        is_float: false,
        is_closure: false
    )
}

func parseIfExpr(_ ifExpr: IfExprSyntax) -> SyntaxNodeJson {
    var bindingName = ""
    var condStr = ""
    if let firstCond = ifExpr.conditions.first {
        switch firstCond.condition {
        case .optionalBinding(let ob):
            bindingName = ob.pattern.trimmedDescription
            if let initClause = ob.initializer {
                condStr = initClause.value.trimmedDescription
            } else {
                condStr = bindingName
            }
        case .expression(let e):
            condStr = e.trimmedDescription
        default:
            condStr = ifExpr.conditions.trimmedDescription
        }
        if ifExpr.conditions.count > 1 {
            let condText = ifExpr.conditions.trimmedDescription
            var allNodes: [SyntaxNodeJson] = [makeHoleNode("?view", "multi_if: \(condText)")]
            allNodes.append(contentsOf: parseCodeBlockItems(ifExpr.body.statements))
            if let elseBody = ifExpr.elseBody {
                switch elseBody {
                case .codeBlock(let cb):
                    allNodes.append(contentsOf: parseCodeBlockItems(cb.statements))
                case .ifExpr(let nestedIf):
                    allNodes.append(parseIfExpr(nestedIf))
                }
            }
            return SyntaxNodeJson(
                kind: "Call",
                name: "Group",
                args: [],
                has_parens: false,
                closure_param: "",
                closure_params: [],
                action_body: "",
                binding_name: "",
                condition: "",
                leading_comments: extractLeadingComments(from: ifExpr.leadingTrivia),
                children: allNodes,
                else_children: [],
                extra_closures: [],
                switch_cases: [],
                modifiers: []
            )
        }
    }
    let thenNodes = parseCodeBlockItems(ifExpr.body.statements)
    var elseNodes: [SyntaxNodeJson] = []
    if let elseBody = ifExpr.elseBody {
        switch elseBody {
        case .codeBlock(let cb):
            elseNodes = parseCodeBlockItems(cb.statements)
        case .ifExpr(let nestedIf):
            elseNodes = [parseIfExpr(nestedIf)]
        }
    }
    return SyntaxNodeJson(
        kind: "If",
        name: "if",
        args: [],
        has_parens: false,
        closure_param: "",
        closure_params: [],
        action_body: "",
        binding_name: bindingName,
        condition: condStr,
        leading_comments: extractLeadingComments(from: ifExpr.leadingTrivia),
        children: thenNodes,
        else_children: elseNodes,
        extra_closures: [],
        switch_cases: [],
        modifiers: []
    )
}

func parseSwitchExpr(_ sw: SwitchExprSyntax) -> SyntaxNodeJson {
    let subj = sw.subject.trimmedDescription
    var cases: [SyntaxSwitchCaseJson] = []
    for item in sw.cases {
        if let sc = item.as(SwitchCaseSyntax.self) {
            let pat: String
            switch sc.label {
            case .case(let label):
                pat = label.caseItems.trimmedDescription
            case .default:
                pat = "default"
            }
            let body = parseCodeBlockItems(sc.statements)
            cases.append(SyntaxSwitchCaseJson(pattern: pat, body: body))
        }
    }
    return SyntaxNodeJson(
        kind: "Switch",
        name: "switch",
        args: [],
        has_parens: false,
        closure_param: "",
        closure_params: [],
        action_body: "",
        binding_name: "",
        condition: subj,
        leading_comments: extractLeadingComments(from: sw.leadingTrivia),
        children: [],
        else_children: [],
        extra_closures: [],
        switch_cases: cases,
        modifiers: []
    )
}

func parseViewExpr(_ expr: ExprSyntax, leadingComments: [String] = []) -> SyntaxNodeJson {
    if let ifExpr = expr.as(IfExprSyntax.self) {
        return parseIfExpr(ifExpr)
    }
    if let swExpr = expr.as(SwitchExprSyntax.self) {
        return parseSwitchExpr(swExpr)
    }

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
            let hasParens = call.leftParen != nil
            var mchildren: [SyntaxNodeJson] = []
            if let trailing = call.trailingClosure {
                mchildren.append(contentsOf: parseCodeBlockItems(trailing.statements))
            }
            for extra in call.additionalTrailingClosures {
                mchildren.append(contentsOf: parseCodeBlockItems(extra.closure.statements))
            }
            modifiers.append(SyntaxModifierJson(name: mname, args: margs, has_parens: hasParens, children: mchildren))
            current = base
            continue
        }
        break
    }
    modifiers.reverse()

    if let ifExpr = current.as(IfExprSyntax.self) {
        let baseNode = parseIfExpr(ifExpr)
        if modifiers.isEmpty { return baseNode }
        return SyntaxNodeJson(
            kind: "Call",
            name: "Group",
            args: [],
            has_parens: false,
            closure_param: "",
            closure_params: [],
            action_body: "",
            binding_name: "",
            condition: "",
            leading_comments: leadingComments,
            children: [baseNode],
            else_children: [],
            extra_closures: [],
            switch_cases: [],
            modifiers: modifiers
        )
    }

    if let call = current.as(FunctionCallExprSyntax.self) {
        let name = call.calledExpression.trimmedDescription
        let hasParens = call.leftParen != nil
        var args = call.arguments.map { arg in
            decodeExprArg(label: arg.label?.text, expr: arg.expression)
        }

        if name == "ForEach" {
            let params = call.trailingClosure.map(extractClosureParams) ?? []
            let param = params.first ?? ""
            let body = call.trailingClosure.map { parseCodeBlockItems($0.statements) } ?? []
            return SyntaxNodeJson(
                kind: "ForEach",
                name: "ForEach",
                args: args,
                has_parens: hasParens,
                closure_param: param.isEmpty ? "item" : param,
                closure_params: params,
                action_body: "",
                binding_name: "",
                condition: "",
                leading_comments: leadingComments,
                children: body,
                else_children: [],
                extra_closures: [],
                switch_cases: [],
                modifiers: modifiers
            )
        }

        if name == "Button" {
            var actionBody = ""
            var children: [SyntaxNodeJson] = []
            var cleanedArgs: [SyntaxArgJson] = []
            for a in args {
                if a.label == "action" {
                    actionBody = a.value
                } else {
                    cleanedArgs.append(a)
                }
            }
            args = cleanedArgs

            // Handle Button(action: { ... }) { Label } vs Button("Title") { action } vs Button { action } label: { Label }
            if !call.additionalTrailingClosures.isEmpty {
                if let firstClosure = call.trailingClosure {
                    actionBody = firstClosure.statements.trimmedDescription
                }
                for extra in call.additionalTrailingClosures {
                    if extra.label.text == "label" {
                        children.append(contentsOf: parseCodeBlockItems(extra.closure.statements))
                    }
                }
            } else if let trailing = call.trailingClosure {
                if !actionBody.isEmpty {
                    children.append(contentsOf: parseCodeBlockItems(trailing.statements))
                } else if !args.isEmpty {
                    actionBody = trailing.statements.trimmedDescription
                } else {
                    actionBody = trailing.statements.trimmedDescription
                }
            }

            return SyntaxNodeJson(
                kind: "Call",
                name: "Button",
                args: args,
                has_parens: hasParens,
                closure_param: "",
                closure_params: [],
                action_body: actionBody,
                binding_name: "",
                condition: "",
                leading_comments: leadingComments,
                children: children,
                else_children: [],
                extra_closures: [],
                switch_cases: [],
                modifiers: modifiers
            )
        }

        var children: [SyntaxNodeJson] = []
        var extraClosures: [SyntaxNamedClosureJson] = []
        let params = call.trailingClosure.map(extractClosureParams) ?? []
        let param = params.first ?? ""
        if let trailing = call.trailingClosure {
            children.append(contentsOf: parseCodeBlockItems(trailing.statements))
        }
        for extra in call.additionalTrailingClosures {
            extraClosures.append(SyntaxNamedClosureJson(
                label: extra.label.text,
                children: parseCodeBlockItems(extra.closure.statements)
            ))
        }
        return SyntaxNodeJson(
            kind: "Call",
            name: name,
            args: args,
            has_parens: hasParens,
            closure_param: param,
            closure_params: params,
            action_body: "",
            binding_name: "",
            condition: "",
            leading_comments: leadingComments,
            children: children,
            else_children: [],
            extra_closures: extraClosures,
            switch_cases: [],
            modifiers: modifiers
        )
    }

    let baseText = current.trimmedDescription
    if baseText == "content" || baseText == "configuration.label" {
        return SyntaxNodeJson(
            kind: "Call",
            name: baseText,
            args: [],
            has_parens: false,
            closure_param: "",
            closure_params: [],
            action_body: "",
            binding_name: "",
            condition: "",
            leading_comments: leadingComments,
            children: [],
            else_children: [],
            extra_closures: [],
            switch_cases: [],
            modifiers: modifiers
        )
    }

    return makeHoleNode("?view", expr.trimmedDescription, comments: leadingComments)
}

func parseCodeBlockItems(_ items: CodeBlockItemListSyntax) -> [SyntaxNodeJson] {
    var nodes: [SyntaxNodeJson] = []
    for item in items {
        let itemComments = extractLeadingComments(from: item.leadingTrivia)
        switch item.item {
        case .expr(let expr):
            nodes.append(parseViewExpr(expr, leadingComments: itemComments))
        case .stmt(let stmt):
            if let exprStmt = stmt.as(ExpressionStmtSyntax.self) {
                nodes.append(parseViewExpr(exprStmt.expression, leadingComments: itemComments))
            } else if let retStmt = stmt.as(ReturnStmtSyntax.self), let retExpr = retStmt.expression {
                nodes.append(parseViewExpr(retExpr, leadingComments: itemComments))
            } else {
                nodes.append(makeHoleNode("?view", stmt.trimmedDescription, comments: itemComments))
            }
        case .decl(let decl):
            if let ifCfg = decl.as(IfConfigDeclSyntax.self) {
                nodes.append(makeHoleNode("?view", "#if \(ifCfg.clauses.first?.condition?.trimmedDescription ?? "cond")", comments: itemComments))
            } else {
                nodes.append(makeHoleNode("?view", decl.trimmedDescription, comments: itemComments))
            }
        }
    }
    return nodes
}

func detectConformance(_ decl: StructDeclSyntax) -> String? {
    guard let inheritance = decl.inheritanceClause else { return nil }
    let known = ["View", "Shape", "Layout", "ButtonStyle", "ViewModifier"]
    let representables = [
        "UIViewRepresentable",
        "UIViewControllerRepresentable",
        "NSViewRepresentable",
        "NSViewControllerRepresentable",
    ]
    for item in inheritance.inheritedTypes {
        let tname = item.type.trimmedDescription
        if known.contains(tname) {
            return tname
        }
        if representables.contains(tname) {
            return tname
        }
    }
    return nil
}

func hasViewBuilderAttr(_ attrs: AttributeListSyntax) -> Bool {
    for attr in attrs {
        if let simple = attr.as(AttributeSyntax.self),
           simple.attributeName.trimmedDescription == "ViewBuilder"
        {
            return true
        }
    }
    return false
}

func extractStructViews(_ decl: StructDeclSyntax) -> [SyntaxViewJson] {
    guard let conformance = detectConformance(decl) else { return [] }
    let representables = [
        "UIViewRepresentable",
        "UIViewControllerRepresentable",
        "NSViewRepresentable",
        "NSViewControllerRepresentable",
    ]
    if representables.contains(conformance) {
        var props: [SyntaxPropertyJson] = []
        for member in decl.memberBlock.members {
            guard let varDecl = member.decl.as(VariableDeclSyntax.self) else { continue }
            let isStatic = varDecl.modifiers.contains { $0.name.text == "static" }
            var attrName = ""
            for attr in varDecl.attributes {
                if let simple = attr.as(AttributeSyntax.self) {
                    attrName = simple.attributeName.trimmedDescription
                    break
                }
            }
            for binding in varDecl.bindings {
                if binding.accessorBlock != nil { continue }
                let pname = binding.pattern.trimmedDescription
                let typeName = binding.typeAnnotation?.type.trimmedDescription ?? "Any"
                if isStatic { continue }
            let isClosure = binding.typeAnnotation?.type.as(FunctionTypeSyntax.self) != nil
                    || typeName.contains("->")
                props.append(SyntaxPropertyJson(
                    name: pname,
                    type_name: typeName,
                    attr: attrName,
                    is_closure: isClosure
                ))
            }
        }
        return [SyntaxViewJson(
            name: decl.name.text,
            conformance: "View",
            properties: props,
            body: [makeHoleNode("?view", "\(conformance): \(decl.name.text)")]
        )]
    }

    var props: [SyntaxPropertyJson] = []
    var bodyNodes: [SyntaxNodeJson] = []
    var helperViews: [SyntaxViewJson] = []

    for member in decl.memberBlock.members {
        if let funcDecl = member.decl.as(FunctionDeclSyntax.self) {
            let fname = funcDecl.name.text
            let retStr = funcDecl.signature.returnClause?.type.trimmedDescription ?? ""
            if conformance == "ViewModifier" && fname == "body", let body = funcDecl.body {
                bodyNodes.append(contentsOf: parseCodeBlockItems(body.statements))
                continue
            }
            if conformance == "ButtonStyle" && fname == "makeBody", let body = funcDecl.body {
                bodyNodes.append(contentsOf: parseCodeBlockItems(body.statements))
                continue
            }
            if (hasViewBuilderAttr(funcDecl.attributes) || retStr == "some View"),
               let body = funcDecl.body
            {
                let hnodes = parseCodeBlockItems(body.statements)
                var hprops: [SyntaxPropertyJson] = []
                for p in funcDecl.signature.parameterClause.parameters {
                    let pname = p.secondName?.text ?? p.firstName.text
                    let ptype = p.type.trimmedDescription
                    hprops.append(SyntaxPropertyJson(
                        name: pname == "_" ? "arg" : pname,
                        type_name: ptype,
                        attr: "",
                        is_closure: ptype.contains("->")
                    ))
                }
                helperViews.append(SyntaxViewJson(
                    name: "\(decl.name.text)_\(fname)",
                    conformance: "View",
                    properties: hprops,
                    body: hnodes
                ))
            } else {
                let sig = "\(fname)\(funcDecl.signature.trimmedDescription)"
                bodyNodes.append(makeHoleNode("?effect", "unconverted_func \(sig)"))
            }
            continue
        }
        guard let varDecl = member.decl.as(VariableDeclSyntax.self) else { continue }
        let isStatic = varDecl.modifiers.contains { $0.name.text == "static" }
        var attrName = ""
        for attr in varDecl.attributes {
            if let simple = attr.as(AttributeSyntax.self) {
                attrName = simple.attributeName.trimmedDescription
                break
            }
        }
        for binding in varDecl.bindings {
            let pname = binding.pattern.trimmedDescription
            let typeName = binding.typeAnnotation?.type.trimmedDescription ?? "Any"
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
            if let accessor = binding.accessorBlock {
                if hasViewBuilderAttr(varDecl.attributes) || typeName == "some View" {
                    var hnodes: [SyntaxNodeJson] = []
                    switch accessor.accessors {
                    case .getter(let list):
                        hnodes.append(contentsOf: parseCodeBlockItems(list))
                    case .accessors(let list):
                        for acc in list where acc.accessorSpecifier.text == "get" {
                            if let body = acc.body {
                                hnodes.append(contentsOf: parseCodeBlockItems(body.statements))
                            }
                        }
                    }
                    helperViews.append(SyntaxViewJson(
                        name: "\(decl.name.text)_\(pname)",
                        conformance: "View",
                        properties: [],
                        body: hnodes
                    ))
                } else if !isStatic {
                    bodyNodes.append(makeHoleNode("?view", "unconverted_prop \(pname): \(typeName)"))
                }
                continue
            }
            if isStatic { continue }
            let isClosure = binding.typeAnnotation?.type.as(FunctionTypeSyntax.self) != nil
                || typeName.contains("->")
            props.append(SyntaxPropertyJson(
                name: pname,
                type_name: typeName,
                attr: attrName,
                is_closure: isClosure
            ))
        }
    }

    var out: [SyntaxViewJson] = [SyntaxViewJson(
        name: decl.name.text,
        conformance: conformance,
        properties: props,
        body: bodyNodes
    )]
    out.append(contentsOf: helperViews)
    return out
}

func collectViews(from decl: DeclSyntax, into views: inout [SyntaxViewJson]) {
    if let structDecl = decl.as(StructDeclSyntax.self) {
        views.append(contentsOf: extractStructViews(structDecl))
    } else if let extDecl = decl.as(ExtensionDeclSyntax.self) {
        for member in extDecl.memberBlock.members {
            collectViews(from: member.decl, into: &views)
        }
    } else if let ifCfg = decl.as(IfConfigDeclSyntax.self) {
        for clause in ifCfg.clauses {
            if let elements = clause.elements {
                switch elements {
                case .statements(let stmts):
                    for s in stmts {
                        if case .decl(let inner) = s.item {
                            collectViews(from: inner, into: &views)
                        }
                    }
                case .decls(let decls):
                    for m in decls {
                        collectViews(from: m.decl, into: &views)
                    }
                default:
                    break
                }
            }
        }
    }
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
        if case .decl(let decl) = stmt.item {
            collectViews(from: decl, into: &views)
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
