// tools/test/test-windows-exe-av-surface.cjs
// Fails when the Ergoptia.exe antivirus-surface gate could let the v1.0.4
// class of verdict through: the PE resource reader must find the compiled
// script and the bundle, a forbidden inline PowerShell P/Invoke stage or an
// encoded-command stage must fail, a ceiling must not be exceeded, and the
// build stage must run the gate on the compiled exe before it is signed.
// Synthetic PE images keep the test
// independent of a compiler; CI runs the same gate on the real build.
'use strict';
const assert = require('node:assert/strict');
const childProcess = require('node:child_process');
const crypto = require('node:crypto');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const zlib = require('node:zlib');
const {
	parsePe,
	readZip,
	checkSection,
	countSection,
	breakdownFiles,
	readSourceFiles,
	stripAhkComments,
	ahkPatternSites,
	bundlePatternSites,
	familySites,
	validateSiteLedger,
	validatePolicy,
	scanExecutable,
	POLICY_PATH,
	SITES_PATH,
	TEXT_MEMBER
} = require('../ci/security/windows-exe-av-surface.cjs');
const { compactSource } = require('../build/release/compact-bundle-sources.cjs');
const { compareKnownDebt, withOrdinals } = require('./lib/known-debt.cjs');

const root = path.resolve(__dirname, '../..');

/** Builds a ZIP with one deflated member per entry. */
function zip(entries) {
	const locals = [];
	const centrals = [];
	let offset = 0;
	for (const [name, text] of entries) {
		const nameBytes = Buffer.from(name, 'utf8');
		const raw = Buffer.from(text, 'utf8');
		const packed = zlib.deflateRawSync(raw);
		const local = Buffer.alloc(30);
		local.writeUInt32LE(0x04034b50, 0);
		local.writeUInt16LE(8, 8);
		local.writeUInt32LE(packed.length, 18);
		local.writeUInt32LE(raw.length, 22);
		local.writeUInt16LE(nameBytes.length, 26);
		const central = Buffer.alloc(46);
		central.writeUInt32LE(0x02014b50, 0);
		central.writeUInt16LE(8, 10);
		central.writeUInt32LE(packed.length, 20);
		central.writeUInt32LE(raw.length, 24);
		central.writeUInt16LE(nameBytes.length, 28);
		central.writeUInt32LE(offset, 42);
		locals.push(local, nameBytes, packed);
		centrals.push(central, nameBytes);
		offset += local.length + nameBytes.length + packed.length;
	}
	const directory = Buffer.concat(centrals);
	const end = Buffer.alloc(22);
	end.writeUInt32LE(0x06054b50, 0);
	end.writeUInt16LE(entries.length, 8);
	end.writeUInt16LE(entries.length, 10);
	end.writeUInt32LE(directory.length, 12);
	end.writeUInt32LE(offset, 16);
	return Buffer.concat([...locals, directory, end]);
}

/**
 * Builds a PE32+ image whose .rsrc holds RCDATA resources, keyed by numeric
 * id or by name, the way Ahk2Exe stores the script and the bundle.
 */
