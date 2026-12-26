// tools/test/tools-codegen/h-l/hotstring-families-committed.test.cjs

/**
 * ==============================================================================
 * MODULE: Hotstring Family Committed Outputs
 * DESCRIPTION:
 * The generator publishes through a shared writer, so its three files are caught
 * on the way there and compared byte for byte with the committed ones.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { REPO_ROOT } = require('#paths');
const { load } = require('../helpers/memory-sandbox.cjs');

test('the three committed family tables are what the generator writes', () => {
	const published = [];
	load('hotstrings/codegen-hotstring-families.cjs', {
		modules: {
			'../../lib/host/generated-outputs.cjs': {
				publish: (label, outputs) => published.push([label, outputs])
			}
		}
	});
	const [[label, outputs]] = published;
	assert.equal(label, 'hotstring families');
	assert.equal(Object.keys(outputs).length, 3);
	for (const [file, content] of Object.entries(outputs))
		assert.equal(content, fs.readFileSync(path.join(REPO_ROOT, file), 'utf8'), file);
});
