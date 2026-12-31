// tools/test/run-lua-shards.cjs

/**
 * ==============================================================================
 * MODULE: Lua Shard Runner
 * DESCRIPTION:
 * Runs test files of the macOS or Linux Lua suite over the host's cores, and
 * writes which files are red for verify-change.
 *
 * USAGE:
 *     node run-lua-shards.cjs --driver=macos --files=<list>
 *     node run-lua-shards.cjs --driver=linux --all
 *
 * The list holds one path relative to the driver per line. --all runs every
 * tracked test file. --report=<json> receives { shards: [{ files, red, opened }] }, or
 * { skipped } when the host cannot run the suite. --jobs=<n> bounds the shards
 * at once (the host's cores by default).
 * ==============================================================================
 */

'use strict';

// A hook's GIT_DIR / GIT_INDEX_FILE must not reach a fixture repository's git calls.
require('./lib/isolated-git-env.cjs').isolateProcessGitEnv();

const fs = require('node:fs');
const path = require('node:path');
const { trackedUnder } = require('../lib/drivers/driver-files.cjs');
const { runnerPath } = require('../lib/drivers/driver-tests.cjs');
const { REPO_ROOT } = require('../lib/repo-paths.cjs');
const { APP_ROOT, isRunnableTest } = require('./lib/change-features.cjs');
const { hostJobs } = require('./lib/job-slots.cjs');
const { TIMING_PREFIX, runLuaShards } = require('./lib/lua-shards.cjs');

const DRIVERS = ['macos', 'linux'];

/** Parses the command line. */
function parseArguments(argv) {
	const options = { driver: null, files: null, all: false, report: null, jobs: hostJobs() };
	for (const argument of argv) {
		const [name, value] = argument.split(/=(.*)/s);
		if (argument === '--all') options.all = true;
		else if (name === '--driver' && DRIVERS.includes(value)) options.driver = value;
		else if (name === '--files' && value) options.files = value;
		else if (name === '--report' && value) options.report = value;
		else if (name === '--jobs' && /^[1-9]\d*$/.test(value)) options.jobs = Number(value);
		else throw new Error(`Invalid argument: ${argument}`);
	}
	if (!options.driver || options.all === (options.files !== null))
		throw new Error('Usage: run-lua-shards --driver=macos|linux --files=<list>|--all');
	return options;
}

/** The files a run covers, relative to the driver. */
function selectedFiles(options, prefix) {
	if (options.files)
		return fs
			.readFileSync(options.files, 'utf8')
			.split(/\r?\n/)
			.map((line) => line.trim())
			.filter(Boolean);
	return trackedUnder([prefix])
		.filter((file) => isRunnableTest(file, options.driver))
		.map((file) => runnerPath(file).slice(prefix.length))
		.sort();
}

async function main(argv) {
	const options = parseArguments(argv);
	const prefix = `${APP_ROOT}/${options.driver}/`;
	const files = selectedFiles(options, prefix);
	const started = Date.now();
	let done = 0;
	const outcome = await runLuaShards({
		driver: options.driver,
		driverRoot: path.join(REPO_ROOT, prefix),
		files,
		jobs: options.jobs,
		isObserved: options.report !== null,
		onShard(shard) {
			done += shard.files.length;
			const timings = shard.output.split('\n').filter((line) => line.startsWith(TIMING_PREFIX));
			console.log(
				`[${options.driver}] ${done}/${files.length} files: a shard of ${shard.files.length} took ${shard.seconds.toFixed(1)} s${shard.red.length ? `, RED: ${shard.red.join(', ')}` : ''}`
			);
			if (shard.red.length > 0 || shard.status !== 0) {
				console.log(`  status=${shard.status ?? 'none'} signal=${shard.signal ?? 'none'}`);
				console.log(
					shard.output
						.split('\n')
						.filter((line) => !line.startsWith(TIMING_PREFIX))
						.join('\n')
				);
			}
			// The rows stay machine-readable for update-unit-durations.cjs.
			console.log(timings.filter((line) => line.includes('"kind":"module"')).join('\n'));
		}
	});
	if (options.report)
		fs.writeFileSync(
			options.report,
			JSON.stringify(
				outcome.skipped
					? outcome
					: {
							shards: outcome.shards.map(({ files: list, red, names, opened }) => ({
								files: list,
								red,
								names,
								opened
							}))
						}
			),
			'utf8'
		);
	if (outcome.skipped) {
		console.error(`[${options.driver}] skipped: ${outcome.skipped}`);
		return 1;
	}
	const red = outcome.shards.flatMap((shard) => shard.red);
	console.log(
		`[${options.driver}] ${files.length} file(s) in ${outcome.shards.length} shard(s), ${red.length} red, ${((Date.now() - started) / 1000).toFixed(1)} s`
	);
	for (const file of red) console.log(`  RED ${file}`);
	return red.length === 0 && done === files.length ? 0 : 1;
}

if (require.main === module)
	main(process.argv.slice(2)).then(
		(status) => {
			process.exitCode = status;
		},
		(error) => {
			console.error(error);
			process.exitCode = 1;
		}
	);
