// tools/test/test-layer-key-words.cjs

/**
 * ==============================================================================
 * MODULE: Layer Key Words
 * DESCRIPTION:
 * A drawn key shows what it runs as a sign over at most two lines of words
 * (keyviz keys[id].action). This check fits the words of every layer action on
 * a key one unit wide, in every language, and refuses one that keyviz would cut
 * with an ellipsis: such an action needs shorter words, `short` in
 * layer_actions.toml, or a soft hyphen where a word may break.
 *
 * WHY IT EXISTS:
 * The navigation layer editor drew the whole label on one squeezed line, which
 * nobody could read (maintainer, 2026-12-23).
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { pathToFileURL } = require('node:url');
const vm = require('node:vm');
const repoPaths = require('../lib/repo-paths.cjs');
const { appPath } = require('../lib/paths.cjs');
const { fillCatalogue } = require('../lib/products.cjs');

const LOCALES = 21;
// A key one unit wide, less keyviz's gap between keys and its padding, in key units.
const ROOM = 0.8;
const LINES = 2;

const page = vm.createContext({});
for (const file of ['_generated/layer_data.js', 'layer_model.js'])
	vm.runInContext(fs.readFileSync(appPath('_shared', 'ui', 'layer_editor', file), 'utf8'), page);
const [data, model] = vm.runInContext('[LAYER_EDITOR_DATA, LayerModel]', page);

(async () => {
	const { fitWords } = await import(
		pathToFileURL(repoPaths.abs('keyviz', 'src', 'common', 'action_legend.js')).href
	);
	assert.ok(
		fitWords('Sélection jusqu’au début du document', ROOM, LINES).lines[1].endsWith('…'),
		'a label too long is seen'
	);
	const folder = appPath('_shared', 'core', 'i18n', 'data', 'locales');
	const files = fs.readdirSync(folder).filter((name) => name.endsWith('.json'));
	assert.equal(files.length, LOCALES);
	const cut = [];
	for (const file of files) {
		const strings = fillCatalogue(JSON.parse(fs.readFileSync(path.join(folder, file), 'utf8')));
		for (const id of Object.keys(data.actions)) {
			const { sign, words, name } = model.actionCaption(id, data, (key) => strings[key]);
			assert.ok(sign && words && name, `${file}: ${id} has a sign, words and a name`);
			const { lines } = fitWords(words, ROOM, LINES);
			if (lines.at(-1).endsWith('…'))
				cut.push(`${path.parse(file).name} ${id}: ${lines.join(' / ')}`);
		}
	}
	assert.deepEqual(cut, [], 'words cut on a key');
	console.log(
		`layer key words: ok (${Object.keys(data.actions).length} actions, ${files.length} languages)`
	);
})();
