// tools/test/test-mutation-metrics-tools-pc-keycodes.cjs

/**
 * ==============================================================================
 * MODULE: PC Scan Codes on the Heatmap Test
 * DESCRIPTION:
 * A Windows or Linux recording counts keys by PC scan code: each key pressed
 * must light the same physical key of the drawn keyboard (the physical-key
 * registry says which), counts of two codes of one key add up, a Mac recording
 * passes through, and the named keys read as each system names them.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const { shared } = require('../lib/paths.cjs');

const registry = JSON.parse(
	fs.readFileSync(shared('layouts', 'data', 'keycodes', 'physical_keys.json'), 'utf8')
);
const SOURCE = fs.readFileSync(shared('ui', 'metrics_typing', 'heatmap_win.js'), 'utf8');

/** The real module in a page. */
function load(names = { 0: 'a', 1: 's', 10: '§', 36: 'return', 123: 'left' }) {
	const context = vm.createContext({
		keyNameLabel: (id, platform) => `${platform}:${id}`,
		...(names === 'undeclared' ? {} : { KEYCODE_NAMES: names })
	});
	context.window = context;
	vm.runInContext(SOURCE, context);
	context.run = (code) => vm.runInContext(code, context);
	return context;
}

const plain = (value) => JSON.parse(JSON.stringify(value ?? null));
const page = load();
const translate = page.run('translate_win_bucket');

// ===================================================
// ======= 1/ Each key lights its own place ==========
// ===================================================

// The keys drawn elsewhere on purpose: a PC's bottom row fills the Mac row from
// left to right (Ctrl, Win, Alt, AltGr, Menu), arrows arrive bare or extended.
const MOVED = {
	29: 63,
	91: 58,
	56: 55,
	312: 54,
	92: 61,
	93: 61,
	72: 126,
	200: 126,
	75: 123,
	203: 123,
	77: 124,
	205: 124,
	80: 125,
	208: 125
};
const range = (first, last) => Array.from({ length: last - first + 1 }, (_, i) => first + i);
// Function, number and letter rows, without the numpad.
const SAME_PLACE = [...range(1, 28), ...range(30, 54), ...range(57, 68), 86, 87, 88];

const expected = { ...MOVED };
for (const [name, key] of Object.entries(registry.keys)) {
	if (key.kind !== 'key') continue;
	const scan = parseInt(key.ahk.slice(2), 16);
	if (!SAME_PLACE.includes(scan) || scan in MOVED) continue;
	// The drawn board is ISO, where two keys trade their Mac codes.
	const hs = key.macos_iso?.hs ?? key.hs;
	assert.ok(Number.isInteger(hs), `${name} has a Mac key code`);
	expected[scan] = hs;
}
for (const scan of SAME_PLACE) if (!(scan in MOVED)) assert.ok(scan in expected, `SC ${scan}`);

const drawn = {};
for (let scan = 0; scan <= 600; scan++) {
	const cells = Object.keys(translate({ sc_kb: { [scan]: { c: 1 } } }).kc);
	assert.ok(cells.length <= 1);
	if (cells.length) drawn[scan] = Number(cells[0]);
}
assert.deepEqual(drawn, expected, 'every scan code lights its physical key and no other');

// ===================================================
// ======= 2/ Counts =================================
// ===================================================

{
	const full = (n) => ({ c: n, t: 10 * n, e: 100 * n, hs: 1000 * n, llm: 10000 * n, o: n / 2 });
	const bucket = {
		kc: { 65: { c: 9 } },
		w: 'kept',
		sc_kb: { 75: full(1), 203: full(2), 30: { c: 4 }, 9999: { c: 8 } }
	};
	const before = plain(bucket);
	const out = translate(bucket);
	assert.deepEqual(plain(out.kc), { 0: { c: 4 }, 123: full(3) }, 'virtual key codes are dropped');
	assert.equal(out.w, 'kept');
	assert.deepEqual(plain(bucket), before, 'the received bucket is left as it was');

	// Either of the two codes may lack a counter the other holds.
	const none = { c: 0, t: 0, e: 0, hs: 0, llm: 0, o: 0 };
	for (const [first, second] of [
		[full(1), {}],
		[{}, full(1)]
	])
		assert.deepEqual(plain(translate({ sc_kb: { 92: first, 93: second } }).kc), { 61: full(1) });
	assert.deepEqual(plain(translate({ sc_kb: { 92: {}, 93: {} } }).kc), { 61: none });

	const mac = { kc: { 0: { c: 1 } } };
	assert.equal(translate(mac), mac, 'a bucket without scan codes is untouched');
	assert.equal(translate(undefined), undefined);
	assert.equal(translate(null), null);
}

