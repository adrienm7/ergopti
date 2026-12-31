// tools/codegen/app/codegen-identifiers.cjs

/**
 * ==============================================================================
 * MODULE: Identifiers and Hosts Codegen
 * DESCRIPTION:
 * Emits common/core/text/_generated/identifiers.lua, the shell, Python, Swift, AutoHotkey and
 * browser counterparts from common/core/text/data/identifiers.json: the
 * ErgoptiPlus file and bundle names, the bundle ids, the service labels and the
 * external hosts (GitHub, Ollama, Hugging Face) that the macOS and Linux Lua
 * drivers used to spell in dozens of files, and the field report names the
 * macOS, Linux and Windows collectors share ({tools}/dev/field-report/collect-*-field-report).
 * It also projects the product names a user text spells through a {@name}
 * placeholder (manifest/products.json `text_placeholders`), with the fill
 * helper the shell readers of a locale value call.
 *
 * WHY THIS EXISTS:
 * The parity audit (K4, K9) counted the `Ergoptia.app` name 459 times, the
 * launcher bundle id 49 times and the Hugging Face host 388 times. A rename or
 * a mirror switch had no single place to start from. The generated file is
 * committed so no driver parses JSON for a constant.
 *
 * USAGE:  node <this file>
 * ==============================================================================
 */

'use strict';

const fs = require('fs');
const path = require('path');
const products = require('../../lib/product/products.cjs');
const { appPath } = require('../../lib/paths.cjs');

const repoPaths = require('../../lib/repo-paths.cjs');

const ROOT = repoPaths.REPO_ROOT;
const SOURCE = appPath('common/core/text/data/identifiers.json');
const OUTPUT = appPath('common/core/text/_generated/identifiers.lua');
const OUTPUT_JS = appPath('common/ui/_generated/identifiers.js');
const OUTPUT_SH = appPath('common/core/text/_generated/identifiers.sh');
const OUTPUT_PY = appPath('common/core/text/_generated/identifiers.py');
const OUTPUT_AHK = appPath('windows/_generated/identifiers.ahk');
const OUTPUT_SWIFT = appPath(
	'macos/launcher/Sources/ErgoptiPlus/_generated/Identifiers.generated.swift'
);

