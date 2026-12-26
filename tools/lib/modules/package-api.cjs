// tools/lib/modules/package-api.cjs

/**
 * ==============================================================================
 * MODULE: Package Public API
 * DESCRIPTION:
 * Reads what a packed package lets its users write: its entries, and the type of
 * each name they export. The API gate (test-package-api.cjs) reads one packed
 * package to find what its declarations leave untyped, and two to find what the
 * newer one breaks for a program written against the older one.
 *
 * FEATURES & RATIONALE:
 * 1. TypeScript judges, not a text comparison: a reordered declaration, a new
 *    optional parameter or a new export breaks nobody, while a new required
 *    option or a member taken out of a result does.
 * 2. The declarations of the tarball are read, not the sources, because they are
 *    what a user's editor and compiler see.
 * 3. An exported type is judged through the functions and values that use it: only
 *    they say whether the user writes it or reads it, hence which way it may grow.
 * 4. A private member is no part of what a user writes, yet two copies of a class
 *    with one never match for TypeScript, so private members are left unread.
 * 5. `any` hides every change behind it, so it is reported as a gap of its own.
 * ==============================================================================
 */

'use strict';

const path = require('node:path');
const ts = require('typescript');

/** How a user's strict project reads the declarations. */
const OPTIONS = Object.freeze({
	target: ts.ScriptTarget.ES2022,
	module: ts.ModuleKind.NodeNext,
	moduleResolution: ts.ModuleResolutionKind.NodeNext,
	lib: ['lib.es2022.d.ts', 'lib.dom.d.ts'],
	types: [],
	strict: true,
	noEmit: true
});

