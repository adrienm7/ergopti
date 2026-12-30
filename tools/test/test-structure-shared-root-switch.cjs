// tools/test/test-structure-shared-root-switch.cjs

/**
 * ==============================================================================
 * MODULE: Structure Plan Shared Lua Root Switch
 * DESCRIPTION:
 * The structure plan moves every shared Lua module out of common/lua into
 * common/<feature>/engine/, and the shared Lua root becomes common itself.
 * The first real application of S01 moved the files but left 349 references
 * to the old root: the LUA_PATH lines of ci-linux.yml, both runners'
 * `drivers_root .. "/common/lua"`, the bytecode package's
 * `shared .. "/lua/"`, the installers' SHARED_LUA, and three generated data
 * modules that no rule gave a home. The Linux runner died on its first
 * require. The step that empties common/lua now carries the switch: every
 * spelling of the old root is rewritten in the same commit, and the plan
 * refuses a map that leaves a file under common/lua.
 * The collector {tools}/dev/field-report/machine/linux-field-run.sh still added "$shared/lua/?.lua"
 * after S01 landed, so its Lua probes died on their first shared require: a
 * bare shell variable is a spelling too, and once common/lua is gone no
 * tracked source may spell it.
 * ==============================================================================
 */

'use strict';

const { expand: repoPath } = require('#paths');
const { matching } = require('../lib/path_pattern.cjs');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { execFileSync } = require('node:child_process');
const Plan = require('../audit/structure/plan.cjs');
const Apply = require('../audit/structure/apply-step.cjs');

