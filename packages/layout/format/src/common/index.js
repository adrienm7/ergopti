// packages/layout/format/src/common/index.js

/**
 * ==============================================================================
 * MODULE: @ergopti/format
 * DESCRIPTION:
 * Builds the Ergopti layout source API (read, write, validate, compile) from
 * the browser model's classic scripts, run in one vm context in the order a
 * page loads them, with the TOML codec and the physical key tables the
 * compiler reads. Every input is passed in, so this file reads no file and
 * knows no repository path: the caller loads the scripts, the codec and the
 * tables (the repository's own binding, layout-source.cjs of its tools
 * library, does it there).
 * ==============================================================================
 */

'use strict';

const vm = require('node:vm');

/** The browser model's scripts, in the order a page loads them. */
const MODEL_SCRIPTS = Object.freeze([
	'composer_model.js',
	'source_model.js',
	'source_compiler.js',
	'source_emulation.js',
	'target_compiler.js',
	'target_export.js'
]);

/** The key tables the compiler reads. */
const TABLE_NAMES = Object.freeze(['macKeycodes', 'physicalKeys', 'hidUsages']);

/**
 * Runs the vendored TOML codec as the page runs it: a classic script writing `exports`.
 * @param {{filename: string, text: string}} codec The codec's script.
 * @returns {{parse: Function, stringify: Function}} The codec, in this realm.
 */
function loadCodec(codec) {
	const loaded = {};
	vm.compileFunction(codec.text, ['exports'], { filename: codec.filename })(loaded);
	if (typeof loaded.parse !== 'function' || typeof loaded.stringify !== 'function')
		throw new Error(`${codec.filename} does not define the TOML codec`);
	return loaded;
}

/**
 * Builds the layout source API.
 * @param {{scripts: {filename: string, text: string}[], codec: {filename: string, text: string},
 * tables: {macKeycodes: object, physicalKeys: object, hidUsages: object}}} input The
 * model's scripts in MODEL_SCRIPTS order, the TOML codec's script and the key tables.
 * @returns {object} The source model with its compiler, composer, emulation and exports.
 */
function createLayoutSource({ scripts, codec, tables }) {
	const names = scripts.map((script) => script.filename.split(/[\\/]/).pop());
	if (names.join('\n') !== MODEL_SCRIPTS.join('\n'))
		throw new Error(`the model scripts must be ${MODEL_SCRIPTS.join(', ')}, in that order`);
	for (const name of TABLE_NAMES)
		if (!tables || typeof tables[name] !== 'object' || tables[name] === null)
			throw new Error(`the key tables lack ${name}`);
	const toml = loadCodec(codec);
	const context = vm.createContext({});
	for (const script of scripts)
		vm.runInContext(script.text, context, { filename: script.filename });
	const model = vm.runInContext('LayoutSource', context);
	const compiler = vm.runInContext('LayoutSourceCompiler', context);
	const composer = vm.runInContext('LayoutComposer', context);
	const emulation = vm.runInContext('LayoutSourceEmulation', context);
	const targetExport = vm.runInContext('LayoutTargetExport', context);
	const targetCompiler = vm.runInContext('LayoutTargetCompiler', context);
	return {
		...model,
		composer,
		emulation,
		targetExport,
		targetCompiler,
		tables,
		read: (text) => model.read(text, toml),
		write: (source) => model.write(source, toml),
		importStructured: (text, id, convention) =>
			compiler.importStructured(text, id, convention, tables),
		compileKeylayout: (source, options) => compiler.compileKeylayout(source, tables, options),
		exportMacos: (source, format, icons) => compiler.exportMacos(source, tables, format, icons),
		compileEmulation: (source, options) => compiler.compileEmulation(source, tables, options),
		driverOmissions: (source, platform, omitted) =>
			compiler.driverOmissions(source, tables, platform, omitted),
		targetKeylayout: (source, platform) => compiler.targetKeylayout(source, tables, platform),
		target: (source, platform) => targetCompiler.target(source, tables, platform),
		hostTarget: (source) => targetCompiler.hostTarget(source, tables)
	};
}

module.exports = Object.freeze({ MODEL_SCRIPTS, TABLE_NAMES, createLayoutSource });
