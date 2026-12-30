// tools/test/test-windows-bundle-stamp-encoding.cjs

/**
 * ==============================================================================
 * MODULE: Windows Bundle Stamp Encoding
 * DESCRIPTION:
 * Runs the actual packaging stamp under native PowerShell and requires exact
 * UTF8 BOM and LF bytes after replacing every CI version and identity token.
 * ==============================================================================
 */

'use strict';

const { abs: repoAbs, expand: repoPath } = require('#paths');
const { HANG_BOUND_MS } = require('./lib/hang-bound.cjs');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const pipeline = require('./ci-pipeline.cjs');
const { readSpelled } = require('./lib/spelled-paths.cjs');

const recipe = pipeline
	.runOf(
		pipeline.step(
			pipeline.job('package-windows'),
			'Stamp BUNDLE_VERSION, BUNDLE_RELEASE_URL, BUNDLE_CHANNEL'
		)
	)
	.join('\n');

// The stamp rewrites every literal copy of a placeholder in bundle.ahk, not only
// its declaration. A comparison against the literal placeholder therefore became
// `BUNDLE_VERSION == "<version>"` in every release: the compiled fast path was
// refused on every launch and each one re-extracted and leaked a whole bundle.
// Code may name a placeholder only in its own `global` declaration.
{
	const yearRecipe = pipeline
		.runOf(pipeline.step(pipeline.job('package-windows'), 'Stamp BUNDLE_BUILD_YEAR'))
		.join('\n');
	const tokens = [...`${recipe}\n${yearRecipe}`.matchAll(/\.Replace\("(__[A-Z_]+__)"/g)].map(
		(match) => match[1]
	);
	assert.ok(tokens.length >= 5, `the stamp steps must replace their placeholders: ${tokens}`);
	const bundleSource = readSpelled(
		repoAbs('ergoptia.windows', 'core/lifecycle/engine/bundle.ahk')
	).split('\n');
	for (const token of tokens) {
		const codeLines = bundleSource.filter((line) => line.includes(token) && !/^\s*;/.test(line));
		const name = token.slice(2, -2);
		assert.deepEqual(
			codeLines,
			[`global ${name} := "${token}"`],
			`${token} may appear in bundle.ahk code only in its declaration; the stamp rewrites every other copy`
		);
	}
	console.log(
		'[OK] The packaging stamp rewrites only the placeholder declarations in bundle.ahk code.'
	);
}

if (process.platform !== 'win32') {
	assert.match(
		recipe,
		/UTF8Encoding\]\s*::\s*new\(\$true\)/,
		'the packaging writer must explicitly preserve the AHK UTF8 BOM'
	);
	console.log(
		'[SKIP] Native PowerShell stamp bytes require the Windows lane; the BOM writer contract passed.'
	);
} else {
	const root = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-bundle-stamp-'));
	try {
		const file = path.join(root, repoPath('{ergoptia.windows}/core/lifecycle/engine/bundle.ahk'));
		fs.mkdirSync(path.dirname(file), { recursive: true });
		const source =
			'\uFEFF; Unicode: café / 𐐀 / 中文\n' +
			'global BUNDLE_VERSION := "__BUNDLE_VERSION__"\n' +
			'global BUNDLE_RELEASE_URL := "__BUNDLE_RELEASE_URL__"\n' +
			'global BUNDLE_CHANNEL := "__BUNDLE_CHANNEL__"\n' +
			'global BUNDLE_COMMIT := "__BUNDLE_COMMIT__"\n';
		fs.writeFileSync(file, source);
		const sha = 'a'.repeat(40);
		const values = {
			"inputs.version || '0.0.0-dev'": '0.0.0-dev',
			'inputs.tag': '0.0.0-dev',
			'inputs.channel': 'dev',
			'github.repository_owner': 'audit',
			'github.event.repository.name': 'ergopti',
			'github.workspace': root,
			'github.sha': sha,
			'inputs.source_sha': sha
		};
		const script = path.join(root, 'stamp.ps1');
		fs.writeFileSync(
			script,
			"$ErrorActionPreference = 'Stop'\n" +
				recipe.replace(/\$\{\{\s*([^}]+?)\s*\}\}/g, (_, key) => {
					assert.ok(Object.hasOwn(values, key), 'every CI input has an explicit native fixture');
					return values[key].replaceAll('`', '``').replaceAll('$', '`$').replaceAll('"', '`"');
				}) +
				'\n'
		);
		const child = spawnSync('pwsh.exe', ['-NoProfile', '-NonInteractive', '-File', script], {
			cwd: root,
			encoding: 'utf8',
			windowsHide: true,
			timeout: HANG_BOUND_MS
		});
		assert.ifError(child.error);
		assert.equal(child.status, 0, child.stdout + child.stderr);
		const expected = source
			.replace('__BUNDLE_VERSION__', '0.0.0-dev')
			.replace('__BUNDLE_RELEASE_URL__', 'https://github.com/audit/ergopti/releases/tag/0.0.0-dev')
			.replace('__BUNDLE_CHANNEL__', 'dev')
			.replace('__BUNDLE_COMMIT__', sha);
		assert.deepEqual(
			fs.readFileSync(file),
			Buffer.from(expected, 'utf8'),
			'the real stamp must preserve BOM, LF and every Unicode byte with exact replacements'
		);
		console.log(
			'[OK] Native Windows packaging stamp preserves exact AHK BOM, LF and Unicode bytes.'
		);
	} finally {
		assert.equal(
			path.dirname(path.resolve(root)),
			path.resolve(os.tmpdir()),
			'cleanup stays inside the owned temporary parent'
		);
		assert.ok(path.basename(root).startsWith('ergopti-bundle-stamp-'));
		fs.rmSync(root, { recursive: true, force: true });
	}
}
