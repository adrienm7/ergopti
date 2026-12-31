// tools/test/outside_lots/pages/browser_packages.test.cjs

/**
 * ==============================================================================
 * MODULE: Browser Packages Test
 * DESCRIPTION:
 * What pages take from the packages: the hotstrings by section, the names of the keys,
 * the sums of the shared core and the layouts one can try, each on data of its own.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { test } = require('node:test');
const { fileURLToPath, pathToFileURL } = require('node:url');
const repoPaths = require('../../../lib/repo-paths.cjs');
const { pageScripts, plain } = require('../support/page_scripts.cjs');

// The folder of the sources, in every package.
const SOURCES = 'src';
const at = (...names) => repoPaths.abs('packages', ...names);
// What reads the catalog is given text, as a reader of TOML asks for.
const textParse = (text) => {
	assert.equal(typeof text, 'string');
	return JSON.parse(text);
};
const own = { license: 'MIT', credit: 'Ergopti', url: null };

/** A catalog of hotstrings in a folder of its own, written as JSON. */
function hotstrings(act) {
	const root = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-catalog-'));
	const write = (name, value) => {
		const file = path.join(root, name);
		fs.mkdirSync(path.dirname(file), { recursive: true });
		fs.writeFileSync(file, typeof value === 'string' ? value : JSON.stringify(value));
	};
	const rule = (output, more) => ({ output, is_word: true, auto_expand: false, ...more });
	write('common/catalogue/_index.toml', {
		menu: { categories_order: ['magickey', 'symbols'] },
		languages: { order: ['french'], french: { locale: 'fr', categories_order: ['mail'] } }
	});
	write('common/catalogue/magickey.toml', {
		_meta: { sections_order: ['one', 'in_code'], sections: { one: { en: 'One' } } },
		one: [
			{ a: rule('A'), b: rule('B', { is_case_sensitive: true, conflicts: ['x'] }) },
			{ c: rule('C', { is_case_sensitive_strict: true, auto_expand: true, is_word: false }) }
		]
	});
	write('common/catalogue/symbols.toml', {
		_meta: { sections_order: ['keys', 'names'] },
		keys: [{ k: rule('a{Enter}') }],
		names: [{ n: rule('a{Left 2}') }]
	});
	write('languages/french/mail.toml', {
		_meta: { sections_order: ['pro'] },
		pro: [{ m: rule('M') }]
	});
	const licenses = { 'symbols.keys': { license: 'L', credit: 'C', url: 'U' } };
	return Promise.resolve(act({ root, write, licenses })).finally(() =>
		fs.rmSync(root, { recursive: true, force: true })
	);
}

const INFOS = [
	{ id: 'magic_key.one', language: null, title: { en: 'One' }, count: 3, ...own },
	{ id: 'symbols.keys', language: null, title: {}, count: 1, license: 'L', credit: 'C', url: 'U' },
	{ id: 'symbols.names', language: null, title: {}, count: 1, ...own },
	{ id: 'french_mail.pro', language: 'fr', title: {}, count: 1, ...own }
];

/** What both entries of the hotstrings answer for that catalog. */
function holds({ listSections, readSection }) {
	assert.deepEqual(listSections(), INFOS);
	assert.deepEqual(listSections('fr'), [INFOS[3]]);
	assert.deepEqual(listSections(null), INFOS.slice(0, 3));
	assert.throws(() => listSections('xx'), { message: 'hotstring catalog: no section in « xx »' });
	const rule = (trigger, output, more) => ({
		trigger,
		output,
		wordStart: true,
		immediate: false,
		caseSensitive: false,
		conformCase: true,
		conflicts: [],
		...more
	});
	assert.deepEqual(readSection('magic_key.one'), [
		rule('a', 'A'),
		rule('b', 'B', { conformCase: false, conflicts: ['x'] }),
		rule('c', 'C', { wordStart: false, immediate: true, caseSensitive: true, conformCase: false })
	]);
	assert.throws(() => readSection('magic_key.in_code'), {
		message: 'hotstring catalog: unknown section « magic_key.in_code »; see listSections()'
	});
	for (const [id, output] of [
		['symbols.keys', 'a{Enter}'],
		['symbols.names', 'a{Left 2}']
	])
		assert.throws(() => readSection(id), {
			message: `hotstring catalog: ${id} presses a key in "${output}"`
		});
}

