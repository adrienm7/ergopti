// tools/test/ui-pages/dialogs/layout-manager-rows.test.cjs

/**
 * ==============================================================================
 * MODULE: Layout Manager Rows
 * DESCRIPTION:
 * Pins every decision the layout manager page takes from the host state: the
 * declared capabilities it accepts, the rows it lists, each row's status,
 * buttons and texts, the catalogue line and the result line.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const {
	STRINGS,
	entry,
	loadLayoutManager,
	plain,
	state,
	tr,
	raw
} = require('../support/mutation-layout-manager-page.cjs');

const page = loadLayoutManager();
const { context } = page;
context.initData({ strings: STRINGS, state: null });
const rows = (over) => plain(context.layoutRows(state(over)));
const listed = (layouts, over) => rows({ index: { layouts }, ...over });
const one = (layout, over) => listed([layout], over)[0];
const ids = (list) => list.map((row) => row.id);

// =====================================
// ===== 1/ Declared capabilities ======
// =====================================

const ALL = { scope: 'all' };
const capabilitiesError = (capabilities, message) =>
	assert.throws(() => context.hostCapabilities({ capabilities }), { message });
for (const declared of [undefined, null, 'all', 0])
	capabilitiesError(declared, 'layout manager host must declare its capabilities');
for (const action of ['install_system', 'add_source']) {
	const other = action === 'install_system' ? 'add_source' : 'install_system';
	const both = (value) => ({ [other]: ALL, [action]: value });
	for (const value of [undefined, null, 'all'])
		capabilitiesError(both(value), 'layout manager host must declare ' + action);
	for (const scope of [undefined, 'some', ''])
		capabilitiesError(
			both({ scope }),
			`layout manager: ${action} scope must be all, none or listed`
		);
	for (const value of [undefined, 'ergol', { 0: 'ergol' }])
		capabilitiesError(
			both({ scope: 'listed', ids: value, reason: 'layout_manager.reason_x' }),
			`layout manager: ${action} lists no ids`
		);
	const badReasons = [
		undefined,
		5,
		['layout_manager.reason_x'],
		'xlayout_manager.reason_x',
		'layout_manager.reason_x y',
		'layout_manager.reason_X',
		'layout_manager.reason_',
		'layout_managerXreason_x',
		'layout_manager.title'
	];
	for (const reason of badReasons)
		for (const scope of ['none', 'listed'])
			capabilitiesError(
				both({ scope, ids: [], reason }),
				`layout manager: ${action} needs a layout_manager.reason_* key`
			);
}
const declared = context.hostCapabilities({
	capabilities: {
		install_system: { scope: 'listed', ids: ['a', 'b'], reason: 'layout_manager.reason_ab_1' },
		add_source: { scope: 'none', ids: ['a'], reason: 'layout_manager.reason_no' }
	}
});
assert.deepEqual(plain(declared), {
	install_system: {
		scope: 'listed',
		ids: new Set(['a', 'b']),
		reason: 'layout_manager.reason_ab_1'
	},
	add_source: { scope: 'none', ids: new Set(), reason: 'layout_manager.reason_no' }
});
assert.deepEqual(
	plain(context.hostCapabilities({ capabilities: { install_system: ALL, add_source: ALL } })),
	{
		install_system: { scope: 'all', ids: new Set(), reason: undefined },
		add_source: { scope: 'all', ids: new Set(), reason: undefined }
	}
);

// =====================================
// ===== 2/ Which rows are listed ======
// =====================================

for (const nothing of [null, undefined, 0, '', 'state'])
	assert.deepEqual(plain(context.layoutRows(nothing)), []);
for (const path of [undefined, '', 5])
	assert.throws(() => context.layoutRows(state({ shortcut_menu_path: path })), {
		message: 'layout manager host must name its shortcut_menu_path'
	});
assert.throws(() => context.layoutRows(state({ capabilities: undefined })), {
	message: 'layout manager host must declare its capabilities'
});

for (const index of [undefined, null, {}, { layouts: { length: 1 } }])
	assert.deepEqual(rows({ index }), []);
assert.deepEqual(ids(listed([null, { id: 5, platforms: ['linux'] }, entry('a')])), ['a']);
const platformEntries = [
	entry('a', { platforms: ['windows', 'linux'] }),
	entry('b', { platforms: ['windows'] }),
	entry('c', { platforms: 'linux' }),
	entry('d', { platforms: undefined })
];
assert.deepEqual(ids(listed(platformEntries)), ['a']);
assert.deepEqual(ids(listed(platformEntries, { platform: 'Stryker was here' })), []);
for (const platform of [undefined, 7])
	assert.deepEqual(ids(listed(platformEntries, { platform })), ['a', 'b', 'c', 'd']);

for (const absent of [undefined, null, 'x']) {
	const row = one(entry('0'), { installed: absent, provided: absent, builtin: absent });
	assert.equal(row.status, 'available');
}

// A builtin list that is not an object names nothing, whatever its properties.
assert.equal(one(entry('length'), { builtin: 'x' }).status, 'available');

// Installed layouts the registry no longer lists, sorted by id.
const orphan = (id) => ({ id, version: '1' });
assert.deepEqual(
	ids(
		listed([entry('m')], {
			installed: {
				z: orphan('z'),
				m: orphan('m'),
				a: orphan('a'),
				empty: null,
				noid: { name: 'x' },
				numeric: { id: 3 }
			}
		})
	),
	['m', 'a', 'z']
);
// An entry hidden from this platform is still listed once installed.
const hidden = listed([entry('b', { platforms: ['windows'] })], {
	installed: { b: orphan('b') }
});
assert.deepEqual([ids(hidden), hidden[0].removed], [['b'], true]);

// Windows DLL layouts.
const native = [
	null,
	{},
	{ dll: ['abc'] },
	{ dll: 'Abc' },
	{ dll: '1ab' },
	{ dll: '_ab' },
	{ dll: 'ab-c' },
	{ dll: 'abcdefghi' },
	{ dll: 'a', name: '', author: 4 },
	{ dll: 'abcdefg8', name: 'Eight', author: 'Me', klid: '1' },
	{ dll: 'kb1', name: 9 }
];
const nativeExpected = (dll, name, author) => ({
	id: 'native:' + dll,
	dll,
	name,
	author,
	licence: '',
	homepage: '',
	version: '',
	installedVersion: '',
	status: 'native',
	active: false,
	removed: false,
	hotstrings: 0,
	shortcuts: 0,
	actions: ['uninstall'],
	blocked: {}
});
assert.deepEqual(rows({ native }), [
	nativeExpected('a', 'a', ''),
	nativeExpected('abcdefg8', 'Eight', 'Me'),
	nativeExpected('kb1', 'kb1', '')
]);
for (const value of [undefined, null, { length: 1 }]) assert.deepEqual(rows({ native: value }), []);

// =====================================
// ===== 3/ One row ====================
// =====================================

const full = entry('erg', {
	name: 'Ergo',
	author: 'Ann',
	licence: 'MIT',
	homepage: 'https://e.org',
	version: '2'
});
assert.deepEqual(one(full), {
	id: 'erg',
	name: 'Ergo',
	author: 'Ann',
	licence: 'MIT',
	homepage: 'https://e.org',
	version: '2',
	installedVersion: '',
	status: 'available',
	active: false,
	removed: false,
	hotstrings: 0,
	shortcuts: 0,
	actions: ['install', 'install_system'],
	blocked: {}
});
const bare = one(entry('n', { name: '', author: 1, licence: 2, homepage: 3, version: 4 }));
assert.deepEqual(
	[bare.name, bare.author, bare.licence, bare.homepage, bare.version],
	['n', '', '', '', '']
);
assert.equal(one(entry('n', { name: 5 })).name, 'n');
for (const homepage of ['http://e.org', 'see https://e.org', ['https://e.org']])
	assert.equal(one(entry('n', { homepage })).homepage, '', String(homepage));
for (const version of [undefined, 3])
	assert.equal(one(entry('n'), { installed: { n: { version } } }).installedVersion, '');
assert.equal(one(entry('n'), { installed: { n: { version: '0.9' } } }).installedVersion, '0.9');
assert.equal(one(entry('Stryker was here!')).active, false);
assert.equal(one(entry('n'), { active: 7 }).active, false);
assert.equal(one(entry('n'), { active: 'n' }).active, true);

// Extension content: hotstring files by their path, the host's shortcut menu.
const extension = (paths) => ({ extension: { files: paths.map((path) => ({ path })) } });
const content = (over) => {
	const row = one(entry('x', over));
	return [row.hotstrings, row.shortcuts];
};
assert.deepEqual(
	content(
		extension([
			'hotstrings/ab.toml',
			'hotstrings/c.toml',
			'hotstrings/.toml',
			'x/hotstrings/a.toml',
			'hotstrings/a.toml.bak',
			'hotstrings/a.txt',
			'hotstrings/a_toml',
			['hotstrings/d.toml'],
			7
		])
	),
	[2, 0]
);
assert.deepEqual(content(extension(['other', 'menu/shortcuts.lua'])), [0, 1]);
assert.deepEqual(content(extension(['other'])), [0, 0]);
assert.deepEqual(content(extension([])), [0, 0]);
for (const over of [{}, { extension: {} }, { extension: { files: 'menu/shortcuts.lua' } }])
	assert.deepEqual(content(over), [0, 0]);

// Status and the buttons each one offers.
const facts = (over, hostState) => {
	const row = one(entry('s', over), hostState);
	return [row.status, row.actions];
};
const installed = (record) => ({ installed: { s: { id: 's', sha256: 's-s', ...record } } });
assert.deepEqual(facts({}, {}), ['available', ['install', 'install_system']]);
assert.deepEqual(facts({}, installed()), [
	'installed',
	['select', 'uninstall', 'install_system', 'add_source']
]);
assert.deepEqual(facts({}, { ...installed(), active: 's' }), [
	'installed',
	['uninstall', 'install_system', 'add_source']
]);
assert.deepEqual(facts({}, installed({ sha256: 'old' })), [
	'update',
	['update', 'select', 'uninstall', 'install_system', 'add_source']
]);
assert.deepEqual(facts({}, { ...installed({ sha256: 'old' }), active: 's' }), [
	'update',
	['update', 'uninstall', 'install_system', 'add_source']
]);
assert.deepEqual(facts({}, { builtin: { s: true } }), [
	'builtin',
	['select', 'install_system', 'add_source']
]);
assert.deepEqual(facts({}, { builtin: { s: 1 }, active: 's' }), [
	'builtin',
	['install_system', 'add_source']
]);
for (const value of ['yes', 0, false])
	assert.equal(one(entry('s'), { builtin: { s: value } }).status, 'available');
assert.deepEqual(facts({}, { provided: { s: true } }), ['provided', []]);
assert.deepEqual(facts({}, { ...installed({ sha256: 'old' }), provided: { s: true } }), [
	'provided',
	[]
]);
assert.equal(one(entry('s'), { provided: { s: true }, builtin: { s: true } }).status, 'builtin');
// The extension's own hash counts, only for an entry that ships one.
const hashed = { extension: { sha256: 'e1' } };
assert.equal(facts(hashed, installed({ extension: { sha256: 'e1' } }))[0], 'installed');
assert.equal(facts(hashed, installed({ extension: { sha256: 'e0' } }))[0], 'update');
assert.equal(facts(hashed, installed())[0], 'update');
assert.equal(facts({}, installed({ extension: { sha256: 'e0' } }))[0], 'installed');
const dropped = rows({ installed: { s: { id: 's', sha256: 'z', name: 'Old' } } })[0];
assert.deepEqual(
	[dropped.status, dropped.removed, dropped.name, dropped.version, dropped.actions],
	['installed', true, 'Old', '', ['select', 'uninstall', 'add_source']]
);

// Greyed actions carry the host's reason.
const limited = (scope, listedIds) => ({
	...installed(),
	capabilities: {
		install_system: { scope, ids: listedIds, reason: 'layout_manager.reason_sys' },
		add_source: { scope, ids: listedIds, reason: 'layout_manager.reason_src' }
	}
});
const greyed = {
	install_system: 'layout_manager.reason_sys',
	add_source: 'layout_manager.reason_src'
};
assert.deepEqual(one(entry('s'), limited('listed', ['s'])).blocked, {});
assert.deepEqual(one(entry('s'), limited('listed', ['t'])).blocked, greyed);
assert.deepEqual(one(entry('s'), limited('none', ['s'])).blocked, greyed);
assert.deepEqual(one(entry('s'), limited('all', ['t'])).blocked, {});
assert.deepEqual(one(entry('Stryker was here'), limited('none')).blocked, {
	install_system: 'layout_manager.reason_sys'
});

// =====================================
// ===== 4/ Catalogue line =============
// =====================================

const line = (value) => plain(context.catalogueStatus(value));
const none = raw('layout_manager.source_none');
for (const value of [null, {}, { source: 3 }, { error: 'boom' }, { record_error: '' }])
	assert.deepEqual(line(value), { text: none, isError: false }, JSON.stringify(value));
assert.deepEqual(line({ source: 'cache' }), {
	text: raw('layout_manager.source_cache'),
	isError: false
});
for (const [code, key] of [
	['offline', 'layout_manager.error_offline'],
	['http', 'layout_manager.error_http']
]) {
	assert.deepEqual(line({ error: { code, detail: '503' } }), {
		text: none + ' ' + tr(key, '503'),
		isError: true
	});
	assert.equal(line({ error: { code } }).text, none + ' ' + tr(key));
	assert.equal(line({ error: { code, detail: 5 } }).text, none + ' ' + tr(key));
}
assert.deepEqual(line({ error: { code: 'odd', detail: 'd' } }), {
	text: none + ' ' + tr('layout_manager.error_generic', 'odd'),
	isError: true
});
assert.deepEqual(line({ record_error: 'bad' }), {
	text: none + ' ' + raw('layout_manager.error_record'),
	isError: true
});
assert.deepEqual(line({ record_error: 5 }), { text: none, isError: true });

// =====================================
// ===== 5/ Result line ================
// =====================================

const known = [{ id: 'a', name: 'Alpha' }];
const message = (result) => plain(context.resultMessage(result, known));
const functionResult = Object.assign(() => {}, { id: 'a' });
for (const result of [null, undefined, 'a', {}, { id: 4 }, functionResult])
	assert.equal(context.resultMessage(result, known), null);

assert.deepEqual(message({ id: 'a', ok: false, code: 'busy', detail: 'why' }), {
	text: tr('layout_manager.result_failed', 'Alpha', raw('layout_manager.failure_busy')),
	isError: true,
	detail: 'why'
});
assert.equal(message({ id: 'a', ok: false, detail: 3 }).detail, '');
const failedWith = (action, code, name = 'Alpha', over = {}) => {
	const got = message({ id: over.id || 'a', action, ok: false, code, ...over });
	return [got.text, name, got.isError];
};
const failures = {
	busy: 'layout_manager.failure_busy',
	provided_by_bundle: 'layout_manager.failure_provided_by_bundle',
	foreign_file: 'layout_manager.failure_foreign_file',
	download_failed: 'layout_manager.failure_download',
	python_missing: 'layouts.linux_needs_python',
	helpers_missing: 'layout_manager.failure_helpers_missing',
	conversion_failed: 'layout_manager.failure_conversion',
	installer_failed: 'layout_manager.failure_installer',
	xorg_session: 'layouts.linux_xorg_session',
	session_unsupported: 'layout_manager.failure_session_unsupported',
	add_source_failed: 'layout_manager.failure_add_source'
};
const systemFailures = {
	elevation_refused: 'layout_manager.failure_elevation',
	foreign_layout: 'layout_manager.failure_foreign_layout',
	profile_not_added: 'layout_manager.failure_profile_not_added',
	install_failed: 'layout_manager.failure_system_install',
	compile_failed: 'layout_manager.failure_compile',
	pkexec_missing: 'layout_manager.failure_pkexec_missing',
	auth_cancelled: 'layout_manager.failure_auth_cancelled',
	system_install_failed: 'layout_manager.failure_system_install'
};
const failed = (key) => tr('layout_manager.result_failed', 'Alpha', raw(key));
const other = failed('layout_manager.failure_other');
for (const [code, key] of Object.entries(failures)) {
	assert.equal(failedWith('install', code)[0], failed(key), code);
	assert.equal(failedWith('install_system', code)[0], failed(key), code);
}
for (const [code, key] of Object.entries(systemFailures)) {
	assert.equal(failedWith('install_system', code)[0], failed(key), code);
	assert.equal(failedWith('install', code)[0], other, code);
}
assert.equal(failedWith('install_system', 'mystery')[0], other);

const done = (action, warning, key) =>
	assert.deepEqual(
		message({ id: 'a', ok: true, action, warning, detail: 'd' }),
		{ text: tr(key, 'Alpha'), isError: false, detail: 'd' },
		action + '/' + warning
	);
done('add_source', 'pending_logout', 'layout_manager.result_source_added_pending_logout');
done('add_source', 'macos_consent', 'layout_manager.result_source_added');
done('add_source', undefined, 'layout_manager.result_source_added');
done('install', 'macos_consent', 'layout_manager.result_installed_consent');
done('install', 'pending_logout', 'layout_manager.result_installed_pending_logout');
done('install', 'not_enabled', 'layout_manager.result_installed_not_enabled');
done('install', undefined, 'layout_manager.result_installed');
done('update', undefined, 'layout_manager.result_installed');
done('uninstall', undefined, 'layout_manager.result_uninstalled');
done('select', undefined, 'layout_manager.result_selected');
done('install_system', undefined, 'layout_manager.result_install_system');
done('mystery', undefined, 'layout_manager.result_installed');

const named = (result) => context.resultMessage({ ok: true, ...result }, known).text;
const installedText = (name) => tr('layout_manager.result_installed', name);
assert.equal(named({ id: 'native:kb', name: 'Gone' }), installedText('Gone'));
assert.equal(named({ id: 'native:kb', name: 4 }), installedText('native:kb'));
assert.equal(named({ id: 'a', name: 'Host name' }), installedText('Alpha'));

console.log('layout manager rows: all checks passed');
