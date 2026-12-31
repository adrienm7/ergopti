// tools/test/push_gates/helpers/planner_double.cjs

/**
 * Loaded before push-verdict.cjs: a verify-change whose answers show what it was
 * asked. The gate `of-range` stands for a.txt and `of-own` for a file only the push
 * holds; `planned` is added when
 * the text of the change is read over another range than the one the files come from.
 */
'use strict';

const path = require('node:path');

const file = path.join(__dirname, '..', '..', 'verify-change.cjs');
let rangeOfFiles = null;
require.cache[file] = {
	id: file,
	filename: file,
	loaded: true,
	exports: {
		changedFiles(range) {
			rangeOfFiles = range;
			return ['a.txt', 'own.txt'];
		},
		diffTextReader: (range) => () => range,
		selectPushGates(files, { changedText }) {
			const names = files.includes('a.txt') ? ['of-range'] : [];
			if (files.includes('own.txt')) names.push('of-own');
			if (process.argv[2] === 'plan' && upstream()) names.push('planned');
			if (changedText('a.txt') !== rangeOfFiles) names.push('unplanned');
			return new Map(names.map((name) => [name, {}]));
		}
	}
};

/** Whether the base of the push moved since the recorded one: the plan then grew. */
function upstream() {
	const { execFileSync } = require('node:child_process');
	const subject = execFileSync('git', ['log', '-1', '--format=%s', process.argv[3]], {
		encoding: 'utf8'
	});
	return subject.trim() === 'upstream';
}
