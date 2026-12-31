// tools/test/mutation/tools/build/lib/process-prediction-copy.cjs

/**
 * ==============================================================================
 * MODULE: Process Prediction Generator Copy
 * DESCRIPTION:
 * A temporary folder holding gen-process-prediction-corpus.lua and the shared
 * Lua it requires, so a test run never writes the committed corpus.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');

const { rel } = require('../../../../../lib/repo-paths.cjs');
const { plantPaths } = require('../../../../lib/planted-paths.cjs');
const { REPO } = require('./lua-script.cjs');
const { tmpTree } = require('./tmp-tree.cjs');

const SCRIPT = rel('tools.build', 'generators/gen-process-prediction-corpus.lua');
const SHARED = rel('ergoptia.shared');
// The package holds the corpus; `npm run gen` copies it to the shared mount.
const CORPUS = rel('ai.package', 'tests/common/unit/process_prediction_vectors.json');
const PARSER = rel('ergoptia.shared', 'ai/engine/api/parser_core.lua');

/**
 * A repository holding the generator and the shared Lua it requires.
 * @param {object} t The test's context.
 * @param {string} [parser] Lua source replacing the shared parser.
 * @returns {string} Its folder.
 */
function copy(t, parser) {
	const root = tmpTree(t, 'corpus-gen-', { [SCRIPT]: fs.readFileSync(path.join(REPO, SCRIPT)) });
	fs.cpSync(path.join(REPO, SHARED), path.join(root, SHARED), {
		recursive: true,
		filter: (source) => fs.statSync(source).isDirectory() || source.endsWith('.lua')
	});
	plantPaths(root);
	fs.mkdirSync(path.dirname(path.join(root, CORPUS)), { recursive: true });
	if (parser) fs.writeFileSync(path.join(root, PARSER), parser);
	return root;
}

module.exports = { CORPUS, SCRIPT, copy };
