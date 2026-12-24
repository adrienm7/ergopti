// tools/dev/doctor.cjs

/**
 * ==============================================================================
 * MODULE: Host Doctor
 * DESCRIPTION:
 * `npm run doctor` reports, in one pass, every way this checkout's host
 * differs from what the gates and the CI runners need (engineering platform
 * item 6): the toolchain pinned in mise.toml, .node-version and
 * .python-version, the CI-equivalence rules verify-change enforces (pinned
 * Node, Lua 5.4 as `lua`, a normal user, USER and LOGNAME, pwsh), the host
 * prerequisites this platform's JS checks declare (a working python3, never the
 * Microsoft Store stub; pwsh; Lua; symlink rights; and so on), Wine with the
 * pinned AutoHotkey on Linux, the Git hooks and the installed dependencies.
 *
 * FEATURES & RATIONALE:
 * 1. Reuses the gates' own rules (host-toolchain and host-prerequisites), so
 *    the doctor never passes a host verify-change would refuse.
 * 2. Every problem names its fix. Exit 1 when one is found, 0 otherwise.
 * 3. diagnose() is a pure function of the probed facts, so its rules are
 *    tested on every OS without changing the host.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const toolchain = require('../test/lib/host-toolchain.cjs');
const prerequisites = require('../test/lib/host-prerequisites.cjs');
const wine = require('../test/lib/wine-host.cjs');
const { loadInventory } = require('../test/lib/js-feature-inventory.cjs');
const repoPaths = require('../lib/repo-paths.cjs');

const ROOT = repoPaths.REPO_ROOT;
const MISE_REL = 'mise.toml';
const PYTHON_PIN_REL = '.python-version';
const HOOKS_PATH = '.husky';
// The Store's App Execution Alias opens the Store instead of running Python.
const STORE_STUB = /[\\/]Microsoft[\\/]WindowsApps[\\/]python3?(?:\.exe)?$/i;

/**
 * Reads the [tools] table of mise.toml. The file keeps to `name = "version"`
 * lines, so a line reader suffices and the doctor runs before `npm ci`.
 * @param {string} text The mise.toml content.
 * @returns {Record<string, string>} Tool name to pinned version.
 */
function parseMiseTools(text) {
	const tools = {};
	let inTools = false;
	for (const raw of text.split('\n')) {
		const line = raw.replace(/#.*$/, '').trim();
		if (line === '') continue;
		if (line.startsWith('[')) {
			inTools = line === '[tools]';
			continue;
		}
		if (!inTools) continue;
		const match = /^"?([A-Za-z0-9:/_.-]+)"?\s*=\s*"([^"]+)"$/.exec(line);
		if (!match) throw new Error(`${MISE_REL}: unreadable tools line « ${raw.trim()} »`);
		tools[match[1]] = match[2];
	}
	return tools;
}

/**
 * Whether a probed version satisfies a mise pin: an exact version, or the
 * prefix a shorter pin such as "5.4" names.
 * @param {string|null} found The probed version, or null when absent.
 * @param {string} pin The pinned version.
 * @returns {boolean} Whether it matches.
 */
function satisfies(found, pin) {
	return found !== null && (found === pin || found.startsWith(`${pin}.`));
}

/**
 * Lists every problem the probed facts show, each with its fix.
 * @param {object} facts The probed facts (see probe()).
 * @returns {string[]} The problems; empty when the host is ready.
 */
