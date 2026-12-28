// tools/ci/windows/windows-test-replay.cjs

/** Replay a declared native AHK selection in isolated processes and reverse order. */
'use strict';

const fs = require('node:fs');
const path = require('node:path');
const os = require('node:os');
const crypto = require('node:crypto');
const assert = require('node:assert/strict');
const { spawnSync, execFileSync } = require('node:child_process');
const { validateAhkSuiteManifest } = require('../../test/validate-ahk-suite-manifest.cjs');
const { smallestCause } = require('../../test/lib/order-culprit.cjs');
const root = path.resolve(__dirname, '../../..');
const runner = path.join(root, 'apps/ergoptia/src/windows/tests/run_all.ahk');
const demand = (condition, message) => {
	if (!condition) throw new Error(message);
};
const writeJson = (file, value) => fs.writeFileSync(file, `${JSON.stringify(value, null, 2)}\n`);
const digest = (file) => crypto.createHash('sha256').update(fs.readFileSync(file)).digest('hex');

function failureDiagnostic(file, limit = 16384) {
	const descriptor = fs.openSync(file, 'r');
	try {
		const status = fs.fstatSync(descriptor);
		// Windows opens a folder and answers a size for it.
		demand(status.isFile(), `${path.basename(file)} is not a file`);
		const bytes = status.size;
		const head = Buffer.alloc(Math.min(bytes, limit / 2));
		fs.readSync(descriptor, head, 0, head.length, 0);
		const tailOffset = Math.max(head.length, bytes - limit / 2);
		const tail = Buffer.alloc(bytes - tailOffset);
		fs.readSync(descriptor, tail, 0, tail.length, tailOffset);
		return {
			bytes,
			omitted_bytes: tailOffset - head.length,
			head: head.toString('utf8'),
			tail: tail.toString('utf8')
		};
	} finally {
		fs.closeSync(descriptor);
	}
}

function failureManifest(file) {
	// This optional console diagnostic must not exhaust memory on runaway output.
	const bytes = fs.statSync(file).size;
	if (bytes > 16 * 1024 * 1024) return { skipped: 'TAP exceeds diagnostic parse budget', bytes };
	return validateAhkSuiteManifest(fs.readFileSync(file, 'utf8'));
}

function reportFailure(directory, label) {
	for (const kind of ['tap', 'stdout', 'stderr']) {
		const file = path.join(directory, `${label}.${kind}.txt`);
		try {
			if (kind === 'tap' && fs.existsSync(file)) {
				const manifest = failureManifest(file);
				const { executed = [], errors = [] } = manifest;
				const counts = Object.fromEntries(
					[
						'complete',
						'planned',
						'executed_count',
						'timed_count',
						'passed',
						'failed',
						'not_executed',
						'skipped',
						'bytes'
					]
						.filter((key) => Object.hasOwn(manifest, key))
						.map((key) => [key, manifest[key]])
				);
				console.log(
					`Native failure manifest: ${JSON.stringify({ label, ...counts, errors: errors.slice(0, 20).map((error) => error.slice(0, 2048)), omitted_cases: Math.max(0, executed.length - 512) })}`
				);
				for (const entry of executed.slice(0, 512))
					console.log(
						`Native failure case: ${JSON.stringify({ label, ...entry, name: entry.name.slice(0, 2048) })}`
					);
			}
			if (fs.existsSync(file))
				console.log(
					`Native failure diagnostic: ${JSON.stringify({ label, kind, ...failureDiagnostic(file) })}`
				);
		} catch (error) {
			console.log(
				`Native diagnostic unavailable: ${JSON.stringify({ label, kind, error: error.message })}`
			);
		}
	}
}

