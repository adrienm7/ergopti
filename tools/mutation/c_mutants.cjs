// tools/mutation/c_mutants.cjs

/**
 * ==============================================================================
 * MODULE: C Mutant List
 * DESCRIPTION:
 * Lists the mutants of a C source file from the syntax tree clang makes of it as
 * the release compiles it: conditions, comparisons, logic, arithmetic, bits,
 * literals, returned values, and removed calls, assignments and jumps.
 *
 * FEATURES & RATIONALE:
 * 1. Clang reads the file with the defines and headers of its own system
 *    (c_programs.cjs), so code the test build leaves out is listed all the same:
 *    it then has no test and says so.
 * 2. What a macro expands to is not in the file and is left alone, but an
 *    argument written here, and the operators around a macro, are mutated.
 * 3. The Windows headers make a tree of 200 MB: only the declarations of the
 *    file itself are parsed.
 * 4. A static assertion is left alone: changing one only yields a file that does
 *    not compile.
 * ==============================================================================
 */

'use strict';

const { spawnSync } = require('node:child_process');
const path = require('node:path');
const { REPO_ROOT } = require('../lib/repo-paths.cjs');
const { shippedArguments } = require('../test/lib/c_compilation.cjs');

const SWAPS = {
	'<': ['<=', '>='],
	'>': ['>=', '<='],
	'<=': ['<', '>'],
	'>=': ['>', '<'],
	'==': ['!='],
	'!=': ['==']
};
const LOGIC = { '&&': '||', '||': '&&' };
const ARITHMETIC = { '+': '-', '-': '+', '*': '/', '/': '*', '%': '*' };
const BITS = { '&': '|', '|': '&', '^': '&', '<<': '>>', '>>': '<<' };
const UPDATES = { '++': '--', '--': '++' };
const BOOLEANS = { true: 'false', false: 'true', TRUE: 'FALSE', FALSE: 'TRUE' };
// The declarations of a file are its tree's first level, printed with this indent.
const DECLARATION = '\n    {';
const NOTHING = new Set(['ImplicitCastExpr', 'ParenExpr', 'ConstantExpr', 'CStyleCastExpr']);
const SCALAR =
	/\*$|^(?:const )?(?:(?:un)?signed|int|long|short|char|_Bool|bool|float|double|enum)\b/;
const JUMPS = new Set(['BreakStmt', 'ContinueStmt', 'GotoStmt']);

/** Clang's tree of one file, as text. */
function dumpTree(file, root, shipped) {
	const { unit, args: given } = shipped(file, root);
	const args = [...given, '-w', '-fsyntax-only', '-Xclang', '-ast-dump=json'];
	const result = spawnSync('clang', [...args, path.join(root, unit)], {
		encoding: 'latin1',
		maxBuffer: Infinity
	});
	if (result.error) throw new Error(`clang could not run: ${result.error.message}`);
	if (result.status !== 0) throw new Error(`clang cannot read ${file}:\n${result.stderr}`);
	return result.stdout;
}

/**
 * Parses the declarations written in one file. A location names its file only
 * where it differs from the one printed before it, so the text is read in order.
 */
function* declarations(text, file) {
	const named = /"file": ("(?:[^"\\]|\\.)*")/g;
	const inside = JSON.stringify(file);
	let from = text.indexOf(DECLARATION);
	let current = '';
	while (from !== -1) {
		const next = text.indexOf(DECLARATION, from + 1);
		const end = next === -1 ? text.lastIndexOf('\n  ]') : next;
		const chunk = text.slice(from, end);
		// « includedFrom » names the file too: its value is not where the code stands.
		const names = [...chunk.replace(/"includedFrom": \{[^}]*\}/g, '').matchAll(named)];
		if (current === inside || names.some(([, name]) => name === inside))
			yield {
				tree: JSON.parse(chunk.trim().replace(/,$/, '')),
				before: JSON.parse(current || '""')
			};
		if (names.length > 0) current = names.at(-1)[1];
		from = next;
	}
}