const GROUPS = [
	'app',
	'bundle_ids',
	'signing_ids',
	'service_labels',
	'hosts',
	'dev_source',
	// config-key-literal-ok: an identifier group, named like the menu row
	'field_report',
	'bytecode_package',
	'macos_notifications',
	'macos_former',
	'macos_host',
	'linux_stage',
	'linux_archive',
	'hotstring_template',
	'emoji_picker',
	'hotstring_import',
	'clipboard_history',
	'linux_launchers',
	'linux_desktop',
	'linux_host_environment',
	'linux_input',
	'locales',
	'windows_vendor'
];
// Groups only the Lua drivers read stay out of the shell, Python, JS, Swift and
// AutoHotkey projections: the bytecode package is the LuaJIT daemon's alone, and
// so is the name its atomic-write stages carry (linux/core/lifecycle/engine/stage_owner.lua). The
// catalogue shown for a system language without one also reaches AutoHotkey.
// The Linux desktop names (the app's GNOME Shell extension's D-Bus switch, the
// Compose state file the user installer writes, the Wayland protocols of the
// COSMIC focus worker, the environment variables of the dialog host's test
// guard) are the Linux daemon's: its Python installer and the extension pin the
// same values in their tests. The launcher's record of the host environment is
// read by the Linux daemon (core/process/adapters/host_environment.lua) and written by
// {tools.build}/linux/templates/linux-portable-runtime-env.sh, where they are the names of
// shell variables it assigns and expands, not values it could read from a
// variable: test-linux-appimage-portability.cjs pins the template's names to this file. The uinput device names are the Linux daemon's alone. The launchers the Linux packages and the Flatpak
// install are the daemon's restart targets; tests/unit/updater/engine/install/
// test_install_origin.lua holds the packagers to the same paths. The hotstring
// template names (its counters file and its clipboard borrower family) are
// read by the three template executors (AutoHotkey reads them too, below), and
// the emoji picker's state file by its three hosts.
const LUA_ONLY_GROUPS = new Set([
	'bytecode_package',
	'linux_stage',
	'linux_archive',
	'hotstring_template',
	'emoji_picker',
	'hotstring_import',
	'clipboard_history',
	'linux_launchers',
	'linux_desktop',
	'linux_host_environment',
	'linux_input',
	'locales'
]);
// Groups the macOS launcher and its Lua runtime share reach Lua and Swift only:
// the launcher's quit request to its embedded runtime (MLC-002), and the names
// the builds before the Ergoptia rename (v1.2.0) installed, which the first
// start renames and the first runtime install retires, and the macOS host
// names: the Dock's bundle id, the quarantine attribute both strip or read, and
// the variable the launcher exports to announce a leftover copy.
const MACOS_ONLY_GROUPS = new Set(['macos_notifications', 'macos_former', 'macos_host']);
// The files the Windows build puts in windows/vendor and the AutoHotkey driver
// runs from there (the layout editor's Lua export host) reach AutoHotkey only;
// Node tools read this file directly.
const WINDOWS_ONLY_GROUPS = new Set(['windows_vendor']);
const PROJECTED_GROUPS = GROUPS.filter(
	(group) =>
		!LUA_ONLY_GROUPS.has(group) && !MACOS_ONLY_GROUPS.has(group) && !WINDOWS_ONLY_GROUPS.has(group)
);
const LUA_GROUPS = GROUPS.filter((group) => !WINDOWS_ONLY_GROUPS.has(group));
const SWIFT_GROUPS = GROUPS.filter(
	(group) => !LUA_ONLY_GROUPS.has(group) && !WINDOWS_ONLY_GROUPS.has(group)
);
// The system-language fallback reaches AutoHotkey too: Windows falls back to the
// same catalogue as the Lua drivers (core/i18n/engine/i18n.ahk _I18nDetectSystemLocale, I18W-001),
// the Windows template executor reads the counters file name, the emoji picker
// its state file name, and the import from
// other applications its pending request and its catalogue.
const AHK_GROUPS = [
	...PROJECTED_GROUPS,
	'hotstring_template',
	'emoji_picker',
	'hotstring_import',
	'clipboard_history',
	'locales',
	...WINDOWS_ONLY_GROUPS
];
const VALUE_SHAPE = /^[A-Za-z0-9][A-Za-z0-9._-]*$/;
// The field report names are repository paths and a branch prefix: slash-
// separated plain segments, with an optional final slash for a prefix.
const PATH_SHAPE = /^[A-Za-z0-9][A-Za-z0-9._-]*(?:\/[A-Za-z0-9._-]+)*\/?$/;
// The bytecode package's file names, wire markers and the compiler's root-relative
// path (linux/core/lifecycle/engine/bytecode_package.lua, updater/engine/installer.lua).
// The Linux desktop names add a D-Bus object path, a dot file name and a GNOME
// Shell extension UUID (<name>@<domain>, as its metadata.json spells it).
const LINUX_DESKTOP_SHAPE =
	/^(?:(?:\/[A-Za-z0-9_]+)+|\.?[A-Za-z0-9][A-Za-z0-9._-]*|[A-Za-z0-9][A-Za-z0-9._-]*@[A-Za-z0-9][A-Za-z0-9.-]*)$/;
// A uinput device name is free text the kernel reports (struct uinput_setup.name,
// at most 79 bytes before its terminating NUL): words separated by single spaces.
const LINUX_INPUT_SHAPE = /^(?=.{1,79}$)[A-Za-z0-9]+(?: [A-Za-z0-9]+)*$/;
// The product name the user reads (app.display_name) carries a plus sign.
const APP_SHAPE = /^[A-Za-z0-9][A-Za-z0-9._+-]*$/;
// The Linux launchers are absolute paths of plain segments.
const ABSOLUTE_PATH_SHAPE = /^(?:\/[A-Za-z0-9._-]+)+$/;
const GROUP_SHAPE = {
	app: APP_SHAPE,
	field_report: PATH_SHAPE,
	bytecode_package: PATH_SHAPE,
	hotstring_import: PATH_SHAPE,
	linux_desktop: LINUX_DESKTOP_SHAPE,
	linux_input: LINUX_INPUT_SHAPE,
	linux_launchers: ABSOLUTE_PATH_SHAPE
};

// Values stored outside the application that must never follow a rename:
// the Linux secret-service items carry their application attribute since
// the first release, and a renamed value would orphan every stored key.
const FROZEN_IDENTITIES = new Set(['linux_desktop.secret_service_application']);

/** Stops generation with one exact reason. */
function fail(message) {
	console.error(`[ERROR] identifiers.json: ${message}`);
	process.exit(1);
}

const source = JSON.parse(fs.readFileSync(SOURCE, 'utf8'));
// The report folder is a folder of the repository: written with its path id.
if (source.field_report?.folder)
	source.field_report.folder = repoPaths.expand(source.field_report.folder);
// The product name the user reads is declared once, in the products manifest:
// every report heading and notification title reads it from here.
if (source.app?.display_name !== undefined)
	fail(`app.display_name is read from ${products.MANIFEST_REL}, never stored.`);
