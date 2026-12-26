// tools/test/test-windows-app-identity.cjs

/**
 * ==============================================================================
 * MODULE: Windows Application Identity Wiring Gate
 * DESCRIPTION:
 * Holds the Windows entry to the order platform/system/app_identity.ahk needs:
 * the process takes the application's AppUserModelID before it can show a
 * window or a notification, and the boot registers that ID's name and icon
 * before the tray icon appears, logging a failure instead of hiding it.
 *
 * WHY:
 * A notification of the driver showed « AutoHotkey 64-bit » and the AutoHotkey
 * icon (aumid-2026-12-21): Windows names a notification after the process's
 * explicit AppUserModelID when it has a registered name, else after the
 * executable, and the driver set none. The behaviour of the module is tested
 * by tests/unit/platform/system/test_app_identity.ahk; this gate pins where the
 * entry calls it, which the headless AHK suite (it never loads the entry)
 * cannot see.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');

const paths = require('#paths');
const { app } = require('../lib/product/identifiers.cjs');

const ENTRY = paths.abs('ergoptia.windows', app.ahk);
const BOOT = paths.abs('ergoptia.windows', 'core', 'lifecycle', 'engine', 'boot.ahk');
const MODULE = paths.abs('ergoptia.windows', 'platform', 'system', 'app_identity.ahk');
const RUNNER = paths.abs('ergoptia.windows', 'tests', 'run_all.ahk');

/** The code of an AutoHotkey file, its full-line comments blanked. */
function code(file) {
	return fs
		.readFileSync(file, 'utf8')
		.split('\n')
		.map((line) => (/^\s*;/.test(line) ? '' : line))
		.join('\n');
}

/** The offset of the only match of a pattern, failing on none or several. */
function only(text, pattern, what) {
	const matches = [...text.matchAll(new RegExp(pattern.source, 'gm'))];
	assert.equal(matches.length, 1, `${what}: expected exactly one, found ${matches.length}`);
	return matches[0].index;
}

const entry = code(ENTRY);
const setProcess = only(
	entry,
	/^try AppIdentity_SetProcess\(AppIdentity_Id\(\)\)$/,
	'the entry sets the process identity'
);
for (const [pattern, what] of [
	[
		/^#Include core\/lifecycle\/engine\/reload\/single_instance_gate\.ahk$/,
		'the single-owner gate'
	],
	[/^Bundle_Init\(\)$/, 'the bundle extraction, which pumps messages'],
	[/^#Include core\/lifecycle\/engine\/boot\.ahk$/, 'the boot, which shows the tray icon']
])
	assert.ok(setProcess < only(entry, pattern, what), `the process identity is set before ${what}`);
assert.match(
	entry.slice(setProcess, setProcess + 200),
	/^catch as _AppIdentityErr\n\t_AppIdentityProcessError := _AppIdentityErr\.Message$/m,
	'a refused process identity is kept for the boot to log, never dropped'
);
only(entry, /^#Include platform\/system\/app_identity\.ahk$/, 'the entry includes the module');

const boot = code(BOOT);
const trayIcon = only(
	boot,
	/^TrayApplyStateIcon\(false, IconPath\)$/,
	'the boot shows the tray icon'
);
const register = only(
	boot,
	/^\t\tif AppIdentity_RegisterDriver\(IconPath\)$/,
	'the boot registers the identity'
);
assert.ok(
	only(boot, /^global IconPath := /, 'the tray logo') < register,
	'the logo exists before the registration'
);
assert.ok(
	register - trayIcon < 1200,
	'the registration follows the tray icon, before any module can notify'
);
const tail = boot.slice(trayIcon, register + 600);
assert.match(
	tail,
	/LoggerError\("Boot", "The application identity of this process was refused/,
	'a refused process identity is logged'
);
assert.match(
	tail,
	/catch as _AppIdentityErr \{\n\t\tLoggerError\("Boot", "The application identity could not be registered/,
	'a refused registration is logged'
);
assert.match(
	tail,
	/if \(_DriverStartupSmokeDir != ""\)\n(?:\t[^\n]*\n)+else\n\tReloadTakeOver_Own\(_DriverRegisterIdentity\)\n/,
	"an isolated profile leaves the user's registry alone"
);

const module_ = code(MODULE);
assert.match(
	module_,
	/^global APP_IDENTITY_REGISTRY_ROOT := "HKCU\\Software\\Classes\\AppUserModelId"$/m
);
assert.match(
	module_,
	/DllCall\("shell32\\SetCurrentProcessExplicitAppUserModelID", "WStr", Id, "Int"\)/
);
assert.match(
	module_,
	/return Identifiers\.BundleIds\.LAUNCHER/,
	'one reverse-DNS identity, from identifiers.json'
);

const runner = code(RUNNER);
only(
	runner,
	/^#Include \.\.\/platform\/system\/app_identity\.ahk$/,
	'the AHK suite loads the module'
);
only(
	runner,
	/^#Include unit\/platform\/system\/test_app_identity\.ahk$/,
	'the AHK suite runs its tests'
);

console.log(
	'[OK] Windows application identity: set before any window, registered before any notification.'
);
