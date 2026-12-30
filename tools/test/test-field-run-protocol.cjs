// tools/test/test-field-run-protocol.cjs

/**
 * ==============================================================================
 * MODULE: Field Run Protocol Tests
 * DESCRIPTION:
 * Pins {ergoptia.shared}/diagnostics/data/field_run_protocol.json, the request
 * and result files every driver and field report collector shares:
 * 1. the declaration is well formed: closed names, patterns that compile,
 *    one document key list per file, a steps file and a folder per driver
 *    under that driver's root of common/core/fs/data/paths/app_dirs.toml;
 * 2. the macOS field run (macos/diagnostics/data/field_run.json, the first implementation)
 *    keeps every protocol key equal to the shared one, and its folder is the
 *    clone folder;
 * 3. every driver steps file that exists declares steps the protocol accepts:
 *    unique ids, declared kinds, positive integer deadlines, a check name for
 *    a field check and one sentence of what its pass proves, and a request
 *    deadline whose default covers every step at its own deadline;
 * 4. the Windows driver (diagnostics/engine/field_run/field_run.ahk, which AutoHotkey cannot run
 *    here) reads every name from the declarations, has a runner for every
 *    declared check, writes only declared verdicts and refusal reasons, starts
 *    in developer source mode only and stops with the driver;
 * 5. the Linux field run (linux/diagnostics/engine/field_run/field_run.lua) has its steps file and
 *    repeats no protocol key in it: it reads the protocol from this file;
 * 6. every driver that declares a reload step writes the resume document with
 *    each key the declaration lists for it, before it asks for the reload;
 * 7. the in-app run's aggregate (report.json, report.txt) is declared once:
 *    the shared Lua report (macOS, Linux) holds the same names and the
 *    AutoHotkey one reads them, and both build every key it lists.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');

const AppDirs = require('./lib/app-dirs.cjs');
const repoPaths = require('../lib/repo-paths.cjs');

const ROOT = path.resolve(__dirname, '../..');
const PROTOCOL = repoPaths.expand('{ergoptia.shared}/diagnostics/data/field_run_protocol.json');
const MACOS = repoPaths.expand('{ergoptia.macos}/diagnostics/data/field_run.json');
// The keys the macOS declaration carries for the protocol, beside its steps.
const SHARED_KEYS = [
	'schema',
	'files',
	'max_request_bytes',
	'request_id_pattern',
	'log_window_max_lines',
	'verdicts',
	'reasons'
];

const read = (relative) => JSON.parse(fs.readFileSync(path.join(ROOT, relative), 'utf8'));
const protocol = read(PROTOCOL);
const DRIVERS = {
	macos: 'ergoptia.macos',
	linux: 'ergoptia.linux',
	windows: 'ergoptia.windows'
};
/** The steps file of a driver, which the declaration names from the driver's own folder. */
const stepsFile = (os) => repoPaths.rel(DRIVERS[os], protocol.steps_file[os]);
let checks = 0;

/** Runs one named check. */
function check(name, body) {
	body();
	checks++;
	console.log(`PASS ${name}`);
}