function pe(resources, { signed = false } = {}) {
	const SECTION_RVA = 0x1000;
	const named = resources.filter(([key]) => typeof key === 'string');
	const numbered = resources.filter(([key]) => typeof key === 'number');
	const ordered = [...named, ...numbered];
	const parts = [];
	let size = 0;
	const reserve = (length) => {
		const at = size;
		const buffer = Buffer.alloc(length);
		parts.push(buffer);
		size += length;
		return { at, buffer };
	};
	const rootDir = reserve(16 + 8);
	const typeDir = reserve(16 + 8 * ordered.length);
	const langDirs = ordered.map(() => reserve(16 + 8));
	const dataEntries = ordered.map(() => reserve(16));
	const names = named.map(([key]) => {
		const text = Buffer.from(key, 'utf16le');
		const entry = reserve(2 + text.length);
		entry.buffer.writeUInt16LE(key.length, 0);
		text.copy(entry.buffer, 2);
		return entry;
	});
	const blobs = ordered.map(([, data]) => {
		const blob = reserve(data.length + ((8 - (data.length % 8)) % 8));
		data.copy(blob.buffer);
		return blob;
	});
	rootDir.buffer.writeUInt16LE(1, 14);
	rootDir.buffer.writeUInt32LE(10, 16);
	rootDir.buffer.writeUInt32LE((0x80000000 | typeDir.at) >>> 0, 20);
	typeDir.buffer.writeUInt16LE(named.length, 12);
	typeDir.buffer.writeUInt16LE(numbered.length, 14);
	ordered.forEach(([key, data], index) => {
		const id = typeof key === 'string' ? (0x80000000 | names[index].at) >>> 0 : key;
		typeDir.buffer.writeUInt32LE(id, 16 + index * 8);
		typeDir.buffer.writeUInt32LE((0x80000000 | langDirs[index].at) >>> 0, 20 + index * 8);
		langDirs[index].buffer.writeUInt16LE(1, 14);
		langDirs[index].buffer.writeUInt32LE(1033, 16);
		langDirs[index].buffer.writeUInt32LE(dataEntries[index].at, 20);
		dataEntries[index].buffer.writeUInt32LE(SECTION_RVA + blobs[index].at, 0);
		dataEntries[index].buffer.writeUInt32LE(data.length, 4);
	});
	const rsrc = Buffer.concat(parts);
	const headers = Buffer.alloc(0x400);
	headers.writeUInt16LE(0x5a4d, 0);
	headers.writeUInt32LE(0x40, 0x3c);
	headers.writeUInt32LE(0x00004550, 0x40);
	headers.writeUInt16LE(0x8664, 0x44);
	headers.writeUInt16LE(1, 0x46);
	headers.writeUInt16LE(240, 0x54);
	const optional = 0x58;
	headers.writeUInt16LE(0x20b, optional);
	const directories = optional + 112;
	headers.writeUInt32LE(SECTION_RVA, directories + 2 * 8);
	headers.writeUInt32LE(rsrc.length, directories + 2 * 8 + 4);
	if (signed) {
		headers.writeUInt32LE(0x400 + rsrc.length, directories + 4 * 8);
		headers.writeUInt32LE(8, directories + 4 * 8 + 4);
	}
	const section = optional + 240;
	headers.write('.rsrc', section, 'latin1');
	headers.writeUInt32LE(rsrc.length, section + 8);
	headers.writeUInt32LE(SECTION_RVA, section + 12);
	headers.writeUInt32LE(rsrc.length, section + 16);
	headers.writeUInt32LE(0x400, section + 20);
	return Buffer.concat([headers, rsrc, signed ? Buffer.alloc(8) : Buffer.alloc(0)]);
}

const policy = validatePolicy(JSON.parse(fs.readFileSync(POLICY_PATH, 'utf8')));
const siteLedger = validateSiteLedger(JSON.parse(fs.readFileSync(SITES_PATH, 'utf8')), policy);
// Synthetic images hold none of the real bundle sites, so they are scanned
// against a ledger that names none.
const syntheticLedger = {
	...siteLedger,
	bundle: Object.fromEntries(Object.keys(policy.bundle.ledgered).map((id) => [id, {}]))
};
const CLEAN_SCRIPT = '; <COMPILER: v1.1.37.02a2>\nRunWait(Cmd, , "Hide")\n';
const exe = (script, bundleEntries = [['vendor/worker.ps1', 'Write-Output 1']], options) =>
	pe(
		[
			['BUILD\\STATIC_BUNDLE.ZIP', zip(bundleEntries)],
			[1, Buffer.from(script, 'utf8')]
		],
		options
	);

// 1. The reader finds both resources and the members of the deflated bundle.
const parsed = parsePe(exe(CLEAN_SCRIPT));
assert.equal(parsed.signed, false);
assert.equal(parsed.resources.get('10/1').toString('utf8'), CLEAN_SCRIPT);
assert.deepEqual(
	readZip(parsed.resources.get('10/BUILD\\STATIC_BUNDLE.ZIP')).map((member) => [
		member.name,
		member.data.toString('utf8')
	]),
	[['vendor/worker.ps1', 'Write-Output 1']]
);
assert.equal(parsePe(exe(CLEAN_SCRIPT, undefined, { signed: true })).signed, true);
assert.throws(() => parsePe(Buffer.from('not a pe')), /MZ/);
assert.throws(
	() => scanExecutable(pe([[1, Buffer.from(CLEAN_SCRIPT)]]), policy, syntheticLedger),
	/STATIC_BUNDLE\.ZIP/,
	'an exe without its bundle cannot be admitted as scanned'
);

// 2. A script within every ceiling passes.
assert.deepEqual(scanExecutable(exe(CLEAN_SCRIPT), policy, syntheticLedger).errors, []);

// 3. The v1.0.4 stage: inline Add-Type/DllImport P/Invoke in the compiled script.
const v104Stage =
	CLEAN_SCRIPT +
	'Run("powershell.exe -NoProfile -WindowStyle Hidden -Command `"Add-Type -TypeDefinition ' +
	'\'[DllImport(\\"user32.dll\\")] static extern IntPtr GetClipboardData(uint f);\'`"")\n';
const v104Errors = scanExecutable(exe(v104Stage), policy, syntheticLedger).errors.join('\n');
for (const id of ['inline_csharp_compile', 'pinvoke_declaration', 'pinvoke_type_definition'])
	assert.match(v104Errors, new RegExp(`forbidden ${id}`), `${id} must be forbidden in the script`);

