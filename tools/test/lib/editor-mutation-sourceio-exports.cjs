// tools/test/lib/editor-mutation-sourceio-exports.cjs

/**
 * ==============================================================================
 * MODULE: Layout Editor Source I/O Export Fixtures
 * DESCRIPTION:
 * The sources, the archive reader and the page globals the export checks of
 * test-editor-mutation-sourceio-*.cjs share. Loading it adds the two scripts an
 * export needs to those of the package.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const vm = require('node:vm');
const zlib = require('node:zlib');
const { loadEditorPackage, runScript, scriptPath } = require('./layout-editor-package.cjs');

const { IO, LayoutComposer, COMPOSER } = loadEditorPackage();
runScript(scriptPath(['src', 'web', 'layout_composer', 'target_export.js']));
runScript(scriptPath(['_generated', 'layout_editor', 'klc_generator.js']));
const globals = vm.runInThisContext(
	'({ Compiler: LayoutSourceCompiler, TargetCompiler: LayoutTargetCompiler, KbdDll: LayoutKbdDll, ' +
		'TABLES: LAYOUT_SOURCE_TABLES, generator: LayoutKlcGenerator })'
);

// ==========================
// ======= 1/ Sources =======
// ==========================

const WINDOWS = { locale: 'fr-FR', layout_id: '0000040c', dll_name: 'kbdemo' };
const DLL_ARCHES = ['x86', 'wow64', 'x64', 'arm64'];

const throwing = (error) => () => {
	throw error;
};

/** An editable source typing « a » and « A » on one key, with Windows metadata. */
function structured() {
	const doc = IO.create('demo', 'Demo');
	// Caps Lock changes nothing: a KLC refuses a key it leaves without a character.
	doc.layers[0].optional = ['caps_lock'];
	doc.layers[0].keys = { KeyA: { text: 'a' }, IntlBackslash: { text: '<' } };
	doc.layers.push({
		id: 'shift',
		required: ['shift'],
		optional: ['caps_lock'],
		keys: { KeyA: { text: 'A' }, IntlBackslash: { text: '>' } }
	});
	doc.exports = { windows: { ...WINDOWS } };
	return doc;
}

const XML = [
	'<?xml version="1.1" encoding="UTF-8"?>',
	'<!-- kept -->',
	'<keyboard group="126" id="-5" name="Kept">',
	'<layouts><layout first="0" last="0" mapSet="m" modifiers="mods"/></layouts>',
	'<modifierMap id="mods" defaultIndex="0">',
	'<keyMapSelect mapIndex="0"><modifier keys=""/></keyMapSelect>',
	'</modifierMap>',
	'<keyMapSet id="m"><keyMap index="0"><key code="0" output="a"/></keyMap></keyMapSet>',
	'</keyboard>',
	''
].join('\n');

/** A preserved import. */
const preserved = (convention = 'iso') => IO.importKeylayout(XML, 'kept', convention);

/** What a key of a .keylayout types on one level, read by the composer reader. */
function typed(xml, code, level = 'base') {
	const cell = LayoutComposer.parseSource('read', xml, 'iso', COMPOSER).cells[code][level];
	return cell && cell.text;
}

// ===========================
// ======= 2/ Archives =======
// ===========================

/**
 * The entries of a stored ZIP archive by name, read from its central directory
 * (PKWARE APPNOTE 4.3), each checked against its CRC-32.
 */
function unzip(bytes) {
	const buffer = Buffer.from(bytes);
	const end = buffer.length - 22;
	assert.equal(buffer.readUInt32LE(end), 0x06054b50, 'end of central directory');
	const entries = new Map();
	let at = buffer.readUInt32LE(end + 16);
	for (let index = 0; index < buffer.readUInt16LE(end + 10); index++) {
		assert.equal(buffer.readUInt32LE(at), 0x02014b50, 'central entry');
		const crc = buffer.readUInt32LE(at + 16);
		const size = buffer.readUInt32LE(at + 20);
		const nameSize = buffer.readUInt16LE(at + 28);
		const local = buffer.readUInt32LE(at + 42);
		const name = buffer.toString('utf8', at + 46, at + 46 + nameSize);
		const start = local + 30 + buffer.readUInt16LE(local + 26) + buffer.readUInt16LE(local + 28);
		const data = buffer.subarray(start, start + size);
		assert.equal(zlib.crc32(data), crc, name);
		assert.ok(!entries.has(name), `${name} once`);
		entries.set(name, data);
		at += 46 + nameSize;
	}
	return entries;
}

module.exports = {
	...globals,
	WINDOWS,
	DLL_ARCHES,
	XML,
	throwing,
	structured,
	preserved,
	typed,
	unzip
};
