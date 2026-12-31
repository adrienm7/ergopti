// tools/test/test-structure-tool-lua-roots.cjs

/**
 * ==============================================================================
 * MODULE: Structure Plan Lua Roots Of A Tool
 * DESCRIPTION:
 * A Lua tool outside the trees runs on the package.path its caller sets.
 * {tools}/diagnostics/macos/hammerspoon/hs_karabiner_config_native.lua names no driver, so the
 * plan read its requires against the shared tree only and left
 * require("adapters.json_codec") behind when S04 moved the macOS adapters;
 * the macOS Karabiner config fixture then failed to load the tool. A tool
 * that requires a module only one driver has now loads that driver's names.
 * ==============================================================================
 */

'use strict';

const { expand: repoPath, abs: repoAbs } = require('#paths');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const Plan = require('../audit/structure/plan.cjs');
const Apply = require('../audit/structure/apply-step.cjs');
const { parts } = require('./lib/path_spellings.cjs');

const FILE = repoPath('{tools}/diagnostics/zz_probe_tool.lua');
const MAP = new Map([
	['macos/adapters/json_codec.lua', 'macos/core/fs/adapters/json_codec.lua'],
	['macos/adapters/file_system.lua', 'macos/core/fs/adapters/file_system.lua'],
	['linux/adapters/file_system.lua', 'linux/core/fs/adapters/file_system.lua'],
	['linux/adapters/clipboard.lua', 'linux/core/ui/adapters/clipboard.lua']
]);

/** Scans `text` as the probe tool under MAP and applies its rows. */
function rewrite(text) {
	const rows = Plan.scanFile(FILE, text, Plan.referenceContext(MAP));
	return Apply.rewriteText(text, rows, new Map(), FILE);
}

