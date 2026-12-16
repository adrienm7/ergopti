// tools/test/test-i18n-no-raw-reasons.cjs

/**
 * ==============================================================================
 * MODULE: Localized Text Carries No Raw English Reason
 * DESCRIPTION:
 * A dialog read « Le moteur de remappage n’a pas pu être installé jusqu’au
 * bout (the runtime files were published but a service step did not finish) »
 * (maintainer, 2026-12-16): an English failure detail interpolated into a
 * localized sentence. A reason a driver builds in code (an exception's
 * message, a refusal, a backend's detail, a tool's output) is a log line; the
 * user reads a sentence of its code in their language.
 *
 * FEATURES & RATIONALE:
 * 1. Every i18n call site of the Windows, macOS, Linux and shared sources (and
 *    the shared WebView pages) is read with its continuation lines, and a raw
 *    error expression inside it fails: an AHK `.Message`, a Lua
 *    `tostring(err)` or a stderr, a JS `error.message`.
 * 2. A site that shows a details section on purpose would be listed in
 *    ALLOWED with its reason; an entry that no longer matches a site fails
 *    too, so the list cannot outlive its code. It is empty: the details the
 *    health check and the launcher's fatal report show are passed as named
 *    detail fields, not as raw error expressions.
 * 3. A negative control proves each pattern still fires.
 * ==============================================================================
 */

'use strict';

const fs = require('fs');
const path = require('path');

const repoPaths = require('../lib/repo-paths.cjs');

// The driver trees, found by their roles so their product name stays out.
const DRIVER_ANCHORS = ['.shared', '.windows', '.macos', '.linux'].map((role) =>
	Object.keys(repoPaths.manifest.anchors).find(
		(id) =>
			id.endsWith(role) &&
			id.split('.')[0] === Object.keys(repoPaths.manifest.anchors)[0].split('.')[0]
	)
);
const ROOTS = DRIVER_ANCHORS.map((id) => repoPaths.abs(id));
const ROOT = path.dirname(ROOTS[0]);

// The accessors that return localized text, per language.
const ACCESSOR =
	/(?:^|[^\w.])(?:t|tr|_t|i18n_safe|Tr)\(|\b[Ii]18n\.(?:get|format|t)\(|\btranslate(?:\.Call)?\(|\bports\.text\(|\["translate"\]\.Call\(/;

// The raw failure expressions no localized text may carry.
const RAW = [
	{ name: 'an AHK exception message', re: /\b\w+\.Message\b/ },
	{
		name: 'a Lua error, refusal or detail',
		re: /\btostring\(\s*(?:err|error|e|refusal|detail|stderr|stdout|err_\w+|\w+_err|\w+_error)\s*\)/
	},
	{ name: 'a JS error message', re: /\b(?:error|err|e)\.message\b/ },
	{ name: 'a process output', re: /\.(?:stderr|stdout)\b/ }
];

// Sites that show a details section on purpose: { file (relative to the
// drivers' common folder), holds (a text the call holds), why }.
const ALLOWED = [];

/**
 * Lists the source files a driver ships.
 * @param {string} dir
 * @param {string[]} out
 * @returns {string[]}
 */
function sources(dir, out = []) {
	for (const entry of fs.readdirSync(dir, { withFileTypes: true })) {
		const full = path.join(dir, entry.name);
		if (entry.isDirectory()) {
			if (['tests', '_generated', 'node_modules', 'vendor', 'third_party'].includes(entry.name))
				continue;
			sources(full, out);
		} else if (/\.(?:ahk|lua|js)$/.test(entry.name)) out.push(full);
	}
	return out;
}

/**
 * The i18n call sites of a source that carry a raw failure expression.
 * @param {string} text
 * @returns {{line: number, call: string, raw: string}[]}
 */
function offenders(text) {
	const lines = text.split('\n');
	const found = [];
	for (let index = 0; index < lines.length; index += 1) {
		const line = lines[index];
		const code = line.replace(/^\s*(?:;|--|\/\/|\*).*$/, '');
		if (!ACCESSOR.test(code)) continue;
		// The call and its continuation lines, until its parentheses close.
		let call = code;
		let depth = 0;
		for (const char of code) depth += char === '(' ? 1 : char === ')' ? -1 : 0;
		for (let next = index + 1; depth > 0 && next < lines.length && next <= index + 6; next += 1) {
			call += '\n' + lines[next];
			for (const char of lines[next]) depth += char === '(' ? 1 : char === ')' ? -1 : 0;
		}
		for (const raw of RAW) {
			if (raw.re.test(call)) {
				found.push({ line: index + 1, call: call.trim(), raw: raw.name });
				break;
			}
		}
	}
	return found;
}

const failures = [];

// 3. Negative control: every pattern fires on its own spelling, and a
// localized value passes.
for (const [snippet, expected] of [
	['Ui_MsgBox(Format(t("x.failed"), err.Message))', 1],
	['dialogs.error(fill(tr("x.failed"), { tostring(refusal) }))', 1],
	['showStatus(_t("x.failed") + error.message)', 1],
	['notify(i18n.format("x.failed", result.stderr))', 1],
	['notify(i18n.format("x.failed", i18n.get("x.reason." .. code)))', 0]
]) {
	if (offenders(snippet).length !== expected) {
		failures.push(`negative control: "${snippet}" should yield ${expected} offender(s)`);
	}
}

const used = new Set();
for (const file of ROOTS.flatMap((root) => sources(root))) {
	const relative = path.relative(ROOT, file).split(path.sep).join('/');
	for (const hit of offenders(fs.readFileSync(file, 'utf8'))) {
		const allowed = ALLOWED.findIndex(
			(entry) => entry.file === relative && hit.call.includes(entry.holds)
		);
		if (allowed >= 0) {
			used.add(allowed);
			continue;
		}
		failures.push(
			`${relative}:${hit.line}: ${hit.raw} reaches localized text; log it and show a sentence of its code\n      ${hit.call.split('\n')[0]}`
		);
	}
}
ALLOWED.forEach((entry, index) => {
	if (!used.has(index))
		failures.push(`allowlist: ${entry.file} no longer holds ${entry.holds}; remove the entry`);
});

if (failures.length) {
	console.error(`i18n raw reasons: ${failures.length} failure(s)`);
	for (const line of failures) console.error(`  - ${line}`);
	process.exit(1);
}
console.log('i18n raw reasons: no English failure detail reaches localized text — OK');
