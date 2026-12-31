// tools/test/lib/layer-write-cases.cjs

/**
 * ==============================================================================
 * MODULE: Layer Writing Cases for the Editor
 * DESCRIPTION:
 * Replays, on the model of the layer editor, the cases both phone keyboards
 * answer when they change a key of a layer file (layer_write_vectors.json): the
 * three write the same file.
 * ==============================================================================
 */

'use strict';

const fs = require('fs');
const repoPaths = require('../../lib/repo-paths.cjs');

const touch = (name) =>
	JSON.parse(
		fs.readFileSync(repoPaths.abs('packages', `features/touch-keyboard/${name}.json`), 'utf8')
	);

/**
 * Changes the keys of each case with the editor's model.
 * @param {object} Model The model, as layer_model.js defines it.
 * @param {object} data The generated data of the editor.
 * @returns {string[]} One line for each case the editor writes otherwise.
 */
function layerWriteFailures(Model, data) {
	const { cases } = touch('tests/common/unit/layer_write_vectors');
	const { reads, layer } = touch('catalog/common/navigation');
	const failures = [];
	for (const { name, text, keys, gives, phones } of cases) {
		if (phones) continue;
		const { doc, problem } = Model.readLayerFile(text, data);
		for (const [code, value] of Object.entries(keys))
			if (value === null) Model.makeNative(doc, layer, reads, code, data.platforms);
			else Model.setBinding(doc, layer, reads, code, value);
		const written = problem ? null : Model.serialize(doc, data).replace(/^(?:#.*\n)+\n/, '');
		if (written !== gives) failures.push(`${name}: the editor writes ${JSON.stringify(written)}`);
	}
	return failures;
}

module.exports = { layerWriteFailures };
