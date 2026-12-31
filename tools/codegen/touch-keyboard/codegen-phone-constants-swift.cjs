// tools/codegen/touch-keyboard/codegen-phone-constants-swift.cjs

/**
 * ==============================================================================
 * MODULE: Shared Constants of the iOS Keyboard
 * DESCRIPTION:
 * Writes as Swift constants what both phone keyboards share and neither reads at
 * run time: what they are tuned by (tuning.json: distances, delays, limits,
 * short lists) and the texts they show (texts.json). Android compiles the same
 * files into Shared.Tuning and Shared.Texts (make-data.cjs), so the two
 * keyboards cannot drift apart. The engine of the dictionary, a package of its
 * own, has its numbers written for both systems here.
 *
 * FEATURES & RATIONALE:
 * 1. Constants, not a file read at run time: a finger that moves costs no lookup.
 * 2. A whole number is an Int and any other a Double, as Swift reads the literals.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const repoPaths = require('../../lib/repo-paths.cjs');

const touch = (name) =>
	repoPaths.abs('packages', 'features', 'touch-keyboard', 'catalog', 'common', name);
const core = (name) => repoPaths.abs('ergoptia.ios', 'src', 'core', '_generated', name);
const dictionary = (...parts) => repoPaths.abs('dictionary.package', ...parts);
const LIMITS = dictionary('catalog', 'common', 'limits.json');
const rel = (file) => path.relative(repoPaths.REPO_ROOT, file).split(path.sep).join('/');

const { texts, tuning } = require(repoPaths.abs('ergoptia.android', 'tools', 'make-data.cjs'));

const NAME = /^[a-z][A-Za-z0-9]*$/;

/** What each file becomes. */
const FILES = Object.freeze([
	{
		source: touch('tuning.json'),
		output: core('Tuning.swift'),
		type: 'Tuning',
		access: 'public ',
		says: 'What both phone keyboards are tuned by.'
	},
	{
		source: touch('texts.json'),
		output: core('Texts.swift'),
		type: 'Texts',
		access: 'public ',
		says: 'The texts both phone keyboards show; `with` fills a word in braces.'
	},
	{
		source: touch('modes.json'),
		output: core('ModeData.swift'),
		type: 'ModeData',
		access: 'public ',
		says: 'The modes both phone keyboards offer, and how their handles size them.'
	},
	{
		source: touch('edit_block.json'),
		output: core('BlockData.swift'),
		type: 'BlockData',
		access: 'public ',
		says: 'The block that edits a text: its keys, its places and its styles.'
	},
	{
		source: LIMITS,
		output: dictionary('src', 'ios', 'engine', '_generated', 'Limits.swift'),
		type: 'Limits',
		access: '',
		says: 'How far the engine of the dictionary reads.'
	}
]);

/** A list of objects as one list for each of their fields, in the same order: what make-data.cjs does for Android. */
function columnsOf(list, where) {
	const names = Object.keys(list[0]);
	for (const item of list)
		if (Object.keys(item).join() !== names.join())
			throw new Error(`${where}: every item needs ${names.join(', ')}`);
	return Object.fromEntries(names.map((name) => [name, list.map((item) => item[name])]));
}

/** The Swift type and literal of a text, or nothing. JSON writes a control character as \u0000, which Swift spells otherwise. */
const textLiteral = (value) =>
	typeof value === 'string' && !/\p{Cc}/u.test(value)
		? { type: 'String', text: JSON.stringify(value) }
		: undefined;

/** The type and literal of a list, of texts or of numbers all of them Double, and of lists of them; or nothing. */
function listLiteral(value) {
	if (typeof value === 'number' && Number.isFinite(value))
		return { type: 'Double', text: String(value) };
	if (typeof value === 'boolean') return { type: 'Bool', text: String(value) };
	if (!Array.isArray(value)) return textLiteral(value);
	const items = value.map(listLiteral);
	if (!items[0] || items.some((item) => item?.type !== items[0].type)) return undefined;
	return { type: `[${items[0].type}]`, text: `[${items.map(({ text }) => text).join(', ')}]` };
}