// 4. The first-launch unzip through PowerShell is forbidden again.
assert.match(
	scanExecutable(
		exe(CLEAN_SCRIPT + 'x := "Expand-Archive -LiteralPath"\n'),
		policy,
		syntheticLedger
	).errors.join('\n'),
	/forbidden powershell_unzip/
);

// 5. The v1.0.5 updater stage: worker source carried as Base64 in the
// environment, decoded, compiled with ScriptBlock::Create and launched through
// -EncodedCommand. Sandboxes score that chain as a malware stage.
const v105Stage =
	CLEAN_SCRIPT +
	'Args := ["-NoProfile", "-ExecutionPolicy", "Bypass", "-EncodedCommand", Payload]\n' +
	"Bootstrap := '$source=[Text.Encoding]::Unicode.GetString([Convert]::FromBase64String($p));$worker=[ScriptBlock]::Create($source)'\n";
const v105Errors = scanExecutable(exe(v105Stage), policy, syntheticLedger).errors.join('\n');
for (const id of ['powershell_encoded_command', 'scriptblock_create', 'base64_decode'])
	assert.match(
		v105Errors,
		new RegExp(`script: forbidden ${id}`),
		`${id} must be forbidden in the script`
	);
assert.match(
	scanExecutable(
		exe(CLEAN_SCRIPT, [['vendor/a.ps1', 'powershell -EncodedCommand AAAA']]),
		policy,
		syntheticLedger
	).errors.join('\n'),
	/bundle: forbidden powershell_encoded_command/,
	'a bundled worker cannot launch an encoded command either'
);

// 6. A ceiling fails when exceeded and asks to be lowered when undershot.
const bypassMax = policy.script.ceilings.powershell_policy_bypass.max;
const tooMany = CLEAN_SCRIPT + '"-ExecutionPolicy", "Bypass"\n'.repeat(bypassMax + 1);
assert.match(
	scanExecutable(exe(tooMany), policy, syntheticLedger).errors.join('\n'),
	new RegExp(`powershell_policy_bypass .* occurs ${bypassMax + 1} times, ceiling ${bypassMax}`)
);
const runAsMax = policy.script.ceilings.elevated_run.max;
assert.ok(runAsMax > 0, 'the undershoot note is shown on a ceiling above zero');
assert.ok(
	scanExecutable(exe(CLEAN_SCRIPT), policy, syntheticLedger).notes.some((note) =>
		note.includes(`elevated_run dropped to 0; lower its ceiling from ${runAsMax}`)
	)
);
// No PowerShell stage of the compiled exe bypasses the execution policy or
// asks for a hidden window: RemoteSigned runs the scripts the exe ships or
// writes, and every launcher hides the console itself. One more copy fails.
for (const id of ['powershell_policy_bypass', 'hidden_window_style'])
	assert.equal(policy.script.ceilings[id].max, 0, `the script ${id} ceiling is zero`);
assert.equal(
	policy.bundle.ceilings.powershell_policy_bypass.max,
	0,
	'no bundled script bypasses the execution policy'
);
assert.match(
	scanExecutable(
		exe(CLEAN_SCRIPT + 'Args.Push("-WindowStyle", "Hidden")\n'),
		policy,
		syntheticLedger
	).errors.join('\n'),
	/script: hidden_window_style .* occurs 1 times, ceiling 0/
);
const bundleBypass = policy.bundle.ceilings.powershell_policy_bypass.max;
assert.match(
	scanExecutable(
		exe(CLEAN_SCRIPT, [['vendor/a.ps1', '-ExecutionPolicy Bypass\n'.repeat(bundleBypass + 1)]]),
		policy,
		syntheticLedger
	).errors.join('\n'),
	/bundle: powershell_policy_bypass/
);
assert.equal(
	scanExecutable(
		exe(CLEAN_SCRIPT, [['vendor/a.dll', 'Add-Type'.repeat(99)]]),
		policy,
		syntheticLedger
	).errors.length,
	0,
	'binary bundle members are not scanned as text'
);

// 7. The naming left over from the keystats rename and the API families that
// engines weigh are gated: the wording is forbidden in the script and the
// bundle, a family with a legitimate use is held at its measured count.
for (const [label, entries, script] of [
	['script', undefined, CLEAN_SCRIPT + 'KeylogInit()\n'],
	['bundle', [['vendor/a.ps1', 'function Start-Keylogger {}']], CLEAN_SCRIPT]
])
	assert.match(
		scanExecutable(exe(script, entries), policy, syntheticLedger).errors.join('\n'),
		new RegExp(`${label}: forbidden keylog_wording`),
		`the keylog wording must be forbidden in the ${label}`
	);
