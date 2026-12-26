// tools/lib/menu/menu-shared-delegation.cjs

/** Credits shared menu methods only through executable native require/call routes. */
'use strict';

const fs = require('fs');
const path = require('path');
const { scriptTokens, stripComments } = require('../drivers/script-source.cjs');

const MODULES = new Set(['menu.engine.personal_files', 'menu.engine.programmable_hotstrings']);
// Shared command builders: a driver hands its ports to the module's `build`, and
// the module's WIRING table names the command id each port answers. The ids live
// in the shared module, so a scan of the driver's own folder alone finds none.
const COMMAND_BUILDERS = new Set(['metrics.engine.view.menu_commands']);
const values = (source) => scriptTokens(source, '.lua');
const same = (tokens, index, expected) =>
	expected.every(
		(value, offset) =>
			tokens[index + offset]?.value === value &&
			(tokens[index + offset]?.kind !== 'string' || offset === expected.length - 2)
	);

/** Finds real member calls; a comment, string or method declaration is not a call. */
function calls(source, owner) {
	const tokens = values(source),
		result = new Set();
	for (let i = 0; i + 3 < tokens.length; i += 1) {
		if (
			tokens[i].kind === 'identifier' &&
			tokens[i].value === owner &&
			tokens[i + 1].value === '.' &&
			tokens[i + 2].kind === 'identifier' &&
			tokens[i + 3].value === '(' &&
			!['function', '.', ':'].includes(tokens[i - 1]?.value)
		)
			result.add(tokens[i + 2].value);
	}
	return result;
}

/** Splits the module's public methods, without crediting its unused neighbors. */
function methods(source) {
	const tokens = values(source),
		starts = [];
	for (let i = 0; i + 5 < tokens.length; i += 1) {
		if (
			same(tokens, i, ['function', 'M', '.', tokens[i + 3]?.value, '(']) &&
			tokens[i + 3].kind === 'identifier'
		)
			starts.push({ name: tokens[i + 3].value, at: tokens[i].start });
	}
	return new Map(
		starts.map((entry, index) => [
			entry.name,
			source.slice(entry.at, starts[index + 1]?.at ?? source.length)
		])
	);
}

/** A reached method must actually render, or delegate to a reached renderer. */
function renders(source) {
	const tokens = values(source);
	const templatePort = tokens.some(
		(token, i) =>
			token.kind === 'identifier' &&
			token.value === 'local' &&
			tokens[i + 1]?.kind === 'identifier' &&
			tokens[i + 1]?.value === 'manifest' &&
			tokens[i + 2]?.value === '=' &&
			tokens[i + 3]?.kind === 'identifier' &&
			tokens[i + 3]?.value === 'opts' &&
			tokens[i + 4]?.value === '.' &&
			tokens[i + 5]?.kind === 'identifier' &&
			tokens[i + 5]?.value === 'manifest'
	);
	return tokens.some(
		(token, i) =>
			token.kind === 'identifier' &&
			token.value === 'manifest' &&
			tokens[i + 1]?.value === '.' &&
			(tokens[i + 2]?.value === 'build' ||
				(tokens[i + 2]?.value === 'template_rows' &&
					templatePort &&
					!['.', ':', 'function'].includes(tokens[i - 1]?.value))) &&
			tokens[i + 2]?.kind === 'identifier' &&
			tokens[i + 3]?.value === '(' &&
			tokens[i + 4]?.kind === 'string'
	);
}

/** Returns callable table keys, rather than adding decorative identifiers to source. */
function handlerKeys(source) {
	const tokens = values(source),
		keys = new Set();
	for (let i = 0; i + 2 < tokens.length; i += 1) {
		if (
			tokens[i].kind === 'identifier' &&
			tokens[i + 1].value === '=' &&
			['command', 'mutation', 'function'].includes(tokens[i + 2].value)
		)
			keys.add(tokens[i].value);
		if (
			tokens[i].value === '[' &&
			tokens[i + 1].kind === 'string' &&
			tokens[i + 2].value === ']' &&
			tokens[i + 3]?.value === '=' &&
			['command', 'mutation', 'function'].includes(tokens[i + 4]?.value)
		)
			keys.add(tokens[i + 1].value);
	}
	return keys;
}