test('a catalog of hotstrings lists its sections and reads their rules', () =>
	hotstrings(async ({ root, licenses }) => {
		const file = at('features/hotstrings/src/node/catalog.js');
		const { createCatalog } = await import(pathToFileURL(file).href);
		holds(createCatalog({ root, parse: textParse, licenses }));
	}));

test('the installed package reads the catalog beside it', () =>
	hotstrings(async ({ root, write, licenses }) => {
		// The place each file has in the repository: a copy anywhere else is not seen as this module.
		const place = repoPaths.expand('{packages}/features/hotstrings');
		const from = at('features/hotstrings/src');
		const copy = (name) =>
			write(`${place}/${SOURCES}/${name}`, fs.readFileSync(path.join(from, name), 'utf8'));
		for (const name of ['node/catalog.js', 'node/installed_catalog.js']) copy(name);
		for (const name of fs.readdirSync(path.join(from, 'web')))
			if (name.endsWith('.js')) copy(`web/${name}`);
		for (const name of ['common', 'languages'])
			fs.renameSync(path.join(root, name), path.join(root, place, name));
		write(`${place}/package.json`, { type: 'module' });
		write(`${place}/${SOURCES}/node/smol-toml.cjs`, 'exports.parse = JSON.parse;');
		write(`${place}/${SOURCES}/node/section_licenses.json`, { sections: licenses });
		const installed = path.join(root, place, SOURCES, 'node/installed_catalog.js');
		holds(await import(pathToFileURL(installed).href));
	}));

test('the names of the keys are read both ways, and nothing is guessed', async () => {
	const file = at('features/tap-hold/src/web/keys.js');
	const { createKeyNames } = await import(pathToFileURL(file).href);
	const names = createKeyNames({
		catalog: [
			{ id: 'caps_lock', code: 'CapsLock' },
			{ id: 'alt_left', code: 'AltLeft' }
		],
		modifier_keys: { alt_left: { role: 'alt' } }
	});
	assert.deepEqual(['CapsLock', 'KeyA'].map(names.keyOfCode), ['caps_lock', 'KeyA']);
	assert.deepEqual(['caps_lock', 'x'].map(names.codeOfKey), ['CapsLock', 'x']);
	assert.deepEqual(['alt_left', 'caps_lock'].map(names.modifierRole), ['alt', null]);
	assert.deepEqual([...names.catalogIds], ['caps_lock', 'alt_left']);
	assert.ok(Object.isFrozen(names));
	for (const odd of ['', undefined, 7]) {
		assert.throws(() => names.keyOfCode(odd), {
			name: 'TypeError',
			message: 'a KeyboardEvent.code is required'
		});
		assert.throws(() => names.codeOfKey(odd), {
			name: 'TypeError',
			message: 'a key name is required'
		});
	}
	for (const odd of [
		undefined,
		{ modifier_keys: {} },
		{ catalog: 'x', modifier_keys: {} },
		{ catalog: [] }
	])
		assert.throws(() => createKeyNames(odd), {
			message: 'createKeyNames needs the generated TAP_HOLD_DATA'
		});
	const entry = await import(pathToFileURL(at('features/tap-hold/src/web/index.js')).href);
	const preset = { a: { tap: 'b' } };
	const copy = entry.recommendedBindings({ preset });
	assert.deepEqual(copy, preset);
	assert.notEqual(copy.a, preset.a, 'the caller may change its own');
	assert.deepEqual(entry.recommendedBindings(), entry.TAP_HOLD_DATA.preset);
	for (const odd of [null, {}])
		assert.throws(() => entry.recommendedBindings(odd), {
			name: 'TypeError',
			message: 'the data has no preset'
		});
});

