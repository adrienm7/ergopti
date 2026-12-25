// tools/test/analyzer-formats/layout_formats.read_messages.test.cjs

/**
 * ==============================================================================
 * MODULE: Wording Refusals and Losses
 * DESCRIPTION:
 * The locale keys and values a page shows for a refusal, a loss and a format.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { load } = require('./load.cjs');

const F = load('layout_formats.js', 'LAYOUT_FORMATS');

module.exports = async () => {
	assert.deepStrictEqual(F.refusalMessage({ code: 'format_invalid', detail: 7 }), {
		key: 'layout_analysis.formats.refused.format_invalid',
		values: { detail: '7' }
	});
	assert.deepStrictEqual(
		F.refusalMessage({ code: 'format_length', detail: 'd', values: { count: 2 } }).values,
		{ detail: 'd', count: 2 }
	);
	// Another error keeps the generic words with what it says of itself.
	const reasons = [
		[{ code: 'EACCES', message: 'denied' }, 'EACCES'],
		[new Error('disk full'), 'disk full'],
		['boom', 'boom'],
		[new Error(''), 'Error'],
		[null, 'null'],
		[undefined, 'undefined']
	];
	for (const [error, reason] of reasons)
		assert.deepStrictEqual(F.refusalMessage(error), {
			key: 'layout_analysis.layouts.import_failed',
			values: { reason }
		});

	assert.deepStrictEqual(F.lossMessage({ what: 'key', detail: '1:2' }), {
		key: 'layout_analysis.formats.loss.key',
		values: { detail: '1:2' }
	});
	assert.throws(() => F.lossMessage({ what: 'mystery' }), {
		code: 'format_loss_unknown',
		detail: 'mystery'
	});
	assert.equal(F.formatNameKey('klc'), 'layout_analysis.formats.name.klc');
	assert.throws(() => F.formatNameKey('doc'), { code: 'format_name_unknown', detail: 'doc' });
};
