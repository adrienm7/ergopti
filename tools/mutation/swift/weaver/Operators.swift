// tools/mutation/swift/weaver/Operators.swift
//
// Lists the mutants of one Swift source with the operators of the other lanes:
// conditions, comparisons, logic, arithmetic, literals, returned values, called
// statements and assignments. The words of a log line are wording, not behaviour,
// and stay; the call that writes the line is still removed.

import Foundation
import SwiftOperators
import SwiftParser
import SwiftSyntax

enum Form: String, Encodable {
	/// Behind the switch.
	case woven
	/// Swift wants a literal there, so the mutant needs a compilation of its own.
	case build
}

/// One replaced range. Its offsets count UTF-16 units, as a JavaScript string does.
struct Mutant: Encodable {
	let id: Int
	let path: String
	let start: Int
	let end: Int
	let line: Int
	let endLine: Int
	let original: String
	let replacement: String
	let `operator`: String
	let form: Form
	/// The part whose execution reaches the mutant.
	var site: Int
}

/// A mutant, its byte range and the part of the source that hosts it.
struct Located {
	var mutant: Mutant
	let start: Int
	let end: Int
	let host: Host
}

struct Source {
	let path: String
	let bytes: [UInt8]
	let tree: Syntax
	let lines: SourceLocationConverter

	init(path: String) throws {
		self.path = path
		bytes = Array(try Data(contentsOf: URL(fileURLWithPath: path)))
		let parsed = Parser.parse(source: String(decoding: bytes, as: UTF8.self))
		tree = try OperatorTable.standardOperators.foldAll(parsed)
		lines = SourceLocationConverter(fileName: path, tree: parsed)
	}

	func text(_ start: Int, _ end: Int) -> String { String(decoding: bytes[start..<end], as: UTF8.self) }
}

func list(_ source: Source, first: Int) throws -> [Located] {
	let lister = Lister(source: source, first: first)
	lister.walk(source.tree)
	var sites: [Host: Int] = [:]
	return lister.found.map { one in
		var one = one
		let site = sites[one.host] ?? one.mutant.id
		sites[one.host] = site
		one.mutant.site = site
		return one
	}
}

private let comparisons = ["<": ["<=", ">="], ">": [">=", "<="], "<=": ["<", ">"], ">=": [">", "<"],
	"==": ["!="], "!=": ["=="], "===": ["!=="], "!==": ["==="]]
private let logic = ["&&": "||", "||": "&&"]
private let arithmetic = ["+": "-", "-": "+", "*": "/", "/": "*", "%": "*", "&+": "&-", "&-": "&+", "&*": "&+"]
private let updates = ["+=": "-=", "-=": "+=", "*=": "/=", "/=": "*="]
private let empties = ["String": "\"\"", "Bool": "false"]
private let numbers: Set = ["Int", "Int8", "Int16", "Int32", "Int64", "UInt", "UInt8", "UInt16", "UInt32", "UInt64",
	"Double", "CGFloat", "TimeInterval", "pid_t", "ssize_t", "size_t", "off_t", "mode_t", "uid_t", "gid_t"]

final class Lister: SyntaxVisitor {
	let source: Source
	let first: Int
	private(set) var found: [Located] = []
	private var known: Set<String> = []
	/// The declared result of each function being walked, innermost last.
	private var results: [TypeSyntax?] = []

	init(source: Source, first: Int) {
		self.source = source
		self.first = first
		super.init(viewMode: .sourceAccurate)
	}

	// ===== Recording =====

	private func units(_ offset: Int) -> Int { source.text(0, offset).utf16.count }
	private func start(_ node: some SyntaxProtocol) -> Int { node.positionAfterSkippingLeadingTrivia.utf8Offset }
	private func end(_ node: some SyntaxProtocol) -> Int { node.endPositionBeforeTrailingTrivia.utf8Offset }

	private func add(_ from: Int, _ to: Int, _ replacement: String, _ name: String, _ host: Host, form: Form = .woven) {
		let original = source.text(from, to)
		// A returned literal is found twice: as an answer, then as a literal.
		if original == replacement || !known.insert("\(from) \(to) \(replacement)").inserted { return }
		let id = first + found.count + 1
		let line = { (offset: Int) in self.source.lines.location(for: AbsolutePosition(utf8Offset: offset)).line }
		found.append(Located(mutant: Mutant(id: id, path: source.path, start: units(from), end: units(to), line: line(from),
			endLine: line(to), original: original, replacement: replacement, operator: name, form: form, site: id),
			start: from, end: to, host: host))
	}

