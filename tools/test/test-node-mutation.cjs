// tools/test/test-node-mutation.cjs

/**
 * ==============================================================================
 * MODULE: Node Mutation Lane Contract
 * DESCRIPTION:
 * Pins the mutants the Node lane lists, and judges mutants of a small
 * repository whose right verdicts are known.
 *
 * FEATURES & RATIONALE:
 * 1. An operator lost on the way would raise every score without a test more,
 *    so the whole list of one sample is compared.
 * 2. The small repository holds what fooled a lane before: a check that reads
 *    the source without running it, a script started without the environment,
 *    a generator that leaves wrong files behind, an endless loop, a red check,
 *    a script compiled with one more line by a check that keeps its files private.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { execFileSync } = require('node:child_process');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { REPO_ROOT, rel } = require('../lib/repo-paths.cjs');
const { isolatedGitEnv } = require('./lib/isolated-git-env.cjs');
const { listNodeMutants, parses } = require('../mutation/node-mutants.cjs');
const { nodeChecks, reachingScripts } = require('../mutation/node-checks.cjs');
const { openNodeLane } = require('../mutation/node-lane.cjs');
const { openSandboxes } = require('../mutation/sandbox.cjs');

const SAMPLE = `'use strict';
const a = require('./x.cjs');
logger.info('words', 1);
if (a <= 2 && !b) throw new RangeError('bad ' + a);
for (let i = 0; i < n; i++) t.push(\`\${i}\`);
const g = (v) => v /* - */ - -1;
function h() { return null; }
assert.equal(h(), 'v', 'message');
const r = c ? /re/ : '';
await stop(true);
`;
assert.deepEqual(
	listNodeMutants(SAMPLE).map(
		({ line, original, replacement }) => `${line}: ${original} -> ${replacement}`
	),
	[
		"3: logger.info('words', 1) -> void 0",
		'3: 1 -> 2',
		'4: a <= 2 && !b -> true',
		'4: a <= 2 && !b -> false',
		'4: <= -> <',
		'4: <= -> >',
		'4: 2 -> 3',
		'4: && -> ||',
		'4: ! -> ',
		"4: throw new RangeError('bad ' + a); -> {}",
		'5: 0 -> 1',
		'5: i < n -> false',
		'5: < -> <=',
		'5: < -> >=',
		'5: ++ -> --',
		'5: t.push(`${i}`) -> void 0',
		'5: `${i}` -> ``',
		'6: v /* - */ - -1 -> undefined',
		'6: - -> +',
		'6: - -> ',
		'6: 1 -> 2',
		"8: assert.equal(h(), 'v', 'message') -> void 0",
		"8: 'v' -> ''",
		'9: c -> true',
		'9: c -> false',
		'9: /re/ -> /(?!)/',
		"9: '' -> 'mutated'",
		'10: await stop(true) -> void 0',
		'10: true -> false'
	]
);
assert.equal(parses('const a = 1;'), true);
assert.equal(parses('const a = ;'), false);

const TESTS = rel('tools.test');
const unregistered = [`${TESTS}/lot/one.test.cjs`, `${TESTS}/test-new.cjs`];
const ignored = [`${TESTS}/fixtures/a.test.cjs`, `${TESTS}/lot/one.cjs`, 'sample/a.test.cjs'];
assert.deepEqual(
	nodeChecks(REPO_ROOT, [...unregistered, ...ignored])
		.filter(({ script }) => [...unregistered, ...ignored].includes(script))
		.map(({ script }) => script),
	unregistered
);
// From the checks of the small repository to its root.
const UP = path.posix.relative(TESTS, '');
const FILES = {
	'.gitignore': '.scratch\n',
	'sample/add.cjs': `'use strict';
module.exports = (a, b) => (a > 9 ? 'unseen' : a + b);
`,
	'sample/count.cjs': `'use strict';
let left = 3;
while (left > 0) left--;
console.log(left);
`,
	'sample/write.cjs': `'use strict';
const fs = require('node:fs');
fs.writeFileSync('out.txt', String(2 * 2));
`,
	'out.txt': '4',
	[`${TESTS}/test-add.cjs`]: `'use strict';
if (require('${UP}/sample/add.cjs')(1, 2) !== 3) process.exit(1);
`,
	[`${TESTS}/test-add-text.cjs`]: `'use strict';
require('${UP}/sample/add.cjs')(1, 2);
const text = require('node:fs').readFileSync('sample/add.cjs', 'utf8');
if (!text.includes("'unseen'")) process.exit(1);
`,
	[`${TESTS}/test-count.cjs`]: `'use strict';
const { execFileSync } = require('node:child_process');
const said = execFileSync(process.execPath, ['sample/count.cjs'], { env: {}, encoding: 'utf8' });
if (said !== '0\\n') process.exit(1);
`,
	[`${TESTS}/test-write.cjs`]: `'use strict';
const fs = require('node:fs');
if (fs.readFileSync('out.txt', 'utf8') !== '4') process.exit(1);
require('${UP}/sample/write.cjs');
if (fs.readFileSync('out.txt', 'utf8') !== '4') process.exit(1);
`,
	'sample/limit.cjs': `'use strict';
const limit = 4 + 1;
`,
	[`${TESTS}/lot/limit.test.cjs`]: `'use strict';
process.umask(0o477);
const vm = require('node:vm');
const file = require('node:path').resolve('sample/limit.cjs');
const text = require('node:fs').readFileSync(file, 'utf8');
if (vm.runInThisContext(text + '\\nlimit;', { filename: file }) !== 5) process.exit(1);
`,
	'sample/first.cjs': `'use strict';
