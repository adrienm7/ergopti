// tools/test/test-linux-source-toolchain.cjs

/** Source capability probes, closed package projections and genuine Linux clone receiving. */
'use strict';
const { REPO_ROOT: root, expand: repoPath, abs: repoAbs } = require('#paths');
const assert = require('node:assert/strict');
const { plantPaths } = require('./lib/planted-paths.cjs');
const fs = require('node:fs');
const path = require('node:path');
const os = require('node:os');
const { spawnSync } = require('node:child_process');
const { bashExecutable, bashPath } = require('../lib/host/git-bash.cjs');
const pipeline = require('./ci-pipeline.cjs');
const linuxInstall = require('./fixtures/linux-install-source.cjs');
const generator = require('../codegen/network/codegen-linux-native-runtime.cjs');
const { HANG_BOUND_MS } = require('./lib/hang-bound.cjs');
const { readSpelled } = require('./lib/spelled-paths.cjs');
const driver = repoAbs('ergoptia.linux');
const installer = fs.readFileSync(process.argv[2] || path.join(driver, 'install.sh'), 'utf8');
const helper = path.join(driver, 'install/native_source_build.sh');
const data = JSON.parse(fs.readFileSync(path.join(root, generator.SOURCE), 'utf8'));
const quote = (value) => "'" + value.replaceAll("'", "'\\''") + "'";
function shellFunction(name) {
	const start = installer.indexOf(name + '() {\n');
	assert.equal(installer.split(name + '() {\n').length, 2, 'actual function definition is unique');
	const end = installer.indexOf('\n}\n', start);
	assert.ok(end > start);
	return installer.slice(start, end + 3);
}
const functions = ['_native_output_build_packages', '_ensure_native_output_toolchain']
	.map(shellFunction)
	.join('\n');