/** Index just past the bracket that closes the one opened at `open`, or -1. */
function closing(tokens, open) {
	let depth = 0;
	for (let i = open; i < tokens.length; i += 1) {
		if (tokens[i].kind !== 'symbol') continue;
		if (['(', '[', '{'].includes(tokens[i].value)) depth += 1;
		if ([')', ']', '}'].includes(tokens[i].value) && --depth === 0) return i + 1;
	}
	return -1;
}

/**
 * The command ids a shared builder wires, read from its WIRING table. A module
 * that does not bind COMMAND to the generated keys, has no `build` reading
 * M.WIRING, or names an id the generated table lacks wires nothing.
 * @param {string} shared Builder module source.
 * @returns {{src: string, handlers: Set<string>}|undefined}
 */
function wiredCommands(shared) {
	const { commandConstantId } = require('./menu-command-constant.cjs');
	const tokens = values(shared),
		at = (i, kind, value) => tokens[i]?.kind === kind && tokens[i].value === value;
	const binds = tokens.some(
		(token, i) =>
			at(i, 'identifier', 'local') &&
			at(i + 1, 'identifier', 'COMMAND') &&
			at(i + 2, 'symbol', '=') &&
			at(i + 3, 'identifier', 'require') &&
			at(i + 5, 'string', 'settings.engine.keys') &&
			at(i + 7, 'symbol', '.') &&
			at(i + 8, 'identifier', 'COMMAND') &&
			tokens[i + 9]?.value !== '.'
	);
	const build = methods(shared).get('build');
	const readsWiring =
		build !== undefined &&
		values(build).some(
			(token, i, body) =>
				token.kind === 'identifier' &&
				token.value === 'M' &&
				body[i + 1]?.value === '.' &&
				body[i + 2]?.value === 'WIRING'
		);
	const start = tokens.findIndex(
		(token, i) =>
			at(i, 'identifier', 'M') &&
			at(i + 1, 'symbol', '.') &&
			at(i + 2, 'identifier', 'WIRING') &&
			at(i + 3, 'symbol', '=') &&
			at(i + 4, 'symbol', '{') &&
			!['.', ':'].includes(tokens[i - 1]?.value)
	);
	if (!binds || !readsWiring || start < 0) return undefined;
	const end = closing(tokens, start + 4);
	if (end < 0) return undefined;
	const handlers = new Set();
	for (let i = start + 5; i < end; i += 1) {
		if (!at(i, 'identifier', 'id') || !at(i + 1, 'symbol', '=') || tokens[i - 1]?.value === '.')
			continue;
		const id =
			tokens[i + 2]?.kind === 'string'
				? tokens[i + 2].value
				: at(i + 2, 'identifier', 'COMMAND') && at(i + 3, 'symbol', '.')
					? commandConstantId('.lua', 'COMMAND', tokens[i + 4]?.value)
					: undefined;
		if (id === undefined) return undefined;
		handlers.add(id);
	}
	const src = stripComments(shared.slice(tokens[start].start, tokens[end - 1].end), '.lua');
	return { src, handlers };
}

/**
 * True when native source really calls `build` on the builder module: through
 * `require("module").build(...)` or a local bound to that require.
 * @param {object[]} tokens Native Lua tokens.
 * @param {string} module Builder module name.
 * @param {string} source Native source, for alias calls.
 * @returns {boolean}
 */
function callsBuilder(tokens, module, source) {
	return tokens.some((token, i) => {
		if (
			token.value !== 'require' ||
			token.kind !== 'identifier' ||
			tokens[i + 1]?.value !== '(' ||
			tokens[i + 2]?.kind !== 'string' ||
			tokens[i + 2].value !== module ||
			tokens[i + 3]?.value !== ')' ||
			['.', ':', 'function'].includes(tokens[i - 1]?.value)
		)
			return false;
		if (
			tokens[i + 4]?.value === '.' &&
			tokens[i + 5]?.kind === 'identifier' &&
			tokens[i + 5].value === 'build' &&
			tokens[i + 6]?.value === '('
		)
			return true;
		return (
			tokens[i - 1]?.value === '=' &&
			tokens[i - 2]?.kind === 'identifier' &&
			calls(source, tokens[i - 2].value).has('build')
		);
	});
}