test('the sums ask the shared core in its own memory', async () => {
	const { openSums } = await import(pathToFileURL(at('core/ergopti-core/src/web/index.mjs')).href);
	const memory = { buffer: new ArrayBuffer(8192) };
	const asked = [];
	const core = (version, answer) => ({
		memory,
		ergopti_core_abi_version: () => version,
		ergopti_buffer: (size) => (asked.push(size), size === 4096 ? 100 : 5000),
		ergopti_sum(input, written, separator, output, capacity) {
			const text = Buffer.from(memory.buffer, input, written).toString();
			asked.push([text, separator, capacity]);
			if (typeof answer === 'number') return answer;
			return new TextEncoder().encodeInto(answer, new Uint8Array(memory.buffer, output)).written;
		}
	});
	const { instantiate } = WebAssembly;
	const open = async (...given) => {
		WebAssembly.instantiate = async (bytes) => {
			assert.equal(bytes, 'bytes');
			return { instance: { exports: core(...given) } };
		};
		try {
			return await openSums('bytes');
		} finally {
			WebAssembly.instantiate = instantiate;
		}
	};
	const sums = await open(1, '62,5 €');
	assert.equal(sums.sum('é 1+1=', ','), '62,5 €');
	assert.deepEqual(asked, [4096, 64, ['é 1+1=', 44, 64]]);
	assert.equal(sums.sum('x'.repeat(4096), ','), '62,5 €');
	assert.throws(() => sums.sum('x'.repeat(4097), ','), {
		message: 'a text over 4096 bytes reached the sums'
	});
	assert.equal((await open(1, -1)).sum('1', '.'), null);
	assert.equal((await open(1, 0)).sum('1', '.'), '');
	const refused = await open(1, -2);
	assert.throws(() => refused.sum('1', '.'), { message: 'the shared core refused the call: -2' });
	await assert.rejects(open(2, ''), {
		message: 'the shared core speaks interface 2, this adapter 1'
	});
});

