// tools/test/tools-codegen/m-s/spelled-paths.test.cjs

/**
 * ==============================================================================
 * MODULE: Spelled Paths And Planted Readers, Behavior
 * DESCRIPTION:
 * A source shown with its paths spelled out says what it said before its folders
 * were named by id, and a planted checkout can run a program that reads them.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const repoPaths = require('#paths');
const lib = (name) => require(repoPaths.abs('tools.test', `lib/${name}`));
const { plantPaths } = lib('planted-paths.cjs');
const { spelled } = lib('spelled-paths.cjs');

const BUILD = repoPaths.rel('tools.build');

for (const [language, source, shown] of [
	['shell', 'cp "${SRC}/${P_TOOLS_BUILD}/x" "${P_OWN}"', `cp "\${SRC}/${BUILD}/x" "\${P_OWN}"`],
	['a workflow', 'run: node ${{ env.P_TOOLS_BUILD }}/x', `run: node ${BUILD}/x`],
	[
		'an expression',
		"key: a-${{ hashFiles(format('{0}/x/**', env.P_TOOLS_BUILD), 'y') }}",
		`key: a-\${{ hashFiles('${BUILD}/x/**', 'y') }}`
	],
	['PowerShell', "F (Get-RepoRel -Id 'tools.build' -Child 'x/y')", `F '${BUILD}/x/y'`],
	['PowerShell, a folder', "F (Get-RepoRel -Id 'tools.build')", `F '${BUILD}'`],
	['Python', 'f(rel("tools.build", "x"), rel(name))', `f("${BUILD}/x", rel(name))`],
	['JavaScript', "f(repoPath('a {tools.build}/x'))", `f('a ${BUILD}/x')`],
	['a template', "`${a} ${paths.expand('{tools.build}')}/x`", `\`\${a} ${BUILD}/x\``],
	[
		'a comment',
		'# {tools.build}/x and {no.id} and ${tools}',
		`# ${BUILD}/x and {no.id} and \${tools}`
	]
])
	test(`${language} is shown with its paths spelled out`, () => {
		assert.equal(spelled(source), shown);
		assert.equal(spelled(shown), shown, 'a spelled source is left as it is');
	});

test('a planted checkout runs a program that reads its paths', (t) => {
	const root = fs.mkdtempSync(path.join(os.tmpdir(), 'planted-paths-'));
	t.after(() => fs.rmSync(root, { recursive: true, force: true }));
	fs.writeFileSync(path.join(root, 'package.json'), '{"type":"commonjs","imports":{"#own":"./x"}}');
	plantPaths(root);
	const run = (command, args) => {
		const done = spawnSync(command, args, { cwd: root, encoding: 'utf8' });
		assert.equal(done.status, 0, done.stderr);
		return done.stdout;
	};
	fs.writeFileSync(
		path.join(root, 'a.cjs'),
		"process.stdout.write(require('#paths').abs('tools.build') + require('#products').manifest.schema)"
	);
	const { schema } = require('#products').manifest;
	const real = fs.realpathSync(root);
	assert.equal(run(process.execPath, ['a.cjs']), path.join(real, BUILD) + schema);
	const manifest = JSON.parse(fs.readFileSync(path.join(root, 'package.json'), 'utf8'));
	assert.equal(manifest.type, 'commonjs');
	assert.equal(manifest.imports['#own'], './x');
	const shell = fs.readFileSync(path.join(root, 'manifest/_generated/paths.env'), 'utf8');
	assert.ok(shell.includes(`P_TOOLS_BUILD="${BUILD}"`));
});