function run() {
	const cases = [
		[
			'local shared_lua = drivers_root .. "/common/lua"',
			'local shared_lua = drivers_root .. "/common"'
		],
		[
			"LUA_PATH: './?.lua;../common/lua/?.lua;../common/lua/?/init.lua;;'",
			"LUA_PATH: './?.lua;../common/?.lua;../common/?/init.lua;;'"
		],
		['SHARED_LUA="$DRIVER_ROOT/common/lua"', 'SHARED_LUA="$DRIVER_ROOT/common"'],
		['local common = logger_shared_root .. "/lua"', 'local common = logger_shared_root'],
		[
			'package.path = shared .. "/lua/?.lua;" .. SHARED .. "lua/?/init.lua;"',
			'package.path = shared .. "/?.lua;" .. SHARED .. "?/init.lua;"'
		],
		['return shared and shared .. "/lua/" or nil', 'return shared and shared .. "/" or nil'],
		['(shared / "lua").mkdir()', '(shared).mkdir()'],
		["[SHARED_ROOT + '/lua', DRIVER_ROOT]", '[SHARED_ROOT, DRIVER_ROOT]'],
		['`${macos}/?.lua;${shared}/lua/?.lua;`', '`${macos}/?.lua;${shared}/?.lua;`'],
		[
			'"LUA_PATH": f"{DRIVER}/?.lua;{SHARED}/lua/?.lua;{SHARED}/lua/?/init.lua;;",',
			'"LUA_PATH": f"{DRIVER}/?.lua;{SHARED}/?.lua;{SHARED}/?/init.lua;;",'
		],
		// A bare shell variable ({tools}/dev/field-report/machine/linux-field-run.sh, linux/install.sh).
		[
			'LUA_PATH="$driver/?.lua;$shared/lua/?.lua;$shared/lua/?/init.lua;;" luajit -e',
			'LUA_PATH="$driver/?.lua;$shared/?.lua;$shared/?/init.lua;;" luajit -e'
		],
		[
			'export ERGOPTI_LITERAL_SHARED_ROOT="$SRC_SHARED/lua" ;;',
			'export ERGOPTI_LITERAL_SHARED_ROOT="$SRC_SHARED" ;;'
		],
		['local root = Paths.shared("lua")', 'local root = Paths.shared_root()'],
		['package.path = arg[1] .. "/lua/?.lua;" .. p', 'package.path = arg[1] .. "/?.lua;" .. p'],
		["read(shared('lua', page.Lua.modulePath(name)))", 'read(shared(page.Lua.modulePath(name)))'],
		["local shared_lua = 'common' .. sep .. 'lua'", "local shared_lua = 'common'"],
		// The shared test folder as a whole is now the shared test tree.
		['{ driver .. "/common/lua/test/" }', '{ driver .. "/common/tests/" }']
	];
	for (const [before, after] of cases)
		assert.equal(Plan.sharedRootRewrite(before), after, `the switch rewrites: ${before}`);
	// Names that only start like the root are not the root.
	for (const keep of [
		'x/common/lua_extra',
		'y/common/lua.md',
		'my_shared/lua',
		'shared .. "/luac"',
		"SHARED_ROOT + '/lua_extra'",
		'`${shared}/luac`',
		'f"{SHARED}/luac"',
		'"$shared/luac"',
		'"$SHARED_ROOT/lua_extra"'
	])
		assert.equal(Plan.sharedRootRewrite(keep), keep, `not the root: ${keep}`);

	// The step that empties common/lua carries the switch; no other does.
	const empties = new Map([
		['common/lua/json.lua', 'common/core/text/engine/json.lua'],
		['linux/infra/x.lua', 'linux/infra/x.lua']
	]);
	assert.equal(Plan.switchesSharedRoot(empties), true);
	assert.equal(
		Plan.switchesSharedRoot(new Map([['linux/infra/x.lua', 'linux/core/x.lua']])),
		false,
		'a step that moves no shared file does not switch the root'
	);
	assert.equal(
		Plan.switchesSharedRoot(new Map([...empties, ['common/lua/left.lua', 'common/lua/left.lua']])),
		false,
		'a step that leaves a shared file behind cannot switch the root'
	);

	// A map that leaves a file under common/lua is refused, not half applied.
	assert.throws(
		() => Plan.moveMap(['common/lua/zz_a.lua', 'common/lua/zz_b.lua', 'common/lua/zz_c.lua']),
		/stay under common\/lua\//
	);
	// The three generated data modules S01 left behind have a home.
	const { map } = Plan.moveMap([
		'common/lua/secure_apps.lua',
		'common/lua/secure_apps_data.lua',
		'common/lua/linux_app_identities_data.lua',
		'common/lua/app_parameter.lua'
	]);
	for (const [old, target] of map)
		assert.ok(target && !target.startsWith('common/lua/'), `${old} leaves common/lua`);

	// The applier rewrites a file's paths first and switches the root last.
	const text = repoPath('p = "{ergoptia.shared}/lua/json.lua"; q = root .. "/common/lua/?.lua"');
	const out = Apply.rewriteText(
		text,
		[
			{ kind: 'shared-root', old: 'common/lua', new: 'common' },
			{
				kind: 'path',
				old: repoPath('{ergoptia.shared}/lua/json.lua'),
				new: repoPath('{ergoptia.shared}/core/text/engine/json.lua'),
				file: repoPath('{ergoptia.linux}/x.lua'),
				resolution: {
					form: 'repo',
					lead: '',
					newRepo: repoPath('{ergoptia.shared}/core/text/engine/json.lua')
				}
			}
		],
		new Map(),
		repoPath('{ergoptia.linux}/x.lua')
	);
	assert.equal(
		out,
		repoPath('p = "{ergoptia.shared}/core/text/engine/json.lua"; q = root .. "/common/?.lua"')
	);
	// shared('lua', name) is a join onto the old root, not a split folder: the
	// switch drops the piece, and the step is not refused for it.
	const root = repoPath('{ergoptia.shared}/lua');
	const had = Plan.EXISTING.has(root);
	Plan.EXISTING.add(root);
	try {
		const ctx = Plan.referenceContext(empties);
		const line = "const src = read(shared('lua', page.Lua.modulePath(name)));\n";
		const rows = Plan.scanFile(repoPath('{tools.test}/z.cjs'), line, ctx);
		assert.deepEqual(
			rows.map((r) => r.kind),
			['shared-root'],
			'a join onto the old root leaves the respelling to the switch'
		);
		assert.equal(
			Apply.rewriteText(line, rows, new Map(), repoPath('{tools.test}/z.cjs')),
			'const src = read(shared(page.Lua.modulePath(name)));\n'
		);
	} finally {
		if (!had) Plan.EXISTING.delete(root);
	}
	leftoverRootSpellings();
	console.log(
		'[OK] the step that empties common/lua switches every spelling of the shared Lua root.'
	);
}

/**
 * Once no tracked file is left under common/lua, no source spells that root.
 * Records (docs, data tables, a published release's layout), comments and the
 * structure tooling with its tests, which name the old root on purpose, are
 * not sources.
 */
function leftoverRootSpellings() {
	const repo = path.resolve(__dirname, '../..');
	const tracked = execFileSync('git', ['ls-files', '-z'], { cwd: repo, maxBuffer: 1 << 30 })
		.toString()
		.split('\0')
		.filter(Boolean);
	if (tracked.some((f) => f.startsWith(repoPath('{ergoptia.shared}/lua/')))) return;
	const leftovers = [];
	for (const file of tracked) {
		if (matching`^(docs|{tools}/audit/structure)/`.test(file)) continue;
		if (
			/\/(test-structure-[\w-]+\.cjs|structure-[\w-]+\.test\.js)$/.test(file) ||
			/\.(md|json|tsv)$/.test(file)
		)
			continue;
		if (Plan.neverRewritten(file)) continue;
		const text = fs.readFileSync(path.join(repo, file), 'utf8');
		if (text.includes('\0')) continue;
		text.split('\n').forEach((line, i) => {
			if (/^\s*(?:\/\/|\/?\*|#|--|;)/.test(line)) return;
			if (Plan.sharedRootRewrite(line) !== line) leftovers.push(`${file}:${i + 1}`);
		});
	}
	assert.deepEqual(leftovers, [], 'a source still spells the retired common/lua root');
}

run();