/** The offset after the bracket closing the one at `open`, past strings and comments. */
function closing(source, open) {
	const skipped = /"(?:[^"\\\n]|\\.)*"|'(?:[^'\\\n]|\\.)*'|\/\*[\s\S]*?\*\/|\/\/[^\n]*|[()]/g;
	skipped.lastIndex = open;
	let depth = 0;
	for (let found = skipped.exec(source); found; found = skipped.exec(source)) {
		if (found[0] === '(') depth += 1;
		else if (found[0] === ')') depth -= 1;
		if (depth === 0) return found.index + 1;
	}
	throw new Error(`no bracket closes the one at ${open}`);
}

/** Where the next token starts, past blanks and comments. */
function nextToken(source, from) {
	const blank = /(?:\s|\\\n|\/\*[\s\S]*?\*\/|\/\/[^\n]*)*/y;
	blank.lastIndex = from;
	return from + blank.exec(source)[0].length;
}

/** Lists the mutants of one parsed file. */
class Lister {
	/** @param {string} source The file, one character per byte. */
	constructor(source, file) {
		Object.assign(this, { source, file, current: '', found: new Map(), body: null, within: null });
	}

	/** Places one printed location: its offsets when it is in the file, or null. */
	place(location) {
		if (!location || Object.keys(location).length === 0) return null;
		if (location.expansionLoc) {
			const spelled = this.place(location.spellingLoc);
			const expanded = this.place(location.expansionLoc);
			if (location.expansionLoc.isMacroArgExpansion && spelled) return spelled;
			if (!expanded) return null;
			const after = nextToken(this.source, expanded.end);
			const end = this.source[after] === '(' ? closing(this.source, after) : expanded.end;
			return { start: expanded.start, end, macro: true };
		}
		if (location.file) this.current = location.file;
		if (this.current !== this.file || location.offset === undefined) return null;
		return { start: location.offset, end: location.offset + location.tokLen };
	}

	/** Gives every node its range, in the order the locations were printed. */
	locate(node) {
		for (const [key, value] of Object.entries(node)) {
			if (key === 'loc') this.place(value);
			else if (key === 'range') {
				const begin = this.place(value.begin);
				const end = this.place(value.end);
				if (begin && end) node.at = { start: begin.start, end: end.end, first: begin, last: end };
			} else if (Array.isArray(value)) value.forEach((item) => this.locate(item));
			else if (value && typeof value === 'object') this.locate(value);
		}
	}

	/** Whether a node stands inside what a macro expands to. */
	expanded({ at }) {
		return !at || (at.first.macro && at.last.macro && at.first.start === at.last.start);
	}

	add(operator, start, end, replacement) {
		const original = this.source.slice(start, end);
		if (end <= start || original === replacement) return;
		// A macro using its argument twice shows the same text twice.
		this.found.set(`${start}:${end}:${replacement}`, {
			start,
			end,
			original,
			replacement,
			operator,
			// A literal given to a macro may be spelled in a « #define », where no line ever runs.
			global: !this.within || start < this.within.start || start >= this.within.end
		});
	}

	/** The operator standing between two operands. */
	between(left, right, text) {
		if (!left?.at || !right?.at) return null;
		let from = left.at.end;
		for (;;) {
			from = nextToken(this.source, from);
			if (from >= right.at.start) return null;
			if (this.source.startsWith(text, from)) return { start: from, end: from + text.length };
			if (this.source[from] !== ')') return null;
			from += 1;
		}
	}