const start = 'NATIVE_OUTPUT_SOURCE="${SRC_DRIVER}/bin/libergopti_archive_publication.so"';
const end = '\tNATIVE_OUTPUT_STAGE="$(mktemp -d)"';
for (const boundary of [start, end]) assert.equal(installer.split(boundary).length, 2);
const acquisition = installer.slice(installer.indexOf(start), installer.indexOf(end)) + 'fi\n';
const scratchParent = fs.realpathSync(os.tmpdir());
const scratch = fs.mkdtempSync(path.join(scratchParent, 'ergopti-source-toolchain-'));
let childrenTerminal = true;
function run(script) {
	const result = spawnSync(bashExecutable(), ['-c', script], {
		encoding: 'utf8',
		timeout: HANG_BOUND_MS
	});
	if (result.error || result.status === null || result.signal !== null) childrenTerminal = false;
	assert.ifError(result.error);
	assert.notEqual(result.status, null);
	assert.equal(result.signal, null);
	return result;
}
try {
	const sourceDriver = path.join(scratch, repoPath('model repository\n/{ergoptia.linux}'));
	const sourceDirectory = path.join(sourceDriver, 'updater/native');
	const builderRelative = repoPath('{tools.build}/linux/build-linux-native-output.sh');
	fs.mkdirSync(sourceDirectory, { recursive: true });
	for (const file of ['archive_publication.c', 'archive_publication.h'])
		fs.copyFileSync(path.join(driver, 'updater/native', file), path.join(sourceDirectory, file));
	const copiedBuilder = path.join(scratch, 'model repository\n', builderRelative);
	fs.mkdirSync(path.dirname(copiedBuilder), { recursive: true });
	fs.copyFileSync(path.join(root, builderRelative), copiedBuilder);
	plantPaths(path.join(scratch, 'model repository\n'));
	if (process.platform === 'linux') {
		const unusualSource = path.join(scratch, 'source with trailing newline\n');
		const unusualOutput = path.join(scratch, 'output with trailing newline\n');
		fs.mkdirSync(unusualSource);
		for (const name of ['archive_publication.c', 'archive_publication.h'])
			fs.copyFileSync(path.join(sourceDirectory, name), path.join(unusualSource, name));
		const built = spawnSync(
			bashExecutable(),
			[
				bashPath(copiedBuilder),
				'--source-directory',
				bashPath(unusualSource),
				'--output-directory',
				bashPath(unusualOutput)
			],
			{ encoding: 'utf8', timeout: HANG_BOUND_MS }
		);
		assert.equal(built.status, 0, built.stderr || built.error?.message);
		assert.ok(fs.existsSync(path.join(unusualOutput, 'libergopti_archive_publication.so')));
		assert.equal(fs.existsSync(unusualOutput.trimEnd()), false);
	}
	if (process.platform === 'linux') {
		const stageLine =
			/^\s*NATIVE_OUTPUT_STAGE="\$\([^\n]+\)"[\s\S]*?(?=\n\s*# A failed\/uncertain compiler)/m.exec(
				installer
			);
		assert.ok(stageLine, 'actual native output stage allocation');
		const relativeTemp = path.join(scratch, 'relative-tmp');
		fs.mkdirSync(relativeTemp);
		const result = run(
			`set -euo pipefail\ncd ${quote(bashPath(scratch))}\nexport TMPDIR=relative-tmp\n${stageLine[0]}\nbash ${quote(bashPath(copiedBuilder))} --source-directory ${quote(bashPath(sourceDirectory))} --output-directory "$NATIVE_OUTPUT_STAGE"`
		);
		assert.equal(
			result.status,
			0,
			`relative TMPDIR must permit source compilation: ${result.stderr}`
		);
	}
	if (process.platform === 'linux') {
		const fakeCompiler = path.join(scratch, 'bad-compiler');
		const foreign = path.join(scratch, 'foreign-file');
		fs.writeFileSync(foreign, 'personal bytes', { mode: 0o600 });
		fs.writeFileSync(
			fakeCompiler,
			'#!/bin/bash\nwhile [ "$#" -gt 0 ]; do if [ "$1" = -o ]; then shift; output="$1"; break; fi; shift; done\ncase "$BAD_OUTPUT" in invalid) printf non-elf > "$output" ;; empty) : > "$output" ;; link) ln -s "$FOREIGN_FILE" "$output" ;; fifo) mkfifo "$output" ;; esac\n',
			{ mode: 0o755 }
		);
		for (const kind of ['empty', 'link', 'fifo', 'invalid']) {
			const output = path.join(scratch, `bad-native-${kind}`);
			const result = spawnSync(
				bashExecutable(),
				[
					bashPath(copiedBuilder),
					'--source-directory',
					bashPath(sourceDirectory),
					'--output-directory',
					bashPath(output)
				],
				{
					encoding: 'utf8',
					timeout: HANG_BOUND_MS,
					env: { ...process.env, CC: fakeCompiler, BAD_OUTPUT: kind, FOREIGN_FILE: foreign }
				}
			);
			assert.notEqual(result.status, 0, `${kind} compiler output must be refused`);
			assert.equal(fs.existsSync(path.join(output, 'libergopti_archive_publication.so')), false);
			assert.equal(fs.readFileSync(foreign, 'utf8'), 'personal bytes');
			assert.equal(fs.statSync(foreign).mode & 0o777, 0o600);
		}
	}
	const archiveDriver = path.join(scratch, 'archive/linux');
	fs.mkdirSync(archiveDriver, { recursive: true });
	for (const [label, selectedDriver, manager, skip, repair, ready, packageStatus, expected] of [
		['package success without compiler capability', sourceDriver, 'apt', false, false, false, 0, 1],
		['source repair', sourceDriver, 'apt', false, true, false, 0, 0],
		['package refusal', sourceDriver, 'apt', false, true, false, 7, 1],
		['already capable source', sourceDriver, 'apt', false, false, true, 0, 0],
		['no-deps caller ownership', sourceDriver, 'apt', true, false, false, 0, 0],
		['archive layout', archiveDriver, 'apt', false, false, false, 0, 0],
		['null provider', sourceDriver, 'xbps', false, false, false, 0, 1],
		['unknown provider', sourceDriver, 'APT', false, false, false, 0, 1]
	]) {
		const owned = path.join(scratch, label.replaceAll(' ', '-'));
		fs.mkdirSync(owned);
		const compiler = path.join(owned, 'compiler'),
			calls = path.join(owned, 'packages'),
			args = path.join(owned, 'args');
		const compilerBody =
			'#!/usr/bin/env bash\nprintf "%s\\0" "$@" > ' + quote(bashPath(args)) + '\nexit 0\n';
		if (ready) {
			fs.writeFileSync(compiler, compilerBody);
			fs.chmodSync(compiler, 0o755);
		}
		const script = `set -euo pipefail
source ${quote(bashPath(helper))}
${functions}
SRC_DRIVER=${quote(bashPath(selectedDriver))}
SKIP_DEPS=${skip}
CC=${quote(bashPath(compiler))}
_detect_pkg_manager() { echo ${manager}; }
_install_required_package() {
 printf '%s\\n' "$2" >> ${quote(bashPath(calls))}
 if [ ${packageStatus} -ne 0 ]; then return ${packageStatus}; fi
 if [ "$2" = linux-libc-dev ] && ${repair}; then
  printf '%s' ${quote(compilerBody)} > "$CC"
  chmod 755 "$CC"
 fi
}
${acquisition}`;
		const result = run(script);
		assert.equal(
			result.status,
			expected,
			label + ': real checkout acquisition branch must retain capability admission'
		);
		const observed = fs.existsSync(calls) ? fs.readFileSync(calls, 'utf8').trim().split('\n') : [];
		const expectedPackages =
			selectedDriver === sourceDriver && !skip && !ready && manager === 'apt'
				? packageStatus
					? data.archive_build_packages.apt.slice(0, 1)
					: data.archive_build_packages.apt
				: [];
		assert.deepEqual(observed, expectedPackages);
		if (ready || (repair && packageStatus === 0 && selectedDriver === sourceDriver && !skip)) {
			const receivedArgs = fs.readFileSync(args, 'utf8').split('\0').filter(Boolean);
			assert.ok(receivedArgs.includes('-fsyntax-only'));
			assert.ok(
				receivedArgs.includes(bashPath(path.join(sourceDirectory, 'archive_publication.c')))
			);
		}
		assert.ok(
			!fs.existsSync(path.join(sourceDriver, 'bin/libergopti_archive_publication.so')),
			'a model never supplies an archive backend'
		);
	}
	console.log('Actual checkout capability controls: 8 passed; compiler seam is a model.');
	if (process.platform === 'linux') {
		const lifecycle = spawnSync(
			'python3',
			[repoAbs('tools.test', 'test-linux-archive-native-lifecycle.py')],
			{ encoding: 'utf8', timeout: HANG_BOUND_MS }
		);
		assert.equal(lifecycle.status, 0, lifecycle.stderr || lifecycle.error?.message);
		assert.match(
			lifecycle.stdout,
			/complete publication, independent readers and retirement passed/
		);
		const clone = path.join(scratch, 'genuine-git-clone');
		const cloned = spawnSync(
			'git',
			['clone', '--quiet', '--local', '--no-hardlinks', root, clone],
			{ encoding: 'utf8' }
		);
		assert.ifError(cloned.error);
		assert.equal(cloned.status, 0);
		for (const checkout of [root, clone]) {
			const head = spawnSync('git', ['rev-parse', 'HEAD'], { cwd: checkout, encoding: 'utf8' });
			assert.equal(head.status, 0);
			assert.match(head.stdout.trim(), /^[0-9a-f]{40}$/);
			if (checkout === root) data.control_head = head.stdout.trim();
			else assert.equal(head.stdout.trim(), data.control_head);
		}
		const clonedDriver = path.join(clone, repoPath('{ergoptia.linux}'));
		const actualSource = path.join(clonedDriver, 'updater/native');
		const compiler = run('command -v cc');
		assert.equal(compiler.status, 0, 'receiving requires a genuine compiler');
		const wrapper = path.join(scratch, 'native-compiler'),
			ready = path.join(scratch, 'headers-ready');
		fs.writeFileSync(
			wrapper,
			'#!/bin/bash\nif [ ! -f ' +
				quote(ready) +
				' ]; then exec ' +
				quote(compiler.stdout.trim()) +
				' -nostdinc "$@"; fi\nexec ' +
				quote(compiler.stdout.trim()) +
				' "$@"\n'
		);
		fs.chmodSync(wrapper, 0o755);
		const result = run(`set -euo pipefail
source ${quote(helper)}
${functions}
SRC_DRIVER=${quote(clonedDriver)}
SKIP_DEPS=false
export CC=${quote(wrapper)}
_detect_pkg_manager() { echo apt; }
_install_required_package() { if [ "$2" = linux-libc-dev ]; then touch ${quote(ready)}; fi; }
if native_source_compile_probe ${quote(actualSource)}; then exit 91; fi
${acquisition}
native_source_compile_probe ${quote(actualSource)}
bash ${quote(path.join(clone, builderRelative))} --source-directory ${quote(actualSource)} --output-directory ${quote(path.join(scratch, 'actual-output'))}`);
		assert.equal(
			result.status,
			0,
			'real cloned source must refuse missing headers then compile through unchanged builder'
		);
		assert.equal(
			fs
				.readFileSync(path.join(scratch, 'actual-output/libergopti_archive_publication.so'))
				.subarray(0, 4)
				.toString('hex'),
			'7f454c46'
		);
		console.log(
			'Genuine Linux clone/C/header/ELF control: 1 passed; probe/acquisition from candidate, C and builder from exact cloned HEAD.'
		);
	} else console.log('Genuine Linux clone/C/header/ELF control: 1 skipped (Linux required).');
} finally {
	assert.equal(path.dirname(scratch), scratchParent);
	if (childrenTerminal) fs.rmSync(scratch, { recursive: true, force: true });
	else console.error('Owned toolchain namespace retained: child retirement is unobserved.');
}
assert.equal(data.archive_build_packages.xbps, null);
assert.equal(data.network_runtime.providers.dnf, null);
assert.ok(data.network_runtime.source_luv_build_packages.dnf.includes('luajit-devel'));
const workflow = readSpelled(repoAbs('github.workflows', 'ci-linux.yml'));
const { plan } = linuxInstall.read(root, workflow);
function sourcePrerequisites(source, selectedPlan, recipe) {
	const { job } = linuxInstall.admit(source, selectedPlan);
	const managers = {
		'archive-install-debian': 'apt',
		'archive-install-fedora': 'dnf',
		'archive-install-arch': 'pacman',
		'archive-install-alpine': 'apk',
		'archive-install-opensuse': 'zypper'
	};
	const rows = Object.values(selectedPlan.metadata).filter((row) => row.kind === 'install');
	assert.equal(rows.length, 5);
	assert.deepEqual(
		rows.map((row) => row.id),
		Object.keys(managers)
	);
	for (const row of rows) {
		const prep = row.prep;
		assert.match(prep, /\bgit\b/, 'pre-checkout Git is mandatory');
		assert.ok(
			prep.endsWith('git ' + recipe.archive_build_packages[managers[row.id]].join(' ')),
			'CI caller prerequisites match the canonical package vector'
		);
	}
	return { job, rows };
}
const { job, rows } = sourcePrerequisites(workflow, plan, data);
function sourceTransportControls(source, selectedPlan) {
	const cuts = [
		['missing producer', '        id: install-plan\n', ''],
		[
			'foreign producer',
			repoPath('run: node {tools.ci}/scope/linux-install-matrix.cjs'),
			repoPath('run: node {tools.ci}/foreign.cjs')
		],
		[
			'conditional producer',
			'        id: install-plan\n',
			'        id: install-plan\n        if: success()\n'
		],
		[
			'matrix writer',
			'install_matrix: ${{ steps.install-plan.outputs.matrix }}',
			'install_matrix: ${{ steps.install-plan.outputs.metadata }}'
		],
		[
			'metadata writer',
			'install_metadata: ${{ steps.install-plan.outputs.metadata }}',
			'install_metadata: ${{ steps.install-plan.outputs.matrix }}'
		],
		['adjacent receiver', '    needs: [package-linux]\n', '    needs: [e2e-linux]\n'],
		[
			'matrix receiver',
			'matrix: ${{ fromJSON(needs.package-linux.outputs.install_matrix) }}',
			'matrix: ${{ fromJSON(needs.package-linux.outputs.install_metadata) }}'
		],
		[
			'container receiver',
			'container: ${{ fromJSON(needs.package-linux.outputs.install_metadata)[matrix.lot].container }}',
			'container: ubuntu:latest'
		],
		...['id', 'kind', 'distro', 'image', 'prep', 'known'].map((field) => [
			'foreign selected ' + field,
			'INSTALL_' +
				field.toUpperCase() +
				': ${{ fromJSON(needs.package-linux.outputs.install_metadata)[matrix.lot].' +
				field +
				' }}',
			'INSTALL_' + field.toUpperCase() + ': foreign'
		]),
		['withdraw lot refusal', '            *) exit 1 ;;', '            *) exit 0 ;;'],
		['archive prep bypass', '        run: ${{ env.INSTALL_PREP }}', '        run: true'],
		['Docker prep transfer', '-e ERGOPTI_E2E_PREP ', ''],
		[
			'Docker image',
			"run_in_docker.sh '${{ env.INSTALL_IMAGE }}'",
			"run_in_docker.sh 'foreign:latest'"
		],
		[
			'Docker known limitations',
			"ERGOPTI_E2E_KNOWN_LIMITATIONS=${{ env.INSTALL_KNOWN || '' }}",
			'ERGOPTI_E2E_KNOWN_LIMITATIONS=foreign'
		]
	];
	for (const [label, from, to] of cuts) {
		assert.equal(source.split(from).length, 2, label + ': unique actual source seam');
		assert.throws(
			() => linuxInstall.admit(source.replace(from, to), selectedPlan),
			assert.AssertionError,
			label
		);
	}
	return cuts.length;
}
assert.equal(sourceTransportControls(workflow, plan), 19);
for (const id of rows.map((row) => row.id)) {
	const changed = structuredClone(plan);
	linuxInstall.row(changed, id).prep = 'true';
	assert.throws(() => sourcePrerequisites(workflow, changed, data), assert.AssertionError, id);
}
const check = pipeline.step(job, 'Verify source compiler and checkout');
const verification = pipeline.runOf(check).join('\n');
const checkoutAssertions = verification
	.split('\n')
	.filter((line) => /^test "\$\(git .+\)" = "\$GITHUB_SHA"$/.test(line));
