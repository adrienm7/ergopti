// tools/test/test-mutation-remap-keys.cjs

/**
 * ==============================================================================
 * MODULE: Remap Import Key Names Check
 * DESCRIPTION:
 * Every key each remap tool names is read as the same key of the application:
 * a Kanata, keyd, QMK, ZMK, xremap, Karabiner, PowerToys or AutoHotkey file
 * remapping a key shows that key, never its spelling in the other tool.
 * ==============================================================================
 */

'use strict';

const { Remap, catalog, same, source } = require('./support/mutation-import-plan.cjs');

/** The items one file gives. */
const read = (name, text, format) => Remap.parse(source({ [name]: text }), catalog, format).items;

/** « name=key » pairs as [name, key] rows. */
const table = (text) =>
	text
		.trim()
		.split(/\s+/)
		.map((pair) => pair.split('='));

/**
 * The keys a reader gives for the names, one remap per name.
 * @param {Array} rows - [name, key] rows.
 * @param {function(string[]): Object[]} items - The items of a file remapping the names.
 * @param {string} field - 'key' or 'tap'.
 */
function reads(rows, items, field = 'key') {
	const found = items(rows.map(([name]) => name));
	same(
		found.map((item) => item[field]),
		rows.map(([, key]) => key)
	);
}

const COMMON = `up=up down=down left=left home=home end=end`;

// ====================================
// ======= 1/ Keys ====================
// ====================================

const KANATA = table(`esc=escape tab=tab caps=caps_lock capslock=caps_lock lsft=left_shift
	rsft=right_shift lctl=left_ctrl rctl=right_ctrl lalt=left_alt ralt=alt_gr lmet=win
	rmet=right_win spc=space ret=enter enter=enter bspc=backspace del=delete menu=context_menu
	comp=context_menu ${COMMON} rght=right right=right pgup=page_up pgdn=page_down
	lsht=left_shift lshift=left_shift lctrl=left_ctrl lmeta=win lgui=win`);
reads(KANATA, (names) =>
	read(
		'k.kbd',
		`(defcfg)(defsrc ${names.join(' ')})(deflayer base ${names.map(() => 'XX').join(' ')})`,
		'kanata'
	)
);

const KEYD = table(`esc=escape escape=escape tab=tab capslock=caps_lock leftshift=left_shift
	rightshift=right_shift leftcontrol=left_ctrl rightcontrol=right_ctrl leftalt=left_alt
	rightalt=alt_gr leftmeta=win rightmeta=right_win space=space enter=enter backspace=backspace
	delete=delete compose=context_menu ${COMMON} right=right pageup=page_up pagedown=page_down`);
reads(KEYD, (names) =>
	read('k.conf', `[main]\n${names.map((name) => `${name} = x`).join('\n')}`, 'keyd')
);
reads(
	KEYD,
	(names) => read('k.conf', `[main]\n${names.map((name) => `f1 = ${name}`).join('\n')}`, 'keyd'),
	'tap'
);

const QMK = table(`ESC=escape ESCAPE=escape TAB=tab CAPS=caps_lock CAPS_LOCK=caps_lock SPC=space
	SPACE=space ENT=enter ENTER=enter BSPC=backspace BACKSPACE=backspace DEL=delete DELETE=delete
	LSFT=left_shift RSFT=right_shift LCTL=left_ctrl RCTL=right_ctrl LALT=left_alt RALT=alt_gr
	LGUI=win RGUI=right_win APP=context_menu UP=up DOWN=down LEFT=left RGHT=right RIGHT=right
	HOME=home END=end PGUP=page_up PGDN=page_down A=a`);
reads(QMK, (names) =>
	read(
		'keymap.c',
		`keymaps[][1] = { [0] = LAYOUT(${names.map((name) => `LT(1, KC_${name})`).join(', ')}) };`,
		'qmk'
	)
);

