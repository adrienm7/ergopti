// tools/test/mutation/tools/mutation-lanes/lib/go-play.js

/**
 * ==============================================================================
 * MODULE: A Go Module To Play A Lane On
 * DESCRIPTION:
 * A module of two packages, its mutants and what the stand-in for Go says of
 * them, given to the work of a test with a lane that is new each time.
 * ==============================================================================
 */

import { createRequire } from 'node:module';
import path from 'node:path';

import { withGo } from './fake-go.js';
import { write } from './repository.js';

const require = createRequire(import.meta.url);
/** The lane under test. */
export const LANE = require.resolve('../../../../../mutation/go-lane.cjs');
export const HOST = { linux: 'linux', darwin: 'darwin', win32: 'windows' }[process.platform];
export const [SECOND, THIRD] = ['linux', 'darwin', 'windows'].filter((name) => name !== HOST);

export const FAST = 'm/a_test.go#TestFast';
export const SLOW = 'm/a_test.go#TestSlow';
export const DEEP = 'm/deep/b_test.go#TestDeep';

/** A mutant of a file, woven in or compiled apart. */
const mutant = (id, file, more = {}) => ({
	id,
	path: file,
	package: 'm',
	form: 'switch',
	site: id,
	...more
});

/** Gives some work the lane, new each time, over a module of two packages. */
export const play = (work, more = {}) =>
	withGo(async (go) => {
		const root = path.join(go.folder, 'root');
		const at = (name) => path.join(root, name);
		write(root, {
			'm/go.mod': 'module m\n',
			'm/a.go': 'package m // one = 1\n',
			'm/other.go': 'package m\n',
			'm/a_test.go': 'func TestFast(t *T) {}\nfunc TestSlow(t *T) {}\nfunc helper() {}\n',
			'm/deep/b.go': 'package deep\n',
			'm/deep/b_test.go': 'func TestDeep(t *T) {}\n'
		});
		const mutants = [
			mutant(1, at('m/a.go')),
			mutant(2, at('m/a.go'), { form: 'invalid' }),
			mutant(3, at('m/a.go'), { form: 'build', start: 19, end: 20, replacement: '2' }),
			mutant(4, at('m/other.go'))
		];
		const plan = {
			lists: {
				m: {
					host: {
						mutants,
						files: [at('m/a.go'), at('m/other.go'), at('m/deep/b.go')],
						overlay: { [at('m/a.go')]: 'woven a', [at('m/other.go')]: 'woven other' },
						binaries: [
							{ package: 'm', folder: at('m'), uses: ['m'] },
							{ package: 'm/deep', folder: at('m/deep'), uses: ['m', 'm/deep'] }
						]
					},
					[SECOND]: { mutants: [], files: [] },
					[THIRD]: { mutants: [mutant(9, at('m/far.go'))], files: [at('m/far.go')] }
				}
			},
			tests: {
				TestFast: { folder: at('m'), sites: '1\n' },
				TestSlow: { folder: at('m'), sites: '1\n4\n' },
				TestDeep: { folder: at('m/deep'), sites: '4\n' }
			},
			...more
		};
		go.plan(plan);
		// What it was told of a module is kept by the process: each test asks anew.
		delete require.cache[LANE];
		const { listGoMutants, openGoLane } = require(LANE);
		const lanes = [];
		const each = async (items, job) => {
			for (const item of items) await job(item, 0);
		};
		const open = async (accepts = () => true) => {
			listGoMutants('m/a.go', root);
			const lane = await openGoLane({ tests: accepts, root, each });
			lanes.push(lane);
			return lane;
		};
		const replan = (change) => {
			change(plan);
			go.plan(plan);
		};
		try {
			await work({ ...go, root, at, mutants, list: listGoMutants, open, openGoLane, each, replan });
		} finally {
			lanes.forEach((lane) => lane.dispose());
		}
	});