function repositoryFile(relative) {
	demand(
		typeof relative === 'string' && !path.isAbsolute(relative) && !path.win32.isAbsolute(relative),
		'selection must be repository-relative'
	);
	const resolved = fs.realpathSync(path.resolve(root, relative));
	demand(
		resolved.startsWith(`${fs.realpathSync(root)}${path.sep}`),
		'selection escapes repository'
	);
	demand(path.extname(resolved) === '.json', 'selection must be JSON');
	return resolved;
}
function parsePlan(source) {
	const rows = source
		.replace(/^\uFEFF/, '')
		.trimEnd()
		.split(/\r?\n/);
	demand(rows.length > 0 && rows[0] !== '', 'native discovery plan is empty');
	return rows.map((line) => {
		const fields = line.split('\t');
		demand(fields.length === 3 && fields.every(Boolean), 'malformed native discovery row');
		const [group, file, name] = fields;
		return { group, file, name };
	});
}
function selectTests(plan, selection) {
	if (Object.hasOwn(selection, 'native_proxy_relay_owner_e2e'))
		demand(
			typeof selection.native_proxy_relay_owner_e2e === 'boolean',
			'native proxy relay owner E2E selection must be Boolean'
		);
	if (Object.hasOwn(selection, 'native_http_client_e2e'))
		demand(
			typeof selection.native_http_client_e2e === 'boolean',
			'native HTTP E2E selection must be Boolean'
		);
	if (Object.hasOwn(selection, 'native_hotstring_e2e'))
		demand(
			typeof selection.native_hotstring_e2e === 'boolean',
			'native hotstring E2E selection must be Boolean'
		);
	demand(
		Number.isSafeInteger(selection.expected_count) && selection.expected_count > 0,
		'invalid total expected_count'
	);
	demand(
		Array.isArray(selection.filters) && selection.filters.length > 0,
		'selection filters are required'
	);
	const filters = new Set();
	const chosen = new Set();
	for (const entry of selection.filters) {
		demand(typeof entry.contains === 'string' && entry.contains.trim() !== '', 'invalid filter');
		const filter = entry.contains.toLowerCase();
		demand(!filters.has(filter), `duplicate filter: ${filter}`);
		filters.add(filter);
		demand(
			Number.isSafeInteger(entry.expected_count) && entry.expected_count > 0,
			'invalid filter expected_count'
		);
		const matches = plan.filter(({ name }) => name.toLowerCase().includes(filter));
		demand(
			matches.length === entry.expected_count,
			`filter ${filter}: expected ${entry.expected_count}, found ${matches.length}`
		);
		for (const { name } of matches) {
			demand(!chosen.has(name.toLowerCase()), `duplicate or overlapping selection: ${name}`);
			chosen.add(name.toLowerCase());
		}
	}
	const selected = plan.filter(({ name }) => chosen.has(name.toLowerCase()));
	demand(
		selected.length === selection.expected_count,
		'selected total disagrees with expected_count'
	);
	return selected.map(({ name }) => name);
}
/**
 * The tests of a module that turn the selected one red, when the selection asks for them: a
 * test that passes alone and fails in its module answers for what an earlier one left.
 * @param {{group: string, name: string}[]} plan The native plan, in its order.
 * @param {string} module The module the red test runs in.
 * @param {string} name The red test.
 * @param {(tests: string[]) => Promise<boolean>} isRed Whether the last of these tests is red.
 * @returns {Promise<string[]>} The smallest set found; empty when it stays green after all.
 */
async function orderCulprit(plan, module, name, isRed) {
	const names = plan.filter(({ group }) => group === module).map((row) => row.name);
	const at = names.indexOf(name);
	demand(at > 0, `no test of ${module} runs before ${name}`);
	const before = names.slice(0, at);
	const redAfter = (kept) => isRed([...kept, name]);
	if (!(await redAfter(before))) return [];
	return smallestCause(before, redAfter, (count) =>
		console.log(`still red after ${count} of the ${at} tests before it`)
	);
}
function validateExecution(tap, expected) {
	const manifest = validateAhkSuiteManifest(tap);
	demand(
		!/^# dry-run/m.test(tap) && manifest.timed_count === expected.length,
		'execution receipt is dry-run or lacks timings'
	);
	demand(manifest.complete, `incomplete native manifest: ${manifest.errors.join('; ')}`);
	demand(
		manifest.failed === 0 && manifest.passed === expected.length,
		'native test failures or wrong count'
	);
	assert.deepEqual(
		manifest.executed.map(({ name }) => name),
		expected,
		'native manifest names/order differ'
	);
	// The shared validator sorts ordinal slots. Also receive their physical order.
	const sequence = [...tap.matchAll(/^(?:(RUNNING) (\d+)\/\d+ - |(?:ok|not ok) (\d+) - )/gm)].map(
		(match) => `${match[1] ? 'start' : 'end'}:${match[2] || match[3]}`
	);
	assert.deepEqual(
		sequence,
		expected.flatMap((_, index) => [`start:${index + 1}`, `end:${index + 1}`])
	);
	return manifest;
}

