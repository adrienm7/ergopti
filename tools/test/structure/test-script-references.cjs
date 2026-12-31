// tools/test/structure/test-script-references.cjs

/**
 * ==============================================================================
 * MODULE: Climbs That Lead Nowhere
 * DESCRIPTION:
 * A script names a file of the repository by climbing from its own folder. This
 * check resolves each such path and refuses one that leads to nothing tracked.
 *
 * ROOT CAUSE GUARDED:
 * Many scripts run on one system only. When the build tools were sorted into
 * folders, the Windows build of the Lua host still went up one folder, and only a
 * real Windows runner said so (2026-12-31). The same reading found the field
 * report and the keyboard trace of Windows broken by older moves.
 *
 * FEATURES & RATIONALE:
 * 1. A path Git ignores is a file a build writes: it is right to be absent.
 * 2. A package file runs from the application's copy of it, which is read too.
 * 3. A JS check is not read: it runs on every push, so its own dead path is red.
 * 4. A script that runs from another place than the repository says so in
 *    ELSEWHERE. A line there that excuses nothing fails.
 *
 * USAGE: npm run test:script-references
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { spawnSync } = require('node:child_process');
const fs = require('node:fs');
const path = require('node:path');
const { mountFiles } = require('../../build/build-module-mounts.cjs');
const { gitPaths } = require('../../lib/host/git-paths.cjs');
const { climbedPaths } = require('../../lib/modules/script-references.cjs');
const repoPaths = require('../../lib/repo-paths.cjs');

const INSTALLED = 'it runs from the installed application, whose folders differ';
const PUBLISHED = 'it runs from the published package, whose folders differ';
const RETIRED = 'it was run once, on a folder that has gone since; kept until it is retired';

/** The scripts whose climb is not from their place in the repository, each with its reason. */
const ELSEWHERE = new Map([
	[repoPaths.rel('ergoptia.linux', 'install', 'standalone_launcher.sh'), INSTALLED],
	[repoPaths.rel('ergoptia.linux', 'install', 'start_at_login.sh'), INSTALLED],
	[repoPaths.rel('ergoptia.linux', 'uninstall.sh'), INSTALLED],
	[
		repoPaths.rel('ergoptia.macos', 'ai', 'engine', 'ensure-mtplx-deps.sh'),
		'it creates the Python environment it names'
	],
	[repoPaths.rel('format', 'src', 'node', 'index.js'), PUBLISHED],
	[repoPaths.rel('generator', 'src', 'node', 'index.js'), PUBLISHED],
	[repoPaths.rel('generator', 'src', 'linux', 'xkb_package', 'xkb_init.py'), PUBLISHED],
	[
		repoPaths.rel('tools.ci', 'release', 'windows-stable-signing.cjs'),
		'the release job fills the folder it names'
	],
	[
		repoPaths.rel('tools', 'dev', 'tests', 'script_loading_mutation_test.py'),
		'it asks for a script that does not exist, to read the refusal'
	],
	[
		repoPaths.rel(
			'tools',
			'diagnostics',
			'apple_shortcuts_installed_target',
			'test_collector_source_binding.py'
		),
		'the macOS job lays its folder out again, the dependencies beside it'
	],
	[
		repoPaths.rel('tools', 'diagnostics', 'macos_managed_ollama_serve_test.py'),
		'the line belongs to a program the test writes elsewhere'
	],
	[
		repoPaths.rel('tools', 'mutation', 'python_coverage.py'),
		'it writes the two folders it names in its own copy'
	],
	[repoPaths.rel('tools', 'locale', 'translate_radio_labels.ps1'), RETIRED],
	[repoPaths.rel('tools', 'locale', 'translate_welcome_keys.ps1'), RETIRED],
	[repoPaths.rel('tools', 'locale', 'update_locales_onboarding.ps1'), RETIRED],
	[repoPaths.rel('tools', 'locale', 'update_onboarding_style.ps1'), RETIRED]
]);

