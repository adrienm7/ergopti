// tools/test/lib/i18n-dynamic-keys/metrics-tables.cjs

/**
 * ==============================================================================
 * MODULE: Typing Metrics Popup Key Families
 * DESCRIPTION:
 * The run-time key families of the typing dashboard's popups: the words of a
 * heatmap key and the sentences that explain the finger distance.
 * ==============================================================================
 */

'use strict';

const ctx = require('./context.cjs');

const STATE = ctx.repoRel('lab.ui', 'metrics_typing/state.js');
const TABLE = ctx.repoRel('lab.ui', 'metrics_typing/table.js');

/** The names a pattern captures in a source; none at all is a broken family. */
function named(rel, pattern) {
	const names = [...ctx.read(rel).matchAll(pattern)].map(([, name]) => name);
	if (names.length === 0) throw new Error(`${rel} names no ${pattern}`);
	return [...new Set(names)];
}

module.exports = [
	{
		prefix: 'ui_typing.distance_tip_',
		files: [STATE],
		source: 'the sentences finger_distance_tooltip_html names in metrics_typing/state.js',
		keys: () =>
			ctx.keysOf('ui_typing.distance_tip_', [
				...named(STATE, /\b(?:text|title)\('(\w+)'\)/g),
				...named(STATE, /'(case_\w+)'/g)
			])
	},
	{
		prefix: 'ui_typing.key_tip_',
		files: [TABLE],
		source: 'the key_tip_text calls of metrics_typing/table.js',
		keys: () => ctx.keysOf('ui_typing.key_tip_', named(TABLE, /key_tip_text\('(\w+)'\)/g))
	}
];