	/// The part an expression mutant lives in, with the marks its surroundings give it.
	private func host(_ node: some SyntaxProtocol, _ wanted: HostKind) -> Host {
		let kind = wanted == .bool && source.text(start(node), end(node)).contains("$") ? .value : wanted
		let marks = Marks(around: Syntax(node))
		return Host(start: start(node), end: end(node), kind: kind, marks: marks.text, suspends: marks.awaits)
	}

	private func replace(_ node: some SyntaxProtocol, _ replacement: String, _ name: String, in whole: some SyntaxProtocol,
		_ kind: HostKind) {
		add(start(node), end(node), replacement, name, host(whole, kind))
	}

	private func condition(_ node: ExprSyntax, _ forced: [String] = ["true", "false"]) {
		for value in forced where source.text(start(node), end(node)) != value {
			replace(node, value, "condition", in: node, .bool)
		}
	}

	private func remove(_ node: some SyntaxProtocol, _ name: String, holding held: Syntax? = nil) {
		let part = held ?? Syntax(node)
		add(start(node), end(node), "", name, Host(start: start(part), end: end(part), kind: .removed, marks: "", suspends: false))
	}

	// ===== Statements =====

	override func visit(_ node: IfExprSyntax) -> SyntaxVisitorContinueKind {
		for one in node.conditions { if case .expression(let value) = one.condition { condition(value) } }
		return .visitChildren
	}
	override func visit(_ node: GuardStmtSyntax) -> SyntaxVisitorContinueKind {
		for one in node.conditions { if case .expression(let value) = one.condition { condition(value) } }
		return .visitChildren
	}
	override func visit(_ node: WhileStmtSyntax) -> SyntaxVisitorContinueKind {
		// An endless loop has no condition to change.
		if node.conditions.trimmedDescription == "true" {
			walk(node.body)
			return .skipChildren
		}
		// Forced true, a loop never ends.
		for one in node.conditions { if case .expression(let value) = one.condition { condition(value, ["false"]) } }
		return .visitChildren
	}
	override func visit(_ node: RepeatStmtSyntax) -> SyntaxVisitorContinueKind {
		condition(node.condition, ["false"])
		return .visitChildren
	}
	override func visit(_ node: TernaryExprSyntax) -> SyntaxVisitorContinueKind {
		condition(node.condition)
		return .visitChildren
	}
	override func visit(_ node: WhereClauseSyntax) -> SyntaxVisitorContinueKind {
		condition(node.condition)
		return .visitChildren
	}

	override func visit(_ node: CodeBlockItemSyntax) -> SyntaxVisitorContinueKind {
		switch node.item {
		case .stmt(let statement):
			// Put under a condition of its own, a defer would run at once: what it holds goes there.
			// A single statement is removed for itself.
			if let deferred = statement.as(DeferStmtSyntax.self), deferred.body.statements.count > 1 {
				remove(statement, "statement", holding: Syntax(deferred.body.statements))
			}
		case .expr(let expression):
			if isOnlyItem(node), answers(node) { returned(expression); break }
			let bare = Marks.stripped(expression)
			if bare.is(FunctionCallExprSyntax.self) { remove(expression, "statement") }
			if let infix = bare.as(InfixOperatorExprSyntax.self), infix.operator.is(AssignmentExprSyntax.self) {
				let discarded = infix.leftOperand.is(DiscardAssignmentExprSyntax.self)
				remove(expression, discarded ? "statement" : "assignment")
			}
		case .decl: break
		}
		return .visitChildren
	}

	private func isOnlyItem(_ node: CodeBlockItemSyntax) -> Bool { node.parent?.as(CodeBlockItemListSyntax.self)?.count == 1 }

	/// Whether a lone expression is the answer of a function, a getter or a closure.
	private func answers(_ node: CodeBlockItemSyntax) -> Bool {
		guard let holder = node.parent?.parent else { return false }
		if holder.is(AccessorBlockSyntax.self) { return true }
		if holder.is(ClosureExprSyntax.self) { return !(results.last.flatMap { $0 }.map(isVoid) ?? false) }
		guard holder.is(CodeBlockSyntax.self), let owner = holder.parent else { return false }
		if owner.is(AccessorDeclSyntax.self) || owner.is(FunctionDeclSyntax.self) { return results.last.flatMap { $0 } != nil }
		return false
	}
	private func isVoid(_ type: TypeSyntax) -> Bool { ["Void", "()", "Never"].contains(type.trimmedDescription) }

	// ===== Returned values =====

	override func visit(_ node: ReturnStmtSyntax) -> SyntaxVisitorContinueKind {
		if let value = node.expression { returned(value) }
		return .visitChildren
	}

