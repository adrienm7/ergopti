'use strict';
// Judges again listed equivalents, one configuration and one lane at a time. Lives OUTSIDE the checkout; run as runner, from the checkout:
//   LANE=macos nohup node <kit>/kit.cjs <configuration> [<configuration>...] > <kit>/queue.log 2>&1 &
// First pass: the tests the configuration selects. SUITE=whole: the second pass, every unit test of the lane.
// ONLY=<file.json>, [{file,line,original,replacement,occurrence}]: just these mutants (uncovered, doubtful).
// Per configuration: <name>.<LANE>.<own|whole>.log, .json (the tool's report) and .raw.jsonl (the REAL state of each, before the
// tool renames it « equivalent »: read survived / uncovered / killed / timeout there). A raw file present = skipped, so the queue resumes.
// All the configurations share one cache: coverage is measured once per test file.
const fs = require('node:fs'), path = require('node:path'), { spawnSync } = require('node:child_process');
const at = (file) => path.join(process.cwd(), 'tools/mutation', file);
const RUST = /packages\/layout\/layouts\/src\/common\/engine\/composer\/|layouts\/src\/linux\/engine\/xkb_keymap\.lua$|dictionary\/.*engine\/words(?!.*packed)/;
const { LANE, SUITE = 'own', ONLY } = process.env;
if (!['linux', 'macos'].includes(LANE)) throw new Error('LANE is linux or macos');
if (require.main === module) {
	for (const name of process.argv.slice(2)) {
		const base = path.join(__dirname, `${name}.${LANE}.${SUITE}${ONLY ? '.only' : ''}`);
		if (fs.existsSync(`${base}.raw.jsonl`)) continue;
		const log = fs.openSync(`${base}.log`, 'w'), from = Date.now();
		const { status } = spawnSync(process.execPath, ['-r', __filename, at('run.cjs'), `tools/mutation/modules/${name}.mutation.json`,
			'--check-equivalents', `--workers=${process.env.WORKERS || 3}`, `--report=${base}.json`], { stdio: ['ignore', log, log], env: { ...process.env, KIT_BASE: base } });
		const states = {};
		if (fs.existsSync(`${base}.raw.jsonl`)) for (const row of fs.readFileSync(`${base}.raw.jsonl`, 'utf8').split('\n').filter(Boolean)) { const { state } = JSON.parse(row); states[state] = (states[state] || 0) + 1; }
		console.log(`${name} exit ${status} ${Math.round((Date.now() - from) / 1000)} s ${JSON.stringify(states)}`);
	}
	console.log('QUEUE END');
} else if (process.env.KIT_BASE) {
	const config = require(at('config.cjs')), equivalents = require(at('equivalents.cjs')), cache = require(at('cache.cjs'));
	const read = config.readConfig, name = equivalents.nameEquivalents, accept = equivalents.acceptEquivalents, open = cache.openCache;
	config.readConfig = (file) => {
		const own = read(file);
		const targets = own.targets.filter(({ lane }) => lane === LANE).map((target) => (SUITE === 'whole' ? { ...target, tests: () => true } : target));
		return { ...own, targets, equivalents: own.equivalents.filter((entry) => entry.file.endsWith('.lua') && !RUST.test(entry.file)) };
	};
	cache.openCache = (folder, which) => open(folder, which === 'node-coverage' ? which : 'rejudge-shared');
	equivalents.nameEquivalents = (mutants, entries) => {
		const broad = name(mutants, entries), total = mutants.length;
		const key = (m) => [m.file, m.line, m.original, m.replacement, m.occurrence || 1].join('\0');
		const only = ONLY && new Set(JSON.parse(fs.readFileSync(ONLY, 'utf8')).map(key));
		mutants.splice(0, total, ...mutants.filter((mutant) => mutant.entries.length > 0 && (!only || only.has(key(mutant)))));
		console.log(`kit: ${mutants.length} of ${total} mutants are named by an entry`);
		return broad;
	};
	equivalents.acceptEquivalents = (mutants, ...rest) => {
		fs.writeFileSync(`${process.env.KIT_BASE}.raw.jsonl`, mutants.map((m) => JSON.stringify({ file: m.file, line: m.line, state: m.state, tests: (m.tests || []).length,
			by: ['killed', 'timeout'].includes(m.state) ? m.tests : undefined, occurrence: m.occurrence, original: m.original, replacement: m.replacement, source: m.text }) + '\n').join(''));
		return accept(mutants, ...rest);
	};
}