test('a layout is typed as its rows and its dead keys say', () => {
	const file = repoPaths.abs('lab', SOURCES, 'common/layout_try/typing.js');
	const { create, LEVELS } = pageScripts([file])('LAYOUT_TRY_TYPING');
	assert.deepEqual(plain(LEVELS), ['base', 'shift', 'altgr', 'shift_altgr']);
	const layout = {
		id: 'mine',
		rows: {
			KeyA: ['a', 'A', 'æ', 'Æ'],
			KeyI: ['i', 'İ', '1', '1'],
			KeyE: ['e', 'E'],
			Quote: [{ dead: 'hat' }, { dead: 'dots' }, null, ''],
			KeyX: [{ dead: 'none' }],
			Space: [' ']
		},
		dead: {
			hat: { ' ': '^', a: 'â', 'dead:dots': { dead: 'both' }, e: { dead: 'lost' } },
			dots: { a: 'ä', 'dead:hat': 'x' },
			both: { ' ': '~', a: 'ấ' }
		}
	};
	const typist = create(layout);
	const press = (code, held) => plain(typist.press(code, held));
	const typed = (text, pending = null) => ({ owned: true, text, pending });
	assert.deepEqual(press('KeyA'), typed('a'));
	assert.deepEqual(press('KeyA', { shift: true }), typed('A'));
	assert.deepEqual(press('KeyA', { altgr: true }), typed('æ'));
	assert.deepEqual(press('KeyA', { altgr: true, shift: true }), typed('Æ'));
	assert.deepEqual(press('KeyA', { caps: true }), typed('A'));
	assert.deepEqual(press('KeyA', { caps: true, altgr: true }), typed('Æ'));
	assert.deepEqual(press('KeyA', { caps: true, shift: true }), typed('A'));
	assert.deepEqual(press('KeyI', { caps: true }), typed('i'), 'Caps Lock shifts plain letters');
	assert.deepEqual(press('KeyI', { caps: true, altgr: true }), typed('1'));
	assert.deepEqual(press('Quote', { caps: true }), typed('', 'hat'));
	assert.equal(typist.pending(), '^');
	assert.deepEqual(press('Enter'), { owned: false, text: '', pending: 'hat' });
	assert.deepEqual(press('KeyA'), typed('â'));
	assert.equal(typist.pending(), null);
	press('Quote');
	assert.deepEqual(press('KeyI'), typed('^i'), 'without a rule, both are typed');
	press('Quote');
	assert.deepEqual(press('Quote', { altgr: true }), typed('', 'hat'), 'an empty key types nothing');
	assert.deepEqual(press('Quote', { altgr: true, shift: true }), typed('', 'hat'));
	assert.deepEqual(press('Quote', { shift: true }), typed('', 'both'));
	assert.deepEqual(press('KeyA'), typed('ấ'));
	press('Quote', { shift: true });
	assert.equal(typist.pending(), '');
	assert.deepEqual(press('Quote'), typed('x'));
	press('Quote', { shift: true });
	assert.deepEqual(press('Quote', { shift: true }), typed('', 'dots'));
	assert.deepEqual(press('KeyI'), typed('i'));
	press('Quote');
	assert.deepEqual(press('Quote'), typed('^', 'hat'));
	typist.reset();
	assert.deepEqual(press('Space'), typed(' '));
	const undeclared = (name) => ({
		message: `layout try: mine names the undeclared dead key ${name}`
	});
	assert.throws(() => press('KeyX'), undeclared('none'));
	press('Quote');
	assert.throws(() => press('KeyE'), undeclared('lost'));
	press('Quote');
	assert.throws(() => press('KeyX'), undeclared('none'));
	assert.deepEqual([typist.owns('KeyA'), typist.owns('toString')], [true, false]);
	assert.deepEqual(
		['base', 'shift', 'altgr', 'shift_altgr'].map((level) => typist.legend('Quote', level)),
		['^', '', '', '']
	);
	assert.deepEqual([typist.legend('KeyA', 'altgr'), typist.legend('Enter', 'base')], ['æ', '']);
	assert.throws(() => typist.legend('KeyA', 'other'), { message: 'layout try: no level other' });
	assert.deepEqual(
		[undefined, { shift: true }, { altgr: true }, { shift: true, altgr: true }].map(typist.level),
		plain(LEVELS)
	);
	assert.deepEqual(plain(create({ id: 'bare', rows: { KeyA: ['a'] } }).press('KeyA')), typed('a'));
	for (const odd of [undefined, { rows: {} }, { id: 'x' }, { id: 'x', rows: 'y' }])
		assert.throws(() => create(odd), { message: 'layout try: a layout needs an id and its rows' });
});

test('a rule a table only inherits is no rule of the dead key', () => {
	const file = repoPaths.abs('lab', SOURCES, 'common/layout_try/typing.js');
	const { create } = pageScripts([file])('LAYOUT_TRY_TYPING');
	const hat = Object.assign(Object.create({ a: 'â' }), { ' ': '^' });
	const typist = create({ id: 'mine', rows: { D: [{ dead: 'hat' }], A: ['a'] }, dead: { hat } });
	typist.press('D', {});
	assert.equal(typist.press('A', {}).text, '^a');
});

test('the entry of the Optimot package names the file the registry holds', async () => {
	const folder = 'layout/layout-optimot';
	const entry = await import(pathToFileURL(at(folder, SOURCES, 'common/index.js')).href);
	const registry = JSON.parse(
		fs.readFileSync(at('layout/layouts/catalog/common/index.json'), 'utf8')
	);
	const { version, keycode_convention } = registry.layouts.find(({ id }) => id === 'optimot');
	assert.deepEqual([entry.LAYOUT_VERSION, entry.KEYCODE_CONVENTION], [version, keycode_convention]);
	const { include } = JSON.parse(fs.readFileSync(at(folder, 'package.json'), 'utf8')).publishConfig;
	const file = path.relative(at(folder), fileURLToPath(entry.keylayoutUrl));
	assert.match(include[file], /\.keylayout$/, 'the packer puts the file where the entry looks');
});