	private func returned(_ value: ExprSyntax) {
		guard let type = results.last.flatMap({ $0 }), let empty = Self.empty(of: type) else { return }
		let text = source.text(start(value), end(value))
		if text == empty || value.is(BooleanLiteralExprSyntax.self) || value.is(NilLiteralExprSyntax.self) { return }
		replace(value, empty, "return", in: value, empty == "false" ? .bool : .value)
	}

	/// The empty value of a type, when its name alone tells it.
	private static func empty(of type: TypeSyntax) -> String? {
		if type.is(OptionalTypeSyntax.self) { return "nil" }
		if type.is(ArrayTypeSyntax.self) { return "[]" }
		if type.is(DictionaryTypeSyntax.self) { return "[:]" }
		let name = type.trimmedDescription
		return numbers.contains(name) ? "0" : empties[name]
	}

	override func visit(_ node: FunctionDeclSyntax) -> SyntaxVisitorContinueKind {
		results.append(node.signature.returnClause?.type)
		return .visitChildren
	}
	override func visitPost(_ node: FunctionDeclSyntax) { results.removeLast() }
	override func visit(_ node: ClosureExprSyntax) -> SyntaxVisitorContinueKind {
		results.append(node.signature?.returnClause?.type)
		return .visitChildren
	}
	override func visitPost(_ node: ClosureExprSyntax) { results.removeLast() }
	override func visit(_ node: PatternBindingSyntax) -> SyntaxVisitorContinueKind {
		results.append(node.accessorBlock == nil ? nil : node.typeAnnotation?.type)
		return .visitChildren
	}
	override func visitPost(_ node: PatternBindingSyntax) { results.removeLast() }
	override func visit(_ node: InitializerDeclSyntax) -> SyntaxVisitorContinueKind {
		results.append(nil)
		return .visitChildren
	}
	override func visitPost(_ node: InitializerDeclSyntax) { results.removeLast() }
	override func visit(_ node: SubscriptDeclSyntax) -> SyntaxVisitorContinueKind {
		results.append(node.returnClause.type)
		return .visitChildren
	}
	override func visitPost(_ node: SubscriptDeclSyntax) { results.removeLast() }

	// ===== Expressions =====

	override func visit(_ node: InfixOperatorExprSyntax) -> SyntaxVisitorContinueKind {
		guard let used = node.operator.as(BinaryOperatorExprSyntax.self) else { return .visitChildren }
		let name = used.operator.text
		for swap in comparisons[name] ?? [] { replace(used, swap, "comparison", in: node, .bool) }
		if let swap = logic[name] { replace(used, swap, "logic", in: node, .bool) }
		if let swap = arithmetic[name], !joins(node) { replace(used, swap, "arithmetic", in: node, .value) }
		if let swap = updates[name], !joins(node) { replace(used, swap, "arithmetic", in: node, .updated) }
		return .visitChildren
	}
	/// Whether an addition joins texts or lists, which cannot be subtracted.
	private func joins(_ node: InfixOperatorExprSyntax) -> Bool {
		[node.leftOperand, node.rightOperand].contains { side in
			if side.is(StringLiteralExprSyntax.self) || side.is(ArrayExprSyntax.self) { return true }
			guard let inner = side.as(InfixOperatorExprSyntax.self) else { return false }
			return inner.operator.trimmedDescription == "+" && joins(inner)
		}
	}
	override func visit(_ node: PrefixOperatorExprSyntax) -> SyntaxVisitorContinueKind {
		let name = node.operator.text
		let next = start(node.expression)
		if name == "!" { add(start(node), next, "", "negation", host(node, .bool)) }
		if name == "-" { add(start(node), next, "", "sign", host(node, .value)) }
		return .visitChildren
	}
	override func visit(_ node: BooleanLiteralExprSyntax) -> SyntaxVisitorContinueKind {
		replace(node, node.literal.text == "true" ? "false" : "true", "boolean", in: node, .value)
		return .skipChildren
	}
	override func visit(_ node: IntegerLiteralExprSyntax) -> SyntaxVisitorContinueKind {
		let digits = node.literal.text.replacingOccurrences(of: "_", with: "")
		let radix = ["0x": 16, "0o": 8, "0b": 2][String(digits.prefix(2))]
		guard let value = radix.map({ UInt64(digits.dropFirst(2), radix: $0) }) ?? UInt64(digits), value < UInt64.max else { return .skipChildren }
		literal(node, String(value + 1), "number")
		return .skipChildren
	}
	override func visit(_ node: FloatLiteralExprSyntax) -> SyntaxVisitorContinueKind {
		if let value = Double(node.literal.text.replacingOccurrences(of: "_", with: "")) { literal(node, String(value + 1), "number") }
		return .skipChildren
	}
	override func visit(_ node: StringLiteralExprSyntax) -> SyntaxVisitorContinueKind {
		if isLogged(Syntax(node)) { return .visitChildren }
		literal(node, Self.changed(node.segments.trimmedDescription), "string")
		return .visitChildren
	}

