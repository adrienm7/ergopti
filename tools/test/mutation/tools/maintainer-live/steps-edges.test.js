// tools/test/mutation/tools/maintainer-live/steps-edges.test.js

/**
 * ==============================================================================
 * MODULE: Live Check Steps, Defaults
 * DESCRIPTION:
 * What a step does when nothing was asked of it: a rule outside any section, a
 * switch with no dialog named, a row that changes nothing.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import test from 'node:test';

import worldModule from './lib/world.cjs';

const { makeWorld } = worldModule;
const inWorld = (options, body) => async () => {
	const world = makeWorld(options);
	try {
		await body(world.steps, world);
	} finally {
		world.dispose();
	}
};

test(
	'a rule written before any section belongs to none',
	inWorld(
		{
			stubs: {
				fs: {
					...fs,
					readFileSync: (file, encoding) =>
						file.endsWith('x.toml')
							? '"asa" = { output = "ASA" }\n'
							: fs.readFileSync(file, encoding)
				}
			}
		},
		(steps) => {
			assert.deepEqual(
				{ ...steps.shippedRule('x.toml', 'asa') },
				{ section: '', line: '"asa" = { output = "ASA" }' }
			);
		}
	)
);

test(
	'Explorer is asked through PowerShell without a profile',
	inWorld({}, (steps, world) => {
		steps.closeExplorerWindows('C:\\f');
		assert.deepEqual(world.spawned[0].args.slice(0, 2), ['-NoProfile', '-Command']);
	})
);

test(
	'a switch confirms any dialog unless one is named',
	inWorld({}, async (steps) => {
		const calls = [];
		const session = {
			run: async (...args) => {
				calls.push(args);
				return 'M > Enable x';
			},
			quiesce: async () => ({ pid: 2 })
		};
		await steps.ensureCategoryOn(session, 1, 're:M$', 'Enable x');
		assert.equal(calls[1][1][0], '.');
	})
);

test(
	'a row that changes neither file counts no change and no backup is asked',
	inWorld({}, async (steps, world) => {
		const config = path.join(world.scratch, 'c');
		fs.mkdirSync(path.join(config, 'autohotkey'), { recursive: true });
		const text = '"zz_live_unknown"."keep" = "unknown key"\n"llm"."trigger_shortcut" = "^!a"\n';
		fs.writeFileSync(path.join(config, 'autohotkey', 'config.toml'), text);
		const session = {
			config,
			configText: () => text,
			run: async (name) => (name === 'dialogs' ? 'dialogs=' : ''),
			quiesce: async () => ({ pid: 3 })
		};
		const problems = [];
		const made = await steps.clickScoped(session, 1, ['a'], 'L', /x/, problems);
		assert.equal(made.changed, 0);
		assert.equal(made.pid, 3);
		assert.equal(problems.length, 0);
		// A tap_hold.toml that appears counts as one change.
		session.run = async (name) => {
			if (name === 'click_confirming')
				fs.writeFileSync(path.join(config, 'autohotkey', 'tap_hold.toml'), 'a');
			return name === 'dialogs' ? 'dialogs=' : '';
		};
		assert.equal((await steps.clickScoped(session, 1, ['a'], 'L', /x/, problems)).changed, 1);
	})
);
