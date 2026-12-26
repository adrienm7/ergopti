// tools/dev/ahk/bench-ahk-startup.cjs

/**
 * ==============================================================================
 * MODULE: Isolated AutoHotkey Startup Benchmark
 * DESCRIPTION:
 * Runs the real entry under a unique wrapper and copies the chosen configuration,
 * or that of a used driver (lib/ahk-used-config.cjs), into a private temporary
 * fixture for each sample. The live driver is preserved. Prints startup timing
 * lines only, never configuration or general log content.
 *
 * FEATURES & RATIONALE:
 * 1. Comparable workload: default samples retain the correctness smoke's 650 ms
 *    pump. Menu-latency samples omit that synthetic wait in the private entry
 *    and reuse its cache across launches to measure cold and repeated startup.
 * 2. No generated-code cache: the production entry resolves its ordinary shared
 *    caches, so a source edit invalidates them through their real owners.
 * 3. Private copies are deleted; measurements remain in stdout for archiving.
 * 4. The fixture stands for %LOCALAPPDATA%: its paths.toml and logs folder come
 *    from app_dirs.toml, as the startup smoke's do, so a folder rename cannot
 *    leave the copied configuration unread and the logs looked for elsewhere.
 * 5. Warm-up boots: the hotstring and locale caches the shipped sources keep
 *    are keyed by the absolute path of the code that wrote them, so the first
 *    boot of a fresh private code copy rebuilds them (about 1 s on the
 *    maintainer's PC) where an installed driver reuses them. One warm-up boot
 *    (--warmup, default 1) is run and printed but kept out of the summary;
 *    --warmup=0 measures the cold first boot after an update.
 * 6. --ai-off-interleave: one preparation boot settles the AI-off variant
 *    (ai/off_variant.ahk writes its menu snapshot and forwarder in the private
 *    copy), then every sample boots the full graph and the variant, in
 *    alternating order, and the summary pairs them.
 * 7. --profile: the functions the boot spends its time in, by total and by own
 *    time (lib/ahk-boot-profile.cjs). The warm-up boot counts the calls. It
 *    implies --menu-latency, so the measured boots find their caches.
 * ==============================================================================
 */

'use strict';

const fs = require('fs');
const os = require('os');
const path = require('path');
const { spawnSync } = require('child_process');
const { app } = require('../../lib/product/identifiers.cjs');
const {
	createStartupCodeFixture,
	prepareStartupPersonalInclude,
	STARTUP_SCRATCH_REMOVAL
} = require('../../test/lib/ahk-startup-fixture.cjs');
const AppDirs = require('../../test/lib/app-dirs.cjs');
const Profile = require('../lib/ahk-boot-profile.cjs');
const { writeUsedConfiguration } = require('../lib/ahk-used-config.cjs');

const ROOT = path.resolve(__dirname, '../../..');
const PROFILE_LINES = 100;
const WINDOWS = path.join(ROOT, 'apps/ergoptia/src/windows');

/**
 * Where a boot under LOCALAPPDATA=<fixture> reads its paths.toml and writes its logs.
 * @param {string} fixture The private folder that stands for %LOCALAPPDATA%.
 * @returns {{pathsFile: string, logDir: string}}
 */
function benchmarkFixturePaths(fixture) {
	return {
		pathsFile: path.join(fixture, ...AppDirs.segments('config.windows', 'windows', 'paths_file')),
		logDir: path.join(fixture, ...AppDirs.segments('logs.windows', 'windows'))
	};
}

/**
 * Reads the command line.
 * @param {string[]} args The arguments after the script name.
 * @returns {{configArg: string|undefined, samples: number, warmup: number, menuLatency: boolean, webviewWarmup: boolean, aiOffInterleave: boolean, profile: boolean}}
 */
