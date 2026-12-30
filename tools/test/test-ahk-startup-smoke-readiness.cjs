// tools/test/test-ahk-startup-smoke-readiness.cjs

/** Proves actual full-startup admission with inert launches and owned disk receipts. */
'use strict';

const assert = require('node:assert/strict');
const repoPaths = require('../lib/repo-paths.cjs');
const { PATH_READERS } = require('./lib/planted-paths.cjs');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const vm = require('node:vm');
const HangBound = require('./lib/hang-bound.cjs');
const AppDirs = require('./lib/app-dirs.cjs');
const Fixture = require('./lib/ahk-startup-fixture.cjs');

// The default logs folder below a startup smoke root ([logs.windows]).
const LOGS_SEGMENTS = AppDirs.segments('logs.windows', 'windows');

const ROOT = path.resolve(__dirname, '../..');
const OWNER = repoPaths.expand('{tools.test}/test-ahk-full-startup-smoke.cjs');
const SLOTS = [
	'script_altgr_enter',
	'script_altgr_backspace',
	'script_altgr_delete',
	'script_altgr_escape'
];

/** Strips the stamp the real runner seeds: an unstamped file would skip every migration. */
function withoutOldestStamp(text) {
	assert.match(text, /^\[_meta\]\nschema_version = \d+\n\n/, 'the runner stamps seeded configs');
	return text.replace(/^\[_meta\]\nschema_version = \d+\n\n/, '');
}

