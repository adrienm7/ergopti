// tools/mutation/go/operators.go

package main

import (
	"go/ast"
	"go/constant"
	"go/token"
	"go/types"
	"regexp"
	"strconv"
)

// mutant is one replaced range, as the JavaScript tool reports it. Its offsets
// count UTF-16 units there, which index a JavaScript string.
type mutant struct {
	ID          int    `json:"id"`
	Package     string `json:"package"`
	File        string `json:"path"`
	Start       int    `json:"start"`
	End         int    `json:"end"`
	Line        int    `json:"line"`
	EndLine     int    `json:"endLine"`
	Original    string `json:"original"`
	Replacement string `json:"replacement"`
	Operator    string `json:"operator"`
	// Form is "switch" (woven), "build" (its own compilation) or "invalid".
	Form string `json:"form"`
	// Site names the woven expression whose execution reaches the mutant.
	Site int `json:"site"`
}

// located joins a mutant to its byte range and to the syntax that hosts it.
type located struct {
	*mutant
	file       *source
	start, end int
	host       ast.Node
	kind       hostKind
	// typed is the type the host must answer with, for an expression.
	typed types.Type
}

type hostKind int

const (
	hostNone hostKind = iota
	hostReturn
	hostRemoved
	hostUpdated
	hostExpression
)

var swaps = map[token.Token][]string{
	token.LSS: {"<=", ">="}, token.GTR: {">=", "<="}, token.LEQ: {"<", ">"}, token.GEQ: {">", "<"},
	token.EQL: {"!="}, token.NEQ: {"=="},
}
var arithmetic = map[token.Token]string{token.ADD: "-", token.SUB: "+", token.MUL: "/", token.QUO: "*", token.REM: "*"}
var logic = map[token.Token]string{token.LAND: "||", token.LOR: "&&"}
var updates = map[token.Token]string{token.INC: "--", token.DEC: "++", token.ADD_ASSIGN: "-=", token.SUB_ASSIGN: "+="}

// loggerName is the JavaScript lister's rule: the words of a log line are left
// alone, the call that writes it is still removed.
var loggerName = regexp.MustCompile(`(?i)^(?:logger|log|_?log(?:ger)?_?\w*)$`)

// renamedTag changes the wire name of a field: an empty tag would often keep it.
const renamedTag = "`json:\"mutated\"`"

type lister struct {
	*unit
	file      *source
	first     int
	found     []*located
	untouched map[ast.Node]bool
	results   []*types.Tuple
	// inherited types the operands of a constant, which the checker leaves untyped.
	inherited map[ast.Expr]types.Type
	// unknown operands meet a C value, whose type only cgo can tell.
	unknown map[ast.Expr]bool
}

// list returns the package's mutants in source order.
func (u *unit) list(first int) []*located {
	all := []*located{}
	for _, file := range u.files {
		current := &lister{unit: u, file: file, first: first + len(all), untouched: map[ast.Node]bool{}, inherited: map[ast.Expr]types.Type{}, unknown: map[ast.Expr]bool{}}
		ast.Walk(current, file.tree)
		all = append(all, current.found...)
	}
	return all
}

func (l *lister) offset(position token.Pos) int { return l.set.Position(position).Offset }

// units counts UTF-16 units before a byte offset.
func (l *lister) units(offset int) int {
	count := 0
	for _, r := range string(l.file.text[:offset]) {
		count++
		if r > 0xffff {
			count++
		}
	}
	return count
}

func (l *lister) add(from, to token.Pos, replacement, operator string, host ast.Node, kind hostKind, typed types.Type) {
	start, end := l.offset(from), l.offset(to)
	original := string(l.file.text[start:end])
	if original == replacement {
		return
	}
	l.found = append(l.found, &located{
		mutant: &mutant{
			ID: l.first + len(l.found) + 1, Package: l.path, File: l.file.path,
			Start: l.units(start), End: l.units(end),
			Line: l.set.Position(from).Line, EndLine: l.set.Position(to).Line,
			Original: original, Replacement: replacement, Operator: operator,
		},
		file: l.file, start: start, end: end, host: host, kind: kind, typed: typed,
	})
}

// expression records a mutant hosted by the expression it changes.
func (l *lister) expression(from, to token.Pos, replacement, operator string, host ast.Expr) {
	kind := hostExpression
	if l.unknown[host] {
		kind = hostNone
	}
	l.add(from, to, replacement, operator, host, kind, l.typeOf(host))
}

