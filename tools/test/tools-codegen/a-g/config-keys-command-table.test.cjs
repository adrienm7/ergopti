// tools/test/tools-codegen/a-g/config-keys-command-table.test.cjs

/**
 * ==============================================================================
 * MODULE: Config-Key Codegen Command Table Tests
 * DESCRIPTION:
 * A refused menu command id must be reported against the COMMAND table, so the
 * reader looks at the menu manifest and not at the configuration keys.
 * ==============================================================================
 */

'use strict';

const { expand: repoPath } = require('#paths');
const test = require('node:test');
const assert = require('node:assert/strict');
const { REPO, withTree } = require('../helpers/script-tree.cjs');

const codegen = require(`${REPO}/${repoPath('{tools.codegen}')}/settings/codegen-config-keys.cjs`);

test('a malformed or clashing command id is refused as a COMMAND', () => {
	const refusals = [
		[['Bad'], 'COMMAND: "Bad" is not a dotted lower-case identifier'],
		[['a.b', 'a_b'], 'COMMAND: "a.b" and "a_b" both fold to A_B']
	];
	for (const [ids, message] of refusals) {
		const files = {
			[codegen.SCHEMA]: JSON.stringify({ properties: { solo: {} } }),
			[codegen.MENU_MANIFEST]: JSON.stringify({
				rows: ids.map((id) => ({ type: 'command', id }))
			}),
			[codegen.EXTRAS]: JSON.stringify({ paths: [] })
		};
		withTree({ files }, (root) => {
			assert.throws(() => codegen.collect(root), { message });
		});
	}
});