module.exports = (a, b) => a || b;
`,
	[`${TESTS}/test-first.cjs`]: `'use strict';
if (require('${UP}/sample/first.cjs')(1, 2) !== 1) process.exit(1);
`,
	[`${TESTS}/test-red.cjs`]: `'use strict';
require('${UP}/sample/add.cjs');
process.exit(1);
`
};

/** Writes the small repository and commits it. */
function writeRepository(root) {
	for (const [file, text] of Object.entries(FILES)) {
		fs.mkdirSync(path.dirname(path.join(root, file)), { recursive: true });
		fs.writeFileSync(path.join(root, file), text);
	}
	const git = (...args) =>
		execFileSync('git', args, { cwd: root, env: isolatedGitEnv(), stdio: 'ignore' });
	git('init', '-q');
	git('add', '-A');
	git('-c', 'user.name=a', '-c', 'user.email=a@example.com', 'commit', '-q', '-m', 'sample');
}

/** A cache that lives as long as this check. */
function memory() {
	const entries = new Map();
	return { get: (key) => entries.get(key), set: (key, value) => entries.set(key, value) };
}

/** Judges every mutant of the small repository, one after the other. */
async function judgeAll(lane, root) {
	const verdicts = {};
	for (const file of Object.keys(FILES).filter((name) => name.startsWith('sample/'))) {
		const source = fs.readFileSync(path.join(root, file), 'utf8');
		for (const found of listNodeMutants(source)) {
			const mutant = { ...found, file, source, paths: [file] };
			const names = lane.select(mutant.paths, mutant);
			const { state } = names.length
				? await lane.judgeMutant(0, mutant, names)
				: { state: 'uncovered' };
			verdicts[`${file} ${mutant.line}: ${mutant.original} -> ${mutant.replacement}`] = state;
			lane.annotate([mutant]);
			const red =
				file === 'sample/add.cjs' ? [`${TESTS}/test-red.cjs (red without any mutant)`] : [];
			assert.deepEqual(mutant.unrun, red);
		}
	}
	return verdicts;
}

const EXPECTED = {
	"sample/add.cjs 2: a > 9 ? 'unseen' : a + b -> undefined": 'killed',
	'sample/add.cjs 2: a > 9 -> true': 'killed',
	'sample/add.cjs 2: a > 9 -> false': 'survived',
	'sample/add.cjs 2: > -> >=': 'survived',
	'sample/add.cjs 2: > -> <=': 'killed',
	'sample/add.cjs 2: 9 -> 10': 'survived',
	"sample/add.cjs 2: 'unseen' -> ''": 'uncovered',
	'sample/add.cjs 2: + -> -': 'killed',
	'sample/count.cjs 2: 3 -> 4': 'survived',
	'sample/count.cjs 3: left > 0 -> false': 'killed',
	'sample/count.cjs 3: > -> >=': 'killed',
	'sample/count.cjs 3: > -> <=': 'killed',
	'sample/count.cjs 3: 0 -> 1': 'killed',
	'sample/count.cjs 3: -- -> ++': 'timeout',
	'sample/count.cjs 4: console.log(left) -> void 0': 'killed',
	'sample/first.cjs 2: a || b -> undefined': 'killed',
	'sample/first.cjs 2: || -> &&': 'killed',
	'sample/limit.cjs 2: 4 -> 5': 'killed',
	'sample/limit.cjs 2: + -> -': 'killed',
	'sample/limit.cjs 2: 1 -> 2': 'killed',
	"sample/write.cjs 3: fs.writeFileSync('out.txt', String(2 * 2)) -> void 0": 'survived',
	"sample/write.cjs 3: 'out.txt' -> ''": 'killed',
	'sample/write.cjs 3: 2 -> 3': 'killed',
	'sample/write.cjs 3: * -> /': 'killed'
};

/** A folder nobody may open does not cost the report of a run. */
function assertStubbornSandbox() {
	const { roots, dispose } = openSandboxes(1, []);
	const closed = path.join(roots[0], 'closed');
	fs.mkdirSync(path.join(closed, 'inside'), { recursive: true });
	fs.chmodSync(closed, 0);
	assert.doesNotThrow(dispose);
	if (fs.existsSync(closed)) fs.chmodSync(closed, 0o700);
	fs.rmSync(path.dirname(roots[0]), { recursive: true, force: true });
}

async function main() {
	assertStubbornSandbox();
	const base = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-node-lane-'));
	try {
		const source = path.join(base, 'real');
		const copy = path.join(base, 'copy');
		writeRepository(source);
		fs.cpSync(source, copy, {
			recursive: true,
			preserveTimestamps: true,
			filter: (name) => path.basename(name) !== '.git'
		});
		const files = Object.keys(FILES);
		const reaching = reachingScripts(source, files);
		assert.equal(reaching('sample/add.cjs').has(`${TESTS}/test-count.cjs`), false);
		const lane = await openNodeLane({
			source,
			files,
			roots: [copy],
			checks: files
				.filter((file) => file.startsWith(TESTS))
				.map((file) => ({ name: file, args: [file], script: file, seconds: 0 })),
			minTimeoutMs: 3000,
			tests: () => true,
			mutated: files.filter((file) => file.startsWith('sample/')),
			coverage: memory(),
			each: async (items, job) => {
				for (const item of items) await job(item, 0);
			}
		});
		assert.deepEqual(await judgeAll(lane, source), EXPECTED);
	} finally {
		fs.rmSync(base, { recursive: true, force: true });
	}
	console.log('[OK] node mutation: operators pinned, every verdict of the sample is right.');
}

main().catch((error) => {
	console.error(error);
	process.exit(1);
});
