// tools/test/test-doctor.cjs

/**
 * ==============================================================================
 * MODULE: Host Doctor Gate
 * DESCRIPTION:
 * `npm run doctor` (doctor.cjs) must find every problem a host can
 * have and stay silent on a ready one; mise.toml must pin Lua and LuaJIT and
 * leave Node and Python to their single pins (.node-version, .python-version),
 * which it reads as idiomatic version files.
 * diagnose() is pure, so each rule is proven on planted facts on every OS.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const doctor = require('../dev/doctor.cjs');
const repoPaths = require('../lib/repo-paths.cjs');

const ROOT = repoPaths.REPO_ROOT;
const mise = fs.readFileSync(path.join(ROOT, 'mise.toml'), 'utf8');
const tools = doctor.parseMiseTools(mise);
assert.deepEqual(
	Object.keys(tools).sort(),
	['lua', 'luajit'],
	'mise.toml pins Lua and LuaJIT only'
);
assert.match(mise, /^idiomatic_version_file_enable_tools = \["node", "python"\]$/m);
assert.throws(() => doctor.parseMiseTools('[tools]\nlua 5.4\n'), /unreadable tools line/);

const ready = {
	host: {
		nodeVersion: '22.22.2',
		pinnedNode: '22.22.2',
		platform: 'linux',
		uid: 1000,
		accountVariables: [],
		luaVersionText: 'Lua 5.4.6  Copyright (C) 1994-2023 Lua.org, PUC-Rio',
		pwshVersionText: '7.4.6'
	},
	mise: { lua: '5.4', luajit: '2.1' },
	pythonPin: '3.13',
	versions: { lua: '5.4.6', luajit: '2.1.1703358377', python: '3.13.1' },
	storeStub: null,
	missing: [],
	wine: null,
	hooksPath: '.husky',
	dependencies: true
};
assert.deepEqual(doctor.diagnose(ready), []);
const problems = (change) => doctor.diagnose({ ...ready, ...change }).join('\n');
assert.match(
	problems({ host: { ...ready.host, nodeVersion: '24.0.0' } }),
	/\.node-version pins 22\.22\.2/
);
assert.match(problems({ host: { ...ready.host, uid: 0 } }), /run as a normal user/);
assert.match(
	problems({ versions: { ...ready.versions, luajit: null } }),
	/luajit is not installed/
);
assert.match(
	problems({ versions: { ...ready.versions, lua: '5.1.5' } }),
	/lua 5\.1\.5 runs, mise\.toml pins 5\.4/
);
assert.match(
	problems({ versions: { ...ready.versions, python: '3.11.2' } }),
	/\.python-version pins 3\.13/
);
assert.match(
	problems({ storeStub: 'C:\\Users\\x\\AppData\\Local\\Microsoft\\WindowsApps\\python3.exe' }),
	/Microsoft Store stub/
);
assert.match(
	problems({ missing: [{ name: 'symlink', why: 'no symlink rights' }] }),
	/symlink: no symlink rights/
);
assert.match(
	problems({ wine: 'Wine is not installed; install it with: x' }),
	/Windows suite is deferred on this host: Wine is not installed; install it/
);
assert.match(problems({ hooksPath: null }), /npx husky install/);
// The doctor names what the checks of its own platform declare, and nothing else.
assert.ok(doctor.checkPrerequisites('linux').includes('dpkg-deb'));
assert.ok(!doctor.checkPrerequisites('win32').includes('dpkg-deb'));
assert.ok(doctor.checkPrerequisites('win32').includes('lua'));
assert.match(problems({ dependencies: false }), /npm ci/);
// The Windows driver runs no Lua: a Windows probe has no Lua versions to judge.
const { lua, luajit, ...windowsVersions } = ready.versions;
assert.ok(lua && luajit);
assert.deepEqual(
	doctor.diagnose({
		...ready,
		host: { ...ready.host, platform: 'win32' },
		versions: windowsVersions
	}),
	[]
);
assert.ok(
	doctor.STORE_STUB.test('C:\\Users\\x\\AppData\\Local\\Microsoft\\WindowsApps\\python3.exe')
);
assert.ok(!doctor.STORE_STUB.test('C:\\Python313\\python3.exe'));
console.log('doctor: ok (every host rule proven on planted facts, mise.toml pins Lua and LuaJIT)');
