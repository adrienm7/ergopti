// tools/test/mutation/tools/test_runners/in_memory_unknown_source.test.js

/**
 * ==============================================================================
 * MODULE: A Source The In-Memory Measure Does Not Know
 * DESCRIPTION:
 * A name that chooses no source of the lot is refused.
 *
 * ROOT CAUSE ENCODED:
 * « every source is done » is true of no source at all: a mistyped --file printed
 * an empty table and ended with status 0, the status of a finished lot.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { createRequire } from 'node:module';
import test from 'node:test';

const require = createRequire(import.meta.url);
const { measure } = require('../../../../mutation/in-memory/measure.cjs');

const HEADING = 'file\tline\toperator\toccurrence\toriginal\treplacement\treason';
const lot = (sources) => ({ sources, equivalents: HEADING });

test('a name no source holds is refused', async () => {
	await assert.rejects(
		measure(lot([{ file: 'page.js' }]), { only: 'pgae' }),
		/no source of the lot is named pgae/
	);
});

test('a lot without a source is refused', async () => {
	await assert.rejects(measure(lot([]), {}), /the lot names no source/);
});