/** A private member, as a declaration file writes it: its name alone. */
const PRIVATE_MEMBER = /^[ \t]*(?:private [^;(]*|#private);$/gm;

/** TypeScript's code for an import it cannot resolve, whose types would all be `any`. */
const UNRESOLVED_IMPORT = 2307;

/**
 * Reads files as the compiler does, declarations without their private members.
 * @returns {ts.CompilerHost} The host of a program.
 */
function declarationHost() {
	const host = ts.createCompilerHost(OPTIONS);
	const { readFile } = host;
	host.getSourceFile = (file, options) => {
		const text = readFile(file);
		if (text === undefined) return undefined;
		return ts.createSourceFile(file, text.replace(PRIVATE_MEMBER, ''), options, true);
	};
	return host;
}

/**
 * The declarations of each typed entry.
 * @param {Record<string, unknown>} exportsMap The published "exports".
 * @returns {Map<string, string>} Subpath to declaration file, inside the package.
 */
function typedEntries(exportsMap) {
	return new Map(
		Object.entries(exportsMap)
			.filter(([, target]) => target && typeof target === 'object' && 'types' in target)
			.map(([subpath, target]) => [subpath, target.types])
	);
}

/**
 * Loads the declarations of packages into one program, so their types compare.
 * @param {{folder: string, exports: Record<string, unknown>}[]} packages Unpacked packages.
 * @returns {{checker: ts.TypeChecker, entries: Map<string, ts.Symbol[]>[]}} The checker, and
 *   for each package the exported names of each typed entry.
 */
function load(packages) {
	const files = packages.map(({ folder, exports }) =>
		[...typedEntries(exports)].map(([subpath, file]) => [subpath, path.join(folder, file)])
	);
	const program = ts.createProgram(
		files.flat().map(([, file]) => file),
		OPTIONS,
		declarationHost()
	);
	const checker = program.getTypeChecker();
	const entries = files.map(
		(list) =>
			new Map(
				list.map(([subpath, file]) => {
					const source = program.getSourceFile(file);
					const module = source && checker.getSymbolAtLocation(source);
					if (!module) throw new Error(`${file} declares no module`);
					return [subpath, checker.getExportsOfModule(module)];
				})
			)
	);
	const unresolved = program
		.getSourceFiles()
		.filter((source) => packages.some(({ folder }) => source.fileName.startsWith(`${folder}/`)))
		.flatMap((source) => program.getSemanticDiagnostics(source))
		.filter(({ code }) => code === UNRESOLVED_IMPORT)
		.map(({ messageText }) => ts.flattenDiagnosticMessageText(messageText, ' '));
	if (unresolved.length > 0) throw new Error([...new Set(unresolved)].join('\n'));
	return { checker, entries };
}

/**
 * Follows a re-exported name to its declaration.
 * @param {ts.TypeChecker} checker The program's checker.
 * @param {ts.Symbol} symbol An exported name.
 * @returns {ts.Symbol} What it names.
 */
function declared(checker, symbol) {
	return symbol.flags & ts.SymbolFlags.Alias ? checker.getAliasedSymbol(symbol) : symbol;
}

/**
 * The type a user reads or writes under an exported name.
 * @param {ts.TypeChecker} checker The program's checker.
 * @param {ts.Symbol} symbol An exported name.
 * @returns {{value: ts.Type|null, type: ts.Type|null}} Its value's type and its own.
 */
function typesOf(checker, symbol) {
	const target = declared(checker, symbol);
	return {
		value: target.flags & ts.SymbolFlags.Value ? checker.getTypeOfSymbol(target) : null,
		type: target.flags & ts.SymbolFlags.Type ? checker.getDeclaredTypeOfSymbol(target) : null
	};
}

/**
 * Lists where the public API says `any`.
 * @param {string} folder The unpacked package.
 * @param {Record<string, unknown>} exportsMap Its "exports".
 * @returns {string[]} Each place, as a path from its entry.
 */
function untyped(folder, exportsMap) {
	const {
		checker,
		entries: [entries]
	} = load([{ folder, exports: exportsMap }]);
	const own = (symbol) =>
		(symbol.declarations ?? []).some(
			(declaration) => !path.relative(folder, declaration.getSourceFile().fileName).startsWith('..')
		);
	const places = [];
	const seen = new Set();
	const visit = (type, place) => {
		if (type.flags & ts.TypeFlags.Any) {
			places.push(place);
			return;
		}
		if (seen.has(type)) return;
		seen.add(type);
		if (type.isUnionOrIntersection()) for (const part of type.types) visit(part, place);
		if (!(type.flags & ts.TypeFlags.Object)) return;
		const parts = [...(type.aliasTypeArguments ?? []), ...checker.getTypeArguments(type)];
		for (const part of parts) visit(part, `${place}<>`);
		// The members of an array or a DOM node are the platform's, not the package's.
		if (type.symbol && !own(type.symbol)) return;
		for (const property of type.getProperties())
			visit(checker.getTypeOfSymbol(property), `${place}.${property.name}`);
		for (const { type: indexed } of checker.getIndexInfosOfType(type)) visit(indexed, `${place}[]`);
		for (const signature of [...type.getCallSignatures(), ...type.getConstructSignatures()]) {
			for (const parameter of signature.getParameters())
				visit(checker.getTypeOfSymbol(parameter), `${place}(${parameter.name})`);
			visit(signature.getReturnType(), `${place}()`);
		}
	};
	for (const [subpath, symbols] of entries)
		for (const symbol of symbols) {
			const { value, type } = typesOf(checker, symbol);
			for (const found of [value, type]) if (found) visit(found, `${subpath} ${symbol.name}`);
		}
	return places;
}

/**
 * Lists what a program written against the older package loses with the newer one.
 * @param {{folder: string, exports: Record<string, unknown>}} older The released package.
 * @param {{folder: string, exports: Record<string, unknown>}} newer The one to release.
 * @returns {string[]} Each breaking change.
 */
function breakingChanges(older, newer) {
	const gone = Object.keys(older.exports)
		.filter((subpath) => !(subpath in newer.exports))
		.map((subpath) => `the entry ${subpath} is gone`);
	const { checker, entries } = load([older, newer]);
	const [before, after] = entries;
	for (const [subpath, symbols] of before) {
		if (!(subpath in newer.exports)) continue;
		const offered = new Map((after.get(subpath) ?? []).map((symbol) => [symbol.name, symbol]));
		for (const symbol of symbols) {
			const label = `${subpath} ${symbol.name}`;
			const successor = offered.get(symbol.name);
			const was = typesOf(checker, symbol);
			const is = successor ? typesOf(checker, successor) : { value: null, type: null };
			if ((was.value && !is.value) || (was.type && !is.type)) gone.push(`${label} is gone`);
			else if (
				was.value &&
				!checker.isTypeAssignableTo(is.value, checker.getBaseTypeOfLiteralType(was.value))
			)
				gone.push(
					`${label} was ${checker.typeToString(was.value)} and is ${checker.typeToString(is.value)}`
				);
		}
	}
	return gone;
}

module.exports = Object.freeze({ typedEntries, untyped, breakingChanges });