function run() {
	// adapters.json_codec exists in macOS only: the tool runs there, and its
	// file_system is macOS's too.
	const out = rewrite(
		'local Codec = require("adapters.json_codec")\nlocal FS = require("adapters.file_system")\n'
	);
	assert.ok(out.includes('require("core.fs.adapters.json_codec")'), out);
	assert.ok(out.includes('require("core.fs.adapters.file_system")'), out);

	// A module both drivers have proves no driver: the tool keeps its names.
	const both = 'local FS = require("adapters.file_system")\n';
	assert.equal(rewrite(both), both);
	// A JavaScript test that runs Lua with its working directory joined as
	// path.join(root, 'macos'): that piece names the driver its chunk loads.
	const JS = repoPath('{tools.test}/zz_probe_runner.cjs');
	const js =
		"const cwd = path.join(root, 'macos');\n" +
		'const chunk = "package.loaded[\'adapters.file_system\'].read = nil";\n';
	const jsMap = new Map([
		['macos/adapters/file_system.lua', 'macos/core/fs/adapters/file_system.lua'],
		['linux/adapters/file_system.lua', 'linux/system/adapters/file_system.lua']
	]);
	const jsRows = Plan.scanFile(JS, js, Plan.referenceContext(jsMap));
	const jsOut = Apply.rewriteText(js, jsRows, new Map(), JS);
	assert.ok(jsOut.includes("package.loaded['core.fs.adapters.file_system']"), jsOut);

	// A tool on one driver's files names them under its root: the exemption
	// list of the Linux shared-path guard ('infra/paths.lua') kept its old
	// entry after S04 moved the resolver, and the guard flagged the resolver.
	// The driver-relative reading checks the file exists today: once its step
	// has landed, the case is gone.
	if (fs.existsSync(repoAbs('ergoptia.linux', 'infra/paths.lua'))) {
		const GUARD = repoPath('{tools.test}/zz_probe_guard.cjs');
		const guard =
			`const DRIVER = path.join(ROOT, ${parts('{ergoptia.linux}')});\n` +
			"const EXEMPT = new Set(['infra/paths.lua', 'ui/webkit_host.lua']);\n";
		const guardMap = new Map([
			['linux/infra/paths.lua', 'linux/core/fs/engine/paths.lua'],
			['linux/ui/webkit_host.lua', 'linux/ui/webkit_host.lua']
		]);
		const guardRows = Plan.scanFile(GUARD, guard, Plan.referenceContext(guardMap));
		const guardOut = Apply.rewriteText(guard, guardRows, new Map(), GUARD);
		assert.ok(
			guardOut.includes("new Set(['core/fs/engine/paths.lua', 'ui/webkit_host.lua'])"),
			guardOut
		);
	}

	// A driver module escaped in a tool's regular expression: the config
	// surface ratchet's /require\("adapters\.file_system"\)/ kept its name
	// after S04, and the ratchet lost the secondary owner it checks.
	const RX = repoPath('{tools.test}/zz_probe_ratchet.cjs');
	const rx =
		"const src = read(path.join(DRIVERS_DIR, 'macos', 'x.lua'));\n" +
		'const ok = /require\\("adapters\\.file_system"\\)/.test(src);\n';
	const rxRows = Plan.scanFile(RX, rx, Plan.referenceContext(jsMap));
	const rxOut = Apply.rewriteText(rx, rxRows, new Map(), RX);
	assert.ok(rxOut.includes('/require\\("core\\.fs\\.adapters\\.file_system"\\)/'), rxOut);

	// path.join(DRIVERS, drv.name, 'infra', 'paths.lua'): literal pieces after
	// the driver as a variable. They name the file under each driver that has
	// one there; the shared-root resolver test lost both resolvers after S04.
	const REPO = require('#paths').REPO_ROOT;
	if (fs.existsSync(path.join(REPO, repoPath('{ergoptia.linux}/infra/paths.lua')))) {
		const { map } = Plan.moveMap();
		const step = Plan.steps(map).find((s) => s.moves.some(([o]) => o === 'linux/infra/paths.lua'));
		const stepMap = new Map(
			[...map].map(([o, t]) => [o, step.moves.some(([so]) => so === o) ? t : o])
		);
		const fresh = map.get('linux/infra/paths.lua').slice('linux/'.length);
		const VAR = repoPath('{tools.test}/zz_probe_resolvers.cjs');
		const join = "const resolver = path.join(DRIVERS, drv.name, 'infra', 'paths.lua');\n";
		const varRows = Plan.scanFile(VAR, join, Plan.referenceContext(stepMap));
		const varOut = Apply.rewriteText(join, varRows, new Map(), VAR);
		const pieces = fresh
			.split('/')
			.map((p) => `'${p}'`)
			.join(', ');
		assert.ok(varOut.includes(`path.join(DRIVERS, drv.name, ${pieces})`), varOut);
	}

	// A quoted Lua line that reads a module through a package.loaded alias,
	// rawget(separator_modules, "infra.i18n"): the Linux menu parts check and
	// its caption counterexamples kept the old key after S05.
	const RAW = repoPath('{tools.test}/zz_probe_linux_menu.cjs');
	const raw = 'const LINE = \'local x = rawget(separator_modules, "infra.i18n")\';\n';
	const rawMap = new Map([['linux/infra/i18n.lua', 'linux/core/i18n/engine/i18n.lua']]);
	const rawRows = Plan.scanFile(RAW, raw, Plan.referenceContext(rawMap));
	const rawOut = Apply.rewriteText(raw, rawRows, new Map(), RAW);
	assert.ok(rawOut.includes('rawget(separator_modules, "core.i18n.engine.i18n")'), rawOut);

	// A stub stored under a module only one driver has names that driver,
	// though the tool's path names another: the histogram harness stubs the
	// macOS logger as package.loaded['infra.logger'] beside a linux/ path.
	if (fs.existsSync(repoAbs('ergoptia.macos', 'infra/logger.lua'))) {
		const STUB = repoPath('{tools.test}/zz_probe_stub.lua');
		const stub =
			repoPath("package.path = root .. '/{ergoptia.linux}/?.lua;' .. package.path\n") +
			"package.loaded['infra.logger'] = logger\n";
		const stubMap = new Map([['macos/infra/logger.lua', 'macos/core/logger/engine/logger.lua']]);
		const stubRows = Plan.scanFile(STUB, stub, Plan.referenceContext(stubMap));
		const stubOut = Apply.rewriteText(stub, stubRows, new Map(), STUB);
		assert.ok(stubOut.includes("package.loaded['core.logger.engine.logger'] = logger"), stubOut);
	}

	// The feature requirements' content patterns name a driver's module,
	// regex-escaped, under that driver's detection section. A probe path:
	// the real file also carries listed edits (edits.cjs) the probe text lacks.
	const REQ = repoPath('{ergoptia.shared}/zz_probe/features/requirements.toml');
	const req =
		"[detection.linux.uinput]\ncontent = ['/dev/uinput', '\"adapters\\.uinput_writer\"']\n" +
		'[detection.macos.zz]\ncontent = [\'"adapters\\.uinput_writer"\']\n';
	const reqMap = new Map([
		['linux/adapters/uinput_writer.lua', 'linux/platform/input/uinput_writer.lua']
	]);
	// Spelled under two drivers' sections, the token is refused, not guessed.
	const reqRows = Plan.scanFile(REQ, req, Plan.referenceContext(reqMap));
	assert.ok(
		reqRows.some((r) => Plan.REFUSED_KINDS.has(r.kind)),
		JSON.stringify(reqRows)
	);
	const one = req.slice(0, req.indexOf('[detection.macos'));
	const oneRows = Plan.scanFile(REQ, one, Plan.referenceContext(reqMap));
	const oneOut = Apply.rewriteText(one, oneRows, new Map(), REQ);
	assert.ok(oneOut.includes('\'"platform\\.input\\.uinput_writer"\']'), oneOut);

	console.log('[OK] a Lua tool that requires a module only one driver has loads that driver.');
}

run();
