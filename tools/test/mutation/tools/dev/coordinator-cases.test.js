// tools/test/mutation/tools/dev/coordinator-cases.test.js

/**
 * ==============================================================================
 * MODULE: Regeneration And Renumbering Boundary Cases
 * DESCRIPTION:
 * The smallest inputs of the pre-commit regeneration and of the suite
 * renumbering: one unstaged output, and a check numbered zero.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import path from 'node:path';
import test from 'node:test';

import repoPaths from '../../../../lib/repo-paths.cjs';
import { load, tool, exitCode, fakeFs, fakeProcess, fakeConsole } from '../lib/load-source.js';

test('a single generated file with unstaged work stops the commit untouched', () => {
	const git = [];
	const ran = [];
	const console_ = fakeConsole();
	const code = exitCode(() =>
		load(tool('dev', 'regen-staged.cjs'), {
			main: true,
			console: console_,
			fakes: {
				child_process: {
					execFileSync: (command, args) => {
						git.push(args[0]);
						return args[1] === '--cached' ? `${repoPaths.rel('tools.lib', 'a')}\0` : 'out/only\0';
					}
				},
				'../build/generators/generators.cjs': {
					GENERATORS: [{ script: 'g' }],
					allOutputs: () => ['out/only']
				},
				'../build/generators/run-generator.cjs': { runGenerator: (script) => ran.push(script) },
				'../lib/repo-paths.cjs': repoPaths
			}
		})
	);
	assert.equal(code, 1);
	assert.deepEqual(ran, []);
	assert.deepEqual(git, ['diff', 'diff']);
	assert.equal(console_.lines.at(-1)[1], '  out/only');
});

test('a check numbered zero sorts before the number one of an earlier file', () => {
	const folder = '/features';
	const suite = (id, ordinal) =>
		`{\n\t"checks": [\n\t\t{\n\t\t\t"id": "${id}",\n\t\t\t"ordinal": ${ordinal}\n\t\t}\n\t]\n}\n`;
	const file = (name) => path.join(folder, name, 'suite.json');
	const files = fakeFs({ [file('a')]: suite('a', 1), [file('b')]: suite('b', 0) });
	files.readdirSync = () => ['a', 'b'];
	load(tool('dev', 'coordinator', 'renumber-suite-ordinals.cjs'), {
		console: fakeConsole(),
		process: fakeProcess({ argv: ['node', 'x', folder] }),
		fakes: { fs: files }
	});
	assert.deepEqual(Object.fromEntries(files.log.map(([, name, text]) => [name, text])), {
		[file('a')]: suite('a', 2),
		[file('b')]: suite('b', 1)
	});
});