{
	const today = page.translate_win_today;
	assert.equal(today(null), null);
	assert.equal(today(undefined), undefined);
	assert.equal(today('text'), 'text');
	const flat = { c: 'chars', sc_kb: { 30: { c: 2 } } };
	assert.deepEqual(plain(today(flat)), { ...flat, kc: { 0: { c: 2 } } }, 'the history block');
	const live = {
		'chrome.exe': { sc_kb: { 31: { c: 3 } } },
		'mail.exe': { c: {} }
	};
	const out = plain(today(live));
	assert.deepEqual(out['chrome.exe'].kc, { 1: { c: 3 } }, 'one translation per application');
	assert.deepEqual(out['mail.exe'], { c: {} });
	assert.equal(live['chrome.exe'].kc, undefined);
}

// ===================================================
// ======= 3/ What the keys read =====================
// ===================================================

const build = page.build_keycode_layout_for_driver;
assert.deepEqual(plain(build({ os: 'mac' }, { 0: 'q', 30: 'x' })), {
	0: 'q',
	1: 's',
	10: '§',
	30: 'x',
	36: 'return',
	123: 'left'
});
assert.deepEqual(plain(build(undefined, undefined)).id, undefined);
assert.equal(plain(build(undefined, { 0: 'q' }))[0], 'q', 'no driver means a Mac');

for (const os of ['win', 'linux']) {
	// 16 is the key drawn as Q: an AZERTY layout types « a » on it.
	const layout = plain(build({ os }, { 16: 'a', 41: '²', 9999: 'ghost' }));
	assert.deepEqual(layout, {
		0: 'a',
		1: 's',
		10: '²',
		12: 'a',
		36: 'return',
		123: '←',
		124: '→',
		125: '↓',
		126: '↑'
	});
	for (const absent of [null, undefined, 'fr'])
		assert.deepEqual(plain(build({ os }, absent)), {
			0: 'a',
			1: 's',
			10: '§',
			36: 'return',
			123: '←',
			124: '→',
			125: '↓',
			126: '↑'
		});
}
for (const names of ['undeclared', null, 'none']) {
	const bare = load(names);
	assert.deepEqual(plain(bare.build_keycode_layout_for_driver({ os: 'mac' }, { 0: 'q' })), {
		0: 'q'
	});
	assert.equal(bare.name_keycode_layout({}, { os: 'mac' })[0], undefined);
	assert.equal(bare.name_keycode_layout({}, { os: 'mac' })[36], 'macos:enter');
}

const named = (ids, platform) =>
	Object.fromEntries(Object.entries(ids).map(([code, id]) => [code, `${platform}:${id}`]));
const PC = {
	49: 'space',
	36: 'enter',
	48: 'tab',
	51: 'backspace',
	53: 'escape',
	56: 'shift',
	60: 'shift',
	57: 'caps_lock',
	63: 'ctrl',
	59: 'fn',
	58: 'win',
	55: 'alt',
	54: 'alt_gr',
	61: 'context_menu'
};
// A Mac's special keys, as « code:name ».
const MAC = Object.fromEntries(
	(
		'36:enter 48:tab 49:space 51:backspace 53:escape 54:right_command 55:cmd 56:shift ' +
		'57:caps_lock 58:option 59:ctrl 60:right_shift 61:right_option 62:right_ctrl ' +
		'63:fn 76:enter 115:home 116:page_up 117:delete 119:end_key 121:page_down'
	)
		.split(' ')
		.map((pair) => pair.split(':'))
);
const name = page.name_keycode_layout;
const given = { 0: 'q' };
for (const [meta, ids, platform] of [
	[{ os: 'win' }, PC, 'windows'],
	[{ os: 'linux' }, PC, 'linux'],
	[{ os: 'mac' }, MAC, 'macos'],
	[{}, MAC, 'macos'],
	[undefined, MAC, 'macos']
])
	assert.deepEqual(plain(name(given, meta)), { ...given, ...named(ids, platform) }, platform);
assert.deepEqual(given, { 0: 'q' }, 'the source is kept for the next language');
for (const empty of [undefined, null, {}, 'qwerty']) {
	const out = plain(name(empty, { os: 'mac' }));
	assert.equal(out[0], 'a', 'an absent layout keeps its letters');
	assert.equal(out[36], 'macos:enter');
}
assert.throws(() => name(given, { os: 'bsd' }), /metrics heatmap: unknown driver OS bsd/);

console.log('[OK] PC scan codes: positions, counts and key names.');