assert.deepEqual(
	scanExecutable(
		exe(CLEAN_SCRIPT + 'DllCall("user32\\SetWindowsHookExW")\n'),
		policy,
		syntheticLedger
	).errors,
	[],
	'a documented hook import stays inside its ceiling'
);
const hookMax = policy.script.ceilings.keyboard_hook_api.max;
assert.match(
	scanExecutable(
		exe(CLEAN_SCRIPT + 'DllCall("user32\\SetWindowsHookExW")\n'.repeat(hookMax + 1)),
		policy,
		syntheticLedger
	).errors.join('\n'),
	new RegExp(`keyboard_hook_api .* occurs ${hookMax + 1} times, ceiling ${hookMax}`),
	'the keyboard hook import count is capped'
);
for (const [id, sample] of [
	['key_state_polling', 'GetAsyncKeyState'],
	['injection_wording', 'LoadLibraryW'],
	['elevation_wording', 'requireAdministrator'],
	['registry_run_key', 'CurrentVersion\\Run'],
	['clipboard_listener', 'AddClipboardFormatListener'],
	['screen_capture_api', 'BitBlt']
])
	assert.match(
		scanExecutable(
			exe(CLEAN_SCRIPT, [['vendor/a.ps1', sample]]),
			policy,
			syntheticLedger
		).errors.join('\n'),
		new RegExp(`bundle: forbidden ${id}`),
		`${id} must be forbidden in the bundle`
	);
assert.match(
	scanExecutable(
		exe(CLEAN_SCRIPT + 'URLDownloadToFile(a, b)\n'),
		policy,
		syntheticLedger
	).errors.join('\n'),
	/script: forbidden download_api/,
	'a download API call must not appear in the compiled script'
);

// 8. Counts of every family are returned for the per-build record, and the
// breakdown names the files that hold them, largest first.
const surface = scanExecutable(
	exe(CLEAN_SCRIPT + 'SendInput\nSendInput\n', [
		['vendor/a.ps1', 'powershell powershell'],
		['vendor/b.ps1', 'powershell']
	]),
	policy,
	syntheticLedger
);
assert.equal(surface.counts.script.send_input_api, 2);
assert.equal(surface.counts.bundle.powershell_mentions, 3);
assert.deepEqual(surface.bundleBreakdown.powershell_mentions, [
	['vendor/a.ps1', 2],
	['vendor/b.ps1', 1]
]);
assert.deepEqual(countSection('a SendInput', { reported: { x: 'SendInput', y: 'zzz' } }), {
	x: 1,
	y: 0
});
assert.deepEqual(
	breakdownFiles(
		[
			{ name: 'low.ahk', text: 'x' },
			{ name: 'b.ahk', text: 'xx' },
			{ name: 'a.ahk', text: 'xx' }
		],
		{ reported: { x: 'x' } },
		2
	),
	{
		x: [
			['a.ahk', 2],
			['b.ahk', 2]
		]
	}
);
assert.equal(surface.signed, false);

// 8b. The bundle patterns with a legitimate use are named site by site, by
// member and owner: a PowerShell function, a TOML table, a JSON path (an array
// element by its id), else the top level. A bare count of 127 SendInput and 10
// PowerShell mentions failed every new locale string and passed a swap.
for (const id of ['send_input_api', 'powershell_mentions'])
	assert.equal(policy.bundle.ceilings[id], undefined, `the bundle ${id} is named, not counted`);
