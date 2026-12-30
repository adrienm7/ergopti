// tools/test/mutation/tools/build/phone_iphone_command.test.js

/**
 * ==============================================================================
 * MODULE: Unit Tests Of The iPhone Command Tests
 * DESCRIPTION:
 * Runs « ios.cjs unit » ({tools.build}) with a scripted Swift: the whole command it is
 * given.
 *
 * ROOT CAUSE ENCODED:
 * An optimized build drops the checks that end the keyboard on a wrong read. Without
 * its last options, the unit tests pass where the phone stops.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import path from 'node:path';
import test from 'node:test';

import repoPaths from '../../../../lib/repo-paths.cjs';
import { fakeProcess, load, tool } from '../lib/load-source.js';

test('the core of the keyboard is tested fast, and with the checks of a phone', () => {
	const calls = [];
	load(tool('build', 'ios.cjs'), {
		process: fakeProcess({ argv: ['node', 'ios.cjs', 'unit'] }),
		fakes: {
			child_process: { spawnSync: (...call) => calls.push(call) && { status: 0 } }
		}
	});
	const app = repoPaths.abs('ergoptia.ios');
	assert.deepEqual(calls[1].slice(0, 2), [
		'swift',
		[
			...['test', '--package-path', app, '--scratch-path', path.join(app, 'out', 'core')],
			...['-c', 'release', '-Xswiftc', '-enable-testing'],
			...['-Xswiftc', '-assert-config', '-Xswiftc', 'Debug']
		]
	]);
});
