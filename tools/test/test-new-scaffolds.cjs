// tools/test/test-new-scaffolds.cjs

/**
 * ==============================================================================
 * MODULE: Feature Scaffolds Gate
 * DESCRIPTION:
 * Plans each `npm run new:*` feature scaffold against the real tree, in
 * memory, and checks what it would write:
 * 1. new:locale-key puts the key at one place in all 21 catalogues, French
 *    translated, the others pending and listed one by one in the allowlist;
 * 2. new:hotstring puts the rule in its section and its regression sentence
 *    in the vectors;
 * 3. new:geometry writes a geometry the keyviz suite accepts: the plan is
 *    written into a copy of the package and its tests run there;
 * 4. new:action writes a row the action catalogue generator accepts and its
 *    label key.
 * Each scaffold's refusals are proven too, so a gate that passes has seen
 * them refuse.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const toml = require('smol-toml');
const repoPaths = require('../lib/repo-paths.cjs');
const lib = require('../maintainer/scaffold-lib.cjs');
const localeKey = require('../maintainer/new-locale-key.cjs');
const hotstring = require('../maintainer/new-hotstring.cjs');
const geometry = require('../maintainer/new-geometry.cjs');
const action = require('../maintainer/new-action.cjs');

const ROOT = repoPaths.REPO_ROOT;
const localeTexts = lib.readTexts(ROOT, lib.localeInputs(ROOT));
const order = JSON.parse(localeTexts[lib.ORDER_REL]).order;

// ----- 1. new:locale-key -----
const key = 'menu.about.zz_scaffold_probe';
const planned = localeKey.plan(localeTexts, { key, en: 'Probe', fr: 'Sonde' });
assert.equal(Object.keys(planned).length, order.length + 1);
const positions = new Set();
for (const code of order) {
	const catalogue = JSON.parse(planned[`${lib.LOCALES_REL}/${code}.json`]);
	assert.equal(catalogue[key], code === 'fr' ? 'Sonde' : 'Probe', code);
	positions.add(Object.keys(catalogue).indexOf(key));
	assert.equal(
		Object.keys(catalogue).length,
		Object.keys(JSON.parse(localeTexts[`${lib.LOCALES_REL}/${code}.json`])).length + 1
	);
}
assert.equal(positions.size, 1, 'the key sits at one place in every catalogue');
const en = Object.keys(JSON.parse(planned[`${lib.LOCALES_REL}/en.json`]));
assert.ok(en[en.indexOf(key) - 1].startsWith('menu.about.'), 'the key follows its closest sibling');
const pending = JSON.parse(planned[lib.ALLOWLIST_REL]).entries[key];
assert.equal(pending.reason, lib.PENDING);
assert.deepEqual(pending.locales, order.filter((c) => c !== 'en' && c !== 'fr').sort());
assert.throws(
	() => localeKey.plan(localeTexts, { key: 'Bad Key', en: 'a', fr: 'b' }),
	/dotted lowercase/
);
assert.throws(
	() => localeKey.plan(localeTexts, { key: '_meta.name', en: 'a', fr: 'b' }),
	/dotted lowercase|already exists/
);
assert.throws(() => localeKey.plan(localeTexts, { key, en: 'Probe', fr: '' }), /French text/);
assert.throws(() => localeKey.plan(localeTexts, { key, en: 'Probe', fr: 'Probe' }), /translate it/);

// ----- 2. new:hotstring -----
const pack = 'french/magickey';
const packRel = hotstring.packPath(pack);
const hotstringTexts = lib.readTexts(ROOT, [packRel, hotstring.VECTORS_REL]);
const section = Object.entries(toml.parse(hotstringTexts[packRel])).find(([, v]) =>
	Array.isArray(v)
)[0];
const rule = hotstring.plan(hotstringTexts, {
	pack,
	section,
	trigger: 'zzprobe★',
	output: 'sonde',
	flags: { word: true, 'auto-expand': true }
});
const parsedRules = toml.parse(rule[packRel])[section];
assert.deepEqual(
	{ ...parsedRules.find((t) => Object.hasOwn(t, 'zzprobe★'))['zzprobe★'] },
	{
		output: 'sonde',
		is_word: true,
		auto_expand: true,
		is_case_sensitive: false,
		final_result: false
	}
);
const vector = JSON.parse(rule[hotstring.VECTORS_REL]).vectors.at(-1);
assert.deepEqual(
	[vector.typed, vector.expected, vector.sections],
	['zzprobe★', 'sonde', [`french_magickey.${section}`]]
);
assert.throws(
	() =>
		hotstring.plan(hotstringTexts, {
			pack,
			section: 'no_such_section',
			trigger: 'x',
			output: 'y',
			flags: {}
		}),
	/no section/
);
const existing = Object.keys(toml.parse(hotstringTexts[packRel])[section][0])[0];
assert.throws(
	() =>
		hotstring.plan(hotstringTexts, { pack, section, trigger: existing, output: 'y', flags: {} }),
	/already has the trigger/
);
assert.throws(() => hotstring.packPath('../x'), /write <language>\/<file>/);

// ----- 3. new:geometry -----
const geometryTexts = lib.readTexts(ROOT, geometry.inputs());
assert.throws(
	() => geometry.plan(geometryTexts, { id: 'ortho_4x12', name: 'Planck', from: 'ortho_4x12' }),
	/already exists/
);
assert.throws(
	() => geometry.plan(geometryTexts, { id: 'zz_probe', name: 'Probe', from: 'nope' }),
	/not a geometry/
);
assert.throws(
	() => geometry.plan(geometryTexts, { id: 'Bad', name: 'Probe', from: 'ortho_4x12' }),
	/snake_case/
);
const board = geometry.plan(geometryTexts, {
	id: 'zz_probe_board',
	name: "Probe's board",
	from: 'ortho_4x12'
});
// The npm package's file list names the new module, or the tarball gate refuses it.
const packed = (texts) =>
	JSON.parse(texts[geometry.TARBALLS_REL]).packages['@ergopti/keyviz'].files;
const [packedBefore, packedAfter] = [packed(geometryTexts), packed(board)];
for (const [before, after, name] of [
	[packedBefore, packedAfter, 'zz-probe-board.js'],
	[packedBefore.types, packedAfter.types, 'zz-probe-board.d.ts']
])
	assert.deepEqual(
		after.src.common.geometries,
		{ ...before.src.common.geometries, [name]: true },
		`the npm file list gains ${name} alone`
	);
const keyviz = path.join(ROOT, repoPaths.rel('packages'), 'layout', 'keyviz');
const scratch = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-new-geometry-'));
try {
	const copy = path.join(scratch, 'keyviz');
	fs.cpSync(keyviz, copy, {
		recursive: true,
		filter: (src) => !src.includes(`${path.sep}node_modules`)
	});
	const keyvizRel = path.relative(ROOT, keyviz).split(path.sep).join('/');
	for (const [rel, text] of Object.entries(board)) {
		if (!rel.startsWith(`${keyvizRel}/`)) continue;
		const target = path.join(copy, rel.slice(keyvizRel.length + 1));
		fs.mkdirSync(path.dirname(target), { recursive: true });
		fs.writeFileSync(target, text, 'utf8');
	}
	const run = spawnSync(
		process.execPath,
		[
			'--test',
			'tests/common/unit/geometry.test.js',
			'tests/common/unit/geometry-zz-probe-board.test.js'
		],
		{
			cwd: copy,
			encoding: 'utf8'
		}
	);
	assert.equal(run.status, 0, `${run.stdout}\n${run.stderr}`);
} finally {
	fs.rmSync(scratch, { recursive: true, force: true });
}

// ----- 4. new:action -----
const actionTexts = lib.readTexts(ROOT, action.inputs(ROOT));
const request = {
	id: 'zz_probe_action',
	group: 'edition',
	en: 'Probe action',
	fr: 'Action sonde',
	ahk: 'ctrl+shift+F9',
	hs: 'cmd+shift+f9',
	linux: 'ctrl+shift+F9'
};
const added = action.plan(actionTexts, request);
const catalogueText = added[action.CATALOGUE_REL];
const parsedCatalogue = toml.parse(catalogueText);
assert.deepEqual(JSON.parse(JSON.stringify(parsedCatalogue.sg_actions.zz_probe_action)), {
	platform: 'all',
	emit_ahk_key: 'F9',
	emit_ahk_mods: ['ctrl', 'shift'],
	emit_hs_key: 'f9',
	emit_hs_mods: ['cmd', 'shift'],
	emit_linux: 'ctrl+shift+F9'
});
// The macOS menu test replays a frozen projection: the action has its row in every language.
const frozen = JSON.parse(actionTexts[action.PROJECTION_REL]);
const projected = JSON.parse(added[action.PROJECTION_REL]);
assert.equal(projected.entries_per_locale, frozen.entries_per_locale + 1);
for (const [code, { rows }] of Object.entries(projected.locales)) {
	const at = rows.findIndex(([name]) => name === 'zz_probe_action');
	assert.deepEqual(rows[at], [
		'zz_probe_action',
		code === 'fr' ? 'Action sonde' : 'Probe action',
		'action'
	]);
	assert.deepEqual(rows.toSpliced(at, 1), frozen.locales[code].rows, `${code}: the others stay`);
}
const items = parsedCatalogue.sg_order.items;
assert.ok(
	items.indexOf('zz_probe_action') > items.indexOf('##edition'),
	'ordered under its heading'
);
assert.equal(
	JSON.parse(added[`${lib.LOCALES_REL}/fr.json`])['sg_actions.zz_probe_action'],
	'Action sonde'
);
assert.throws(
	() => action.plan(actionTexts, { ...request, group: 'no_such_heading' }),
	/not a heading/
);
assert.throws(() => action.plan(actionTexts, { ...request, linux: undefined }), /--reason-linux/);
assert.throws(() => action.plan(actionTexts, { ...request, id: 'copy' }), /already exists/);
assert.throws(() => action.splitCombo('ctrl+'), /mods\+key/);

console.log(
	'new:locale-key, new:hotstring, new:geometry and new:action: ok (plans valid, refusals proven)'
);
