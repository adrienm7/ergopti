// tools/test/lib/i18n-dynamic-keys/widgets.cjs

/**
 * ==============================================================================
 * MODULE: Desktop Widgets Key Families
 * DESCRIPTION:
 * The run-time key families of the page of the desktop widgets: what a widget
 * counts, over how long, and where it is moved.
 * ==============================================================================
 */

'use strict';

const ctx = require('./context.cjs');

const CATALOGUE = ctx.repoRel('ergoptia.shared', 'metrics/data/widgets/widgets.toml');
const PAGE = ctx.repoRel('ergoptia.shared', 'ui/widgets/script.js');

module.exports = [
	{
		prefix: 'widgets.metric.',
		files: [PAGE],
		source: 'the metrics of widgets.toml',
		keys: () => ctx.keysOf('widgets.metric.', Object.keys(ctx.toml(CATALOGUE).metric))
	},
	{
		prefix: 'widgets.period.',
		files: [PAGE],
		source: 'the periods of widgets.toml',
		keys: () => ctx.keysOf('widgets.period.', ctx.toml(CATALOGUE).periods.map(String))
	},
	{
		prefix: 'widgets.move.',
		files: [PAGE],
		source: 'the moves of ui/widgets/script.js',
		keys: () => ctx.keysOf('widgets.move.', Object.keys(ctx.literal(PAGE, 'MOVES')))
	}
];