function parseArgs(args) {
	const configArg = args.find((arg) => arg.startsWith('--config-dir='));
	const samplesArg = args.find((arg) => arg.startsWith('--samples='));
	const warmupArg = args.find((arg) => arg.startsWith('--warmup='));
	const profile = args.includes('--profile');
	const menuLatency = profile || args.includes('--menu-latency');
	const webviewWarmup = args.includes('--webview-warmup');
	const aiOffInterleave = args.includes('--ai-off-interleave');
	if (
		args.some(
			(arg) =>
				arg !== configArg &&
				arg !== samplesArg &&
				arg !== warmupArg &&
				arg !== '--profile' &&
				arg !== '--menu-latency' &&
				arg !== '--webview-warmup' &&
				arg !== '--ai-off-interleave'
		)
	)
		throw new Error(
			'Usage: [--config-dir=<existing configuration folder>] [--samples=3] [--warmup=1] [--menu-latency] [--webview-warmup] [--ai-off-interleave] [--profile]'
		);
	const samples = samplesArg ? Number(samplesArg.slice('--samples='.length)) : 3;
	if (!Number.isInteger(samples) || samples < 1 || samples > 100)
		throw new Error('--samples must be an integer from 1 to 100.');
	const warmup = warmupArg ? Number(warmupArg.slice('--warmup='.length)) : 1;
	if (!Number.isInteger(warmup) || warmup < 0 || warmup > 10)
		throw new Error('--warmup must be an integer from 0 to 10.');
	if (profile && (aiOffInterleave || !warmup))
		throw new Error('--profile needs a warm-up boot, and one version of the driver.');
	return { configArg, samples, warmup, menuLatency, webviewWarmup, aiOffInterleave, profile };
}

/**
 * The summary of the measured samples; warm-up boots are left out.
 * @param {{elapsed_ms: number, warmup: boolean}[]} results Every boot, in order.
 * @returns {{samples: number, warmup: number, median_ms: number, max_ms: number, min_ms: number}}
 */
function summarizeSamples(results) {
	const measured = results.filter((result) => !result.warmup);
	if (!measured.length) throw new Error('No measured sample to summarize.');
	const times = measured.map((result) => result.elapsed_ms).sort((a, b) => a - b);
	return {
		samples: measured.length,
		warmup: results.length - measured.length,
		median_ms:
			(times[Math.floor((times.length - 1) / 2)] + times[Math.floor(times.length / 2)]) / 2,
		max_ms: times[times.length - 1],
		min_ms: times[0]
	};
}