/** The Swift type and literal of a value. */
function literal(value, where) {
	if (typeof value === 'number' && Number.isFinite(value))
		return { type: Number.isInteger(value) ? 'Int' : 'Double', text: String(value) };
	const found = Array.isArray(value) ? listLiteral(value) : textLiteral(value);
	if (found) return found;
	throw new Error(`${where} is neither a number, a text nor a list of texts or of numbers`);
}

/** Whether what stands at the top of a file is one value, or a list of them, rather than a part with its own names. */
const isAlone = (value) =>
	typeof value !== 'object' || (Array.isArray(value) && typeof value[0] !== 'object');

/** The parts of a file, without its comment, their names checked. */
function partsOf(data, where) {
	const parts = Object.entries(data)
		.filter(([name]) => !name.startsWith('_'))
		.map(([name, values]) => [
			name,
			Array.isArray(values) && !isAlone(values) ? columnsOf(values, `${where}: ${name}`) : values
		]);
	for (const [part, values] of parts)
		for (const name of [part, ...(isAlone(values) ? [] : Object.keys(values))])
			if (!NAME.test(name))
				throw new Error(`${where}: ${part}.${name} is not written in lowerCamelCase`);
	return parts;
}

const header = (output, source) => `// ${rel(output)}

// AUTO-GENERATED by ${path.basename(__filename)}; do not edit.
// Source: ${path.basename(source)}, in the catalogue of the touch keyboard.
`;

/**
 * The Swift source of one file of constants.
 * @param {(typeof FILES)[number]} file What it becomes.
 * @param {Record<string, Record<string, number|string|string[]>>} data Each part with its values.
 * @returns {string} Swift source.
 * @throws {Error} When a value has another kind, or a name is not written like the others.
 */
function render({ source, output, type, access, says }, data) {
	const parts = partsOf(data, path.basename(source));
	const line = (name, value, where) => {
		const { type: kind, text } = literal(value, `${path.basename(source)}: ${where}`);
		return `${access}static let ${name}: ${kind} = ${text}`;
	};
	const alone = parts
		.filter(([, value]) => isAlone(value))
		.map(([name, value]) => `\t${line(name, value, name)}`);
	const enums = parts
		.filter(([, values]) => !isAlone(values))
		.map(([part, values]) => {
			const lines = Object.entries(values).map(
				([name, value]) => `\t\t${line(name, value, `${part}.${name}`)}`
			);
			return `\t${access}enum ${part[0].toUpperCase()}${part.slice(1)} {\n${lines.join('\n')}\n\t}`;
		});
	return `${header(output, source)}
/// ${says}
${access}enum ${type} {
${[...(alone.length ? [alone.join('\n')] : []), ...enums].join('\n\n')}
}
`;
}

/** The Java source of the numbers of the dictionary: the application compiles its own through make-data.cjs. */
function renderJava(output, data) {
	const lines = partsOf(data, path.basename(LIMITS)).flatMap(([part, values]) =>
		Object.entries(values).map(([name, value]) => {
			if (!Number.isInteger(value))
				throw new Error(`limits.json: ${part}.${name} is no whole number`);
			const constant = `${part}_${name}`.replace(/([a-z0-9])([A-Z])/g, '$1_$2').toUpperCase();
			return `\tstatic final int ${constant} = ${value};`;
		})
	);
	return `${header(output, LIMITS)}package ergopti.dictionary;

/** How far the engine of the dictionary reads. */
final class Limits {

${lines.join('\n')}

	private Limits() {}
}
`;
}

/** Writes a generated file, its folder made when it is the first one there. */
function write(output, text) {
	fs.mkdirSync(path.dirname(output), { recursive: true });
	fs.writeFileSync(output, text, 'utf8');
}

if (require.main === module) {
	const read = (file) => JSON.parse(fs.readFileSync(file, 'utf8'));
	const joined = { Tuning: tuning, Texts: texts };
	for (const file of FILES)
		write(file.output, render(file, joined[file.type]?.() ?? read(file.source)));
	const java = dictionary('_generated', 'android', 'engine', 'Limits.java');
	write(java, renderJava(java, read(LIMITS)));
	console.log('[OK] Generated the shared constants of the phone keyboards.');
}

module.exports = Object.freeze({ FILES, render, renderJava });
