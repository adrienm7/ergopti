// tools/test/test-keyviz-keylayout-parity.cjs

/**
 * ==============================================================================
 * MODULE: Keyviz Keylayout Parity
 * DESCRIPTION:
 * @ergopti/keyviz carries its own .keylayout reader, since the package may
 * import nothing of the repository (test-keylayout-single-parser.cjs admits
 * it). This gate holds it to the readers the drivers trust:
 * 1. the shared corpus: every fixture of edge_cases.json reads to its
 *    canonical form, or is refused, and the composer corpus layout reads to
 *    composed.canonical.json;
 * 2. every shipped layout (the registry, the macOS bundles and archives):
 *    each layer of the model types what the web composer's reader
 *    (common/ui/layout_composer/composer_model.js) resolves on that key, and
 *    each dead-key output is the composer's keystroke after that dead key.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const repoPaths = require('../lib/repo-paths.cjs');

const ROOT = repoPaths.REPO_ROOT;
// The drivers' shared folder holds the Lab's web UI and the corpus.
const SHARED = path.dirname(path.join(ROOT, repoPaths.rel('lab.ui')));
const CORPUS = path.join(SHARED, 'tests', 'corpus');
const REGISTRY = path.join(ROOT, repoPaths.rel('layouts.registry'));
// The macOS bundles and the archived macOS layouts of the layouts package.
const MACOS = ['layouts.macos_bundles', 'layouts.macos_archive'].map((id) => repoPaths.abs(id));

/** Every .keylayout under a folder. */
function keylayouts(directory) {
	const out = [];
	for (const entry of fs.readdirSync(directory, { withFileTypes: true })) {
		const full = path.join(directory, entry.name);
		if (entry.isDirectory()) out.push(...keylayouts(full));
		else if (entry.name.endsWith('.keylayout')) out.push(full);
	}
	return out;
}

/** The key code convention of a registry layout (meta.toml). */
function registryConvention(file) {
	const meta = fs.readFileSync(path.join(path.dirname(file), 'meta.toml'), 'utf8');
	const match = /^keycode_convention\s*=\s*"(\w+)"/m.exec(meta);
	assert.ok(match, `${file}: meta.toml names no keycode_convention`);
	return match[1];
}

(async () => {
	const keyviz = await import('@ergopti/keyviz');
	const sandbox = {};
	vm.createContext(sandbox);
	const composerFile = path.join(SHARED, 'ui', 'layout_composer', 'composer_model.js');
	vm.runInContext(fs.readFileSync(composerFile, 'utf8'), sandbox, { filename: composerFile });
	const Composer = vm.runInContext('LayoutComposer', sandbox);

	// 1. The shared corpus.
	const edge = JSON.parse(
		fs.readFileSync(path.join(CORPUS, 'keylayout', 'edge_cases.json'), 'utf8')
	);
	for (const vector of edge.vectors) {
		if (vector.error) assert.throws(() => keyviz.readKeylayout(vector.keylayout), vector.name);
		else assert.deepEqual(keyviz.readKeylayout(vector.keylayout), vector.canonical, vector.name);
	}
	const composed = JSON.parse(
		fs.readFileSync(path.join(CORPUS, 'keylayout', 'composed.canonical.json'), 'utf8')
	).canonical;
	const composedText = fs.readFileSync(
		path.join(CORPUS, 'layouts', 'composer', '_generated/composed.keylayout'),
		'utf8'
	);
	assert.deepEqual(
		JSON.parse(JSON.stringify(keyviz.readKeylayout(composedText))),
		JSON.parse(JSON.stringify(composed)),
		'the composer corpus layout'
	);

	// 2. Every shipped layout against the web composer.
	const files = keylayouts(REGISTRY)
		.concat(MACOS.flatMap(keylayouts))
		.concat(keylayouts(repoPaths.abs('layouts.kbdedit')));
	assert.ok(files.length >= 20, 'the shipped layouts are found');
	let cells = 0;
	let compositions = 0;
	for (const file of files) {
		const rel = path.relative(ROOT, file);
		const text = fs.readFileSync(file, 'utf8');
		const convention = file.startsWith(REGISTRY) ? registryConvention(file) : 'iso';
		const model = keyviz.parseKeylayout(text, { convention });
		const reference = Composer.parseModel(text);
		const macOf = new Map();
		const table = JSON.parse(
			fs.readFileSync(path.join(SHARED, 'layouts', 'data', 'mac_keycodes.json'), 'utf8')
		);
		for (const key of table.keys.concat(table.extra_keys ?? []))
			macOf.set(key.code, typeof key.mac === 'object' ? key.mac[convention] : key.mac);
		for (const layer of model.layers) {
			for (const [code, mac] of macOf) {
				const expected = Composer.resolve(reference, layer.index, mac);
				const cell = model.keys[code]?.[layer.id];
				const where = `${rel} ${code} ${layer.id}`;
				if (expected.kind === 'dead') {
					assert.equal(cell?.kind, 'dead', `${where}: a dead key`);
					assert.equal(cell.state, expected.state, `${where}: its state`);
				} else if (expected.kind === 'text')
					assert.deepEqual(cell, { kind: 'text', text: expected.text }, where);
				else assert.ok(!cell || cell.kind === 'control', `${where}: types nothing visible`);
				cells++;
			}
		}
		for (const dead of Object.values(model.deadKeys))
			for (const [code, row] of Object.entries(dead.keys))
				for (const [layerId, cell] of Object.entries(row)) {
					if (cell.kind !== 'text') continue;
					const layer = model.layers.find((candidate) => candidate.id === layerId);
					const step = Composer.step(reference, dead.state, layer.index, macOf.get(code));
					assert.equal(step.output, cell.text, `${rel} ${dead.state} then ${code} ${layerId}`);
					compositions++;
				}
	}
	console.log(
		`[OK] @ergopti/keyviz reads the shared corpus and ${files.length} shipped layouts as the web composer does: ${cells} cells, ${compositions} dead-key outputs.`
	);
})().catch((error) => {
	console.error(error);
	process.exitCode = 1;
});