/** The reader, on made-up scripts two folders deep. */
function selfTest() {
	const cases = [
		['a.ps1', `& node (Join-Path (Split-Path $PSScriptRoot -Parent) 'x/a.cjs')`, 'kit/x/a.cjs'],
		[
			'a.ps1',
			`$Root = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent\n$A = Join-Path $Root 'b'`,
			'b'
		],
		['a.ps1', `Join-Path $PSScriptRoot "..\\..\\x\\a.txt"`, 'x/a.txt'],
		[
			'a.ps1',
			`$Root = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path\n$A = "$Root\\a.txt"`,
			'kit/a.txt'
		],
		['a.ps1', `[IO.Path]::GetFullPath([IO.Path]::Combine($PSScriptRoot, '..', 'a'))`, 'kit/a'],
		['a.sh', `. "$(dirname "\${BASH_SOURCE[0]}")/../a.sh"`, 'kit/a.sh'],
		['a.sh', `ROOT="$(cd "$(dirname "$0")/../.." && pwd -P)"\ncat "$ROOT/x/a.txt"`, 'x/a.txt'],
		['a.py', `ROOT = Path(__file__).resolve().parents[2]\nA = ROOT / "x" / "a.py"`, 'x/a.py'],
		['a.py', `A = os.path.join(os.path.dirname(os.path.dirname(__file__)), "a")`, 'kit/a'],
		['a.cjs', `const A = path.join(\n\t__dirname,\n\t'..',\n\t'x',\n\t'a.cjs'\n);`, 'kit/x/a.cjs'],
		['a.cjs', `const ROOT = path.resolve(__dirname, '../..');\nread(\`\${ROOT}/a\`)`, null]
	];
	for (const [name, text, end] of cases)
		assert.deepEqual(
			climbedPaths(`kit/deep/${name}`, text).filter((found) => found !== '.' && found !== 'kit'),
			end === null ? [] : [end],
			text
		);
	const silent = [
		['a.ps1', `Join-Path $PSScriptRoot 'beside.ps1'`],
		['a.ps1', `# Join-Path $PSScriptRoot '../gone'`],
		['a.ps1', `Join-Path $PSScriptRoot "..\\$Name"`],
		['a.sh', `cat <<'END'\n$(dirname "$0")/../gone\nEND\n`],
		['a.py', `"""Reads Path(__file__).parent.parent / "gone"."""`],
		['a.py', `find(Path(__file__).parent.parent) / "gone"`],
		['a.py', `R = Path(__file__).parents[1]\nR = other()\nA = R / "gone"`]
	];
	for (const [name, text] of silent)
		assert.ok(!climbedPaths(`kit/deep/${name}`, text).some((end) => end.includes('gone')), text);
	assert.deepEqual(
		climbedPaths('kit/a.sh', 'cd "$(dirname "$0")/../.."'),
		['..'],
		'above the root'
	);
}

/**
 * The paths Git ignores among some.
 * @param {string[]} paths Repository-relative paths, files or folders.
 * @returns {Set<string>}
 */
function ignored(paths) {
	// The dependencies may be a link in a worktree, which Git refuses to look behind.
	const asked = paths.filter((each) => !each.startsWith('..') && !each.startsWith('node_modules'));
	const run = spawnSync('git', ['check-ignore', '--no-index', '--stdin', '-z'], {
		cwd: repoPaths.REPO_ROOT,
		input: asked.flatMap((each) => [each, `${each}/`]).join('\0'),
		encoding: 'utf8'
	});
	if (run.error) throw run.error;
	assert.ok(run.status === 0 || run.status === 1, `git check-ignore failed: ${run.stderr}`);
	return new Set(run.stdout.split('\0').map((each) => each.replace(/\/$/, '')));
}

selfTest();
const files = gitPaths(repoPaths.REPO_ROOT, ['ls-files', '-z']);
const tracked = new Set(['.', ...files]);
for (const file of files)
	for (let dir = path.posix.dirname(file); !tracked.has(dir); dir = path.posix.dirname(dir))
		tracked.add(dir);
const copied = new Set(mountFiles().map(({ source }) => source));
const checks = `${repoPaths.rel('tools.test')}/`;
let resolved = 0;
const missing = [];
for (const file of files) {
	if (copied.has(file) || (file.startsWith(checks) && file.endsWith('js'))) continue;
	const full = path.join(repoPaths.REPO_ROOT, file);
	if (!fs.existsSync(full)) continue;
	for (const end of climbedPaths(file, fs.readFileSync(full, 'utf8'))) {
		resolved++;
		if (!tracked.has(end)) missing.push({ file, end });
	}
}
const built = ignored(missing.map(({ end }) => end));
const dead = missing.filter(({ end }) => !built.has(end) && !end.startsWith('node_modules'));
assert.deepEqual(
	dead.filter(({ file }) => !ELSEWHERE.has(file)).map(({ file, end }) => `${file} names ${end}`),
	[],
	'a script climbs to a path the repository does not hold; ask the path of repo-paths instead'
);
assert.deepEqual(
	[...ELSEWHERE.keys()].filter((name) => !dead.some(({ file }) => file === name)),
	[],
	'an excused script climbs to nothing missing any more: remove its line'
);
assert.ok(resolved > 1000, `only ${resolved} climbed paths were found: the reader no longer reads`);
console.log(
	`[OK] ${resolved} path(s) taken from a script's own place exist, ${ELSEWHERE.size} excused.`
);