async function main() {
	if (process.platform !== 'win32') throw new Error('This benchmark requires Windows.');
	const { configArg, samples, warmup, menuLatency, webviewWarmup, aiOffInterleave, profile } =
		parseArgs(process.argv.slice(2));
	const ahk = process.env.ERGOPTI_AHK_EXE || 'C:/Program Files/AutoHotkey/v2/AutoHotkey64.exe';
	if (!fs.existsSync(ahk)) throw new Error('AutoHotkey v2 is missing; set ERGOPTI_AHK_EXE.');
	const scratch = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-startup-benchmark-'));
	// A configuration folder is only read; without one, a used driver's stands for it.
	const configSource = configArg
		? path.resolve(configArg.slice('--config-dir='.length))
		: path.join(scratch, 'used-config');
	if (!configArg) writeUsedConfiguration(configSource, WINDOWS);
	const code = createStartupCodeFixture(path.join(scratch, 'code'), WINDOWS);
	const wrapper = path.join(code.windows, `.ergopti_startup_benchmark_${process.pid}.ahk`);
	const results = [];
	const wrappers = {};
	try {
		if (menuLatency) {
			// Only the private copied entry drops the synthetic onboarding pump.
			// The live driver and the correctness smoke keep their original behavior.
			const entry = path.join(code.windows, app.ahk);
			const source = fs.readFileSync(entry, 'utf8');
			const guard = 'while !TickExpired(_StartupSmokePumpStarted, 650)';
			if (source.split(guard).length !== 2)
				throw new Error('The private onboarding-pump seam changed; refusing misleading timings.');
			fs.writeFileSync(
				entry,
				source.replace(guard, 'while !TickExpired(_StartupSmokePumpStarted, 0)')
			);
		}
		if (webviewWarmup) {
			// The smoke boot skips the shared browser warm-up; the private copy runs it so
			// its cost on the main thread is part of the measured startup.
			const entry = path.join(code.windows, app.ahk);
			const source = fs.readFileSync(entry, 'utf8');
			const guard = 'if _DriverStartupSmokeDir == ""\n\tWebView_BeginBrowserWarmup()';
			if (source.split(guard).length !== 2)
				throw new Error('The private browser warm-up seam changed; refusing misleading timings.');
			fs.writeFileSync(entry, source.replace(guard, 'WebView_BeginBrowserWarmup()'));
		}
		const report = path.join(scratch, 'profile.tsv');
		// The smoke calls this at ready, before it ends the process.
		const inspect = profile ? `_DriverStartupSmokeInspect := (*) => ${Profile.MARK}.Write()\n` : '';
		const runtime = profile ? Profile.profileRuntime(report) : '';
		fs.writeFileSync(
			wrapper,
			`\uFEFF#Requires AutoHotkey v2.0+\n${inspect}#Include ${app.ahk}\n${runtime}`
		);
		const marked = profile && Profile.createProfile(code.windows);
		const profiles = [];
		if (marked) marked.mark(new Set());
		const variantDir = path.join(code.windows, '_generated', 'ai_off');
		let forwarder = null;
		if (aiOffInterleave) {
			// The preparation boot settles the selection the way the driver does
			// after its tray is published; the benchmark boots exit before that timer.
			const prepare = path.join(
				code.windows,
				`.ergopti_startup_benchmark_prepare_${process.pid}.ahk`
			);
			fs.writeFileSync(
				prepare,
				`\uFEFF#Requires AutoHotkey v2.0+\n_DriverStartupSmokeInspect := _BenchAiOffSelect\n#Include ${app.ahk}\n_BenchAiOffSelect(*) {\n\tSetTimer(_AiOffVariant_RefreshTimer, 0)\n\tif !AiOffVariant_Refresh()\n\t\tthrow Error("the AI-off variant was not selected")\n}\n`
			);
			wrappers.prepare = prepare;
			await bootOnce('prepare', null);
			const forwarderFile = path.join(variantDir, 'ai', 'graph.ahk');
			if (!fs.existsSync(forwarderFile))
				throw new Error(
					'The preparation boot did not select the AI-off variant: is the AI or the agent on?'
				);
			forwarder = fs.readFileSync(forwarderFile);
		}
		for (let sample = 0; sample < warmup + samples; sample++) {
			const graphs = !aiOffInterleave ? [null] : sample % 2 ? ['off', 'full'] : ['full', 'off'];
			for (const graph of graphs) {
				if (graph === 'full') fs.rmSync(variantDir, { recursive: true, force: true });
				if (graph === 'off') {
					fs.mkdirSync(path.join(variantDir, 'ai'), { recursive: true });
					fs.writeFileSync(path.join(variantDir, 'ai', 'graph.ahk'), forwarder);
				}
				results.push(await bootOnce(sample, graph));
				if (!marked) continue;
				const seen = Profile.readProfile(fs.readFileSync(report, 'utf8'));
				if (sample < warmup) marked.mark(Profile.busyFunctions(seen));
				else profiles.push(seen);
			}
		}
		if (aiOffInterleave) {
			for (const graph of ['full', 'off'])
				console.log(
					JSON.stringify({ graph, ...summarizeSamples(results.filter((r) => r.graph === graph)) })
				);
			const usable = results.filter((r) => !r.warmup);
			const deltas = [];
			for (let i = 0; i + 1 < usable.length; i += 2) {
				const full = usable[i].graph === 'full' ? usable[i] : usable[i + 1];
				const off = usable[i].graph === 'off' ? usable[i] : usable[i + 1];
				deltas.push(full.elapsed_ms - off.elapsed_ms);
			}
			deltas.sort((a, b) => a - b);
			console.log(
				JSON.stringify({
					paired_saved_ms_median:
						(deltas[Math.floor((deltas.length - 1) / 2)] + deltas[Math.floor(deltas.length / 2)]) /
						2
				})
			);
		} else console.log(JSON.stringify(summarizeSamples(results)));
		for (const figure of marked ? ['total', 'own'] : [])
			console.log(
				[
					`Costliest functions, ${figure} time:`,
					...Profile.costliest(profiles, figure, PROFILE_LINES)
				].join('\n')
			);
	} finally {
		code.close();
		fs.rmSync(wrapper, { force: true });
		if (wrappers.prepare) fs.rmSync(wrappers.prepare, { force: true });
		// Delete only the exact fresh mkdtemp tree owned by this invocation.
		if (
			path.dirname(path.resolve(scratch)) !== path.resolve(os.tmpdir()) ||
			!path.basename(scratch).startsWith('ergopti-startup-benchmark-')
		)
			throw new Error('Refusing cleanup outside the owned temporary fixture.');
		await new Promise((resolve) => setImmediate(resolve));
		await fs.promises.rm(scratch, STARTUP_SCRATCH_REMOVAL);
	}

	/**
	 * Boots the private copy once and returns its timing record.
	 * @param {number|string} sample The sample index, or "prepare".
	 * @param {string|null} graph "full", "off", or null outside the interleave.
	 */
	async function bootOnce(sample, graph) {
		const fixture = path.join(
			scratch,
			menuLatency ? 'reload' : `${sample}${graph ? '-' + graph : ''}`
		);
		const config = path.join(fixture, 'config');
		if (!fs.existsSync(config))
			fs.cpSync(configSource, config, {
				recursive: true,
				filter: (file) => !/[\\/](metrics|logs|cache)([\\/]|$)/.test(file)
			});
		const { pathsFile, logDir } = benchmarkFixturePaths(fixture);
		fs.mkdirSync(path.dirname(pathsFile), { recursive: true });
		fs.writeFileSync(pathsFile, `ConfigDirPath = "${config.replace(/\\/g, '/')}"\n`);
		prepareStartupPersonalInclude(code.windows, config);
		const logOffsets = new Map(
			fs.existsSync(logDir)
				? fs
						.readdirSync(logDir)
						.map((name) => [name, fs.readFileSync(path.join(logDir, name), 'utf8').length])
				: []
		);
		const started = performance.now();
		const child = spawnSync(
			ahk,
			['/ErrorStdOut', sample === 'prepare' ? wrappers.prepare : wrapper],
			{
				cwd: code.windows,
				windowsHide: true,
				encoding: 'utf8',
				timeout: 90000,
				env: { ...process.env, LOCALAPPDATA: fixture, ERGOPTI_STARTUP_SMOKE_DIR: fixture }
			}
		);
		if (child.error || child.status !== 0)
			throw new Error(
				`Sample ${sample} failed (exit=${child.status}): ${child.error?.message || child.stderr || child.stdout}`
			);
		const lines = fs
			.readdirSync(logDir)
			.filter((name) => /^Ergoptia_\d/.test(name))
			.flatMap((name) =>
				fs
					.readFileSync(path.join(logDir, name), 'utf8')
					.slice(logOffsets.get(name) || 0)
					.split(/\r?\n/)
			);
		if (lines.some((line) => /\[(ERROR|FATAL)\]/.test(line)))
			throw new Error(`Sample ${sample} logged a startup error; it is not a performance success.`);
		const result = {
			sample,
			graph,
			elapsed_ms: Math.round(performance.now() - started),
			smoke_pump_ms: menuLatency ? 0 : 650,
			cache: menuLatency ? (sample === 0 ? 'cold' : 'reused') : 'independent',
			cache_events: lines.filter((line) =>
				/Registry parse cache|Active locale.*cache retained|Hotstring cache ready/.test(line)
			),
			warmup: sample === 'prepare' || sample < warmup,
			timing: lines.filter((line) => /\[(BootProfile|Perf|WebView|MetricsFilters)\]/.test(line))
		};
		if (sample !== 'prepare') console.log(JSON.stringify(result));
		return result;
	}
}

if (require.main === module)
	main().catch((error) => {
		console.error(error);
		process.exitCode = 1;
	});

module.exports = { benchmarkFixturePaths, parseArgs, summarizeSamples };