if (source.app) source.app.display_name = products.name('app', 'display');
const seen = new Map();
for (const group of GROUPS) {
	const table = source[group];
	if (!table || typeof table !== 'object' || Object.keys(table).length === 0)
		fail(`"${group}" must be a non-empty object.`);
	for (const [key, value] of Object.entries(table)) {
		if (!/^[a-z][a-z0-9_]*$/.test(key)) fail(`${group}.${key}: key must be snake_case.`);
		if (typeof value !== 'string' || !(GROUP_SHAPE[group] ?? VALUE_SHAPE).test(value))
			fail(`${group}.${key}: ${JSON.stringify(value)} is not a plain identifier, host or path.`);
		// Two keys with one value are two names for one thing: keep one. A
		// frozen storage identity may equal a product name of today: it keeps
		// its value when the product is renamed.
		const frozen = FROZEN_IDENTITIES.has(`${group}.${key}`) && seen.get(value)?.startsWith('app.');
		if (group !== 'app' && seen.has(value) && !frozen)
			fail(`${group}.${key} repeats ${seen.get(value)} (${value}).`);
		seen.set(value, `${group}.${key}`);
	}
}
for (const key of Object.keys(source))
	if (key !== '_comment' && !GROUPS.includes(key)) fail(`unknown group "${key}".`);