/**
 * Resolves exact shared menu methods from production native sources, and the
 * WIRING table of each shared command builder whose `build` a native file calls.
 * @param {Array<{rel: string, src: string}>} sources Native production files.
 * @param {string} sharedRoot Shared Lua root.
 * @param {Function} readFile Optional independent fixture reader.
 * @returns {Array<{rel: string, src: string, handlers: Set<string>}>} Reached methods and wirings.
 */
function delegatedMenuSources(
	sources,
	sharedRoot,
	readFile = (file) => fs.readFileSync(file, 'utf8')
) {
	const result = [],
		seen = new Set();
	for (const native of sources) {
		if (!native.rel.endsWith('.lua')) continue;
		const tokens = values(native.src);
		for (const module of COMMAND_BUILDERS) {
			const rel = `${module}.WIRING`;
			if (seen.has(rel) || !callsBuilder(tokens, module, native.src)) continue;
			const wired = wiredCommands(
				readFile(path.join(sharedRoot, module.replaceAll('.', '/') + '.lua'))
			);
			if (wired === undefined) continue;
			seen.add(rel);
			result.push({ rel, ...wired });
		}
		for (let i = 0; i + 6 < tokens.length; i += 1) {
			if (
				tokens[i].kind !== 'identifier' ||
				tokens[i + 1]?.value !== '=' ||
				tokens[i + 2]?.value !== 'require' ||
				tokens[i + 3]?.value !== '(' ||
				tokens[i + 4]?.kind !== 'string' ||
				tokens[i + 5]?.value !== ')'
			)
				continue;
			const module = tokens[i + 4].value;
			if (!MODULES.has(module)) continue;
			const shared = readFile(path.join(sharedRoot, module.replaceAll('.', '/') + '.lua'));
			const bodies = methods(shared),
				reached = new Set();
			const visit = (name, visiting = new Set()) => {
				if (visiting.has(name) || !bodies.has(name)) return false;
				const body = bodies.get(name),
					children = [...calls(body, 'M')];
				const next = new Set(visiting).add(name);
				const childrenRender = children.map((child) => visit(child, next)).some(Boolean);
				if (!renders(body) && !childrenRender) return false;
				reached.add(name);
				return true;
			};
			for (const name of calls(native.src, tokens[i].value)) visit(name);
			for (const name of reached) {
				const rel = `${module}.${name}`;
				if (seen.has(rel)) continue;
				seen.add(rel);
				const src = stripComments(bodies.get(name), '.lua');
				result.push({ rel, src, handlers: handlerKeys(src) });
			}
		}
	}
	return result;
}

/** Unions independent incoming routes without extending an edge's visibility. */
function combineMenuVisibility(platforms, previous, incoming) {
	return platforms.filter(
		(platform) => (previous || []).includes(platform) || incoming.includes(platform)
	);
}

/**
 * Owns reusable lexical evidence for one immutable source within one scan.
 * @param {string} source Complete native producer source.
 * @param {string} extension Native source language.
 * @returns {Function} Section query preserving all original publication predicates.
 */
function menuTemplatePublicationReader(source, extension) {
	let tokens;
	return (section) => {
		if (extension === '.lua' && section === 'personal_info_editor_frame')
			return require('./menu-native-personal-info-binding.cjs').retainedPersonalInfoProjection(
				source
			);
		if (
			extension === '.lua' &&
			section === 'llm_download_shortcut_frame' &&
			require('./menu-native-download-binding.cjs').retainedNativeDownloadProjection(source)
		)
			return true;
		tokens ??= scriptTokens(source, extension);
		return tokens.some((token, i) => {
			if (token.kind !== 'identifier' || tokens[i - 1]?.value === 'function') return false;
			const lua =
				extension === '.lua' &&
				token.value === 'template_rows' &&
				tokens[i - 1]?.value === '.' &&
				tokens[i - 2]?.value === 'ManifestMenu' &&
				!['function', '.', ':'].includes(tokens[i - 3]?.value);
			const ahk =
				extension === '.ahk' &&
				token.value === 'MenuRenderer_TemplateRows' &&
				!['.', ':'].includes(tokens[i - 1]?.value);
			return (
				(lua || ahk) &&
				tokens[i + 1]?.value === '(' &&
				tokens[i + 2]?.kind === 'string' &&
				tokens[i + 2]?.value === section &&
				[',', ')'].includes(tokens[i + 3]?.value)
			);
		});
	};
}