assert.deepEqual(
	bundlePatternSites(
		[
			{
				name: 'vendor/w.ps1',
				text: '# SendInput at the top\nfunction Send-Keys {\n\tSendInput; SendInput\n}\n'
			},
			{ name: 'menu.toml', text: '# SendInput\n[[menu.debug]]\nlabel = "SendInput"\n' },
			{
				name: 'locales/fr.json',
				text: JSON.stringify({
					'menu.send': 'Mesurer SendInput',
					apps: [{ id: 'term', windows: ['a.exe', 'SendInput.exe'] }, 'SendInput'],
					SendInput: 1
				})
			},
			{ name: 'notes.txt', text: 'SendInput' }
		],
		'SendInput'
	),
	[
		'vendor/w.ps1 (top level)',
		'vendor/w.ps1 Send-Keys',
		'vendor/w.ps1 Send-Keys',
		'menu.toml (top level)',
		'menu.toml [[menu.debug]]',
		'locales/fr.json menu.send',
		'locales/fr.json apps/term/windows',
		'locales/fr.json apps',
		'locales/fr.json SendInput',
		'notes.txt (top level)'
	],
	'every bundle site is named by its member and owner, comments included'
);
assert.throws(
	() => bundlePatternSites([{ name: 'a.json', text: '{"a": "\\u0053endInput"}' }], 'SendInput'),
	/0 occurrence\(s\).*but 1 named/,
	'a JSON spelling the raw text does not show cannot be named'
);
const namedLedger = {
	...syntheticLedger,
	bundle: {
		...syntheticLedger.bundle,
		send_input_api: { 'vendor/a.ps1': { reason: 'A test worker.', sites: ['Send-Keys'] } }
	}
};
const namedBundle = [['vendor/a.ps1', 'function Send-Keys {\n\tSendInput\n}\n']];
assert.deepEqual(
	scanExecutable(exe(CLEAN_SCRIPT, namedBundle), policy, namedLedger).errors,
	[],
	'a named bundle site passes'
);
assert.match(
	scanExecutable(
		exe(CLEAN_SCRIPT, [['vendor/a.ps1', 'function Send-Keys {\n\tSendInput; SendInput\n}\n']]),
		policy,
		namedLedger
	).errors.join('\n'),
	/bundle: send_input_api new site vendor\/a\.ps1 Send-Keys #2/,
	'a second site in a named owner fails until it is named'
);
assert.match(
	scanExecutable(exe(CLEAN_SCRIPT), policy, namedLedger).errors.join('\n'),
	/bundle: send_input_api site vendor\/a\.ps1 Send-Keys is gone/,
	'a removed bundle site fails until its entry goes'
);
assert.throws(
	() => familySites({ 'vendor/a.ps1': { reason: ' ', sites: ['Send-Keys'] } }),
	/needs the reason/,
	'a ledger entry without its reason is refused'
);
assert.throws(
	() => validateSiteLedger({ ...siteLedger, bundle: {} }, policy),
	/bundle names nothing; the policy needs/,
	'a ledgered bundle pattern without its family is refused'
);

// 9. The source breakdown reads the driver folder without its tests.
const scratch = fs.mkdtempSync(path.join(os.tmpdir(), 'av-surface-'));
try {
	fs.mkdirSync(path.join(scratch, 'tests'));
	fs.mkdirSync(path.join(scratch, 'adapters'));
	fs.writeFileSync(path.join(scratch, 'tests', 't.ahk'), 'SendInput');
	fs.writeFileSync(path.join(scratch, 'adapters', 'a.ahk'), 'SendInput');
	fs.writeFileSync(path.join(scratch, 'adapters', 'note.txt'), 'SendInput');
	assert.deepEqual(readSourceFiles(scratch), [{ name: 'adapters/a.ahk', text: 'SendInput' }]);
} finally {
	fs.rmSync(scratch, { recursive: true, force: true });
}

// 10. The command line records the counts with the exe hash.
const recordDir = fs.mkdtempSync(path.join(os.tmpdir(), 'av-surface-'));
try {
	const image = exe(CLEAN_SCRIPT + 'SendInput\n');
	const exePath = path.join(recordDir, 'Ergoptia.exe');
	const recordPath = path.join(recordDir, 'counts.json');
	const sitesPath = path.join(recordDir, 'sites.json');
	fs.writeFileSync(exePath, image);
	fs.writeFileSync(sitesPath, JSON.stringify(syntheticLedger));
	const run = childProcess.spawnSync(
		process.execPath,
		[
			path.join(root, 'tools/ci/security/windows-exe-av-surface.cjs'),
			'--sites',
			sitesPath,
			'--record',
			recordPath,
			exePath
		],
		{ encoding: 'utf8' }
	);
	assert.equal(run.status, 0, run.stderr);
	const record = JSON.parse(fs.readFileSync(recordPath, 'utf8'));
	assert.equal(record.sha256, crypto.createHash('sha256').update(image).digest('hex'));
	assert.equal(record.bytes, image.length);
	assert.equal(record.authenticode, false);
	assert.equal(record.script.send_input_api, 1);
	assert.equal(record.bundle.powershell_mentions, 0);
	assert.equal(
		childProcess.spawnSync(process.execPath, [
			path.join(root, 'tools/ci/security/windows-exe-av-surface.cjs'),
			'--record'
		]).status,
		1,
		'--record without a value must fail loudly'
	);
} finally {
	fs.rmSync(recordDir, { recursive: true, force: true });
}

assert.throws(
	() => validatePolicy({ ...policy, schema: 2 }),
	/schema 1/,
	'an unknown policy schema must be refused'
);

