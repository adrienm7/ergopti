// tools/test/test-ahk-reload-prepared.cjs

/**
 * ==============================================================================
 * MODULE: A Prepared Windows Reload
 * DESCRIPTION:
 * Reloads the real driver under Wine with script.prepared_reload on, while another
 * process types: the next driver boots beside the running one and takes the keys as
 * they are released. Then the same with what can go wrong between the two.
 *
 * FEATURES & RATIONALE:
 * 1. A key every 15 ms. That pace once hung one prepared boot in 45: AutoHotkey ended
 *    its hook's thread under a key that waited for an answer (2026-12-23).
 * 2. Each fallback must end with a driver that serves the keys and a log line that
 *    names the reason, since the user is told nothing.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { runReloads } = require('../dev/ahk/bench-ahk-reload.cjs');
const { reportNotExecuted } = require('./lib/host-capabilities.cjs');
const wine = require('./lib/wine-host.cjs');

const LABEL = 'a prepared Windows reload';
const HANDOVER = 'core/lifecycle/engine/reload/handover.ahk';
const CACHE = '_SharedDir . "\\hotstrings\\data\\catalogue\\generated_hotstrings.tsv"';
const EVERY_MS = 15;
const RELOADS = 6;
const ONE_RELOAD = { reloads: 1, every: EVERY_MS, prepared: true, wine: true };
// Left Shift, and Caps Lock, which the shipped tap-holds turn into another key.
const HELD_KEYS = ['sc02a', 'sc03a'];
const RELEASED = 'Keys released to the prepared driver (signaled=true)';
const LAST_LINE = '[HotPath] Latency statistics stopped.';
const FALLBACK = 'The prepared reload started again as an ordinary one: ';

/**
 * Puts a statement after another in the private copy of the driver.
 * @param {string} windows
 * @param {string} after
 * @param {string} statement
 */
function insert(windows, after, statement) {
	const file = path.join(windows, HANDOVER);
	const source = fs.readFileSync(file, 'utf8');
	assert.equal(source.split(after).length, 2, `${HANDOVER} must hold « ${after.trim()} » once`);
	fs.writeFileSync(
		file,
		source.replace(after, () => after + statement)
	);
}

/**
 * Checks that a line of the log holds a text, showing only the lines of the reload
 * when none does.
 * @param {string} log
 * @param {RegExp} expected
 */
function assertLogged(log, expected) {
	const lines = log.split(/\r?\n/).filter((line) => /\[Lifecycle\]|prepared/.test(line));
	assert(expected.test(log), `no line matches ${expected}:\n${lines.join('\n')}`);
}

/**
 * How many lines of a log hold a text.
 * @param {string} log
 * @param {string} text
 * @returns {number}
 */
function count(log, text) {
	return log.split(text).length - 1;
}

async function main() {
	const session = wine.openSession(1);
	Object.assign(process.env, session.desktops[0].env, { ERGOPTI_AHK_EXE: session.ahk });
	const run = (reloads, alter) =>
		runReloads({ reloads, every: EVERY_MS, prepared: true, wine: true }, alter);
	try {
		const { log, served } = await run(RELOADS);
		assert(served, 'the last driver must serve the keys');
		assert.equal(count(log, RELEASED), RELOADS, 'every reload must be prepared');
		assert.equal(count(log, FALLBACK), 0, 'nothing changed, so nothing starts again');
		// A prepared driver starts its logger late: its process must still end after it.
		assert(count(log, LAST_LINE) >= RELOADS, 'every driver must write its last lines');

		// The user, or another program, saves the configuration while the next driver boots.
		const changed = await run(1, (windows) =>
			insert(
				windows,
				'\tFolder.AddFolder(RTrim(ConfigDir, "\\"), [KL_MetricsDirFor(ConfigDir), LogsDir])\n',
				'\tFileAppend("`n# saved meanwhile`n", ConfigDir . "autohotkey\\config.toml", "UTF-8-RAW")\n'
			)
		);
		assert.equal(count(changed.log, FALLBACK), 1, 'a changed file must start an ordinary reload');
		assert(changed.served, 'the driver after the reload must serve the keys');
		assertLogged(changed.log, /as an ordinary one: a changed file: /);

		// The boot must write after its hotkeys exist: it once took over with them held,
		// and stayed without a key for good.
		const late = await run(1, (windows) =>
			insert(
				windows,
				'ReloadHandover_KeepFiles(ConfigDir, LogsDir) {\n',
				`\tif ReloadHandoverPrepared.Offer is Map\n\t\tFileDelete(${CACHE})\n`
			)
		);
		assert(late.served, 'the driver after the reload must serve the keys');
		assertLogged(late.log, /asks for the keys: a write to .*generated_hotstrings/);

		// A key held down through the switch, then released: the previous driver may have
		// turned it into another one, and only the next driver sees its release.
		for (const held of HELD_KEYS) {
			const { typed, ...after } = await runReloads({ ...ONE_RELOAD, held });
			assert.match(typed, /^m \d+\s*$/m, `no modifier may stay down after ${held}`);
			assert(after.served, `the driver must serve the keys after ${held} was held`);
		}

		// The previous driver ends without a word.
		const silent = await run(1, (windows) =>
			insert(
				windows,
				'ReloadHandover_ReleaseKeys() {\n',
				'\tif ReloadHandoverOffered.Event\n\t\treturn false\n'
			)
		);
		assert(silent.served, 'the driver after the reload must serve the keys');
		assertLogged(silent.log, /The previous driver ended after \d+ ms\./);
		assert.equal(count(silent.log, FALLBACK), 0, 'an ended driver has released everything');
		console.log(
			`[OK] ${LABEL}: ${RELOADS} hand-overs while typing, 2 held keys and 3 mishaps end with a driver.`
		);
	} finally {
		session.dispose();
	}
}

const missing = wine.unavailable();
if (missing) reportNotExecuted(LABEL, missing);
else
	main().catch((error) => {
		console.error(error);
		process.exitCode = 1;
	});