check('the shared declaration is well formed', () => {
	assert.equal(protocol.schema, 1);
	for (const key of [
		'request_id_pattern',
		'step_id_pattern',
		'code_pattern',
		'result_file_pattern'
	])
		assert.doesNotThrow(() => new RegExp(protocol[key]), key);
	assert.deepEqual(
		Object.keys(protocol.documents).sort(),
		[...Object.keys(protocol.files).filter((name) => name !== 'results'), 'result'].sort()
	);
	for (const [name, keys] of Object.entries(protocol.optional_keys)) {
		assert(name in protocol.documents, `optional keys of an undeclared document ${name}`);
		for (const key of keys)
			assert(!protocol.documents[name].includes(key), `${name}.${key} is both`);
	}
	// The guard a driver runs after the last step is a kind, never a declared step.
	assert(protocol.step_kinds.includes('guard'));
	for (const [name, keys] of Object.entries(protocol.documents)) {
		assert(keys.includes('schema'), `${name} carries the schema`);
		assert.equal(new Set(keys).size, keys.length, `${name} lists a key twice`);
	}
	assert.equal(new Set(protocol.verdicts).size, protocol.verdicts.length);
	assert.equal(new Set(protocol.reasons).size, protocol.reasons.length);
	assert.deepEqual(Object.keys(protocol.steps_file).sort(), [...protocol.drivers].sort());
	for (const os of protocol.drivers) {
		const folder = protocol.folder[os];
		assert(folder && /^[A-Z_]+$/.test(folder.base) && folder.segments.length > 0, `${os} folder`);
	}
	// An installed driver's field run folder sits under its one root of
	// app_dirs.toml: the macOS and Windows roots, the Linux runtime folder. The
	// macOS one serves the menu's in-app run of an installed app.
	const macosRoot = AppDirs.segments('support.macos', 'macos');
	assert.equal(protocol.folder.macos.base, AppDirs.data.support.macos.base);
	assert.deepEqual(protocol.folder.macos.segments.slice(0, macosRoot.length), macosRoot);
	const windowsRoot = AppDirs.segments('support.windows', 'windows');
	assert.equal(protocol.folder.windows.base, AppDirs.data.support.windows.base);
	assert.deepEqual(protocol.folder.windows.segments.slice(0, windowsRoot.length), windowsRoot);
	assert.equal(protocol.folder.linux.base, AppDirs.data.xdg.linux.runtime_base);
	assert.equal(protocol.folder.linux.segments[0], AppDirs.folderName('linux'));
	assert(!path.isAbsolute(protocol.folder.clone), 'the clone folder is relative to the clone root');
	assert.match('mac-2026-10-30_191337', new RegExp(protocol.request_id_pattern));
	// The in-app run's prefix (Débogage « Lancer le field report »): AutoHotkey
	// reads it here; the shared Lua module holds the same value.
	assert.match(
		`${protocol.in_app_prefix}20261124T120000Z`,
		new RegExp(protocol.request_id_pattern)
	);
	const inApp = fs.readFileSync(
		repoPaths.abs('ergoptia.shared', 'diagnostics/engine/field_run/in_app.lua'),
		'utf8'
	);
	assert.equal(
		inApp.match(/^M\.PREFIX = "([^"]*)"$/m)?.[1],
		protocol.in_app_prefix,
		'in_app.lua M.PREFIX'
	);
	assert.match('03_field_network.json', new RegExp(protocol.result_file_pattern));
	assert.doesNotMatch('../x.json', new RegExp(protocol.result_file_pattern));
});

check('the macOS field run keeps every protocol key of the shared declaration', () => {
	const macos = read(MACOS);
	for (const key of SHARED_KEYS)
		assert.deepEqual(macos[key], protocol[key], `${MACOS} ${key} differs from ${PROTOCOL}`);
	assert.equal(macos.folder, protocol.folder.clone);
	assert.equal(stepsFile('macos'), MACOS);
});

