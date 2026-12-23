// tools/test/test-linux-webview-security.cjs

/**
 * ==============================================================================
 * MODULE: Linux WebView Security Gate
 * DESCRIPTION:
 * Proves that privileged Linux WebViews load only byte-pinned local browser
 * dependencies and expose one native bridge capability per shared UI page.
 * ==============================================================================
 */

'use strict';

const crypto = require('crypto');
const fs = require('fs');
const path = require('path');
const repoPaths = require('../lib/repo-paths.cjs');

const ROOT = path.resolve(__dirname, '..', '..');
const UI_ROOT = path.join(ROOT, repoPaths.rel('lab.ui'));
const VENDOR_ROOT = path.join(UI_ROOT, 'vendor');
const MANIFEST = JSON.parse(
	fs.readFileSync(path.join(VENDOR_ROOT, 'vendor-manifest.json'), 'utf8')
);

function fail(message) {
	throw new Error(message);
}

if (
	MANIFEST.schema_version !== 1 ||
	!Array.isArray(MANIFEST.assets) ||
	MANIFEST.assets.length !== 8
) {
	fail('vendor-manifest.json must declare the eight reviewed browser bundles');
}

for (const asset of MANIFEST.assets) {
	if (!/^https:\/\/cdn\.jsdelivr\.net\/npm\/[^@]+@[^/]+\//.test(asset.source)) {
		fail(`${asset.file}: source must be an immutable package@version jsDelivr URL`);
	}
	const body = fs.readFileSync(path.join(VENDOR_ROOT, asset.file));
	const digest = crypto.createHash('sha256').update(body).digest('hex');
	if (digest !== asset.sha256) {
		fail(`${asset.file}: SHA-256 ${digest} does not match reviewed digest ${asset.sha256}`);
	}
}

const remoteExecutable =
	/<(?:script\b[^>]*\bsrc|link\b[^>]*\brel=["']stylesheet["'][^>]*\bhref)=["'](?:https?:)?\/\//i;
const htmlFiles = fs
	.readdirSync(UI_ROOT, { withFileTypes: true })
	.filter((entry) => entry.isDirectory())
	.map((entry) => path.join(UI_ROOT, entry.name, 'index.html'))
	.filter((file) => fs.existsSync(file));

for (const file of htmlFiles) {
	if (remoteExecutable.test(fs.readFileSync(file, 'utf8'))) {
		fail(`${path.relative(ROOT, file)} loads executable code from a remote origin`);
	}
}

const host = fs.readFileSync(
	path.join(ROOT, 'apps', 'ergoptia', 'src', 'linux', 'core', 'ui', 'ui', 'webkit_host.lua'),
	'utf8'
);
// The document policy is shared with macOS; Linux must publish it, not its own.
const documentCsp = fs.readFileSync(
	path.join(
		ROOT,
		'apps',
		'ergoptia',
		'src',
		'_shared',
		'core',
		'ui',
		'engine',
		'webview',
		'document_csp.lua'
	),
	'utf8'
);
for (const required of [
	"default-src 'none'",
	"connect-src 'self' file:;",
	"object-src 'none'",
	"frame-src 'none'"
]) {
	if (!documentCsp.includes(required))
		fail(`document_csp.lua is missing security invariant: ${required}`);
}
for (const required of [
	'require("core.ui.engine.webview.document_csp")',
	'DocumentCsp.apply(html, nonce)',
	'function M.bridge_for_app(app_name)'
]) {
	if (!host.includes(required)) fail(`webkit_host.lua is missing security invariant: ${required}`);
}
if (/https:\/\/api\.github\.com/.test(host) || /connect-src[^;]*https?:/.test(documentCsp)) {
	fail('no Linux page may connect to a remote origin; the changelog bridge fetches natively');
}

const manager = fs.readFileSync(
	path.join(ROOT, 'apps', 'ergoptia', 'src', 'linux', 'core', 'ui', 'ui', 'webview_manager.lua'),
	'utf8'
);
// A native retirement must unregister its exact bridge. Count complete method
// identifiers so that required inverse cannot masquerade as another acquisition.
function registrationCalls(source) {
	return source.match(/\bregister_script_message_handler\s*\(/g) || [];
}

const registrationFixtures = [
	{
		source:
			'ucm:register_script_message_handler(name); ucm:unregister_script_message_handler(name)',
		count: 1
	},
	{
		source:
			'first:register_script_message_handler(name); second:register_script_message_handler(name)',
		count: 2
	},
	{ source: 'ucm:unregister_script_message_handler(name)', count: 0 },
	{ source: 'ucm:register_script_message_handler \n(name)', count: 1 },
	{ source: 'ucm:foreign_register_script_message_handler(name)', count: 0 }
];
for (const fixture of registrationFixtures) {
	if (registrationCalls(fixture.source).length !== fixture.count) {
		fail('native bridge registration must count complete acquisition identifiers');
	}
}

const registrations = registrationCalls(manager);
if (registrations.length !== 1 || manager.includes('for _, bridge_name in ipairs(bridge_names)')) {
	fail('each Linux WebView must register only its page-owned bridge');
}
if (!/M\.route_message\(app_name,\s*bridge_name,\s*payload,\s*window_epoch\)/.test(manager)) {
	fail('bridge routing must carry the trusted app identity and page epoch');
}

console.log(
	`ok - ${MANIFEST.assets.length} pinned vendors, ${htmlFiles.length} offline pages, one bridge per app`
);
