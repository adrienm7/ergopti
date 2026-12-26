// tools/test/tools-codegen/t-z/terminators-spec-context.test.cjs

/**
 * ==============================================================================
 * MODULE: Terminator Catalogue Evaluation
 * DESCRIPTION:
 * The catalogue is evaluated as a CommonJS module, with its own folder and file
 * name, and a separator never adds a character to the page's list.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const { load } = require('../helpers/memory-sandbox.cjs');
const { shared } = require('../../../lib/paths.cjs');

const SPEC = shared('core/text/data/domain/Terminators.spec.js');
const PAGE = shared('ui/_generated/terminators.js');

test('the catalogue sees where it is, and a separator stays out of the page list', () => {
	const spec = `module.exports = { TERMINATOR_DEFS: [
		{ type: 'separator', default_enabled: true, chars: ['|'] },
		{ key: 'here', label_key: 'terminators.label_here', default_enabled: true,
			consume: false, chars: [__dirname, __filename] }
	] };`;
	const run = load('hotstrings/codegen-terminators.cjs', { files: { [SPEC]: spec } });
	const list = [shared('core/text/data/domain'), SPEC].map((value) => JSON.stringify(value));
	assert.ok(
		run.writes.get(PAGE).includes(`Object.freeze([${list.join(', ')}]);`),
		run.writes.get(PAGE)
	);
});