	/// Another text. One character stays one: the literal may stand for a character.
	private static func changed(_ text: String) -> String {
		if text.isEmpty { return "\"mutated\"" }
		return text.count == 1 ? (text == "?" ? "\"!\"" : "\"?\"") : "\"\""
	}

	private func literal(_ node: some SyntaxProtocol, _ replacement: String, _ name: String) {
		let fixed = isFixed(Syntax(node))
		add(start(node), end(node), replacement, name, host(node, .value), form: fixed ? .build : .woven)
	}

	/// Whether the language wants a literal there: a raw value of an enumeration.
	private func isFixed(_ node: Syntax) -> Bool {
		node.parent?.is(InitializerClauseSyntax.self) == true && node.parent?.parent?.is(EnumCaseElementSyntax.self) == true
	}

	/// Whether a text belongs to a line of the log.
	private func isLogged(_ node: Syntax) -> Bool {
		var at = node.parent
		while let one = at, !one.is(CodeBlockItemSyntax.self), !one.is(ClosureExprSyntax.self) {
			if let call = one.as(FunctionCallExprSyntax.self) {
				let name = call.calledExpression.trimmedDescription
				if name.range(of: #"(^|\.)(NSLog|log|\w*Log\.\w+)$"#, options: .regularExpression) != nil { return true }
			}
			at = one.parent
		}
		return false
	}

	// ===== Left alone: they name things, they compute nothing =====

	/// Code compiled for the tests alone is never delivered: like the fixture files, it is not judged.
	private static let testOnly = "ERGOPTI_GUARDIAN_TEST_SUPPORT"
	override func visit(_ node: IfConfigClauseSyntax) -> SyntaxVisitorContinueKind {
		if node.condition?.trimmedDescription == Self.testOnly { return .skipChildren }
		if let elements = node.elements { walk(elements) }
		return .skipChildren
	}
	override func visit(_ node: ImportDeclSyntax) -> SyntaxVisitorContinueKind { .skipChildren }
	override func visit(_ node: AttributeSyntax) -> SyntaxVisitorContinueKind { .skipChildren }
	override func visit(_ node: AvailabilityConditionSyntax) -> SyntaxVisitorContinueKind { .skipChildren }
	override func visit(_ node: MacroExpansionExprSyntax) -> SyntaxVisitorContinueKind { .skipChildren }
}

/// The `try` and `await` inside an expression, outside the closures it holds.
private final class InnerMarks: SyntaxVisitor {
	private(set) var throwing = false
	private(set) var awaiting = false
	override func visit(_ node: TryExprSyntax) -> SyntaxVisitorContinueKind {
		if node.questionOrExclamationMark == nil { throwing = true }
		return .visitChildren
	}
	override func visit(_ node: AwaitExprSyntax) -> SyntaxVisitorContinueKind {
		awaiting = true
		return .visitChildren
	}
	override func visit(_ node: ClosureExprSyntax) -> SyntaxVisitorContinueKind { .skipChildren }
}

/// The `try` and `await` an expression stands under, or holds.
struct Marks {
	private(set) var text = ""
	private(set) var awaits = false

	init(around node: Syntax) {
		var throwing = false
		var at: Syntax? = node
		while let one = at, !one.is(CodeBlockItemSyntax.self), !one.is(ClosureExprSyntax.self), !one.is(MemberBlockItemSyntax.self) {
			if one.is(TryExprSyntax.self) { throwing = true }
			if one.is(AwaitExprSyntax.self) { awaits = true }
			at = one.parent
		}
		let inner = InnerMarks(viewMode: .sourceAccurate)
		inner.walk(node)
		throwing = throwing || inner.throwing
		awaits = awaits || inner.awaiting
		text = (throwing ? "try " : "") + (awaits ? "await " : "")
	}

	/// An expression without the marks in front of it.
	static func stripped(_ node: ExprSyntax) -> ExprSyntax {
		if let marked = node.as(TryExprSyntax.self) { return stripped(marked.expression) }
		if let marked = node.as(AwaitExprSyntax.self) { return stripped(marked.expression) }
		return node
	}
}