// 11. The build stage runs the gate on the compiled exe between compile and sign.
// The pipeline's view: the shared build action's steps sit in package-windows.
const workflow = require('./ci-pipeline.cjs').file(
	require('../lib/repo-paths.cjs').rel('github.workflows', 'ci-windows.yml')
);
const compile = workflow.indexOf('- name: Compile Ergoptia.ahk');
const gate = workflow.indexOf('- name: Check the Ergoptia.exe antivirus surface');
const sign = workflow.indexOf('- name: Sign and verify Ergoptia.exe');
assert.ok(compile > 0 && gate > compile && sign > gate, 'the gate runs between compile and sign');
const step = workflow.slice(gate, workflow.indexOf('- name:', gate + 1));
assert.ok(
	step.includes('node tools/ci/security/windows-exe-av-surface.cjs') &&
		step.includes('Ergoptia.exe'),
	'the gate step scans the compiled exe'
);
assert.ok(!/continue-on-error/.test(step), 'the gate step must be able to fail the build');
assert.ok(
	step.includes('--record') && step.includes('GITHUB_STEP_SUMMARY'),
	'the gate step records the counts and prints the hash in the job summary'
);
assert.ok(
	step.indexOf('--record') < step.indexOf('throw "Ergoptia.exe exceeds'),
	'the record is written before a failing gate throws'
);
const keep = workflow.indexOf('- name: Keep the Ergoptia.exe antivirus surface record');
assert.ok(
	keep > gate && keep < sign && workflow.slice(keep, sign).includes('actions/upload-artifact@'),
	'the record is uploaded with the build, before signing'
);

// 12. The tracked bundle holds its ceilings before any Windows build: the
// bundle members are the builder's selection, less the comments it takes out
// (read with them, a site only a comment held was named here and gone from the
// exe, which refused the Windows build of 2026-12-24), so a script or a locale that adds a P/Invoke declaration or a SendInput mention fails here
// instead of on the compiled exe (the 17e9011468 Windows build exceeded both).
const bundlePython = [
	['python3', []],
	['py', ['-3']],
	['python', []]
].find(
	([command, prefix]) =>
		childProcess.spawnSync(command, [...prefix, '--version'], { encoding: 'utf8' }).status === 0
);
assert.ok(bundlePython, 'a Python interpreter must list the bundle selection');
const listing = childProcess.spawnSync(
	bundlePython[0],
	[...bundlePython[1], path.join(root, 'tools/build/release/build_static_bundle.py'), '--list'],
	{ cwd: root, encoding: 'utf8', maxBuffer: 64 * 1024 * 1024 }
);
assert.equal(listing.status, 0, listing.stderr);
const selection = JSON.parse(listing.stdout);
const compacted = new Set(selection.compacted);
const shippedText = ({ source }) => {
	const text = fs.readFileSync(path.join(root, source), 'utf8');
	return compacted.has(source) ? compactSource(source, text) : text;
};
const trackedMembers = selection.files
	.filter((file) => TEXT_MEMBER.test(file.arcname))
	.map((file) => ({ name: file.arcname, text: shippedText(file) }));
assert.ok(trackedMembers.length > 0, 'the bundle selection lists text members');
assert.deepEqual(
	checkSection('bundle', trackedMembers.map((member) => member.text).join('\n'), policy.bundle)
		.errors,
	[],
	'the tracked bundle selection stays under every bundle ceiling'
);
for (const [id, pattern] of Object.entries(policy.bundle.ledgered))
	assert.deepEqual(
		compareKnownDebt(
			withOrdinals(bundlePatternSites(trackedMembers, pattern)),
			familySites(siteLedger.bundle[id])
		),
		{ added: [], fixed: [] },
		`every ${id} site of the tracked bundle is named in tools/ci/security/windows-exe-av-sites.json ` +
			'(added: a new site, name it with its reason; fixed: drop its entry)'
	);

// 13. The shipped AutoHotkey sources hold every script ceiling before any
// Windows build. Ahk2Exe embeds them without comments and resolves #Include
// lines, so with both stripped a string counts as in the compiled script: the
// e14155d93f6 build failed when the owner-drawn tray menu added a BitBlt, and
// the 2026-11-25 dev build when two hidden PowerShell workers and the workflow
// shortcut parser raised the policy, window-style and SendInput counts. A
// block comment may close at the end of its opening line.
assert.equal(
	stripAhkComments('/** doc */\nA := "-File"\n/*\nB := 1\n*/\n#Include x.ahk\nC := 2 ; note\n'),
	'\nA := "-File"\n\n\nC := 2\n',
	'one-line doc blocks end on their line, #Include lines and comments are dropped'
);
const shippedScript = readSourceFiles(path.join(root, 'apps/ergoptia/src/windows'))
	.map((file) => stripAhkComments(file.text))
	.join('\n');
assert.ok(shippedScript.length > 0, 'the shipped Windows sources are read');
assert.deepEqual(
	checkSection('sources', shippedScript, {
		forbidden: policy.script.forbidden,
		ceilings: policy.script.ceilings
	}).errors,
	[],
	'the shipped Windows sources stay under every script ceiling'
);

