// tools/test/tools-codegen/m-s/platform-parity-supported-reason.test.cjs

/**
 * ==============================================================================
 * MODULE: Platform Parity Reason Counts
 * DESCRIPTION:
 * A reason counts the cells it takes something away from: a supported cell that
 * names one is not such a cell.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const { load } = require('../helpers/memory-sandbox.cjs');

const { render } = load('settings/codegen-platform-parity.cjs').exports;

test('only degraded and unavailable cells are counted against a reason', () => {
	const cell = (status) => ({ status, reason_key: 'reason.a', owner: null });
	const table = [
		{
			kind: 'feature',
			path: 'f.one',
			id: 'one',
			label_key: null,
			cells: { windows: cell('supported'), macos: cell('degraded'), linux: cell('unavailable') }
		}
	];
	const context = {
		parity: {
			reasons: { 'reason.a': { kind: 'os_api', technical: 'A' } },
			unowned: { windows: { 'f.one': { finding: 'X' } }, macos: { 'f.one': { finding: 'Y' } } }
		},
		locales: { en: { 'reason.a': 'No' } }
	};
	assert.match(render(table, context), /^\| `reason\.a` \| os_api \| A \| No \| 2 \|$/m);
});