check('every driver steps file declares steps the protocol accepts', () => {
	const stepId = new RegExp(protocol.step_id_pattern);
	let found = 0;
	for (const os of Object.keys(protocol.steps_file)) {
		const relative = stepsFile(os);
		if (!fs.existsSync(path.join(ROOT, relative))) continue;
		found++;
		const steps = read(relative).steps;
		assert(Array.isArray(steps) && steps.length > 0, `${relative} declares no step`);
		const ids = new Set();
		for (const step of steps) {
			const label = `${os} step ${step.id}`;
			assert.match(step.id, stepId, label);
			assert.notEqual(step.id, protocol.all_steps, label);
			assert(!ids.has(step.id), `${label} is declared twice`);
			ids.add(step.id);
			assert(
				protocol.step_kinds.includes(step.kind),
				`${label} has an undeclared kind ${step.kind}`
			);
			assert.notEqual(step.kind, 'guard', `${label}: the guard is not a declared step`);
			assert(
				Number.isInteger(step.deadline_seconds) && step.deadline_seconds > 0,
				`${label} deadline`
			);
			if (step.kind === 'field_check') assert.match(step.check, stepId, `${label} names no check`);
			assert(
				typeof step.proves === 'string' && step.proves.endsWith('.'),
				`${label} proves nothing`
			);
		}
		const deadline = read(relative).deadline_seconds;
		if (deadline && typeof deadline.default === 'number') {
			const total = steps.reduce((sum, step) => sum + step.deadline_seconds, 0);
			assert(deadline.min <= deadline.default && deadline.default <= deadline.max, `${os} bounds`);
			assert(deadline.default >= total, `${os} default ${deadline.default} s < steps ${total} s`);
		}
	}
	assert(found >= 1, 'no driver steps file exists');
});