// 13b. Key-state reads, SendInput calls, PowerShell launches and DLL loads are
// antivirus heuristics with legitimate uses, so each one the compiled script
// holds is named, by file and owner, in a ledger that gives the file's reason.
// Bare ceilings (58 key-state reads, 73 SendInput, 44 PowerShell, 11 DLL loads)
// failed every fix that added a legitimate site and passed one that swapped a
// removed site for a new one.
const keyStatePattern = policy.script.reported.key_state_polling;
assert.ok(keyStatePattern, 'key_state_polling is a reported script pattern');
for (const id of [
	'key_state_polling',
	'send_input_api',
	'powershell_mentions',
	'injection_wording'
]) {
	assert.ok(policy.script.reported[id], `${id} is a reported script pattern`);
	assert.equal(
		policy.script.ceilings[id],
		undefined,
		`${id} is gated by its site ledger, not by a count`
	);
}
assert.deepEqual(
	ahkPatternSites(
		[
			{
				name: 'a.ahk',
				text: [
					'; GetKeyState in a comment is not code',
					'global _Down := (Name) => GetKeyState(Name)',
					'#HotIf GetKeyState("CapsLock", "T")',
					'SC039:: {',
					'\tif GetKeyState("Shift", "P")',
					'}',
					'Outer(Key)',
					'{',
					'\tif (Key) {',
					'\t\treturn GetKeyState(Key) or GetAsyncKeyState(Key)',
					'\t}',
					'}',
					'Inline() => GetKeyboardState(0)'
				].join('\n')
			}
		],
		keyStatePattern
	),
	[
		'a.ahk global _Down',
		'a.ahk #HotIf',
		'a.ahk hotkey SC039',
		'a.ahk Outer',
		'a.ahk Outer',
		'a.ahk Inline'
	],
	'every key-state read is named by its function, hotkey, criterion or global, comments skipped'
);
const shippedSources = readSourceFiles(path.join(root, 'apps/ergoptia/src/windows'));
for (const [id, pattern] of Object.entries(policy.script.reported)) {
	const sites = withOrdinals(ahkPatternSites(shippedSources, pattern));
	assert.ok(sites.length > 0, `the site scan finds ${id} in the shipped sources`);
	assert.deepEqual(
		compareKnownDebt(sites, familySites(siteLedger.script[id])),
		{ added: [], fixed: [] },
		`every ${id} site in the shipped sources is named in tools/ci/security/windows-exe-av-sites.json ` +
			'(added: a new site, name it with its reason or go through platform/input; fixed: drop its entry)'
	);
}
assert.ok(
	withOrdinals(ahkPatternSites(shippedSources, keyStatePattern)).some((site) =>
		site.startsWith('platform/input/key_state.ahk KS_IsDown')
	),
	'the site scan reaches the key-state wrapper'
);
// Every PowerShell stage takes its execution policy from the shell runner's
// argv builder, the one spelling of the switch, and that policy is
// RemoteSigned. No shipped source passes Bypass, Unrestricted or a hidden
// window style to PowerShell, whether as one string or as separate argv
// items, nor changes a persistent policy with Set-ExecutionPolicy.
const shippedFiles = readSourceFiles(path.join(root, 'apps/ergoptia/src/windows')).map((file) => ({
	name: file.name,
	code: stripAhkComments(file.text)
}));
const filesMatching = (pattern) =>
	shippedFiles.filter((file) => pattern.test(file.code)).map((file) => file.name);