assert.equal(checkoutAssertions.length, 1, 'the actual checkout SHA assertion is unique');
for (const [label, observed, gitStatus, expected] of [
	['matching checkout with foreign container ownership', 'a'.repeat(40), 0, 0],
	['wrong checkout SHA', 'b'.repeat(40), 0, 1],
	['Git observation refusal', 'a'.repeat(40), 128, 1]
]) {
	const result = run(`set -euo pipefail
GITHUB_WORKSPACE='/__w/model repository/model'
GITHUB_SHA=${quote('a'.repeat(40))}
git() {
 test "$#" -eq 4 && test "$1" = -c && test "$2" = "safe.directory=$GITHUB_WORKSPACE" && test "$3" = rev-parse && test "$4" = HEAD || return 128
 if [ ${gitStatus} -ne 0 ]; then return ${gitStatus}; fi
 printf '%s\\n' ${quote(observed)}
}
${checkoutAssertions[0]}`);
	assert.equal(result.status, expected, label + ': actual workflow assertion must retain refusal');
}
console.log('Actual CI Git/SHA controls: 3 passed; process seam is a model.');
const debianRow = rows.find((row) => row.id === 'archive-install-debian');
assert.ok(debianRow, 'the actual Debian container preparation is present');
const debianPrep = debianRow.prep;
for (const [label, packageStatus, materializeCa, expected] of [
	['HTTPS checkout prerequisites', 0, true, 0],
	['package success without CA capability', 0, false, 1],
	['package refusal before checkout', 7, true, 7]
]) {
	const result = run(`set -euo pipefail
git_ready=false
ca_ready=false
apt-get() {
 if [ "$1" = update ]; then return 0; fi
 test "$1" = install || return 90
 if [ ${packageStatus} -ne 0 ]; then return ${packageStatus}; fi
 for package in "$@"; do
  if [ "$package" = git ]; then git_ready=true; fi
  if [ "$package" = ca-certificates ] && ${materializeCa}; then ca_ready=true; fi
 done
}
${debianPrep}
$git_ready && $ca_ready`);
	assert.equal(result.status, expected, label + ': actual pre-checkout preparation must own CA');
}
console.log('Actual CI HTTPS prerequisite controls: 3 passed; package seam is a model.');
assert.match(verification, /git -c safe\.directory="\$GITHUB_WORKSPACE" rev-parse HEAD/);
assert.match(pipeline.runOf(check).join('\n'), /native_source_compile_probe/);
assert.ok(job.indexOf(check) < job.indexOf(pipeline.step(job, 'Create the installation user')));
assert.ok(
	readSpelled(repoAbs('tools.build', 'linux/build-linux-driver.sh')).includes(
		'"linux/install/native_source_build.sh"'
	)
);
const recipe = JSON.parse(fs.readFileSync(path.join(root, generator.SOURCE), 'utf8'));
const outputs = generator.render(recipe, (name) => readSpelled(path.join(root, name)));
for (const [file, output] of Object.entries(outputs))
	assert.equal(
		readSpelled(path.join(root, file)),
		output,
		'canonical generated output exact: ' + file
	);
console.log(
	'Canonical projections, source-only prerequisites and all five Git/CI caller controls: passed.'
);
