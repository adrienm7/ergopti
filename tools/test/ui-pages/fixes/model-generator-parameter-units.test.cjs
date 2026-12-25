// tools/test/ui-pages/fixes/model-generator-parameter-units.test.cjs

/**
 * ==============================================================================
 * MODULE: Parameter Units Of The Model Generator
 * DESCRIPTION:
 * The catalogue generator sizes a count written in millions or thousands as the
 * fraction of a billion the pages show (generator-parameter-units).
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const path = require('node:path');
const { execFileSync } = require('node:child_process');
const { test } = require('node:test');
const repoPaths = require('../../../lib/repo-paths.cjs');

const GENERATOR = path.join(
	repoPaths.REPO_ROOT,
	repoPaths.rel('ergoptia.macos'),
	'ai/data/generate_models.py'
);
// Sizing a count asks no server: the package that does is not on every CI machine.
const PROGRAM = [
	'import json, runpy, sys, types',
	'sys.modules["requests"] = types.ModuleType("requests")',
	'parse = runpy.run_path(sys.argv[1])["parse_params_billions"]',
	'print(json.dumps([parse(value) for value in json.loads(sys.argv[2])]))'
].join('\n');

test('millions and thousands are fractions of a billion', () => {
	const counts = ['30.53B', '350M', '500K', '8x7B', '7', 'N/A', ''];
	const output = execFileSync(
		'python3',
		['-I', '-B', '-c', PROGRAM, GENERATOR, JSON.stringify(counts)],
		{ encoding: 'utf8' }
	);
	const [billions, millions, thousands, mixture, bare, unknown, empty] = JSON.parse(output);
	assert.deepEqual(
		[billions, millions, thousands, bare, unknown, empty],
		[30.53, 0.35, 0.0005, 7, null, null]
	);
	assert.ok(Math.abs(mixture - 8 * 7 * 0.85) < 1e-9);
});