/** Credits executable native template calls, never comments, strings or declarations. */
function publishesMenuTemplate(source, extension, section) {
	return menuTemplatePublicationReader(source, extension)(section);
}

/** Credits only one independently pinned selected group in its real native owner. */
function publishesSelectedMenuGroup(source, extension, section, definition, proof) {
	if (
		extension !== '.ahk' ||
		!proof ||
		!Array.isArray(definition) ||
		definition.length !== 1 ||
		!require('node:util').isDeepStrictEqual(definition, [proof.row]) ||
		proof.row?.type !== 'group' ||
		typeof proof.row.id !== 'string' ||
		proof.row.id === ''
	)
		return false;
	const loopSource = fs.readFileSync(
		path.join(__dirname, '../../test/test-ahk-loop-capture.cjs'),
		'utf8'
	);
	const start = loopSource.indexOf('function codeLines(src) {'),
		end = loopSource.indexOf('/**', start);
	if (start < 0 || end <= start) return false;
	const codeLines = require('node:vm').runInNewContext(
		loopSource.slice(start, end) + '\ncodeLines'
	);
	const executable = (text) => {
		const lines = codeLines(text);
		let line = 0,
			lineStart = 0,
			nextLine = text.indexOf('\n');
		return scriptTokens(text, '.ahk').filter((token) => {
			if (token.kind === 'string')
				return text.slice(token.start, token.end) === JSON.stringify(token.value);
			while (nextLine >= 0 && nextLine < token.start) {
				line += 1;
				lineStart = nextLine + 1;
				nextLine = text.indexOf('\n', lineStart);
			}
			const column = token.start - lineStart;
			return lines[line]?.slice(column, column + token.value.length) === token.value;
		});
	};
	const matches = (tokens, at, wanted) =>
		wanted.every(
			(token, offset) =>
				tokens[at + offset]?.kind === token.kind && tokens[at + offset]?.value === token.value
		);
	const tokens = executable(source),
		signature = scriptTokens(proof.owner_signature, '.ahk'),
		bodies = [];
	for (let at = 0; at < tokens.length; at++) {
		if (
			!matches(tokens, at, signature) ||
			source.slice(source.lastIndexOf('\n', tokens[at].start - 1) + 1, tokens[at].start).trim() !==
				''
		)
			continue;
		let depth = 1;
		for (let index = at + signature.length; index < tokens.length; index++) {
			if (tokens[index].kind !== 'symbol') continue;
			if (tokens[index].value === '{') depth++;
			if (tokens[index].value === '}') depth--;
			if (!depth) {
				bodies.push(source.slice(tokens[at + signature.length - 1].end, tokens[index].start));
				break;
			}
		}
	}
	if (bodies.length !== 1 || !bodies[0].trim()) return false;
	const body = executable(bodies[0]);
	const call = scriptTokens(proof.call, '.ahk');
	// The authored source proof must actually name this selected physical row.
	const method = call.findIndex(
		(token) => token.kind === 'identifier' && token.value === 'MenuRenderer_GroupRow'
	);
	if (
		method < 0 ||
		call[method + 1]?.value !== '(' ||
		call[method + 2]?.kind !== 'string' ||
		call[method + 2].value !== section ||
		call[method + 3]?.value !== ',' ||
		call[method + 4]?.kind !== 'string' ||
		call[method + 4].value !== proof.row.id
	)
		return false;
	let previous = -1;
	for (const statement of [proof.call, proof.handoff, proof.consumer]) {
		const wanted = scriptTokens(statement, '.ahk'),
			positions = [];
		for (let index = 0; index < body.length; index++) {
			if (matches(body, index, wanted) && !['.', ':'].includes(body[index - 1]?.value))
				positions.push(index);
		}
		if (positions.length !== 1 || positions[0] <= previous) return false;
		previous = positions[0];
	}
	return true;
}

module.exports = {
	delegatedMenuSources,
	combineMenuVisibility,
	menuTemplatePublicationReader,
	publishesMenuTemplate,
	publishesSelectedMenuGroup
};