function diagnose(facts) {
	const problems = [...toolchain.evaluateHost(facts.host)];
	for (const [tool, pin] of Object.entries(facts.mise)) {
		if (!Object.hasOwn(facts.versions, tool)) continue;
		if (!satisfies(facts.versions[tool], pin))
			problems.push(
				facts.versions[tool] === null
					? `${tool} is not installed, ${MISE_REL} pins ${pin}: run mise install`
					: `${tool} ${facts.versions[tool]} runs, ${MISE_REL} pins ${pin}: run mise install`
			);
	}
	if (facts.versions.python !== null && !satisfies(facts.versions.python, facts.pythonPin))
		problems.push(
			`python ${facts.versions.python} runs, ${PYTHON_PIN_REL} pins ${facts.pythonPin}: run mise install or uv python install`
		);
	if (facts.storeStub)
		problems.push(
			`python3 resolves to the Microsoft Store stub (${facts.storeStub}): turn off its App execution alias in Settings, then install Python ${facts.pythonPin}`
		);
	for (const { name, why } of facts.missing) problems.push(`${name}: ${why}`);
	if (facts.wine) problems.push(`the Windows suite is deferred on this host: ${facts.wine}`);
	if (facts.hooksPath !== HOOKS_PATH)
		problems.push(
			`git hooks are not installed (core.hooksPath is « ${facts.hooksPath || 'unset'} »): run npx husky install`
		);
	if (!facts.dependencies) problems.push('node_modules is missing: run npm ci');
	return problems;
}

/**
 * Runs a command and returns its trimmed output, or null when it cannot run.
 * @param {string} command The executable.
 * @param {string[]} args The arguments.
 * @returns {string|null} The output.
 */
function output(command, args) {
	const result = spawnSync(command, args, {
		encoding: 'utf8',
		cwd: ROOT,
		windowsHide: true,
		timeout: 20000
	});
	if (result.error || result.status !== 0) return null;
	return `${result.stdout || ''}${result.stderr || ''}`.trim();
}

/**
 * Extracts the first dotted version of a command's output.
 * @param {string|null} text The output.
 * @returns {string|null} The version.
 */
function versionOf(text) {
	const match = text === null ? null : /(\d+\.\d+(?:\.\d+)?)/.exec(text);
	return match ? match[1] : null;
}

/**
 * What the JS checks of this platform declare they cannot run without.
 * @param {string} [platform] A process.platform value.
 * @returns {string[]} The prerequisite names, each once.
 */
function checkPrerequisites(platform = process.platform) {
	const names = loadInventory(ROOT)
		.checks.filter((check) => !check.platforms || check.platforms.includes(platform))
		.flatMap((check) => check.requires || []);
	return [...new Set(names)].sort();
}

/**
 * Probes the real host.
 * @returns {object} The facts diagnose() reads.
 */
function probe() {
	const posix = process.platform !== 'win32';
	const mise = parseMiseTools(fs.readFileSync(path.join(ROOT, MISE_REL), 'utf8'));
	const python = process.platform === 'win32' ? 'python' : 'python3';
	const where = process.platform === 'win32' ? output('where', ['python3']) : null;
	const stub = where ? where.split(/\r?\n/).find((line) => STORE_STUB.test(line.trim())) : null;
	return {
		host: toolchain.probeHost(),
		mise,
		pythonPin: fs.readFileSync(path.join(ROOT, PYTHON_PIN_REL), 'utf8').trim(),
		// The Windows driver runs no Lua interpreter, so Lua and LuaJIT are
		// checked on macOS and Linux only.
		versions: {
			...(posix
				? {
						lua: versionOf(output('lua', ['-v'])),
						luajit: versionOf(output('luajit', ['-v']))
					}
				: {}),
			python: versionOf(output(python, ['--version']))
		},
		storeStub: stub ? stub.trim() : null,
		missing: prerequisites.missingPrerequisites(checkPrerequisites(), { hostedCi: false }),
		// Linux alone runs the Windows driver's tests under Wine.
		wine: process.platform === 'linux' ? wine.unavailable() : null,
		hooksPath: output('git', ['config', '--get', 'core.hooksPath']),
		dependencies: fs.existsSync(path.join(ROOT, 'node_modules'))
	};
}

if (require.main === module) {
	const problems = diagnose(probe());
	if (problems.length === 0) {
		console.log(`doctor: ok (${os.platform()} ${os.arch()}, Node ${process.version})`);
	} else {
		console.error(`doctor: ${problems.length} problem(s) on this host:`);
		for (const problem of problems) console.error(`  - ${problem}`);
		process.exit(1);
	}
}

module.exports = { checkPrerequisites, diagnose, parseMiseTools, satisfies, probe, STORE_STUB };