/** Runs the complete real JS admission flow; no AHK or native process is started. */
async function observe(source, root, scenario) {
	const owned = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-startup-admission-'));
	const anchor = fs.realpathSync(owned);
	const diagnostics = [];
	let warmCalls = 0;
	let confirmCalls = 0;
	let initialProbe;
	const boots = new Map();
	let retiredMetricsCalls = 0;
	let configTypesCalls = 0;
	let initialReceipt;
	let initialNonce;
	let initialFullSave;
	let launchPid = 21000;
	let forwarderReads = 0;
	const ending = 'main().then(';
	assert.equal(source.split(ending).length, 2, 'the actual startup main must have one invocation');
	const executable =
		source.slice(0, source.indexOf(ending)) +
		'\nglobalThis.bootMain = main;\nglobalThis.smokeWorkOwners = BOOT_WORK_OWNERS;\n';
	// The boot's owner records name every owner the smoke admits, once; each
	// work scenario plants one regression the smoke must name.
	let smokeContext;
	const workRecords = () =>
		Object.entries(smokeContext.smokeWorkOwners)
			.map(([kind, owners]) => {
				const names = Object.keys(owners);
				if (scenario === 'work-stale' && kind === 'Snapshot reads') names.shift();
				const pairs = names.map(
					(owner, index) =>
						`${owner}=${scenario === 'work-doubled' && kind === 'Snapshot reads' && index === 0 ? 2 : 1}`
				);
				if (scenario === 'work-unnamed' && kind === 'Document re-parses')
					pairs.push('ConfigTomlDecodeSnapshot<PersonalFileControls.Refresh=1');
				return `[INFO] [Perf] ${kind} by owner (0 ms): ${pairs.join(' ')}.\n`;
			})
			.join('');
	try {
		const context = vm.createContext({
			__dirname: path.join(root, repoPaths.expand('{tools.test}')),
			process: { platform: 'win32', pid: 20000, env: { ERGOPTI_AHK_EXE: process.execPath } },
			Buffer,
			setImmediate,
			console: {
				log: (...items) => diagnostics.push(items.join(' ')),
				error: (...items) => diagnostics.push(items.join(' '))
			},
			require(name) {
				if (name === 'os') return { ...os, tmpdir: () => owned };
				if (name === 'fs' && scenario === 'forwarder-failure') {
					const forwarder = path.join(
						root,
						repoPaths.expand('{ergoptia.windows}/_generated/personal_shortcuts.ahk')
					);
					return {
						...fs,
						existsSync(file) {
							return file === forwarder || fs.existsSync(file);
						},
						readFileSync(file, ...args) {
							if (file === forwarder)
								return Buffer.from(++forwarderReads === 1 ? 'initial' : 'changed');
							return fs.readFileSync(file, ...args);
						}
					};
				}
				if (name === './lib/ahk-startup-diagnostics.cjs')
					return require('./lib/ahk-startup-diagnostics.cjs');
				if (name === './lib/ahk-startup-fixture.cjs')
					return {
						createStartupCodeFixture(container) {
							if (scenario === 'setup-failure') throw new Error('inert setup failure');
							const windows = path.join(container, repoPaths.expand('{ergoptia.windows}'));
							fs.mkdirSync(path.join(windows, '_generated'), { recursive: true });
							return {
								windows,
								close() {
									if (scenario === 'cleanup-failure') throw new Error('inert cleanup failure');
								}
							};
						},
						prepareStartupPersonalInclude(windows) {
							fs.writeFileSync(path.join(windows, '_generated/personal_shortcuts.ahk'), 'inert');
						},
						realisticPersonalHotstrings: Fixture.realisticPersonalHotstrings,
						STARTUP_SCRATCH_REMOVAL: Fixture.STARTUP_SCRATCH_REMOVAL
					};
				if (name === 'child_process')
					return {
						spawnSync(binary, args, options) {
							assert.equal(binary, process.execPath, 'only the inert recording port is available');
							assert.equal(args[0], '/ErrorStdOut');
							assert.equal(fs.existsSync(args[1]), true, 'the actual wrapper was written');
							const probe = options.env.ERGOPTI_STARTUP_SMOKE_DIR;
							assert.equal(path.relative(anchor, fs.realpathSync(probe)).startsWith('..'), false);
							const fixture = path.basename(probe);
							if (fixture === 'retired-metrics-config') {
								retiredMetricsCalls++;
								const file = path.join(probe, 'config/autohotkey/config.toml');
								const original = fs.readFileSync(file, 'utf8');
								assert.equal(
									withoutOldestStamp(original),
									'# retained legacy dashboard bindings\n[metrics]\n' +
										'metrics_shortcut_typing = "Ctrl+Alt+M" # retained typing\n' +
										'metrics_shortcut_apps = { future = { keep = 9 }, enabled = false } # retained apps\n',
									'the actual runner seeds all independently authored retired records'
								);
								let saved = original + '\n[fixture_owned]\nboot_saved = true\n';
								if (scenario === 'retired-comment') saved = saved.replace(' # retained typing', '');
								if (scenario === 'retired-banner')
									saved = saved.replace('# retained legacy dashboard bindings\n', '');
								if (scenario === 'retired-string')
									saved = saved.replace('Ctrl+Alt+M', 'Ctrl+Alt+N');
								if (scenario === 'retired-future') saved = saved.replace('keep = 9', 'keep = 10');
								if (scenario === 'retired-false')
									saved = saved.replace('enabled = false', 'enabled = 0');
								if (scenario === 'retired-malformed') saved += '\n[broken\n';
								if (scenario === 'retired-duplicate')
									saved += '# retained legacy dashboard bindings\n';
								if (scenario === 'retired-missing') fs.unlinkSync(file);
								else fs.writeFileSync(file, '\uFEFF' + saved);
							}
							if (fixture === 'literal-config-types') {
								configTypesCalls++;
								assert.equal(options.env.ERGOPTI_STARTUP_SMOKE_EXPECT_CONFIG_TYPES, '1');
								const file = path.join(probe, 'config/autohotkey/config.toml');
								if (configTypesCalls === 1)
									assert.equal(
										withoutOldestStamp(fs.readFileSync(file, 'utf8')),
										"[script]\nlocale = 'en'\nlog_level = 'DEBUG'\n" +
											'[personal_editor]\ndefault_section = "001"\n'
									);
								assert.match(
									fs.readFileSync(args[1], 'utf8'),
									/_StartupSmokeConfigTypesReceipt\(\)/
								);
								const typedWarm = configTypesCalls === 2;
								const corrupt = scenario.startsWith('types-warm-') ? typedWarm : !typedWarm;
								const receipt = {
									nonce: options.env.ERGOPTI_STARTUP_SMOKE_NONCE,
									pid: launchPid + 1,
									locale: 'en',
									level: 'DEBUG',
									section: '001'
								};
								if (corrupt && scenario.endsWith('-nonce')) receipt.nonce = 'f'.repeat(32);
								if (corrupt && scenario.endsWith('-numeric')) receipt.section = 1;
								if (corrupt && scenario.endsWith('-pid')) receipt.pid--;
								if (corrupt && scenario.endsWith('-level')) receipt.level = 'INFO';
								if (corrupt && scenario.endsWith('-locale')) receipt.locale = 'fr';
								if (!(corrupt && scenario.endsWith('-missing')))
									fs.writeFileSync(path.join(probe, 'config-types.json'), JSON.stringify(receipt), {
										flag: 'wx'
									});
								fs.writeFileSync(
									file,
									'[script]\nlocale = "en"\nlog_level = "DEBUG"\n' +
										'[personal_editor]\ndefault_section = ' +
										(corrupt && scenario.endsWith('-disk') ? '1' : '"001"') +
										'\n'
								);
							}
							// The warm boot reuses the first boot's folder; a confirmation boot
							// of the same fixture starts from its own copy.
							const warm = fixture === 'fresh-config' && initialProbe === probe;
							if (warm) warmCalls++;
							if (path.basename(path.dirname(probe)) === 'confirmation') confirmCalls++;
							const boot = (boots.get(fixture) ?? 0) + 1;
							boots.set(fixture, boot);
							const pid = ++launchPid;
							const result = { pid, status: 0, stdout: Buffer.alloc(0), stderr: Buffer.alloc(0) };
							if (warm && scenario === 'early-exit') return result;
							if (warm && scenario === 'nonzero-exit') return { ...result, status: 7 };
							if (!warm && scenario === 'first-early-exit') return result;
							fs.writeFileSync(path.join(probe, 'startup-pump.txt'), 'pumped');
							fs.writeFileSync(path.join(probe, 'tray-shell.txt'), 'ready');
							let running = SLOTS;
							if (fixture === 'script-chords-off') running = [];
							if (fixture === 'script-chord-none') running = SLOTS.slice(1);
							fs.writeFileSync(
								path.join(probe, 'script-chords.txt'),
								SLOTS.flatMap((slot) =>
									[0, 1, 2].map(
										(criterion) => `${criterion}|${slot}|1|${Number(running.includes(slot))}`
									)
								).join('\n') + '\n'
							);
							if (fixture.startsWith('extension-'))
								fs.writeFileSync(
									path.join(probe, 'extension-receipt.txt'),
									[
										fixture !== 'extension-neutral',
										fixture !== 'extension-neutral',
										fixture === 'extension-enabled',
										false
									]
										.map(Number)
										.join('|')
								);
							// The AI-and-agent-off boot dumps its tray: the IA switch live, its
							// settings rows greyed (nested ones too) and the agent's root row.
							// The full boot selects the AI-off variant for the next boot,
							// which settles on the off graph with the same submenus.
							if (options.env.ERGOPTI_STARTUP_SMOKE_EXPECT_AI_OFF === '1') {
								const variantBoot = path.basename(probe) === 'ai-off-variant';
								fs.writeFileSync(path.join(probe, 'ai-off-agent-title.txt'), 'Agent\n');
								fs.writeFileSync(
									path.join(probe, 'ai-off-menus.txt'),
									'root|0|0|Agent\nllm|0|0|Enabled\nllm|0|3|Model\nllm|0|3|Profiles\nllm|1|3|Default\n' +
										'agent|0|0|Off\nagent|0|3|Connectors\n'
								);
								fs.writeFileSync(
									path.join(probe, 'ai-off-variant.txt'),
									variantBoot ? 'off|1' : 'full|1'
								);
								if (!variantBoot) {
									const generated = path.join(options.cwd, '_generated');
									fs.mkdirSync(path.join(generated, 'ai_off', 'ai'), { recursive: true });
									fs.writeFileSync(path.join(generated, 'ai_off', 'ai', 'graph.ahk'), '');
									fs.writeFileSync(path.join(generated, 'ai_off_menus.txt'), '');
								}
							}
							if (fixture === 'suspend-marker')
								fs.unlinkSync(path.join(probe, 'suspend_restore.marker'));
							const logs = path.join(probe, ...LOGS_SEGMENTS);
							fs.mkdirSync(logs, { recursive: true });
							// A real boot logs the staged Hotstrings menu publication and
							// the submenu's deferred build at its first open, with its
							// thread cycles and rows. The smoke judges a row's cycles
							// against the costliest other menu row (shortcuts_menu here,
							// none for render-unreferenced). The ready boot keeps the dev
							// CI shape of 2026-11-21: 82 ms of wall time against 73 ms of
							// other builds, while its rows cost what they should. A stalled
							// render keeps the dev CI shape of run 44911375064: one stall on
							// extension-master-off's first boot, none on its second.
							const render = (ms) =>
								`[INFO] [BootProfile] MENU/initMenu: hotstrings menu rendered: +${ms} ms (total ${ms} ms).\n`;
							// Each build line is followed by its probe; the fallback-load
							// scenario keeps the CI shape of run 44983580030, where the
							// Layout submenu loaded the French fallback catalogue.
							const build = (list, ms, cycles, rows, counters = 'none') =>
								`[INFO] [MenuPopulation] Deferred submenu '${list}' built in ${ms} ms, ${cycles} thread cycle(s) for ${rows} row(s), for the smoke.\n` +
								`[INFO] [MenuPopulation] Deferred submenu '${list}' probe: started 2585 ms after process start; counters moved: ${counters}; hot-path segments run: none.\n`;
							const otherMenus =
								scenario === 'render-unreferenced'
									? ''
									: build(
											'shortcuts_menu',
											60,
											120000000,
											100,
											scenario === 'fallback-load'
												? 'i18n.fallback_loads.fr+1, i18n.locale_json_parses+1'
												: 'none'
										) + build('personal_menu', 13, 20000000, 40);
							// A paused AI-on boot defers its AI hotkeys and the resume
							// activates them; the smoke requires both lines (#97).
							let resume = '';
							if (fixture === 'suspend-marker') {
								if (scenario !== 'ai-deferral-missing')
									resume += '[INFO] AI hotkeys deferred to the resume: the driver is paused.\n';
								if (scenario !== 'ai-resume-missing')
									resume += '[INFO] AI hotkeys deferred by the pause are active.\n';
							}
							// A refused file's session names its cause; the smoke requires it.
							if (options.env.ERGOPTI_STARTUP_SMOKE_EXPECT_READ_ONLY === '1')
								resume += '[WARN] config.toml is too old for this build to migrate.\n';
							fs.writeFileSync(
								path.join(logs, 'Ergoptia_20261004.log'),
								warm && scenario === 'logged-error'
									? '[ERROR] inert warm failure\n'
									: render(15) +
											(scenario === 'slow-render'
												? build('hotstrings_menu', 3200, 3200000000, 100)
												: scenario === 'stalled-render' &&
													  fixture === 'extension-master-off' &&
													  boot === 1
													? build('hotstrings_menu', 83, 210473816, 112)
													: build('hotstrings_menu', 82, 20000000, 100)) +
											otherMenus +
											resume +
											// The boot's first counter record and the owner records the smoke judges.
											'[INFO] [Perf] Interval counters (0 ms): config.snapshot_read=1 toml.document_parse=1.\n' +
											workRecords() +
											'[INFO] inert ready\n'
							);
							const receipt = {
								schema_version: 1,
								nonce: options.env.ERGOPTI_STARTUP_SMOKE_NONCE,
								pid,
								executable: binary,
								compiled: false,
								build_commit: '__COMMIT__',
								bundle_identity: '__VERSION__\n__COMMIT__',
								phase: 'ready',
								driver_ready: true,
								menu_ready: true,
								logs_flushed: true
							};
							if (initialProbe === undefined && fixture === 'fresh-config') {
								initialProbe = probe;
								initialReceipt = { ...receipt };
								initialNonce = receipt.nonce;
							}
							if (warm && scenario === 'ready' && receipt.nonce !== undefined)
								assert.notEqual(receipt.nonce, initialNonce, 'warm startup requires its own nonce');
							if (warm && scenario === 'foreign-pid') receipt.pid = initialReceipt.pid;
							if (warm && scenario === 'foreign-nonce') receipt.nonce = 'f'.repeat(32);
							if (warm && scenario === 'incomplete') receipt.logs_flushed = false;
							if (receipt.nonce !== undefined)
								fs.writeFileSync(
									path.join(probe, 'ready.json'),
									warm && scenario === 'malformed'
										? '{'
										: JSON.stringify(warm && scenario === 'stale' ? initialReceipt : receipt),
									{ flag: 'wx' }
								);
							const wrapperSource = fs.readFileSync(args[1], 'utf8');
							// The wrapper gates the save on this variable: a refused file's
							// read-only session must publish none.
							const integrated =
								/_StartupSmokeReceipts\(\*\)\s*\{\s*if EnvGet\("ERGOPTI_STARTUP_SMOKE_EXPECT_READ_ONLY"\) != "1"\s*_StartupSmokeFullSaveReceipt\(\)/.test(
									wrapperSource
								) && options.env.ERGOPTI_STARTUP_SMOKE_EXPECT_READ_ONLY !== '1';
							const fullSave = {
								schema_version: 1,
								nonce: options.env.ERGOPTI_STARTUP_SMOKE_NONCE,
								pid,
								requested: 1,
								committed: 1,
								settled: 1,
								pending: false
							};
							if (initialFullSave === undefined && fixture === 'fresh-config')
								initialFullSave = { ...fullSave };
							if (warm && scenario === 'save-pid') fullSave.pid = initialFullSave.pid;
							if (warm && scenario === 'save-nonce') fullSave.nonce = 'f'.repeat(32);
							if (warm && ['save-uncommitted', 'save-abandoned'].includes(scenario))
								fullSave.committed = 0;
							if (warm && scenario === 'save-pending') fullSave.pending = true;
							if (warm && scenario === 'save-string') fullSave.requested = '1';
							if (warm && scenario === 'save-zero') fullSave.requested = 0;
							if (
								integrated &&
								!(warm && scenario === 'save-missing') &&
								!(!warm && scenario === 'first-save-missing')
							)
								fs.writeFileSync(
									path.join(probe, 'full-save.json'),
									warm && scenario === 'save-malformed'
										? '{'
										: JSON.stringify(
												warm && scenario === 'save-stale' ? initialFullSave : fullSave
											),
									{ flag: 'wx' }
								);
							return result;
						}
					};
				if (name === 'smol-toml') return require(require.resolve(name, { paths: [root] }));
				// The one folder declaration the startup smoke names its logs folder from.
				if (name === './lib/app-dirs.cjs') return AppDirs;
				if (name === './lib/hang-bound.cjs') return HangBound;
				if (name === '#paths' || name.endsWith('/repo-paths.cjs')) return repoPaths;
				assert.ok(['fs', 'path', 'node:crypto'].includes(name), 'unexpected dependency: ' + name);
				return require(name);
			}
		});
		smokeContext = context;
		vm.runInContext(executable, context, { filename: OWNER });
		let status, failure;
		try {
			status = await context.bootMain();
		} catch (error) {
			status = 1;
			failure = error.message;
		}
		const retained = fs
			.readdirSync(owned)
			.filter((name) => name.startsWith('ergopti-startup-diagnostics-'))
			.map((name) => JSON.parse(fs.readFileSync(path.join(owned, name, 'receipt.json'), 'utf8')));
		return {
			status,
			warmCalls,
			confirmCalls,
			retiredMetricsCalls,
			configTypesCalls,
			diagnostics,
			retained,
			failure
		};
	} finally {
		assert.equal(
			fs.realpathSync(owned),
			anchor,
			'the owned fixture root identity must remain unchanged'
		);
		fs.rmSync(owned, { recursive: true, maxRetries: 5, retryDelay: 100 });
	}
}

/** Exercise the real diagnostic filesystem owner with closed, inert disk fixtures. */
function checkStartupDiagnosticRetention() {
	const owner = require('./lib/ahk-startup-diagnostics.cjs');
	const temporary = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-startup-retention-controls-'));
	const anchor = fs.realpathSync(temporary);
	let controls = 0;
	try {
		const source = path.join(temporary, 'source.txt');
		fs.writeFileSync(source, 'owned source');
		const nonce = 'a'.repeat(32);
		const observed = Buffer.from([239, 187, 191, 0, 255, 13, 10]);
		function packet(name, configure = () => {}) {
			const probe = path.join(temporary, name);
			fs.mkdirSync(path.join(probe, ...LOGS_SEGMENTS), { recursive: true });
			const log = path.join(probe, ...LOGS_SEGMENTS, 'Ergoptia_20261014.log');
			const completeLog = Buffer.from(
				'\uFEFF' + Array.from({ length: 40 }, (_, index) => `line ${index}`).join('\r\n')
			);
			fs.writeFileSync(log, completeLog);
			fs.writeFileSync(path.join(probe, 'config.toml'), 'private config must not be collected');
			const receiver = owner.createStartupDiagnostics(temporary, 'local', { owner: source });
			const result = {
				pid: 21,
				status: 7,
				signal: null,
				stdout: observed,
				stderr: Buffer.from('inert failure')
			};
			configure({ probe, log, result });
			receiver.capture(name, 'cold', probe, nonce, result);
			const retained = receiver.finish(false, true, `${name}/verdict`);
			const record = JSON.parse(fs.readFileSync(path.join(retained, 'receipt.json'), 'utf8'));
			assert.equal(record.qualified, false);
			assert.equal(record.descendant_retirement, 'unobserved');
			assert.equal(record.transitive_source_closure, 'unreceived');
			return { receiver, retained, record, completeLog };
		}
		const full = packet('full-log');
		const logMember = full.record.invocations[0].members.find((row) =>
			row.source_member?.startsWith('logs/')
		);
		assert.deepEqual(fs.readFileSync(path.join(full.retained, logMember.file)), full.completeLog);
		controls++;
		assert.deepEqual(fs.readFileSync(path.join(full.retained, '1-stdout.bin')), observed);
		controls++;
		assert.ok(!JSON.stringify(full.record).includes('private config must not be collected'));
		assert.ok(
			full.record.invocations[0].members.every((row) => row.source_member !== 'config.toml')
		);
		controls++;
		assert.ok(full.record.invocations[0].missing.includes('ready.json'));
		controls++;
		assert.equal(full.record.invocations[0].status, 7);
		controls++;
		const timed = packet('timeout', ({ result }) => {
			result.status = null;
			result.signal = 'SIGTERM';
			result.error = { code: 'ETIMEDOUT' };
		});
		assert.equal(timed.record.invocations[0].error_code, 'ETIMEDOUT');
		assert.equal(timed.record.invocations[0].child_output_completeness, 'unknown');
		controls++;
		const missing = packet('missing-streams', ({ result }) => {
			result.stdout = null;
			result.stderr = null;
		});
		assert.ok(missing.record.invocations[0].missing.includes('stdout'));
		assert.ok(!fs.existsSync(path.join(missing.retained, '1-stdout.bin')));
		controls++;
		assert.throws(() => full.receiver.finish(false, true, 'again'), /finalized twice/);
		controls++;
		assert.throws(
			() => full.receiver.capture('full-log', 'cold', temporary, nonce, {}),
			/already finalized/
		);
		controls++;
		assert.throws(() => owner.createStartupDiagnostics('relative', 'local', {}), /absolute root/);
		controls++;
		assert.throws(
			() => owner.createStartupDiagnostics(temporary, 'unknown', {}),
			/context refused/
		);
		controls++;
		const success = owner.createStartupDiagnostics(temporary, 'local', { owner: source });
		const successfulDirectory = success.directory;
		assert.equal(success.finish(true, true, 'ready'), null);
		assert.equal(fs.existsSync(successfulDirectory), false);
		controls++;
		const cleanup = owner.createStartupDiagnostics(temporary, 'local', { owner: source });
		assert.ok(cleanup.finish(true, false, 'cleanup'));
		controls++;
		assert.throws(
			() =>
				owner.createStartupDiagnostics(temporary, 'local', {
					owner: path.join(temporary, 'absent')
				}),
			(error) => {
				assert.equal(
					JSON.parse(fs.readFileSync(path.join(error.retainedStartupDiagnostics, 'receipt.json')))
						.capture_errors[0].stage,
					'source-binding'
				);
				return error.code === 'ENOENT';
			}
		);
		controls++;
		const over = path.join(temporary, 'oversized');
		const fd = fs.openSync(over, 'wx');
		fs.writeSync(fd, Buffer.from('x'), 0, 1, owner.MAX_MEMBER_BYTES);
		fs.closeSync(fd);
		assert.throws(() => owner.readDiagnosticMember(over, temporary), /capture policy/);
		controls++;
		const link = path.join(temporary, 'linked');
		fs.symlinkSync(path.join(temporary, 'full-log'), link, 'junction');
		try {
			assert.throws(
				() => owner.readDiagnosticMember(path.join(link, 'config.toml'), temporary),
				/links refused/
			);
		} finally {
			fs.unlinkSync(link);
		}
		controls++;
		assert.throws(() => owner.readDiagnosticMember(temporary, temporary));
		controls++;
		assert.throws(() => owner.readDiagnosticMember(source, path.join(temporary, 'full-log')));
		controls++;
		const many = path.join(temporary, 'many-logs');
		fs.mkdirSync(path.join(many, ...LOGS_SEGMENTS), { recursive: true });
		for (let index = 0; index <= owner.MAX_LOG_MEMBERS; index++)
			fs.writeFileSync(path.join(many, ...LOGS_SEGMENTS, `${index}.log`), 'x');
		const refused = owner.createStartupDiagnostics(temporary, 'local', {});
		assert.throws(
			() =>
				refused.capture('many-logs', 'cold', many, nonce, {
					status: 1,
					stdout: observed,
					stderr: observed
				}),
			/log census/
		);
		const refusedPath = refused.finish(false, true, 'many-logs');
		assert.equal(
			JSON.parse(fs.readFileSync(path.join(refusedPath, 'receipt.json'))).capture_errors.length,
			1
		);
		controls++;
		const noCleanup = owner.createStartupDiagnostics(temporary, 'local', {});
		const late = noCleanup.finish(false, true, 'forwarder-invariant');
		assert.equal(
			JSON.parse(fs.readFileSync(path.join(late, 'receipt.json'))).last_stage,
			'forwarder-invariant'
		);
		controls++;
		assert.equal(controls, 20);
		console.log(
			'[OK] Twenty real filesystem startup retention controls preserve bytes and reject unsafe or incomplete observations.'
		);
	} finally {
		assert.equal(fs.realpathSync(temporary), anchor);
		fs.rmSync(temporary, { recursive: true });
	}
}

/** Exercises the actual fresh-clone reporter and verdict flow without a child. */
function checkObserverStageRetention(root = ROOT) {
	const freshOwner = repoPaths.expand('{tools.test}/test-ahk-fresh-clone-startup.cjs');
	const source = fs.readFileSync(path.join(root, freshOwner), 'utf8');
	const tree = require('acorn').parse(source, { ecmaVersion: 'latest' });
	const functions = ['run', 'reportSourceObserverStages'].map((name) => {
		const matches = tree.body.filter(
			(node) => node.type === 'FunctionDeclaration' && node.id.name === name
		);
		assert.equal(matches.length, 1, 'the actual fresh-clone owner must have exactly one ' + name);
		return source.slice(matches[0].start, matches[0].end);
	});
	const observer = fs.readFileSync(
		path.join(root, repoPaths.expand('{tools.test}/fixtures/observe_ahk_source_boot.ps1')),
		'utf8'
	);
	assert.match(
		observer,
		/nonce_sha256\s*=\s*\[Convert\]::ToHexString\(\[Security.Cryptography.SHA256\]::HashData\(\s*\[Text.Encoding\]::UTF8.GetBytes\(\$Nonce\)\)\)/
	);
	assert.match(observer, /\$script:observerStageRecordingFailed\s*=\s*\$true/);
	assert.match(observer, /recording_failed\s*=\s*\[bool\]\$observerStageRecordingFailed/);
	const retained = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-source-stage-controls-'));
	const nonce = 'a'.repeat(32);
	try {
		for (const scenario of [
			'success',
			'failure',
			'stale',
			'parse-failure-stale',
			'read-failure',
			'unrelated',
			'malformed',
			'recording-failed'
		]) {
			const record = {
				schema_version: 1,
				diagnostic_only: true,
				clock: 'stopwatch-monotonic',
				nonce_sha256: require('node:crypto')
					.createHash('sha256')
					.update(scenario.includes('stale') ? 'b'.repeat(32) : nonce)
					.digest('hex'),
				recording_failed: scenario === 'recording-failed',
				stages: [{ stage: 'ack-published', elapsed_ms: 12, result: -1 }]
			};
			const file = path.join(retained, 'observer-stages.json');
			fs.writeFileSync(file, scenario === 'malformed' ? '{' : JSON.stringify(record));
			const logs = [],
				errors = [];
			let launches = 0;
			const context = vm.createContext({
				...PATH_READERS,
				root,
				probe: retained,
				path,
				assert,
				crypto: require('node:crypto'),
				fs: {
					...fs,
					readFileSync(fileName, ...args) {
						if (scenario === 'read-failure' && fileName === file)
							throw new Error('private-path-must-not-be-printed');
						return fs.readFileSync(fileName, ...args);
					}
				},
				console: { log: (line) => logs.push(line), error: (line) => errors.push(line) },
				spawnSync() {
					launches++;
					return {
						status: ['failure', 'parse-failure-stale'].includes(scenario) ? 1 : 0,
						stdout: '',
						stderr: ''
					};
				}
			});
			vm.runInContext(functions.join('\n') + '\nglobalThis.actualRun = run;', context, {
				filename: freshOwner
			});
			const args = [
				'-File',
				path.join(
					root,
					scenario === 'unrelated'
						? 'unrelated.ps1'
						: repoPaths.expand('{tools.test}/fixtures/observe_ahk_source_boot.ps1')
				),
				'-Nonce',
				nonce
			];
			let caught;
			try {
				context.actualRun('inert-recording-port', args);
			} catch (error) {
				caught = error;
			}
			assert.equal(launches, 1, 'the exact owner verdict flow must execute once');
			assert.equal(
				Boolean(caught),
				['failure', 'parse-failure-stale'].includes(scenario),
				scenario + ': diagnostics cannot alter the original status verdict'
			);
			const accepted = ['success', 'failure', 'recording-failed'].includes(scenario);
			assert.equal(
				logs.length,
				accepted ? 1 : 0,
				scenario + ': only the current bound record is retained'
			);
			if (accepted)
				assert.deepEqual(JSON.parse(logs[0].slice('source-observer-stages: '.length)), record);
			else if (scenario !== 'unrelated')
				assert.ok(errors.includes('Current passive source observer stages are unavailable.'));
			assert.ok(
				!errors.join('\n').includes('private-path-must-not-be-printed'),
				'observer read failures never expose private paths'
			);
		}
	} finally {
		fs.rmSync(retained, { recursive: true });
	}
}

async function check(source, root = ROOT) {
	checkStartupDiagnosticRetention();
	const Pipeline = require('./ci-pipeline.cjs');
	const pipeline = Pipeline.open(root);
	const unit = pipeline.job('test-ahk');
	const uploader = Pipeline.step(unit, 'Publish AHK execution manifest');
	assert.equal(Pipeline.stepField(uploader, 'if'), 'always()');
	for (const member of [
		'windows-ahk-execution-manifest.json',
		'windows-ahk-suite.stdout.log',
		'windows-ahk-suite.stderr.log',
		'windows-ahk-isolated-*.json',
		'ergopti-ahk-menu-lifecycle-*/**',
		'ergopti-snapshot16-*/**'
	])
		assert.ok(uploader.includes('${{ runner.temp }}/' + member));
	assert.ok(uploader.includes('overwrite: true'));
	assert.ok(uploader.includes('if-no-files-found: warn'));
	// The whole-driver boots are integration tests: they run once, in their own
	// Integration lots, and their diagnostics are retained after them even when
	// a boot fails.
	const integration = pipeline.job('integration-ahk');
	for (const name of [
		'Run the full-driver startup smoke',
		'Test fresh Git clone bootstrap and warm startup'
	])
		assert.ok(
			!Pipeline.steps(unit).some((step) => step.name === name),
			name + ' left the unit job'
		);
	const diagnostics = Pipeline.step(integration, 'Publish startup diagnostics');
	assert.equal(
		Pipeline.stepField(diagnostics, 'if'),
		"${{ always() && matrix.lot != 'Native cohorts and contracts' }}"
	);
	assert.ok(
		integration.indexOf(diagnostics) >
			integration.indexOf('name: Test fresh Git clone bootstrap and warm startup')
	);
	assert.ok(
		integration.indexOf(diagnostics) >
			integration.indexOf('name: Run the full-driver startup smoke')
	);
	assert.ok(diagnostics.includes('${{ runner.temp }}/ergopti-startup-diagnostics-*/**'));
	assert.ok(diagnostics.includes('overwrite: true'));
	assert.ok(diagnostics.includes('if-no-files-found: warn'));
	checkObserverStageRetention(root);
	const observations = [];
	for (const scenario of [
		'early-exit',
		'stale',
		'foreign-pid',
		'foreign-nonce',
		'incomplete',
		'malformed',
		'logged-error',
		'nonzero-exit',
		'first-early-exit',
		'save-missing',
		'save-stale',
		'save-pid',
		'save-nonce',
		'save-uncommitted',
		'save-abandoned',
		'save-pending',
		'save-string',
		'save-zero',
		'save-malformed',
		'first-save-missing',
		'retired-comment',
		'retired-banner',
		'retired-string',
		'retired-future',
		'retired-false',
		'retired-malformed',
		'retired-duplicate',
		'retired-missing',
		'ai-deferral-missing',
		'ai-resume-missing',
		'slow-render',
		'stalled-render',
		'render-unreferenced',
		'fallback-load',
		'work-unnamed',
		'work-doubled',
		'work-stale',
		'types-cold-pid',
		'types-cold-level',
		'types-cold-numeric',
		'types-cold-locale',
		'types-cold-nonce',
		'types-cold-missing',
		'types-cold-disk',
		'types-warm-pid',
		'types-warm-level',
		'types-warm-numeric',
		'types-warm-locale',
		'types-warm-nonce',
		'types-warm-missing',
		'types-warm-disk',
		'ready'
	]) {
		const result = await observe(source, root, scenario);
		observations.push({ scenario, ...result });
		const passing = ['ready', 'stalled-render'].includes(scenario);
		assert.equal(result.retained.length, passing ? 0 : 1);
		if (!passing) {
			const receipt = result.retained[0];
			assert.equal(receipt.qualified, false);
			assert.ok(receipt.invocations.length >= 1, 'failed startup retains actual invocation frames');
			assert.equal(receipt.invocations[0].phase, 'cold');
			assert.equal(
				receipt.invocations.some((invocation) => invocation.phase === 'warm'),
				result.warmCalls > 0,
				'the actual warm invocation retains a separate frame'
			);
			for (const invocation of receipt.invocations) {
				assert.ok(invocation.members.some((member) => member.file.endsWith('-stdout.bin')));
				assert.ok(invocation.members.some((member) => member.file.endsWith('-stderr.bin')));
			}
		}
		assert.equal(
			result.status,
			passing ? 0 : 1,
			scenario + ': the actual smoke admission must require fresh complete readiness'
		);
		assert.equal(
			result.warmCalls,
			[
				'first-early-exit',
				'first-save-missing',
				'slow-render',
				'render-unreferenced',
				'fallback-load',
				'work-unnamed',
				'work-doubled'
			].includes(scenario)
				? 0
				: 1,
			scenario + ': the intended real runner branch must execute'
		);
		if (scenario.startsWith('save-'))
			assert.match(result.diagnostics.join('\n'), /reloaded-config:.*full-save receipt/);
		// Only a render over its bound boots its fixture a second time.
		assert.equal(
			result.confirmCalls,
			['slow-render', 'stalled-render'].includes(scenario) ? 1 : 0,
			scenario + ': the confirmation boot runs exactly when a render is over its bound'
		);
		if (scenario === 'slow-render')
			assert.match(
				result.diagnostics.join('\n'),
				/fresh-config: a Hotstrings menu row cost 26\.67 times a row of shortcuts_menu, the costliest other menu of the boot \(3200000000 cycles for 100 rows in 3200 ms;.*; a second boot of the fixture: a Hotstrings menu row cost 26\.67 times/
			);
		if (scenario === 'stalled-render')
			assert.match(
				result.diagnostics.join('\n'),
				/extension-master-off: a one-off stall, not the menu's cost: a Hotstrings menu row cost 1\.57 times a row of shortcuts_menu.*a second boot of the fixture stayed within its bound/
			);
		if (scenario === 'fallback-load')
			assert.match(
				result.diagnostics.join('\n'),
				/fresh-config: the shortcuts_menu build loaded a locale fallback catalogue \(i18n\.fallback_loads\.fr\+1\)/
			);
		if (scenario === 'render-unreferenced')
			assert.match(
				result.diagnostics.join('\n'),
				/fresh-config: the boot built no other submenu to judge the Hotstrings menu against/
			);
		if (scenario === 'work-unnamed')
			assert.match(
				result.diagnostics.join('\n'),
				/fresh-config: the boot's document re-parses by owner include ConfigTomlDecodeSnapshot<PersonalFileControls\.Refresh \(1\), which BOOT_WORK_OWNERS does not name/
			);
		if (scenario === 'work-doubled')
			assert.match(
				result.diagnostics.join('\n'),
				/fresh-config: ParseConfigTomlFile<Auto-execute did its snapshot reads work 2 times in one boot/
			);
		if (scenario === 'work-stale')
			assert.match(
				result.diagnostics.join('\n'),
				/no boot does the work of Snapshot reads:ParseConfigTomlFile<Auto-execute any more/
			);
		if (scenario === 'first-save-missing')
			assert.match(result.diagnostics.join('\n'), /fresh-config:.*no fresh full-save receipt/);
		if (scenario === 'early-exit')
			assert.match(result.diagnostics.join('\n'), /reloaded-config:.*no fresh readiness/);
		if (scenario === 'logged-error')
			assert.match(result.diagnostics.join('\n'), /reloaded-config reached ready with 1 error/);
		if (scenario === 'ai-deferral-missing')
			assert.match(
				result.diagnostics.join('\n'),
				/suspend-marker: the paused AI-on boot did not defer its AI hotkeys/
			);
		if (scenario === 'ai-resume-missing')
			assert.match(
				result.diagnostics.join('\n'),
				/suspend-marker: the resume did not activate the AI hotkeys its pause deferred/
			);
		if (scenario.startsWith('retired-') || passing)
			assert.equal(
				result.retiredMetricsCalls,
				1,
				'the actual retired-Metrics boot must execute once'
			);
		if (scenario.startsWith('types-') || passing)
			assert.equal(
				result.configTypesCalls,
				scenario.startsWith('types-cold-') ? 1 : 2,
				'the authored configuration must boot and independently restart'
			);
		if (scenario.startsWith('types-'))
			assert.match(result.diagnostics.join('\n'), /literal-config-types.*configuration/);
		if (scenario.startsWith('retired-'))
			assert.match(
				result.diagnostics.join('\n'),
				/retired-metrics-config:.*retired Metrics full.save/
			);
	}
	for (const scenario of ['setup-failure', 'cleanup-failure', 'forwarder-failure']) {
		const observation = await observe(source, root, scenario);
		assert.equal(observation.status, 1);
		assert.equal(
			observation.retained.length,
			1,
			'late and setup failures retain their staging directory'
		);
		assert.equal(observation.retained[0].qualified, false);
		assert.equal(
			observation.retained[0].invocations.length > 0,
			scenario !== 'setup-failure',
			'late failures retain frames; failed setup does not fabricate a native invocation'
		);
		assert.ok(
			observation.failure?.includes(
				scenario === 'forwarder-failure' ? 'personal-shortcuts' : scenario.split('-')[0]
			),
			'the original failure remains visible'
		);
	}
	return observations;
}

/**
 * Requires every owner of a startup code fixture to remove its scratch tree
 * through the shared bounded removal: a single immediate rmdir races the
 * runner's scanner on the freshly copied driver and fails with EBUSY.
 * @param {string} root Repository root.
 */
function checkScratchRemovalBound(root = ROOT) {
	const { STARTUP_SCRATCH_REMOVAL: bound } = Fixture;
	let budget = 0;
	for (let attempt = 1; attempt <= bound.maxRetries; attempt++)
		budget += attempt * bound.retryDelay;
	assert.ok(budget >= 5000, `the shared scratch removal must wait at least 5 s, not ${budget} ms`);
	const owners = [
		repoPaths.expand('{tools.test}'),
		repoPaths.expand('{tools}/dev'),
		repoPaths.expand('{tools.maintainer}')
	]
		.flatMap((dir, index) =>
			// The scripts of the last two are in folders; the checks are at one level.
			fs
				.readdirSync(path.join(root, dir), { recursive: index > 0 })
				.map((name) => `${dir}/${name.split(path.sep).join('/')}`)
		)
		.filter(
			(file) =>
				file.endsWith('.cjs') &&
				file !== repoPaths.expand('{tools.test}/test-ahk-startup-smoke-readiness.cjs')
		)
		// A helper of lib/ builds the tree for the script that owns and removes it.
		.filter((file) => !file.includes('/lib/'))
		.filter((file) =>
			/require\([^)]*ahk-startup-fixture\.cjs'\)/.test(
				fs.readFileSync(path.join(root, file), 'utf8')
			)
		);
	assert.ok(owners.length >= 10, 'the scratch removal check must find the fixture owners');
	for (const file of owners) {
		const source = fs.readFileSync(path.join(root, file), 'utf8');
		const removals = [
			...source.matchAll(/\brm(?:Sync)?\(\s*(?:scratch|container)\s*,\s*([^)]*)\)/g)
		];
		assert.ok(removals.length > 0, `${file} must remove its fixture scratch tree`);
		for (const [, options] of removals)
			assert.equal(
				options.trim(),
				'STARTUP_SCRATCH_REMOVAL',
				`${file} must remove its scratch tree with the shared bound`
			);
	}
}

if (require.main === module) {
	checkScratchRemovalBound();
	check(fs.readFileSync(path.join(ROOT, OWNER), 'utf8')).then(
		() =>
			console.log(
				'[OK] Actual startup admission cases reject stale readiness, uncommitted saves, changed config types and retired-Metrics source loss.'
			),
		(error) => {
			console.error(error);
			process.exitCode = 1;
		}
	);
}

module.exports = { check, observe, checkObserverStageRetention, checkScratchRemovalBound };