// Explicit numeric receipts stay useful when successful TAP artifacts cannot be downloaded.
function numericObservations(tap) {
	const records = [];
	let omitted = 0;
	const pattern =
		/^# OBSERVATION ([a-z][a-z0-9-]{0,63}(?: [a-z][a-z0-9_]{0,63}=[0-9]{1,20}){1,16})\r?$/gm;
	for (const match of tap.matchAll(pattern)) {
		if (match[1].length > 1024) continue;
		if (records.length < 16) records.push(match[1]);
		else omitted += 1;
	}
	return { records, omitted };
}

async function nativeChild(command, args, context) {
	const descriptors = [];
	try {
		for (const file of [context.stdout, context.stderr]) descriptors.push(fs.openSync(file, 'wx'));
		const result = spawnSync(command, args, {
			cwd: root,
			env: { ...process.env, ERGOPTI_AHK_RESULTS_FILE: context.tap },
			stdio: ['ignore', ...descriptors],
			windowsHide: true,
			shell: false,
			timeout: context.timeout_ms,
			killSignal: 'SIGKILL'
		});
		return {
			native_exit_code: result.status,
			signal: result.signal,
			pid: result.pid,
			timeout: result.error?.code === 'ETIMEDOUT',
			process_error: result.error?.message || null
		};
	} finally {
		for (const descriptor of descriptors) fs.closeSync(descriptor);
	}
}
async function invocation(directory, label, ahk, extra, timeout, children, execute = nativeChild) {
	const entry = { label, started_at: new Date().toISOString(), started_ms: Date.now() };
	demand(!fs.existsSync(path.join(directory, `${label}.receipt.json`)), 'stale invocation receipt');
	children.push(entry);
	const context = Object.fromEntries(
		['tap', 'stdout', 'stderr'].map((kind) => [kind, path.join(directory, `${label}.${kind}.txt`)])
	);
	context.timeout_ms = timeout;
	entry.command = [ahk, '/ErrorStdOut', runner, ...extra];
	const clock = process.hrtime.bigint();
	try {
		for (const file of Object.values(context).filter((value) => typeof value === 'string'))
			demand(!fs.existsSync(file), `stale invocation artifact: ${file}`);
		Object.assign(entry, await execute(ahk, entry.command.slice(1), context));
		demand(
			!entry.process_error && !entry.timeout && entry.native_exit_code === 0 && !entry.signal,
			'native exit receipt failed'
		);
		demand(fs.existsSync(context.tap), 'native TAP receipt missing');
		demand(fs.statSync(context.tap).mtimeMs >= entry.started_ms - 1000, 'stale native TAP receipt');
		entry.status = 'received';
		return { entry, tap: fs.readFileSync(context.tap, 'utf8') };
	} catch (error) {
		entry.status = 'failed';
		entry.error = error.message;
		throw error;
	} finally {
		entry.ended_at = new Date().toISOString();
		entry.duration_ms = Number(process.hrtime.bigint() - clock) / 1e6;
		entry.artifacts = Object.fromEntries(
			Object.entries(context)
				.filter(([, file]) => typeof file === 'string' && fs.existsSync(file))
				.map(([kind, file]) => [
					kind,
					{ path: file, bytes: fs.statSync(file).size, sha256: digest(file) }
				])
		);
		writeJson(path.join(directory, `${label}.receipt.json`), entry);
	}
}
async function replay(options) {
	const selectionPath = repositoryFile(options.selection);
	const selection = JSON.parse(fs.readFileSync(selectionPath, 'utf8'));
	const directory = options.output
		? path.resolve(options.output)
		: fs.mkdtempSync(path.join(os.tmpdir(), 'ahk-replay-'));
	if (options.output) fs.mkdirSync(directory, { recursive: false });
	const sourceSha = execFileSync('git', ['rev-parse', 'HEAD'], {
		cwd: root,
		encoding: 'utf8'
	}).trim();
	const summary = {
		source_sha: sourceSha,
		github_run_id: process.env.GITHUB_RUN_ID || null,
		github_run_attempt: process.env.GITHUB_RUN_ATTEMPT || null,
		selection_path: path.relative(root, selectionPath).split(path.sep).join('/'),
		runner_sha256: digest(runner),
		tool_sha256: digest(__filename),
		started_at: new Date().toISOString(),
		status: 'failed',
		children: [],
		selection_sha256: digest(selectionPath),
		runtime_sha256: digest(options.ahk),
		full_suite_qualified: false
	};
	const deadline = Date.now() + 25 * 60 * 1000;
	const run = async (label, extra, expected) => {
		demand(Date.now() < deadline, 'total replay deadline exceeded');
		const result = await invocation(
			directory,
			label,
			options.ahk,
			extra,
			Math.min(options.timeout, deadline - Date.now()),
			summary.children
		);
		if (expected) {
			try {
				result.entry.manifest = validateAhkSuiteManifest(result.tap);
				validateExecution(result.tap, expected);
				result.entry.status = 'passed';
				const observations = numericObservations(result.tap);
				if (observations.records.length)
					console.log(`Native observations: ${JSON.stringify({ label, ...observations })}`);
			} catch (error) {
				result.entry.status = 'failed';
				result.entry.error = error.message;
				throw error;
			} finally {
				writeJson(path.join(directory, `${label}.receipt.json`), result.entry);
			}
		}
		console.log(
			`${label}: native exit 0, ${expected ? `${expected.length} passed` : 'discovery received'}`
		);
		return result;
	};
	try {
		if (process.env.GITHUB_SHA)
			demand(sourceSha === process.env.GITHUB_SHA, 'checkout SHA differs from GITHUB_SHA');
		const planFile = path.join(directory, 'discovery.tsv');
		const discovered = await run('discovery', ['--dry-run', `--dump-plan=${planFile}`]);
		const plan = parsePlan(fs.readFileSync(planFile, 'utf8'));
		const plans = [...discovered.tap.matchAll(/^1\.\.(\d+)\r?$/gm)];
		demand(
			plans.length === 1 &&
				Number(plans[0][1]) === plan.length &&
				discovered.tap.includes('# dry-run - skipping execution.') &&
				!/^RUNNING |^not ok /m.test(discovered.tap),
			'discovery TAP disagrees with native plan'
		);
		const selected = selectTests(plan, selection);
		writeJson(path.join(directory, 'selection.json'), {
			selection,
			selected,
			discovery_sha256: digest(planFile)
		});
		summary.selected_count = selected.length;
		const failures = [];
		for (let index = 0; index < selected.length; index += 1) {
			const list = path.join(directory, `case-${index + 1}.list.txt`);
			fs.writeFileSync(list, `${selected[index]}\n`, { flag: 'wx' });
			try {
				await run(`case-${index + 1}`, [`--list=${list}`], [selected[index]]);
			} catch (error) {
				reportFailure(directory, `case-${index + 1}`);
				failures.push(`case-${index + 1}: ${error.message}`);
			}
		}
		const list = path.join(directory, 'reverse.list.txt');
		fs.writeFileSync(list, `${selected.join('\n')}\n`, { flag: 'wx' });
		try {
			await run('reverse', [`--list=${list}`, '--reverse'], [...selected].reverse());
		} catch (error) {
			reportFailure(directory, 'reverse');
			failures.push(`reverse: ${error.message}`);
		}
		// Throwaway: a stated sequence of runs on one machine.
		for (const [index, step] of (selection.sequence ?? []).entries()) {
			const module = plan.filter(({ group }) => group === 'keymap-gestures').map((row) => row.name);
			const at = module.indexOf(selected[0]);
			const before = step.first ? module.slice(0, step.first) : (step.before ?? []);
			const label = `step-${index + 1}`;
			const kept = path.join(directory, `${label}.list.txt`);
			fs.writeFileSync(kept, `${[...before, selected[0]].join('\n')}\n`);
			for (const name of ['ERGOPTI_PROBE_UNHOOK', 'ERGOPTI_PROBE_PLAIN']) delete process.env[name];
			if (step.env) process.env[step.env] = '1';
			await run(label, [`--list=${kept}`, ...(step.plain ? [] : ['--list-order'])]).catch(
				() => null
			);
			const said = fs.readFileSync(path.join(directory, `${label}.tap.txt`), 'utf8');
			console.log(
				`SEQUENCE ${label} ${step.says}: ${/^not ok/m.test(said) ? 'RED' : 'green'} (number ${at + 1})`
			);
		}
		if (Object.hasOwn(selection, 'order_culprit_module')) {
			demand(selected.length === 1, 'an order culprit is looked for one test at a time');
			let searched = 0;
			const isRed = async (tests) => {
				const label = `order-${++searched}`;
				const kept = path.join(directory, `${label}.list.txt`);
				fs.writeFileSync(kept, `${tests.join('\n')}\n`, { flag: 'wx' });
				await run(label, [`--list=${kept}`, '--list-order']).catch(() => null);
				const said = fs.readFileSync(path.join(directory, `${label}.tap.txt`), 'utf8');
				const red = said.includes(`\nnot ok ${tests.length} - ${selected[0]}`);
				console.log(`${label}: ${red ? 'red' : 'green'} after ${tests.length - 1} test(s)`);
				if (red && !summary.order_red) reportFailure(directory, (summary.order_red = label));
				return red;
			};
			summary.order_culprit = await orderCulprit(
				plan,
				selection.order_culprit_module,
				selected[0],
				isRed
			);
			console.log(`Order culprit: ${JSON.stringify(summary.order_culprit)}`);
		}
		summary.failures = failures;
		demand(failures.length === 0, failures.join('\n'));
		summary.status = 'passed';
	} catch (error) {
		summary.error = error.message;
		throw error;
	} finally {
		summary.ended_at = new Date().toISOString();
		summary.duration_ms = Date.now() - Date.parse(summary.started_at);
		writeJson(path.join(directory, 'summary.json'), summary);
		console.log(`Replay evidence: ${directory}`);
	}
}
/** Runs the tool's tests in their own process. */
function selfTest() {
	const tests = path.join(__dirname, '..', '..', 'test', 'test-ci-windows-test-replay.cjs');
	const result = spawnSync(process.execPath, [tests], { stdio: 'inherit' });
	demand(result.status === 0, `replay self-tests failed with status ${result.status}`);
}
async function main(args) {
	if (args.length === 1 && args[0] === '--self-test') return selfTest();
	const options = { selection: '.github/ci/ahk-replay/windows-fixes.json', timeout: 120000 };
	const seen = new Set();
	for (let index = 0; index < args.length; index += 2) {
		const key = args[index];
		demand(
			['--ahk', '--selection', '--output', '--timeout-ms'].includes(key) &&
				!seen.has(key) &&
				args[index + 1],
			`invalid option: ${key}`
		);
		seen.add(key);
		options[key === '--timeout-ms' ? 'timeout' : key.slice(2)] = args[index + 1];
	}
	options.timeout = Number(options.timeout);
	demand(
		Number.isSafeInteger(options.timeout) && options.timeout > 0 && options.timeout <= 300000,
		'invalid child timeout'
	);
	demand(options.ahk && fs.statSync(options.ahk).isFile(), '--ahk must name an existing runtime');
	await replay(options);
}

module.exports = {
	failureDiagnostic,
	failureManifest,
	invocation,
	main,
	nativeChild,
	numericObservations,
	orderCulprit,
	parsePlan,
	reportFailure,
	selectTests,
	validateExecution
};

if (require.main === module)
	main(process.argv.slice(2)).catch((error) => {
		console.error(error.stack);
		process.exitCode = 1;
	});
