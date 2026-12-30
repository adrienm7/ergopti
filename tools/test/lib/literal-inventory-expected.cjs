// tools/test/lib/literal-inventory-expected.cjs

/**
 * ==============================================================================
 * MODULE: Shared Literal Inventory Expected Appendices
 * DESCRIPTION:
 * The three appendices a developer reads after `--write` on the planted
 * checkout of the report test, spelled out in full.
 * ==============================================================================
 */

'use strict';

const { BASE } = require('../../audit/structure/census.cjs');
const { rel } = require('../../lib/repo-paths.cjs');
const { PRODUCT } = require('./literal-inventory-fixture.cjs');

// Spelled from their parts, so this file names no repository path of its own.
const PLAN = [rel('docs'), 'design', 'structure-plan'].join('/');
const AUDIT = [rel('tools'), 'audit', 'shared-literal-inventory.cjs'].join('/');

/** Where each kind of value should move, and how, as the appendix says it. */
const HOMES = {
	duration: [
		'_shared/core/timing/data/constants.toml',
		'shared data file every driver reads at boot (Timings.ms/sec, TimingsGet)'
	],
	color: [
		'_shared/core/ui/data/native_theme.toml (native) or _shared/ui/theme_tokens.js (web)',
		'shared data file; AHK and Lua read native_theme.toml'
	],
	limit: [
		'_shared/core/timing/data/constants.toml [limits] or _shared/<domain>/constants.toml',
		'shared data file every driver reads at boot'
	],
	path_name: [
		'_shared/core/text/data/identifiers.json',
		`generated constant (${rel('tools.codegen')}/app/codegen-identifiers.cjs)`
	],
	lua_function: ['_shared/core/engine/', 'one Lua module both Lua drivers require'],
	lua_table: ['_shared/core/engine/', 'shared data file (AHK can read it) or one Lua module'],
	enum_name: [
		'_shared/<domain>/*.json, projected by a generator',
		'generated constant table that raises on an unknown name (config_keys pattern)'
	],
	timer_literal: [
		'_shared/core/timing/data/constants.toml',
		'shared data file; the call reads a named registry key'
	]
};

/** The rows of the appendix: file, line, kind, name, value, proposed name. */
const ROWS = [
	[`${BASE}/linux/core/l.lua`, 1, 'duration', 'SHARED_WAIT', '10', '[core] shared_wait'],
	[`${BASE}/linux/core/l.lua`, 2, 'duration', 'DIVERGENT_MS', '2', '[core] divergent_ms'],
	[`${BASE}/linux/core/l.lua`, 3, 'color', 'ACCENT', '#1a2b3cff', '[core] accent'],
	[`${BASE}/linux/core/l.lua`, 4, 'limit', 'CACHE_SIZE', '1e3', '[core] cache_size'],
	[`${BASE}/linux/core/q.lua`, 1, 'path_name', 'ODD_FILE', 'c.json', '[core] odd_file'],
	[
		'macos/core/logic.lua:1 = linux/core/logic.lua',
		1,
		'lua_function',
		'same',
		'similarity 1.00',
		'[core] same'
	],
	[
		'macos/core/logic.lua:7 = linux/core/logic.lua',
		7,
		'lua_table',
		'DATA',
		'similarity 1.00',
		'[core] data'
	],
	[`${BASE}/macos/core/m.lua`, 1, 'duration', 'SHARED_WAIT', '10', '[core] shared_wait'],
	[`${BASE}/macos/core/m.lua`, 2, 'limit', 'CACHE_SIZE', '5 * 2', '[core] cache_size'],
	[
		`${BASE}/macos/core/m.lua`,
		3,
		'path_name',
		'STATE_FILE',
		'state.data.json',
		'[core] state_file'
	],
	[`${BASE}/macos/core/m.lua`, 4, 'path_name', 'PRODUCT_DIR', PRODUCT, '[core] product_dir'],
	[`${BASE}/macos/core/m.lua`, 5, 'enum_name', 'REASON_BUSY', 'busy', '[core] reason_busy'],
	[`${BASE}/macos/core/m.lua`, 6, 'duration', 'DIVERGENT_MS', '1', '[core] divergent_ms'],
	[`${BASE}/macos/core/m.lua`, 7, 'duration', 'ONLY_MS', '7', '[core] only_ms'],
	[`${BASE}/macos/core/m.lua`, 8, 'duration', 'ONLY_MS', '7', '[core] only_ms'],
	[
		`${BASE}/macos/core/m.lua`,
		9,
		'timer_literal',
		'hs.timer.doAfter',
		'2.5',
		'[core] hs.timer.doafter'
	],
	[
		`${BASE}/macos/core/m.lua`,
		10,
		'timer_literal',
		'hs.timer.usleep',
		'1000',
		'[core] hs.timer.usleep'
	],
	[`${BASE}/macos/core/m.lua`, 11, 'timer_literal', ':start', '40', '[core] :start'],
	[`${BASE}/macos/core/q.lua`, 1, 'path_name', 'ODD_FILE', 'a|b.json', '[core] odd_file'],
	[`${BASE}/macos/core/q.lua`, 2, 'path_name', 'TABBED_FILE', 'a b.json', '[core] tabbed_file'],
	[`${BASE}/windows/core/a.ahk`, 1, 'duration', 'RETRY_DELAY_MS', '250', '[core] retry_delay_ms'],
	[`${BASE}/windows/core/a.ahk`, 2, 'limit', 'MAX_ENTRIES', '64', '[core] max_entries'],
	[`${BASE}/windows/core/a.ahk`, 3, 'color', 'ACCENT', '#1A2B3C', '[core] accent'],
	[`${BASE}/windows/core/a.ahk`, 4, 'color', 'BAR_COLOR', '0x1A2B3C', '[core] bar_color'],
	[`${BASE}/windows/core/a.ahk`, 5, 'duration', 'SHARED_WAIT', '10', '[core] shared_wait'],
	[`${BASE}/windows/core/a.ahk`, 6, 'duration', 'EVERY_POLL', '3', '[core] every_poll'],
	[`${BASE}/windows/core/a.ahk`, 12, 'timer_literal', 'SetTimer', '-500', '[core] settimer'],
	[`${BASE}/windows/core/a.ahk`, 15, 'timer_literal', 'Sleep 20', '20', '[core] sleep 20'],
	[`${BASE}/windows/core/a.ahk`, 16, 'timer_literal', 'Sleep', '30', '[core] sleep']
];