func (l *lister) typeOf(host ast.Expr) types.Type {
	if known := l.inherited[host]; known != nil {
		return known
	}
	return l.info.TypeOf(host)
}

func (l *lister) typeless(operand ast.Expr) bool {
	known := l.info.TypeOf(operand)
	return known == nil || known == types.Typ[types.Invalid]
}

// inherit gives untyped operands the type their whole expression ended with.
func (l *lister) inherit(whole ast.Expr, operands ...ast.Expr) {
	known := l.typeOf(whole)
	for _, operand := range operands {
		basic, ok := l.info.TypeOf(operand).(*types.Basic)
		if ok && basic.Info()&types.IsUntyped != 0 && known != nil {
			l.inherited[operand] = known
		}
	}
}

func (l *lister) Visit(node ast.Node) ast.Visitor {
	switch n := node.(type) {
	case *ast.ImportSpec:
		return nil
	case *ast.FuncDecl:
		l.function(n.Body, l.info.Defs[n.Name].Type())
		return nil
	case *ast.FuncLit:
		l.function(n.Body, l.info.TypeOf(n))
		return nil
	case *ast.Field:
		if n.Tag != nil {
			l.add(n.Tag.Pos(), n.Tag.End(), renamedTag, "string", n, hostNone, nil)
			l.untouched[n.Tag] = true
		}
	case ast.Stmt:
		l.statement(n)
	case ast.Expr:
		l.operand(n)
	}
	return l
}

// function walks a body knowing what its return statements must answer.
func (l *lister) function(body *ast.BlockStmt, signature types.Type) {
	if body == nil {
		return
	}
	l.results = append(l.results, signature.(*types.Signature).Results())
	ast.Walk(l, body)
	l.results = l.results[:len(l.results)-1]
}

func (l *lister) statement(node ast.Stmt) {
	switch n := node.(type) {
	case *ast.IfStmt:
		l.condition(n.Cond, "true", "false")
	case *ast.ForStmt:
		// Forced true, a loop never ends.
		if n.Cond != nil {
			l.condition(n.Cond, "false")
		}
	case *ast.SwitchStmt:
		if n.Tag == nil {
			l.cases(n.Body)
		}
	case *ast.ReturnStmt:
		l.returned(n)
	case *ast.ExprStmt:
		if _, called := n.X.(*ast.CallExpr); called {
			l.add(n.Pos(), n.End(), "", "statement", n, hostRemoved, nil)
		}
	case *ast.DeferStmt, *ast.GoStmt:
		l.add(n.Pos(), n.End(), "", "statement", n, hostRemoved, nil)
	case *ast.IncDecStmt:
		l.add(n.TokPos, n.End(), updates[n.Tok], "arithmetic", n, hostUpdated, nil)
	case *ast.AssignStmt:
		if swap := updates[n.Tok]; swap != "" {
			l.add(n.TokPos, n.TokPos+token.Pos(len(n.Tok.String())), swap, "arithmetic", n, hostUpdated, nil)
		}
	}
}

// cases treats each case of a switch without a value as the condition it is.
func (l *lister) cases(body *ast.BlockStmt) {
	for _, clause := range body.List {
		for _, condition := range clause.(*ast.CaseClause).List {
			l.condition(condition, "true", "false")
		}
	}
}

func (l *lister) condition(host ast.Expr, forced ...string) {
	for _, value := range forced {
		l.expression(host.Pos(), host.End(), value, "condition", host)
	}
}

// returned empties each result of a return statement in turn.
func (l *lister) returned(n *ast.ReturnStmt) {
	results := l.results[len(l.results)-1]
	if len(n.Results) == 1 && results.Len() > 1 {
		zeros := ""
		for index := range results.Len() {
			if index > 0 {
				zeros += ", "
			}
			zeros += l.zero(results.At(index).Type())
		}
		l.add(n.Results[0].Pos(), n.Results[0].End(), zeros, "return", n, hostReturn, nil)
		return
	}
	for index, value := range n.Results {
		wanted := results.At(index).Type()
		if !l.plain(value) {
			l.add(value.Pos(), value.End(), l.zero(wanted), "return", value, hostExpression, wanted)
		}
	}
}