	visit(node) {
		if (node.kind === 'StaticAssertDecl') return;
		if (node.kind === 'FunctionDecl') {
			const body = node.inner?.find(({ kind }) => kind === 'CompoundStmt');
			if (!body) return;
			this.body = node.type.qualType.replace(/\s*\(.*$/s, '');
			this.within = node.at;
			this.visit(body);
			Object.assign(this, { body: null, within: null });
			return;
		}
		this.mutate(node);
		(node.inner || []).forEach((inner) => this.visit(inner));
	}

	mutate(node) {
		const inner = node.inner || [];
		const { kind, opcode } = node;
		if (kind === 'BinaryOperator') this.binary(node, inner);
		else if (kind === 'CompoundAssignOperator') this.update(node, inner);
		else if (kind === 'UnaryOperator' && !this.expanded(node)) this.unary(node, opcode);
		else if (kind === 'ReturnStmt' && inner.length > 0) this.returned(inner[0]);
		else if (kind === 'ConditionalOperator') this.condition(inner[0], ['1', '0']);
		else if (/Literal$/.test(kind)) this.literal(node);
		this.statements(node, inner);
	}

	statements(node, inner) {
		const { kind } = node;
		if (kind === 'IfStmt') {
			this.condition(inner[0], ['1', '0']);
			inner.slice(1).forEach((branch) => this.statement(branch));
		}
		// Forced true, a loop never ends.
		else if (kind === 'WhileStmt') {
			this.condition(inner[0], ['0']);
			this.statement(inner.at(-1));
		} else if (kind === 'DoStmt') {
			this.condition(inner[1], ['0']);
			this.statement(inner[0]);
		} else if (kind === 'ForStmt') {
			if (inner[2]?.kind) this.condition(inner[2], ['0']);
			this.statement(inner.at(-1));
		} else if (['CaseStmt', 'DefaultStmt', 'LabelStmt'].includes(kind))
			this.statement(inner.at(-1));
		else if (kind === 'CompoundStmt') inner.forEach((child) => this.statement(child));
	}

	condition(node, forced) {
		if (!node?.at) return;
		for (const value of forced) this.add('condition', node.at.start, node.at.end, value);
	}

	/** Removes a call, an assignment or a jump standing alone. */
	statement(node) {
		if (!node?.at) return;
		let core = node;
		while (NOTHING.has(core.kind) && core.inner) core = core.inner.at(-1);
		const removable =
			core.kind === 'CallExpr' ||
			core.kind === 'CompoundAssignOperator' ||
			(core.kind === 'BinaryOperator' && core.opcode === '=') ||
			(core.kind === 'UnaryOperator' && UPDATES[core.opcode]) ||
			JUMPS.has(core.kind) ||
			(core.kind === 'ReturnStmt' && !core.inner);
		if (removable)
			this.add(JUMPS.has(core.kind) ? 'jump' : 'statement', node.at.start, node.at.end, '');
	}

	binary({ opcode }, [left, right]) {
		if (opcode === '=' || opcode === ',') return;
		const at = this.between(left, right, opcode);
		if (!at) return;
		for (const swap of SWAPS[opcode] || []) this.add('comparison', at.start, at.end, swap);
		if (LOGIC[opcode]) this.add('logic', at.start, at.end, LOGIC[opcode]);
		if (ARITHMETIC[opcode]) this.add('arithmetic', at.start, at.end, ARITHMETIC[opcode]);
		if (BITS[opcode]) this.add('bits', at.start, at.end, BITS[opcode]);
	}

	update({ opcode }, [left, right]) {
		const at = this.between(left, right, opcode);
		const plain = opcode.slice(0, -1);
		const swap = ARITHMETIC[plain] || BITS[plain];
		if (at && swap)
			this.add(ARITHMETIC[plain] ? 'arithmetic' : 'bits', at.start, at.end, `${swap}=`);
	}

	unary({ at, isPostfix }, opcode) {
		const start = isPostfix ? at.end - opcode.length : at.start;
		if (this.source.slice(start, start + opcode.length) !== opcode) return;
		if (UPDATES[opcode]) this.add('arithmetic', start, start + 2, UPDATES[opcode]);
		else if (opcode === '!') this.add('negation', start, start + 1, '');
		else if (opcode === '-') this.add('sign', start, start + 1, '');
		else if (opcode === '~') this.add('bits', start, start + 1, '');
	}

	/** Empties a returned value, unless it is empty already. */
	returned(node) {
		if (!node.at) return;
		const text = this.source.slice(node.at.start, node.at.end);
		if (/^(?:0[uUlL]*|NULL)$/.test(text) || BOOLEANS[text]) return;
		// A structure takes a zero of its own type; so does a type whose definition is not named here.
		const plain = SCALAR.test(typeOf(node));
		this.add('return', node.at.start, node.at.end, plain ? '0' : `(${this.body}){0}`);
	}

	literal(node) {
		if (!node.at) return;
		const { start, end } = node.at;
		const text = this.source.slice(start, end);
		if (node.at.first.macro) {
			if (BOOLEANS[text]) this.add('boolean', start, end, BOOLEANS[text]);
		} else if (node.kind === 'IntegerLiteral') this.add('number', start, end, incremented(text));
		else if (node.kind === 'FloatingLiteral') this.add('number', start, end, `(${text} + 1)`);
		else if (node.kind === 'CharacterLiteral') this.add('character', start, end, `(${text} + 1)`);
		else if (node.kind === 'StringLiteral') {
			const prefix = /^(?:L|u8|u|U)?/.exec(text)[0];
			this.add('string', start, end, `${prefix}${node.value.endsWith('""') ? '"mutated"' : '""'}`);
		}
	}
}

/** The type of an expression without its typedefs. */
const typeOf = ({ type }) => type.desugaredQualType || type.qualType;

/** An integer literal plus one, in its own base and with its own suffix. */
function incremented(text) {
	const [, digits, suffix] = /^(.*?)([uUlL]*)$/.exec(text);
	if (/^0[0-7]+$/.test(digits))
		return `0${(BigInt(`0o${digits.slice(1)}`) + 1n).toString(8)}${suffix}`;
	const next = BigInt(digits) + 1n;
	return `${/^0[xX]/.test(digits) ? `0x${next.toString(16).toUpperCase()}` : next}${suffix}`;
}

/**
 * Lists the mutants of one C file, in source order.
 * @param {string} source Its text.
 * @param {string} file Repository-relative path.
 * @param {string} [root] The tree holding it.
 * @param {(file: string, root: string) => {unit: string, args: string[]}} [shipped] How the release compiles it.
 * @returns {object[]} The mutants; « global » ones stand outside any function.
 */
function listCMutants(source, file, root = REPO_ROOT, shipped = shippedArguments) {
	// Clang counts bytes: the file is read as one character per byte, then counted again.
	const bytes = Buffer.from(source, 'utf8');
	const absolute = path.join(root, file);
	const lister = new Lister(bytes.toString('latin1'), absolute);
	for (const { tree, before } of declarations(dumpTree(file, root, shipped), absolute)) {
		lister.current = before;
		lister.locate(tree);
		lister.visit(tree);
	}
	const plain = bytes.length === source.length;
	const units = (offset) => (plain ? offset : bytes.toString('utf8', 0, offset).length);
	const starts = [...source.matchAll(/\n/g)].map(({ index }) => index);
	const lineAt = (offset) => {
		let low = 0;
		let high = starts.length;
		while (low < high) {
			const middle = (low + high) >> 1;
			if (starts[middle] < offset) low = middle + 1;
			else high = middle;
		}
		return low + 1;
	};
	return [...lister.found.values()]
		.sort((left, right) => left.start - right.start || left.end - right.end)
		.map((mutant) => {
			const start = units(mutant.start);
			const end = units(mutant.end);
			const line = lineAt(start);
			const endLine = lineAt(end - 1);
			return {
				...mutant,
				start,
				end,
				line,
				endLine,
				span: [line, endLine],
				original: source.slice(start, end)
			};
		});
}

module.exports = { listCMutants };