// The product names of the user texts, by placeholder name: computed from the
// products manifest, never stored in identifiers.json. A value is quoted in
// every language and is a sed replacement, so it may hold no quote, backslash,
// dollar sign, backquote, ampersand, slash or line break.
const PRODUCT_NAMES = products.textPlaceholders();
for (const [name, value] of Object.entries(PRODUCT_NAMES))
	if (!/^[^"'\\$`&/\n]+$/.test(value))
		fail(`text placeholder ${name}: ${JSON.stringify(value)} cannot be projected.`);
const productRows = (render) =>
	Object.entries(PRODUCT_NAMES).map(([name, value]) => render(name, value));

/** Renders one group as a Lua table. */
function emitGroup(group) {
	const rows = Object.entries(source[group]).map(([key, value]) => `\t\t${key} = "${value}",`);
	return `\t${group} = {\n${rows.join('\n')}\n\t},`;
}

const lua = `--- common/core/text/_generated/identifiers.lua
--- AUTO-GENERATED from common/core/text/data/identifiers.json.
--- DO NOT EDIT BY HAND — run \`npm run codegen:identifiers\` to refresh.

--- ==============================================================================
--- DATA: Application Identifiers and External Hosts
--- DESCRIPTION:
--- The application file and bundle names, the bundle ids, the service labels and
--- the external hosts shared by the Lua drivers. Hosts are bare names: build a
--- URL as "https://" .. hosts.github .. "/...".
--- ==============================================================================

return {
${LUA_GROUPS.map(emitGroup).join('\n')}
	product_names = {
${productRows((name, value) => `\t\t${name} = "${value}",`).join('\n')}
	},
}
`;

const BANNER = (comment) =>
	`${comment} AUTO-GENERATED from common/core/text/data/identifiers.json.\n` +
	`${comment} DO NOT EDIT BY HAND — run \`npm run codegen:identifiers\` to refresh.`;

/** The upper-case shell prefix of a group. */
const SHELL_PREFIX = {
	app: 'ERGOPTI_APP',
	bundle_ids: 'ERGOPTI_BUNDLE_ID',
	signing_ids: 'ERGOPTI_SIGNING_ID',
	service_labels: 'ERGOPTI_SERVICE_LABEL',
	hosts: 'ERGOPTI_HOST',
	dev_source: 'ERGOPTI_DEV_SOURCE',
	field_report: 'ERGOPTI_FIELD_REPORT'
};

const shell = `#!/bin/sh
# common/core/text/_generated/identifiers.sh
${BANNER('#')}

# Application names, bundle ids, service labels, external hosts and the field
# report names, for the shell tools and installers that source this file. Hosts
# are bare names: build a URL as "https://\${ERGOPTI_HOST_GITHUB}/...".
${PROJECTED_GROUPS.flatMap((group) =>
	Object.entries(source[group]).map(
		([key, value]) => `${SHELL_PREFIX[group]}_${key.toUpperCase()}="${value}"`
	)
).join('\n')}
${productRows((name, value) => `ERGOPTI_PRODUCT_NAME_${name.toUpperCase()}="${value}"`).join('\n')}

# Fills every {@name} product placeholder of the text read on stdin: a locale
# value a script read without a JSON parser.
ergopti_product_fill() {
	sed ${productRows((name, value) => `-e 's/{@${name}}/${value}/g'`).join(' ')}
}
`;

const python = `# common/core/text/_generated/identifiers.py
${BANNER('#')}
"""Application names, bundle ids, service labels and external hosts.

Hosts are bare names: build a URL as f"https://{HOSTS['github']}/...".
"""

${PROJECTED_GROUPS.map((group) => {
	const rows = Object.entries(source[group]).map(([key, value]) => `    "${key}": "${value}",`);
	return `${group.toUpperCase()} = {\n${rows.join('\n')}\n}`;
}).join('\n\n')}

PRODUCT_NAMES = {
${productRows((name, value) => `    "${name}": "${value}",`).join('\n')}
}
`;

// No page shows the engine's file names, and every page loads this file: the
// statistics windows have a budget in bytes.
const PAGELESS_KEYS = ['app.engine_bundle', 'app.engine_executable'];

const js = `${BANNER('//')}

// Application names, bundle ids, service labels and external hosts for the
// classic-script pages. Hosts are bare names: build a URL as
// 'https://' + ERGOPTI_IDENTIFIERS.hosts.github + '/...'.
const ERGOPTI_IDENTIFIERS = Object.freeze({
${PROJECTED_GROUPS.map((group) => {
	const rows = Object.entries(source[group])
		.filter(([key]) => !PAGELESS_KEYS.includes(`${group}.${key}`))
		.map(([key, value]) => `\t\t${key}: '${value}'`);
	return `\t${group}: Object.freeze({\n${rows.join(',\n')}\n\t})`;
}).join(',\n')},
	product_names: Object.freeze({
${productRows((name, value) => `\t\t${name}: '${value}'`).join(',\n')}
	})
});
`;

/** Swift enum name of a group. */
const SWIFT_ENUM = {
	app: 'App',
	bundle_ids: 'BundleIds',
	signing_ids: 'SigningIds',
	service_labels: 'ServiceLabels',
	hosts: 'Hosts',
	dev_source: 'DevSource',
	field_report: 'FieldReport',
	macos_notifications: 'MacosNotifications',
	macos_former: 'MacosFormer',
	macos_host: 'MacosHost'
};
for (const group of SWIFT_GROUPS)
	if (!SWIFT_ENUM[group]) fail(`group "${group}" has no Swift enum name.`);
const camel = (key) => key.replace(/_([a-z0-9])/g, (_m, c) => c.toUpperCase());
const swift = `${BANNER('//')}

/// Application names, bundle ids, service labels and external hosts. Hosts are
/// bare names: build a URL as "https://\\(Identifiers.Hosts.github)/...".
enum Identifiers {
${SWIFT_GROUPS.map((group) => {
	const rows = Object.entries(source[group]).map(
		([key, value]) => `\t\tstatic let ${camel(key)} = "${value}"`
	);
	return `\tenum ${SWIFT_ENUM[group]} {\n${rows.join('\n')}\n\t}`;
}).join('\n')}
	/// The product names of the user texts, by {@name} placeholder.
	enum ProductNames {
		static let byName: [String: String] = [
${productRows((name, value) => `\t\t\t"${name}": "${value}",`).join('\n')}
		]
	}
}
`;

/** AutoHotkey class name of a group. */
const AHK_CLASS = {
	...SWIFT_ENUM,
	hotstring_template: 'HotstringTemplate',
	emoji_picker: 'EmojiPicker',
	hotstring_import: 'HotstringImport',
	clipboard_history: 'ClipboardHistory',
	locales: 'Locales',
	windows_vendor: 'WindowsVendor'
};
const ahk = `\uFEFF; _generated/identifiers.ahk
${BANNER(';')}
#Requires AutoHotkey v2.0

; ==============================================================================
; MODULE: Application Identifiers and External Hosts
; DESCRIPTION:
; The application file names, bundle ids, service labels, external hosts and
; field report names, and the catalogue shown for a system language without
; one. A misspelled name fails at the first access. Hosts are bare names: build a
; URL as "https://" . Identifiers.Hosts.GITHUB . "/...".
; ==============================================================================

class Identifiers {
${AHK_GROUPS.map((group) => {
	const rows = Object.entries(source[group]).map(
		([key, value]) => `\t\tstatic ${key.toUpperCase()} := "${value}"`
	);
	return `\tclass ${AHK_CLASS[group]} {\n${rows.join('\n')}\n\t}`;
}).join('\n')}
	; The product names of the user texts, by {@name} placeholder.
	class ProductNames {
		static ByName := Map(
${productRows((name, value) => `\t\t\t"${name}", "${value}"`).join(',\n')}
		)
	}
}
`;

for (const [file, text] of [
	[OUTPUT, lua],
	[OUTPUT_JS, js],
	[OUTPUT_SH, shell],
	[OUTPUT_PY, python],
	[OUTPUT_SWIFT, swift],
	[OUTPUT_AHK, ahk]
]) {
	fs.mkdirSync(path.dirname(file), { recursive: true });
	fs.writeFileSync(file, text, 'utf8');
	console.log(`  wrote ${path.relative(ROOT, file).split(path.sep).join('/')}`);
}
console.log(
	`[OK] identifiers generated: ${seen.size} value(s) in ${PROJECTED_GROUPS.length} group(s).`
);