check('the Windows driver implements the protocol from the declarations', () => {
	const WINDOWS = repoPaths.expand('{ergoptia.windows}/');
	const source = fs.readFileSync(
		path.join(ROOT, WINDOWS, 'diagnostics/engine/field_run/field_run.ahk'),
		'utf8'
	);
	const code = source
		.split('\n')
		.filter((line) => !/^\s*;/.test(line))
		.join('\n');
	assert.match(code, /_SharedDir \. "\\diagnostics\\data\\field_run_protocol\.json"/);
	assert.match(code, /Spec\["steps_file"\]\["windows"\]/);
	assert.match(code, /Spec\["folder"\]\["clone"\]/);
	// A kind key is read as such ("results" is both a key and its name).
	for (const [kind, name] of Object.entries(protocol.files))
		if (name !== kind)
			assert(!code.includes(`"${name}"`), `field_run.ahk spells the file name ${name} itself`);
	const runners = code.match(/^FieldRun_Runners\(\) \{\n([\s\S]*?)^\}$/m);
	assert(runners, 'no FieldRun_Runners');
	for (const step of read(stepsFile('windows')).steps)
		if (step.kind === 'field_check')
			assert(runners[1].includes(`"${step.check}", `), `no runner for the check ${step.check}`);
	const verdicts = [
		...code.matchAll(/(?:Done\.Call\(|this\.Settle\(Token, |Verdict := )"([a-z_]+)"/g),
		...code.matchAll(/\? "([a-z_]+)" : "([a-z_]+)", (?:\[|Codes)/g)
	].flatMap((match) => match.slice(1).filter(Boolean));
	assert(verdicts.length >= 5, `found only ${verdicts.length} verdict literals`);
	for (const verdict of verdicts)
		assert(protocol.verdicts.includes(verdict), `undeclared verdict ${verdict}`);
	const reasons = [
		...code.matchAll(/this\.Refuse\([^,]+, "([a-z_]+)"\)|Reason := "([a-z_]+)"/g)
	].flatMap((match) => match.slice(1).filter(Boolean));
	assert(reasons.length >= 3, `found only ${reasons.length} refusal literals`);
	for (const reason of reasons)
		assert(protocol.reasons.includes(reason), `undeclared reason ${reason}`);
	const main = fs.readFileSync(path.join(ROOT, WINDOWS, 'Ergoptia.ahk'), 'utf8');
	const devBlock = main.match(
		/if \(DevSource_Root\(\) != ""\) \{\n([\s\S]*?)\n\t\}\n\} catch as _DevSourceErr/
	);
	assert(
		devBlock &&
			/try FieldRun_Start\(DevSource_Root\(\), \(\) => ReloadPreservingSuspend\(\)\)/.test(
				devBlock[1]
			),
		'developer mode only'
	);
	assert.equal(main.split('FieldRun_Start(').length, 2, 'started once');
	assert.match(main, /^#Include diagnostics\/engine\/field_run\/field_run\.ahk$/m);
	const lifecycle = fs.readFileSync(
		path.join(ROOT, WINDOWS, 'core/lifecycle/engine/lifecycle.ahk'),
		'utf8'
	);
	assert.match(
		lifecycle,
		/try FieldRun_Stop\(FieldRun_ShutdownCause\(reason\)\)/,
		'stopped with the driver, naming the cause'
	);
	assert.match(code, /TimingsGet\("ui", "field_run_poll_ms"\)/);
});

check('the Linux field run declares its steps and repeats no protocol key', () => {
	const relative = stepsFile('linux');
	assert(fs.existsSync(path.join(ROOT, relative)), `${relative} is missing`);
	for (const key of Object.keys(read(relative)))
		assert(key === '_comment' || !(key in protocol), `${relative} repeats the protocol key ${key}`);
});

check('every reload step writes the declared resume document', () => {
	const sources = {
		macos: repoPaths.expand('{ergoptia.macos}/diagnostics/engine/field_run/field_run.lua'),
		linux: repoPaths.expand('{ergoptia.linux}/diagnostics/engine/field_run/field_run.lua'),
		windows: repoPaths.expand('{ergoptia.windows}/diagnostics/engine/field_run/field_run.ahk')
	};
	let drivers = 0;
	for (const os of Object.keys(protocol.steps_file)) {
		const relative = stepsFile(os);
		if (!fs.existsSync(path.join(ROOT, relative))) continue;
		if (!read(relative).steps.some((step) => step.kind === 'reload')) continue;
		drivers++;
		assert(os in sources, `${os} declares a reload step this gate cannot read`);
		const source = fs.readFileSync(path.join(ROOT, sources[os]), 'utf8');
		if (os === 'windows') {
			// The AutoHotkey session method, up to the next method at the same indent.
			const method = source.match(/^\tReloadStep\(Token\) \{\n([\s\S]*?)^\t\}$/m);
			assert(method, `${sources[os]} has no reload step`);
			const publish = method[1].match(/this\.Publish\(ResumePath, Map\(([\s\S]*?)\)\)\n/);
			assert(publish, `${sources[os]}: the reload step publishes no resume document`);
			for (const key of protocol.documents.resume)
				assert.match(publish[1], new RegExp(`"${key}",`), `${os} resume document lacks ${key}`);
			const reloadAt = method[1].indexOf('this.Deps["reload"].Call()');
			assert(
				reloadAt > method[1].indexOf(publish[0]),
				`${os} asks for the reload before the resume`
			);
			continue;
		}
		const body = source.match(/^function Session:reload_step\([^)]*\)\n([\s\S]*?)^end$/m);
		assert(body, `${sources[os]} has no reload step`);
		// The resume document is the publish whose path is the resume file.
		const publish = body[1].match(
			/self:publish\((?:"resume", )?resume_path, \{([\s\S]*?)\}\) then/
		);
		assert(publish, `${sources[os]}: the reload step publishes no resume document`);
		for (const key of protocol.documents.resume)
			assert.match(publish[1], new RegExp(`\\b${key} =`), `${os} resume document lacks ${key}`);
		const reloadAt = body[1].search(/pcall\(ports\.reload(?:_driver)?,/);
		assert(reloadAt > body[1].indexOf(publish[0]), `${os} asks for the reload before the resume`);
	}
	assert.equal(drivers, 3, 'macOS, Linux and Windows each declare a reload step');
});

check('the in-app aggregate is declared once and built with every key on each driver', () => {
	const report = protocol.report;
	for (const name of [report.json, report.text]) {
		assert.match(name, /^[a-z_]+\.(json|txt)$/, `${name} is a plain file name`);
		assert(!Object.values(protocol.files).includes(name), `${name} is a field run file`);
		assert.doesNotMatch(
			name,
			new RegExp(protocol.result_file_pattern),
			`${name} reads as a result`
		);
	}
	assert.equal(report.schema, 1);
	for (const list of ['keys', 'optional_keys', 'step_keys', 'not_run_keys'])
		assert.equal(
			new Set(report[list]).size,
			report[list].length,
			`report.${list} lists a key twice`
		);
	assert(report.keys.includes('schema') && report.keys.includes('steps'));
	for (const key of report.optional_keys)
		assert(!report.keys.includes(key), `report.${key} is both`);
	const lua = fs.readFileSync(
		repoPaths.abs('ergoptia.shared', 'diagnostics/engine/field_check/field_report.lua'),
		'utf8'
	);
	assert.equal(
		lua.match(/^M\.AGGREGATE = (\{[^\n]*\})$/m)?.[1],
		`{ json = "${report.json}", text = "${report.text}", schema = ${report.schema} }`,
		'field_report.lua M.AGGREGATE'
	);
	const aggregate = lua.match(/^function M\.aggregate\(opts\)\n([\s\S]*?)^end$/m);
	assert(aggregate, 'field_report.lua has no M.aggregate');
	const returned = aggregate[1].match(/\treturn \{([\s\S]*?)\}\n$/);
	assert(returned, 'M.aggregate returns no document');
	for (const key of [...report.keys, ...report.optional_keys])
		assert.match(returned[1], new RegExp(`\\b${key} =`), `the Lua aggregate lacks ${key}`);
	const stepEntry = aggregate[1].match(/steps\[#steps \+ 1\] = \{([\s\S]*?)\}\n/);
	const notRunEntry = aggregate[1].match(/not_run\[#not_run \+ 1\] = \{([\s\S]*?)\}\n/);
	assert(stepEntry && notRunEntry, 'M.aggregate builds no step or not-run entry');
	for (const key of report.step_keys)
		assert.match(stepEntry[1], new RegExp(`\\b${key} =`), `a Lua step lacks ${key}`);
	for (const key of report.not_run_keys)
		assert.match(notRunEntry[1], new RegExp(`\\b${key} =`), `a Lua not-run step lacks ${key}`);
	const ahk = fs.readFileSync(
		repoPaths.abs('ergoptia.windows', 'diagnostics/ui/field_check/field_report.ahk'),
		'utf8'
	);
	const body = ahk.match(/^FieldReport_Aggregate\([^)]*\) \{\n([\s\S]*?)^\}$/m);
	assert(body, 'field_report.ahk has no FieldReport_Aggregate');
	const documentMap = body[1].match(/Document := Map\(([\s\S]*?)\)\n\tif /);
	assert(documentMap, 'FieldReport_Aggregate builds no document');
	for (const key of report.keys)
		assert(documentMap[1].includes(`"${key}", `), `the Windows aggregate lacks ${key}`);
	for (const key of report.optional_keys)
		assert(body[1].includes(`Document["${key}"] := `), `the Windows aggregate lacks ${key}`);
	const stepMap = body[1].match(/Steps\.Push\(Map\(([\s\S]*?)\)\)\n/);
	const notRunMap = body[1].match(/NotRun\.Push\(Map\(([\s\S]*?)\)\)\n/);
	assert(stepMap && notRunMap, 'FieldReport_Aggregate builds no step or not-run entry');
	for (const key of report.step_keys)
		assert(stepMap[1].includes(`"${key}", `), `a Windows step lacks ${key}`);
	for (const key of report.not_run_keys)
		assert(notRunMap[1].includes(`"${key}", `), `a Windows not-run step lacks ${key}`);
	for (const name of [report.json, report.text])
		assert(!ahk.includes(`"${name}"`), `field_report.ahk spells ${name} itself`);
	assert.match(ahk, /Spec\["report"\]/, 'field_report.ahk reads the names from the protocol');
});

console.log(`[OK] field run protocol (${checks} checks).`);
