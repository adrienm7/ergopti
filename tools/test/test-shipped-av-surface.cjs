// tools/test/test-shipped-av-surface.cjs

/**
 * ==============================================================================
 * MODULE: Shipped Files Antivirus Heuristics Test
 * DESCRIPTION:
 * Runs tools/ci/security/shipped-av-surface.cjs on this checkout (every file the
 * Windows bundle, the macOS app and the Linux packages ship, listed by their
 * own packaging owners, and every tracked text file for an encoded
 * executable), and proves each rule can fail: one fixture per rule that the
 * gate rejects, an allow-list that refuses a grown or a stale count, and the
 * field case (the layout editor's Windows installer as base64 in a script).
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const Gate = require('../ci/security/shipped-av-surface.cjs');
const { shared } = require('../lib/paths.cjs');

const policy = Gate.validatePolicy(JSON.parse(fs.readFileSync(Gate.POLICY_PATH, 'utf8')));
const rule = (id) => policy.rules.find((candidate) => candidate.id === id);

/** The errors of one fixture file against the whole policy. */
function verdict(file, text) {
	const lists = { shipped: [file], tracked: [file] };
	const stripped = file.endsWith('.ahk') ? Gate.stripAhkComments(text) : text;
	return Gate.check(
		{ schema: 1, rules: policy.rules.map((entry) => ({ ...entry, allow: [] })) },
		lists,
		() => stripped
	).errors;
}

// The field case: the installer's bytes as base64 inside a generated script.
const installer = fs.readFileSync(
	shared('ui', 'layout_editor', '_generated', 'ergopti-layout-setup.exe')
);
const exe = installer.subarray(0, 4096);
const elf = Buffer.from([0x7f, 0x45, 0x4c, 0x46, 2, 1, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0]);
const macho = Buffer.from([0xcf, 0xfa, 0xed, 0xfe, 7, 0, 0, 1, 3, 0, 0, 0, 2, 0, 0, 0]);
const fixtures = {
	embedded_executable: [
		[
			'kbd_setup_stub.js',
			`var LayoutKbdSetupStub = { base64: ['${exe.toString('base64')}'].join('') };`
		],
		['elf.json', JSON.stringify({ payload: elf.toString('base64') })],
		['macho.lua', `local image = "${macho.toString('hex')}${'00'.repeat(32)}"`],
		[
			'array.js',
			`const image = [${[...exe.subarray(0, 16)].map((b) => `0x${b.toString(16)}`).join(', ')}];`
		],
		['decimal.py', `IMAGE = bytes([${[...exe.subarray(0, 16)].join(', ')}])`],
		['stub.txt', `${['This program', 'cannot be run', 'in DOS mode'].join(' ')}.`],
		[
			'stub64.js',
			`var s = '${Buffer.from(`\0${['This program', 'cannot be run', 'in DOS mode'].join(' ')}`).toString('base64')}';`
		]
	],
	script_host_file_type: [['static/x/run.vbs', 'MsgBox 1']],
	powershell_encoded_command: [
		['w.ps1', 'powershell -NoProfile -EncodedCommand SQBFAFgAIAAoAE4AZQB3AC0ATwBiAGoAZQBjAHQA']
	],
	powershell_invoke_expression: [['w.ps1', 'iex (New-Object Net.WebClient).DownloadString($u)']],
	powershell_from_base64: [['w.ps1', '$b = [Convert]::FromBase64String($p)']],
	powershell_runtime_csharp: [['w.ps1', 'Add-Type -TypeDefinition $source -Language CSharp']],
	powershell_download: [['w.ps1', 'Invoke-WebRequest -Uri $u -OutFile $f']],
	powershell_hidden_or_bypass: [
		['w.ahk', 'Run("powershell -ExecutionPolicy Bypass -WindowStyle Hidden -File x.ps1")']
	],
	amsi_tampering: [['w.ps1', "[Ref].Assembly.GetType('System.Management.Automation.AmsiUtils')"]],
	script_host_object: [['w.js', 'var shell = new ActiveXObject("WScript.Shell");']],
	eval_of_decoded_text: [['w.js', 'eval(atob(payload));']],
	char_code_obfuscation: [
		['w.js', `String.fromCharCode(${Array.from({ length: 30 }, (_, i) => 65 + i).join(',')})`]
	],
	temp_staged_executable: [
		['w.ahk', 'FileCopy(Src, A_Temp . "\\stage.exe")\nRun(A_Temp . "\\stage.exe")']
	]
};

// 1. Every rule has a fixture, and each fixture is rejected by its own rule.
assert.deepEqual(
	Object.keys(fixtures).sort(),
	policy.rules.map((entry) => entry.id).sort(),
	'one fixture per rule'
);
for (const [id, cases] of Object.entries(fixtures))
	for (const [file, text] of cases)
		assert.ok(
			verdict(file, text).some((error) => error.startsWith(`${id}: `)),
			`${id} rejects ${file}`
		);

// 2. Ordinary text passes: words that merely contain a pattern's letters, an
// AutoHotkey comment that explains a pattern, and data base64 (a PNG).
const png = Buffer.from([
	0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a, 0, 0, 0, 13, 73, 72, 68, 82
]);
for (const [file, text] of [
	['corpus.js', "var words = ['iex', 'Bastiex', 'mz', 'Mazda'];"],
	['w.ahk', '; never -EncodedCommand nor WScript.Shell: antivirus engines score them\nx := 1'],
	['img.css', `background: url(data:image/png;base64,${png.toString('base64')}AAAA);`],
	['w.ps1', 'Start-Process -FilePath $exe -ArgumentList $args -Wait']
])
	assert.deepEqual(verdict(file, text), [], `${file} passes`);

// 3. The allow-list is exact: a grown count and a stale entry both fail.
const one = {
	...rule('powershell_from_base64'),
	allow: [{ path: 'w.ps1', count: 1, reason: 'a fixture allowed once, for this test' }]
};
const run = (text) =>
	Gate.check({ schema: 1, rules: [one] }, { shipped: ['w.ps1'], tracked: [] }, () => text).errors;
assert.deepEqual(run('[Convert]::FromBase64String($a)'), []);
assert.match(
	run('[Convert]::FromBase64String($a); [Convert]::FromBase64String($b)')[0],
	/has 2 occurrences, allowed 1/
);
assert.match(run('$a')[0], /lower its allow-list entry/);
assert.throws(
	() =>
		Gate.validatePolicy({
			schema: 1,
			rules: [{ ...one, allow: [{ path: 'w.ps1', count: 1, reason: '' }] }]
		}),
	/needs a reason/
);

// 4. The file lists come from the packaging owners and cover the editor's files.
const lists = Gate.fileLists();
for (const [name, files] of Object.entries(lists.packages))
	assert.ok(files.length > 0, `the ${name} list is not empty`);
for (const name of ['windows', 'macos', 'linux']) {
	const files = lists.packages[name];
	assert.ok(
		files.some((file) => file.endsWith('layout_editor/_generated/kbd_setup_stub.js')),
		`${name} ships the editor's installer record`
	);
	assert.ok(
		files.some((file) => file.endsWith('layout_editor/_generated/ergopti-layout-setup.exe')),
		`${name} ships the editor's installer file`
	);
}

// 5. This checkout passes.
const result = Gate.check(policy, lists, (file) =>
	Gate.readText(path.resolve(__dirname, '..', '..'), file)
);
assert.deepEqual(result.errors, [], result.errors.join('\n'));

console.log(
	`[OK] shipped antivirus surface: ${policy.rules.length} rules each reject their fixture; ${lists.shipped.length} shipped and ${lists.tracked.length} tracked files pass`
);
