// tools/test/test-windows-script-assemblies.cjs

/**
 * ==============================================================================
 * MODULE: Windows Script Assemblies Contract Test
 * DESCRIPTION:
 * The shipped PowerShell workers never compile C# at run time: each former
 * Add-Type block is a source of windows/platform/script_native/script_assemblies, built by
 * {tools.build}/windows/build_windows_script_assemblies.ps1 into the assembly its script
 * loads from beside it (assemblies.json). This test keeps the four owners of
 * that contract in step: the scripts load exactly their assemblies and compile
 * nothing, the outputs are git-ignored build products the Windows bundle
 * requires from that builder, and every CI job that builds the screen vision
 * assembly builds these too. On Windows it also loads each built assembly's
 * declared type when the assemblies were built.
 * ==============================================================================
 */

'use strict';

const { REPO_ROOT: ROOT, expand: repoPath, expandData } = require('#paths');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { execFileSync, spawnSync } = require('node:child_process');
const { MANIFEST, SOURCE_DIR } = require('./lib/script-assembly.cjs');
const { readSpelled } = require('./lib/spelled-paths.cjs');

const BUILDER = repoPath('{tools.build}/windows/build_windows_script_assemblies.ps1');
const read = (relative) => readSpelled(path.join(ROOT, relative));

assert.equal(MANIFEST.schema, 1);
assert.ok(MANIFEST.assemblies.length > 0, 'assemblies.json lists the script assemblies');

// 1. Each script loads exactly its assemblies from beside it, and no script of
// the list compiles C# any more.
const byScript = new Map();
for (const item of MANIFEST.assemblies) {
	assert.ok(fs.existsSync(path.join(SOURCE_DIR, item.source)), `${item.source} exists`);
	assert.equal(
		path.posix.dirname(item.output),
		path.posix.dirname(item.script),
		`${item.output} is built beside ${item.script}, whose $PSScriptRoot loads it`
	);
	if (!byScript.has(item.script)) byScript.set(item.script, []);
	byScript.get(item.script).push(path.posix.basename(item.output));
}
for (const [script, names] of byScript) {
	const text = read(script);
	// The Ollama launcher names its folder explicitly: the model pull worker
	// re-creates its functions from text, where $PSScriptRoot is empty.
	const loaded = [
		...text.matchAll(
			/\[Reflection\.Assembly\]::LoadFrom\(\(Join-Path \$(?:PSScriptRoot|Directory) '([^']+\.dll)'\)\)/g
		)
	].map((match) => match[1]);
	assert.deepEqual(loaded.sort(), names.slice().sort(), `${script} loads exactly its assemblies`);
	assert.ok(
		!/Add-Type\s+[^\n]*-(TypeDefinition|MemberDefinition|Source)\b/.test(text),
		`${script} compiles no C#`
	);
}

// 2. The outputs are build products: git-ignored, required by the bundle from
// this builder, and shipped at the path their script loads them from.
const bundle = expandData(
	JSON.parse(read(repoPath('{tools.build}/windows/windows_bundle_manifest.json')))
);
for (const item of MANIFEST.assemblies) {
	const ignored = spawnSync('git', ['-C', ROOT, 'check-ignore', '-q', item.output]);
	assert.equal(ignored.status, 0, `${item.output} is git-ignored`);
	const tracked = execFileSync('git', ['-C', ROOT, 'ls-files', '--', item.output], {
		maxBuffer: 64 * 1024 * 1024,
		encoding: 'utf8'
	});
	assert.equal(tracked, '', `${item.output} is not tracked`);
	const required = bundle.required.find((entry) => entry.source === item.output);
	assert.ok(required, `the bundle requires ${item.output}`);
	assert.equal(required.built_by, BUILDER, `${item.output} names its builder`);
	const scriptDest = bundle.required
		.concat(bundle.include)
		.find((entry) => entry.source === item.script || item.script.startsWith(`${entry.source}/`));
	assert.ok(scriptDest, `the bundle ships ${item.script}`);
	assert.equal(
		path.posix.dirname(required.dest),
		path.posix.dirname(
			scriptDest.source === item.script
				? scriptDest.dest
				: `${scriptDest.dest}${item.script.slice(scriptDest.source.length)}`
		),
		`${item.output} ships beside ${item.script}`
	);
}

// 3. Every CI job that builds the screen vision assembly builds these too.
for (const workflow of [
	repoPath('{github.workflows}/ci-windows.yml'),
	repoPath('{github.workflows}/windows-test-replay.yml')
]) {
	const text = read(workflow);
	const vision =
		text.split(repoPath('run: ./{tools.build}/windows/build_windows_screen_vision.ps1')).length - 1;
	const scripts = text.split(`run: ./${BUILDER}`).length - 1;
	assert.ok(vision > 0, `${workflow} builds the screen vision assembly`);
	assert.equal(
		scripts,
		vision,
		`${workflow} builds the script assemblies wherever it builds screen vision`
	);
}

// 4. On Windows, each built assembly loads in Windows PowerShell and declares its type.
if (process.platform === 'win32') {
	const built = MANIFEST.assemblies.filter((item) => fs.existsSync(path.join(ROOT, item.output)));
	if (built.length === MANIFEST.assemblies.length) {
		const check = built
			.map(
				(item) =>
					`$a=[Reflection.Assembly]::LoadFrom('${path.join(ROOT, item.output).replace(/'/g, "''")}'); $null=$a.GetType('${item.type}', $true)`
			)
			.join('; ');
		const run = spawnSync(
			'powershell.exe',
			['-NoProfile', '-NonInteractive', '-Command', `$ErrorActionPreference='Stop'; ${check}`],
			{
				encoding: 'utf8'
			}
		);
		assert.equal(run.status, 0, run.stderr);
	} else
		console.log(
			`[SKIP] load check: ${built.length}/${MANIFEST.assemblies.length} assemblies built (run ${BUILDER}).`
		);
}

console.log(
	`[OK] ${MANIFEST.assemblies.length} script assemblies: their scripts load them and compile no C#, the bundle requires them from ${BUILDER}, and CI builds them.`
);
