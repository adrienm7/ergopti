// tools/test/tools-codegen/m-s/subject-hues-neighbour-limit.test.cjs

/**
 * ==============================================================================
 * MODULE: Subject Hue Neighbour Limit
 * DESCRIPTION:
 * Two neighbouring tabs exactly the required distance apart are apart enough.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const { load } = require('../helpers/memory-sandbox.cjs');

const REQUIRED = 8;

/** The complaints about the neighbour distance when every pair is that far. */
function complaints(distance) {
	const { exports: generator } = load('codegen-subject-hues.cjs', {
		modules: {
			'../lib/colour-vision.cjs': { smallestDistance: () => ({ vision: 'typical', distance }) }
		}
	});
	return generator
		.buildSubjects(generator.readSource())
		.failures.filter((failure) => failure.includes(' apart '));
}

test('the limit itself passes, anything closer is reported', () => {
	assert.deepEqual(complaints(REQUIRED), []);
	assert.ok(complaints(REQUIRED - 0.1).length > 0);
});