const ZMK = table(`ESC=escape ESCAPE=escape TAB=tab CAPS=caps_lock CAPSLOCK=caps_lock SPACE=space
	SPC=space RET=enter RETURN=enter ENTER=enter BSPC=backspace BACKSPACE=backspace DEL=delete
	DELETE=delete LSHFT=left_shift RSHFT=right_shift LCTRL=left_ctrl RCTRL=right_ctrl
	LALT=left_alt RALT=alt_gr LGUI=win RGUI=right_win UP=up DOWN=down LEFT=left RIGHT=right
	HOME=home END=end PG_UP=page_up PG_DN=page_down A=a`);
reads(ZMK, (names) =>
	read(
		'a.keymap',
		`compatible = "zmk,keymap"; bindings = <${names.map((name) => `&lt 1 ${name}`).join(' ')}>;`,
		'zmk'
	)
);

const XREMAP = table(`esc=escape tab=tab capslock=caps_lock shift_l=left_shift shift_r=right_shift
	leftshift=left_shift rightshift=right_shift control_l=left_ctrl control_r=right_ctrl
	ctrl_l=left_ctrl ctrl_r=right_ctrl leftctrl=left_ctrl rightctrl=right_ctrl alt_l=left_alt
	alt_r=alt_gr leftalt=left_alt rightalt=alt_gr super_l=win super_r=right_win leftmeta=win
	rightmeta=right_win space=space enter=enter backspace=backspace delete=delete ${COMMON}
	right=right pageup=page_up pagedown=page_down KEY_CapsLock=caps_lock KEY_A=a`);
reads(XREMAP, (names) =>
	read(
		'c.yml',
		`modmap:\n  - remap:\n${names.map((name) => `      ${name}: x`).join('\n')}`,
		'xremap'
	)
);

const KARABINER = table(`escape=escape tab=tab caps_lock=caps_lock left_shift=left_shift
	right_shift=right_shift left_control=left_ctrl right_control=right_ctrl left_option=left_alt
	right_option=alt_gr left_command=win right_command=right_win spacebar=space
	return_or_enter=enter delete_or_backspace=backspace delete_forward=delete fn=fn
	application=context_menu up_arrow=up down_arrow=down left_arrow=left right_arrow=right
	home=home end=end page_up=page_up page_down=page_down a=a`);
reads(KARABINER, (names) =>
	read(
		'k.json',
		JSON.stringify({
			profiles: [
				{ simple_modifications: names.map((name) => ({ from: { key_code: name }, to: [] })) }
			]
		}),
		'karabiner'
	)
);

const POWERTOYS = table(`8=backspace 9=tab 13=enter 20=caps_lock 27=escape 32=space 33=page_up
	34=page_down 35=end 36=home 37=left 38=up 39=right 40=down 46=delete 91=win 92=right_win
	93=context_menu 160=left_shift 161=right_shift 162=left_ctrl 163=right_ctrl 164=left_alt
	165=alt_gr 16=left_shift 17=left_ctrl 18=left_alt 48=0 57=9 65=a 90=z 47=vk47 58=vk58
	64=vk64 91=win 7=vk7`);
reads(POWERTOYS, (codes) =>
	read(
		'p.json',
		JSON.stringify({
			remapKeys: {
				inProcess: codes.map((code) => ({ originalKeys: code, newRemapKeys: '65' }))
			},
			remapShortcuts: {}
		}),
		'powertoys'
	)
);

const AHK = table(`esc=escape Escape=escape tab=tab CapsLock=caps_lock lshift=left_shift
	rshift=right_shift lctrl=left_ctrl rctrl=right_ctrl lalt=left_alt ralt=alt_gr lwin=win
	rwin=right_win space=space enter=enter backspace=backspace bs=backspace delete=delete
	del=delete appskey=context_menu ${COMMON} right=right pgup=page_up pgdn=page_down
	ctrl=left_ctrl control=left_ctrl shift=left_shift alt=left_alt F13=f13`);
reads(AHK, (names) =>
	read('a.ahk', names.map((name) => `${name}::a`).join('\n'), 'autohotkey_remaps')
);
reads(
	AHK,
	(names) => read('a.ahk', names.map((name) => `F1::${name}`).join('\n'), 'autohotkey_remaps'),
	'tap'
);

console.log('remap import key names: OK');