/**
 * A Markdown table as the repository formats it: the cells as wide as the widest
 * one, which follows the names they hold, and an underscore that could open
 * emphasis escaped outside code.
 * @param {string[][]} rows The header, then the rows.
 * @param {{numeric?: number}} [options] The column aligned to the right.
 * @returns {string[]}
 */
function markdownTable(rows, { numeric } = {}) {
	const cells = rows.map((row) =>
		row.map((cell) => cell.replace(/(`[^`]*`)|(^|\s)_/g, (_, code, gap) => code ?? `${gap}\\_`))
	);
	const widths = cells[0].map((_, at) => Math.max(...cells.map((row) => row[at].length)));
	const lines = cells.map((row) =>
		row.map((cell, at) => (at === numeric ? cell.padStart(widths[at]) : cell.padEnd(widths[at])))
	);
	lines.splice(
		1,
		0,
		widths.map((width, at) => (at === numeric ? `${'-'.repeat(width - 1)}:` : '-'.repeat(width)))
	);
	return lines.map((row) => `| ${row.join(' | ')} |`);
}

const DUPLICATES = [
	`<!-- ${PLAN}/rule-a-duplicates.md -->`,
	'',
	'# Cross-driver duplicates (structure plan, appendix 5)',
	'',
	`GENERATED by \`node ${AUDIT} --write\`; do not edit.`,
	'',
	'## Constants declared under one name on two or three drivers',
	'',
	...markdownTable([
		['name', 'kind', 'drivers', 'values', 'proposed home'],
		[
			'`SHARED_WAIT`',
			'duration',
			'linux + macos + windows',
			'`10`',
			'_shared/core/timing/data/constants.toml'
		],
		[
			'`ACCENT`',
			'color',
			'linux + windows',
			'`#1a2b3cff`, `#1A2B3C` **(divergent)**',
			'_shared/core/ui/data/native_theme.toml (native) or _shared/ui/theme_tokens.js (web)'
		],
		[
			'`CACHE_SIZE`',
			'limit',
			'linux + macos',
			'`1e3`, `5 * 2` **(divergent)**',
			'_shared/core/timing/data/constants.toml [limits] or _shared/<domain>/constants.toml'
		],
		[
			'`DIVERGENT_MS`',
			'duration',
			'linux + macos',
			'`2`, `1` **(divergent)**',
			'_shared/core/timing/data/constants.toml'
		],
		[
			'`ODD_FILE`',
			'path_name',
			'linux + macos',
			'`c.json`, `a\\|b.json` **(divergent)**',
			'_shared/core/text/data/identifiers.json'
		]
	]),
	'',
	'## Lua logic carried by both macOS and Linux',
	'',
	...markdownTable(
		[
			['similarity', 'macOS', 'Linux', 'proposed home'],
			[
				'1.00',
				'`same` `macos/core/logic.lua:1`',
				'`linux/core/logic.lua:1`',
				'`_shared/core/engine/`'
			],
			[
				'1.00',
				'table `DATA` `macos/core/logic.lua:7`',
				'`linux/core/logic.lua:7`',
				'`_shared/core/engine/`'
			]
		],
		{ numeric: 0 }
	)
];

const GATES = [
	`<!-- ${PLAN}/rule-a-gates.md -->`,
	'',
	'# Existing single-source and tree gates (structure plan, appendix 6)',
	'',
	`GENERATED by \`node ${AUDIT} --write\`; do not edit.`,
	'',
	`"In CI" means a check of ${rel('tools.test')}/features/\\*/suite.json runs it; a gate that only has an npm script runs when someone types it. A baseline gate tolerates the listed debt and fails only on growth.`,
	'',
	'| gate                | holds       | strictness | in CI  |',
	'| ------------------- | ----------- | ---------- | ------ |',
	'| `test-a-parity.cjs` | Parity held | strict     | **no** |'
];

module.exports = { HOMES, ROWS, DUPLICATES, GATES };