assert.deepEqual(
	filesMatching(/ExecutionPolicy/i),
	['core/process/adapters/shell_runner.ahk'],
	'the execution policy is spelled only by the shell runner'
);
const runner = shippedFiles.find((file) => file.name === 'core/process/adapters/shell_runner.ahk');
assert.equal(
	(runner.code.match(/ExecutionPolicy/gi) ?? []).length,
	1,
	'the shell runner spells the execution policy once'
);
assert.match(
	runner.code,
	/Out\.Push\("-ExecutionPolicy", "RemoteSigned"\)/,
	'every PowerShell stage runs under the RemoteSigned process policy'
);
// Case-sensitive: the proxy settings name their bypass list in lower case.
for (const [what, pattern] of [
	['a Bypass argv item', /(^|[\s,([])["']Bypass["']\s*[,)\]]/m],
	['an Unrestricted policy', /["'][^"'\n]*\bUnrestricted\b/i],
	['a persistent policy change', /Set-ExecutionPolicy/i],
	['a hidden window style', /WindowStyle/i]
])
	assert.deepEqual(filesMatching(pattern), [], `no shipped source passes ${what} to PowerShell`);

// 14. The screen vision worker compiles nothing at run time: it loads the
// assembly tools/build/windows/build_windows_screen_vision.ps1 compiles at build time,
// the C# sources stay out of the bundle, and every Windows job that runs the
// AHK suites or writes the bundle builds the assembly first. The worker's
// three compiler-cmdlet calls had raised the bundle's count from 18 to 21.
const readRepo = (rel) => fs.readFileSync(path.join(root, rel), 'utf8');
const visionWorker = readRepo('apps/ergoptia/src/windows/vendor/ergopti_screen_vision_worker.ps1');
assert.doesNotMatch(
	visionWorker,
	/Add-Type/i,
	'the screen vision worker compiles nothing at run time'
);
assert.doesNotMatch(visionWorker, /\.cs["']/, 'the screen vision worker reads no C# source');
assert.match(
	visionWorker,
	/\[System\.Reflection\.Assembly\]::LoadFrom\(\(Join-Path \$PSScriptRoot "ergopti_screen_vision\.dll"\)\)/,
	'the screen vision worker loads the prebuilt assembly beside it'
);
const visionBuilder = readRepo('tools/build/windows/build_windows_screen_vision.ps1');
for (const source of ['ergopti_screen_vision_matcher.cs', 'ergopti_screen_vision_capture.cs']) {
	assert.ok(
		fs.existsSync(path.join(root, 'apps/ergoptia/src/windows/shortcuts/native', source)),
		`${source} is a native build source`
	);
	assert.ok(visionBuilder.includes(`"${source}"`), `the builder compiles ${source}`);
}
assert.match(
	visionBuilder,
	/Framework64\\v4\.0\.30319/,
	'the builder uses the .NET Framework 4 compiler'
);
assert.match(visionBuilder, /"\/langversion:5"/, 'the builder holds the C# 5 language level');
assert.ok(
	visionBuilder.includes('apps\\ergoptia\\src\\windows\\vendor\\ergopti_screen_vision.dll'),
	'the builder writes the assembly the worker loads'
);
const bundleListing = JSON.parse(listing.stdout).files;
assert.ok(
	bundleListing.some(
		(file) =>
			file.arcname === 'vendor/ergopti_screen_vision.dll' &&
			file.source === 'apps/ergoptia/src/windows/vendor/ergopti_screen_vision.dll' &&
			(file.built_by === undefined ||
				file.built_by === 'tools/build/windows/build_windows_screen_vision.ps1')
	),
	'the bundle ships the screen vision assembly'
);
assert.ok(
	!bundleListing.some((file) => /\.cs$/i.test(file.arcname)),
	'no C# source ships in the bundle'
);
const visionManifest = JSON.parse(readRepo('tools/build/windows/windows_bundle_manifest.json'));
assert.ok(
	visionManifest.required.some(
		(entry) =>
			entry.dest === 'vendor/ergopti_screen_vision.dll' &&
			entry.built_by === 'tools/build/windows/build_windows_screen_vision.ps1'
	),
	'writing the bundle requires the built assembly'
);
assert.match(
	readRepo('apps/ergoptia/src/windows/platform/system/vision/screen_vision.ahk'),
	/_VendorDir \. "\\ergopti_screen_vision\.dll"/,
	'the driver refuses screen vision when the assembly is missing'
);
const ignored = childProcess.spawnSync(
	'git',
	['check-ignore', '-q', 'apps/ergoptia/src/windows/vendor/ergopti_screen_vision.dll'],
	{ cwd: root }
);
assert.equal(ignored.status, 0, 'the built assembly is never committed');
const visionBuild = 'run: ./tools/build/windows/build_windows_screen_vision.ps1';
for (const [file, consumers] of [
	[
		'.github/workflows/ci-windows.yml',
		['tests\\run_all.ahk', 'tools/build/release/build_static_bundle.py']
	],
	['.github/workflows/windows-test-replay.yml', ['tools/build/release/build_static_bundle.py']]
]) {
	const text = readRepo(file);
	const jobs = text.split(/\n {2}(?=[a-z][a-z0-9_-]*:\n)/);
	let consumersSeen = 0;
	for (const job of jobs)
		for (const consumer of consumers) {
			const at = job.indexOf(consumer);
			if (at < 0) continue;
			consumersSeen += 1;
			const builtAt = job.indexOf(visionBuild);
			assert.ok(
				builtAt >= 0 && builtAt < at,
				`${file}: a job that reads ${consumer} builds the screen vision assembly first`
			);
		}
	assert.ok(consumersSeen > 0, `${file} runs a consumer of the assembly`);
}

console.log(
	'[OK] Ergoptia.exe antivirus surface: resources read, stages forbidden, ceilings held.'
);