// plain tells a result that is already empty, or a boolean its own operator changes.
// A nil needs no word here: it is its own empty value, which is no mutant.
func (l *lister) plain(value ast.Expr) bool {
	known := l.info.Types[value]
	if known.Value == nil {
		return false
	}
	switch known.Value.Kind() {
	case constant.Bool:
		return true
	case constant.String:
		return constant.StringVal(known.Value) == ""
	}
	return constant.Sign(known.Value) == 0
}

// zero writes the empty value of a type.
func (l *lister) zero(wanted types.Type) string {
	if _, generic := wanted.(*types.TypeParam); generic {
		return "*new(" + l.typeName(l.file, wanted) + ")"
	}
	switch under := wanted.Underlying().(type) {
	case *types.Basic:
		switch {
		case under.Info()&types.IsString != 0:
			return `""`
		case under.Info()&types.IsBoolean != 0:
			return "false"
		case under.Info()&types.IsNumeric != 0:
			return "0"
		}
	case *types.Struct, *types.Array:
		return l.typeName(l.file, wanted) + "{}"
	}
	return "nil"
}

func (l *lister) operand(node ast.Expr) {
	switch n := node.(type) {
	case *ast.CallExpr:
		l.logged(n)
	case *ast.BinaryExpr:
		l.binary(n)
	case *ast.ParenExpr:
		l.inherit(n, n.X)
	case *ast.UnaryExpr:
		l.inherit(n, n.X)
		if n.Op == token.SUB {
			l.expression(n.OpPos, n.X.Pos(), "", "sign", n)
		} else if n.Op == token.NOT {
			l.expression(n.OpPos, n.X.Pos(), "", "negation", n)
		}
	case *ast.Ident:
		if object := l.info.Uses[n]; object == types.Universe.Lookup("true") {
			l.expression(n.Pos(), n.End(), "false", "boolean", n)
		} else if object == types.Universe.Lookup("false") {
			l.expression(n.Pos(), n.End(), "true", "boolean", n)
		}
	case *ast.BasicLit:
		if !l.untouched[n] {
			l.literal(n)
		}
	}
}

func (l *lister) binary(n *ast.BinaryExpr) {
	if l.typeless(n.X) || l.typeless(n.Y) {
		l.unknown[n.X], l.unknown[n.Y] = true, true
	}
	if n.Op == token.SHL {
		l.inherit(n, n.X)
	}
	end := n.OpPos + token.Pos(len(n.Op.String()))
	for _, swap := range swaps[n.Op] {
		l.expression(n.OpPos, end, swap, "comparison", n)
	}
	if swap := arithmetic[n.Op]; swap != "" {
		l.inherit(n, n.X, n.Y)
		l.expression(n.OpPos, end, swap, "arithmetic", n)
	}
	if swap := logic[n.Op]; swap != "" {
		l.expression(n.OpPos, end, swap, "logic", n)
	}
}

// logged spares the strings a logging call carries.
func (l *lister) logged(n *ast.CallExpr) {
	var name string
	switch called := n.Fun.(type) {
	case *ast.Ident:
		name = called.Name
	case *ast.SelectorExpr:
		name = called.Sel.Name
	}
	if !loggerName.MatchString(name) {
		return
	}
	ast.Inspect(n, func(inner ast.Node) bool {
		if literal, ok := inner.(*ast.BasicLit); ok && literal.Kind == token.STRING {
			l.untouched[literal] = true
		}
		return true
	})
}

func (l *lister) literal(n *ast.BasicLit) {
	var replacement string
	operator := "number"
	switch n.Kind {
	case token.STRING:
		replacement, operator = `""`, "string"
		if value, err := strconv.Unquote(n.Value); err == nil && value == "" {
			replacement = `"mutated"`
		}
	case token.CHAR:
		// The parser has accepted the literal: it is always one character.
		character, _, _, _ := strconv.UnquoteChar(n.Value[1:len(n.Value)-1], '\'')
		replacement = strconv.QuoteRune(character + 1)
	case token.INT, token.FLOAT:
		value := constant.MakeFromLiteral(n.Value, n.Kind, 0)
		replacement = constant.BinaryOp(value, token.ADD, constant.MakeInt64(1)).ExactString()
	default:
		return
	}
	l.expression(n.Pos(), n.End(), replacement, operator, n)
}
