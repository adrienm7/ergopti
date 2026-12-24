// packages/layout/generator/tests/common/unit/lib/emit-c-fixtures.cjs

/**
 * ==============================================================================
 * MODULE: C Emitter Fixtures
 * DESCRIPTION:
 * An independent reader of the C initializers the emitter writes, a richer
 * tables model, and the complete C text expected for the smallest and the
 * richer model.
 *
 * FEATURES & RATIONALE:
 * 1. The expected text is written section by section from Microsoft's
 *    description of the kbd.h tables; the comment above each section gives the
 *    reason of its values, so a wrong value is refused by the documentation and
 *    not only by a comparison with yesterday's output.
 * 2. The reader knows C initializers only: it holds no layout constant.
 * ==============================================================================
 */

'use strict';

const { baseModel } = require('./model-fixtures.cjs');

// =============================================
// ======= 1/ Reader of C initializers =========
// =============================================

// The members of KBDTABLES in kbd.h's order.
const KBDTABLES_FIELDS = [
	'pCharModifiers',
	'pVkToWcharTable',
	'pDeadKey',
	'pKeyNames',
	'pKeyNamesExt',
	'pKeyNamesDead',
	'pusVSCtoVK',
	'bMaxVSCtoVK',
	'pVSCtoVK_E0',
	'pVSCtoVK_E1',
	'fLocaleFlags',
	'nLgMax',
	'cbLgEntry',
	'pLigature',
	'dwType',
	'dwSubType'
];

/** Splits an initializer into its C tokens; refuses a character it does not know. */
function tokenize(text) {
	const tokens = [];
	const pattern = /\s*(0x[0-9a-f]+|\d+|[A-Za-z_]\w*|[{}(),&;])/y;
	while (pattern.lastIndex < text.length) {
		const at = pattern.lastIndex;
		const match = pattern.exec(text);
		if (!match) throw new Error(`not a C initializer: ${text.slice(at, at + 40)}`);
		tokens.push(match[1]);
		if (match[1] === ';') return tokens;
	}
	throw new Error('an initializer without its semicolon');
}

/**
 * Reads one initializer: a number, a braced list as an array, KP(x) as
 * {ref: x} (null for a null pointer) and sizeof(T) as {sizeof: T}.
 */
function parseInitializer(tokens) {
	let at = 0;
	const expect = (token) => {
		if (tokens[at] !== token) throw new Error(`expected ${token}, read ${tokens[at]}`);
		at += 1;
	};
	const value = () => {
		const token = tokens[at];
		at += 1;
		if (/^\d/.test(token)) return Number(token);
		if (token === '{') {
			const list = [];
			while (tokens[at] !== '}') {
				list.push(value());
				// C accepts a comma after the last value.
				if (tokens[at] !== '}') expect(',');
			}
			expect('}');
			return list;
		}
		if (token !== 'KP' && token !== 'sizeof') throw new Error(`unexpected ${token}`);
		expect('(');
		if (tokens[at] === '&') at += 1;
		const name = tokens[at];
		at += 1;
		expect(')');
		if (token === 'sizeof') return { sizeof: name };
		return { ref: name === '0' ? null : name };
	};
	const result = value();
	expect(';');
	return result;
}

/**
 * Every constant a C text defines.
 * @returns {Object<string, {type: string, value: *}>}
 */
function readTables(text) {
	const tables = {};
	for (const match of text.matchAll(/^static const (\w+) (\w+)(?:\[(\d*)\])? = /gm)) {
		const [head, type, name, length] = match;
		if (tables[name]) throw new Error(`${name} is defined twice`);
		const value = parseInitializer(tokenize(text.slice(match.index + head.length)));
		if (length && Number(length) !== value.length)
			throw new Error(`${name} declares ${length} entries and holds ${value.length}`);
		tables[name] = { type, value };
	}
	return tables;
}

/** The KBDTABLES members by name. */
function readKbdTables(text) {
	const { value } = readTables(text).KbdTables;
	if (value.length !== KBDTABLES_FIELDS.length) throw new Error('KBDTABLES member count');
	return Object.fromEntries(KBDTABLES_FIELDS.map((field, i) => [field, value[i]]));
}

// =====================================
// ======= 2/ The two models ===========
// =====================================

/** The smallest model the emitter takes: no key and no dead key of its own. */
function emptyModel(over = {}) {
	return baseModel({ keys: [], dead_keys: [], ...over });
}

/**
 * A model using every table: a Ctrl+Alt column placed before Ctrl, a Kana
 * column held with VK_OEM_8, a dead cell, two ligature lengths, a Caps Lock
 * row, a chained dead key, an unnamed one, key names and moved scan codes.
 */
function fullModel(over = {}) {
	return baseModel({
		dll_name: 'ergofull',
		layout_text: 'Ergopti full',
		flags: ['altgr'],
		keyboard_type: 'jis',
		columns: [0, 1, 6, 2, 8],
		modifier_vks: { kana: 0xdf },
		keys: [
			{
				vk: 0x41,
				attributes: 1,
				cells: [
					{ char: 0x61 },
					{ char: 0x41 },
					{ ligature: [0xd83d, 0xde00] },
					null,
					{ dead: 0x5e }
				]
			},
			{
				vk: 0x32,
				attributes: 2,
				cells: [{ char: 0xe9 }, { char: 0x32 }, null, null, null],
				caps_cells: [{ char: 0xc9 }, { char: 0x32 }, null, null, null]
			},
			{
				vk: 0x42,
				attributes: 0,
				cells: [{ char: 0x62 }, null, null, null, { ligature: [0x62, 0x69, 0x73] }]
			},
			{
				vk: 0x20,
				attributes: 0,
				cells: [{ char: 0x20 }, { char: 0xa0 }, { char: 0x5f }, { char: 0x20 }, { char: 0x202f }]
			}
		],
		dead_keys: [
			{
				dead: 0x5e,
				name: 'Hat',
				rules: [
					{ base: 0x61, result: 0xe2 },
					{ base: 0x5e, result: 0xa8, dead: true }
				]
			},
			{ dead: 0xa8, rules: [{ base: 0x20, result: 0xa8 }] },
			{ dead: 0x60, name: 'Bar', rules: [{ base: 0x65, result: 0xe8 }] }
		],
		key_names: [
			{ sc: 0x01, name: 'Échap' },
			{ sc: 0x3a, name: 'Maj' }
		],
		key_names_ext: [{ sc: 0x1c, name: 'Go' }],
		scancodes: [{ sc: 0x10, vk: 0x41 }],
		scancodes_e0: [
			{ sc: 0x38, vk: 0xdf },
			{ sc: 0x02, vk: 0x5d }
		],
		...over
	});
}

// =========================================
// ======= 3/ The expected C texts =========
// =========================================

// The Win32 names of the unsigned 8, 16 and 32-bit integers (WCHAR is UTF-16),
// then the pointer of a table: native, or in the SysWOW64 image the 64-bit
// slot kbd.h's KBD_LONG_POINTER makes, a 32-bit address and a zero high half.
const TYPES_AND_POINTERS = `typedef unsigned char BYTE;
typedef unsigned short WORD;
typedef unsigned short WCHAR;
typedef unsigned int DWORD;
#if defined(KBD_WOW64)
/* The SysWOW64 image: kbd.h pointers are 64 bits wide (BUILD_WOW6432). */
#define KPTR(T) struct { T *p; DWORD hi; } __attribute__((aligned(8)))
#define KP(x) { (x), 0 }
#define KBD_PTR_SIZE 8
#else
#define KPTR(T) T *
#define KP(x) (x)
#define KBD_PTR_SIZE (sizeof(void *))
#endif

typedef struct { BYTE Vk; BYTE ModBits; } VK_TO_BIT;
`;

// The structures no model changes: the one-column rows of the keypad table,
// VK_TO_WCHAR_TABLE (pointer, column count, row size), DEADKEY (accent and base
// in one DWORD, the composed unit, its flags), VSC_LPWSTR and VSC_VK.
const FIXED_STRUCTS = `typedef struct { BYTE VirtualKey; BYTE Attributes; WCHAR wch[1]; } VK_TO_WCHARS_1;
typedef struct { KPTR(const void) pVkToWchars; BYTE nModifications; BYTE cbSize; } VK_TO_WCHAR_TABLE;
typedef struct { DWORD dwBoth; WCHAR wchComposed; WORD uFlags; } DEADKEY;
typedef struct { BYTE vsc; KPTR(const WCHAR) pwsz; } VSC_LPWSTR;
typedef struct { BYTE Vsc; WORD Vk; } VSC_VK;
typedef struct { KPTR(const void) p; } DEADNAME;
`;

// KBDTABLES' members in kbd.h's order, then the sizes these layouts have. Of
// KBDTABLES with 8-byte pointers: 7 pointers (56), a BYTE padded to 64, 2
// pointers (80), a DWORD and 2 BYTEs padded to 88, a pointer (96), 2 DWORDs
// (104). With 4-byte pointers: 28, 32, 40, 44, 48, 52, 60. VK_TO_WCHAR_TABLE is
// a pointer and 2 BYTEs padded to a pointer; VSC_LPWSTR a BYTE padded, a
// pointer; DEADKEY 4 + 2 + 2; VSC_VK a BYTE padded to 2, a WORD.
const KBDTABLES_STRUCT = `typedef struct {
	KPTR(const MODIFIERS) pCharModifiers;
	KPTR(const VK_TO_WCHAR_TABLE) pVkToWcharTable;
	KPTR(const DEADKEY) pDeadKey;
	KPTR(const VSC_LPWSTR) pKeyNames;
	KPTR(const VSC_LPWSTR) pKeyNamesExt;
	KPTR(const DEADNAME) pKeyNamesDead;
	KPTR(const WORD) pusVSCtoVK;
	BYTE bMaxVSCtoVK;
	KPTR(const VSC_VK) pVSCtoVK_E0;
	KPTR(const VSC_VK) pVSCtoVK_E1;
	DWORD fLocaleFlags;
	BYTE nLgMax;
	BYTE cbLgEntry;
	KPTR(const void) pLigature;
	DWORD dwType;
	DWORD dwSubType;
} KBDTABLES;

/* The layouts the independent reader (kbd-dll/reader.cjs) expects. */
_Static_assert(sizeof(KBDTABLES) == (KBD_PTR_SIZE == 8 ? 104 : 60), "KBDTABLES layout");
_Static_assert(sizeof(VK_TO_WCHAR_TABLE) == (KBD_PTR_SIZE == 8 ? 16 : 8), "VK_TO_WCHAR_TABLE layout");
_Static_assert(sizeof(VSC_LPWSTR) == 2 * KBD_PTR_SIZE, "VSC_LPWSTR layout");
_Static_assert(sizeof(DEADKEY) == 8, "DEADKEY layout");
_Static_assert(sizeof(VSC_VK) == 4, "VSC_VK layout");
`;

// VK_NUMPAD0 (0x60) to VK_NUMPAD9 (0x69) type the digits U+0030 to U+0039.
const NUMPAD_ROWS = `static const VK_TO_WCHARS_1 aVkToWchNumpad[] = {
	{ 0x60, 0, { 0x0030 } },
	{ 0x61, 0, { 0x0031 } },
	{ 0x62, 0, { 0x0032 } },
	{ 0x63, 0, { 0x0033 } },
	{ 0x64, 0, { 0x0034 } },
	{ 0x65, 0, { 0x0035 } },
	{ 0x66, 0, { 0x0036 } },
	{ 0x67, 0, { 0x0037 } },
	{ 0x68, 0, { 0x0038 } },
	{ 0x69, 0, { 0x0039 } },
	{ 0, 0, { 0 } }
};
/* The keypad digits come last: VkKeyScan prefers the main keys. */
`;

// Scan codes 0x18 to 0x7f of kbd.h's type-4 keyboard (T18 to T7F), 8 a line.
// High byte: KBDEXT 01 (right Shift, Num Lock), KBDMULTIVK 02 (keypad *, Num
// Lock, Scroll Lock), KBDSPECIAL | KBDNUMPAD 0c (the keypad's cursor keys). A
// scan code without key is VK__none_, 0xff.
const SCANCODES_FROM_18 = `	0x004f, 0x0050, 0x00db, 0x00dd, 0x000d, 0x00a2, 0x0041, 0x0053,
	0x0044, 0x0046, 0x0047, 0x0048, 0x004a, 0x004b, 0x004c, 0x00ba,
	0x00de, 0x00c0, 0x00a0, 0x00dc, 0x005a, 0x0058, 0x0043, 0x0056,
	0x0042, 0x004e, 0x004d, 0x00bc, 0x00be, 0x00bf, 0x01a1, 0x026a,
	0x00a4, 0x0020, 0x0014, 0x0070, 0x0071, 0x0072, 0x0073, 0x0074,
	0x0075, 0x0076, 0x0077, 0x0078, 0x0079, 0x0390, 0x0291, 0x0c24,
	0x0c26, 0x0c21, 0x006d, 0x0c25, 0x0c0c, 0x0c27, 0x006b, 0x0c23,
	0x0c28, 0x0c22, 0x0c2d, 0x0c2e, 0x002c, 0x00ff, 0x00e2, 0x007a,
	0x007b, 0x000c, 0x00ee, 0x00f1, 0x00ea, 0x00f9, 0x00f5, 0x00f3,
	0x00ff, 0x00ff, 0x00fb, 0x002f, 0x007c, 0x007d, 0x007e, 0x007f,
	0x0080, 0x0081, 0x0082, 0x0083, 0x0084, 0x0085, 0x0086, 0x00ed,
	0x00ff, 0x00e9, 0x00ff, 0x00c1, 0x00ff, 0x00ff, 0x0087, 0x00ff,
	0x00ff, 0x00ff, 0x00ff, 0x00eb, 0x0009, 0x00ff, 0x00c2, 0x00ec,
};
`;

// The keys behind the E0 prefix below and above right Alt (0x38), all
// KBDEXT, sorted by scan code: media keys, keypad Enter (0x1c), right Ctrl
// (0x1d), keypad / (0x35), Print Screen (0x37), Ctrl+Pause as VK_CANCEL (0x46),
// the cursor block (0x47 to 0x53), the Windows and power keys, the browser keys.
const E0_TO_37 = `	{ 0x10, 0x01b1 },
	{ 0x19, 0x01b0 },
	{ 0x1c, 0x010d },
	{ 0x1d, 0x01a3 },
	{ 0x20, 0x01ad },
	{ 0x21, 0x01b7 },
	{ 0x22, 0x01b3 },
	{ 0x24, 0x01b2 },
	{ 0x2e, 0x01ae },
	{ 0x30, 0x01af },
	{ 0x32, 0x01ac },
	{ 0x35, 0x016f },
	{ 0x37, 0x012c },
`;
const E0_FROM_46 = `	{ 0x46, 0x0103 },
	{ 0x47, 0x0124 },
	{ 0x48, 0x0126 },
	{ 0x49, 0x0121 },
	{ 0x4b, 0x0125 },
	{ 0x4d, 0x0127 },
	{ 0x4f, 0x0123 },
	{ 0x50, 0x0128 },
	{ 0x51, 0x0122 },
	{ 0x52, 0x012d },
	{ 0x53, 0x012e },
	{ 0x5b, 0x015b },
	{ 0x5c, 0x015c },
	{ 0x5d, 0x015d },
	{ 0x5f, 0x015f },
	{ 0x65, 0x01aa },
	{ 0x66, 0x01ab },
	{ 0x67, 0x01a8 },
	{ 0x68, 0x01a9 },
	{ 0x69, 0x01a7 },
	{ 0x6a, 0x01a6 },
	{ 0x6b, 0x01b6 },
	{ 0x6c, 0x01b4 },
	{ 0x6d, 0x01b5 },
	{ 0, 0 }
};
`;

// E1 1D is Pause (VK_PAUSE 0x13), the one key behind the E1 prefix.
const E1_TABLE = `static const VSC_VK aE1VscToVk[] = {
	{ 0x1d, 0x0013 },
	{ 0, 0 }
};
`;

// The export. In the SysWOW64 image it returns 64 bits in EDX:EAX: the address
// in EAX, sign-extended by cdq (cltd in the AT&T syntax clang reads).
const EXPORT = String.raw`
/* The one export (ordinal 1): the system calls it to get the tables. */
#if defined(KBD_WOW64)
/* kbd.h returns a KBD_LONG_POINTER, 64 bits wide under BUILD_WOW6432: EDX:EAX, the high
   half the sign of EAX, as Microsoft's SysWOW64 layouts do (mov eax, imm32; cdq; ret). */
unsigned long long __stdcall KbdLayerDescriptor(void)
{
	unsigned long long tables;
	__asm__("movl %1, %%eax\n\tcltd" : "=A"(tables) : "i"(&KbdTables));
	return tables;
}
#else
const KBDTABLES *__stdcall KbdLayerDescriptor(void) { return &KbdTables; }
#endif
`;

/** The C text of the smallest model: Base and Shift, no key of its own. */
const MINIMAL_C = [
	'/* ergopti.c: generated by tools/kbd-dll.cjs from the kbd tables model; do not edit. */\n',
	TYPES_AND_POINTERS,
	// Shift, Ctrl and Alt always count: 1 | 2 | 4 = 7, hence 8 ModNumber entries.
	'typedef struct { KPTR(const VK_TO_BIT) pVkToBit; WORD wMaxModBits; BYTE ModNumber[8]; } MODIFIERS;\n',
	'typedef struct { BYTE VirtualKey; BYTE Attributes; WCHAR wch[2]; } VK_TO_WCHARS_N;\n',
	FIXED_STRUCTS,
	KBDTABLES_STRUCT,
	// Two BYTEs and two WCHARs.
	'_Static_assert(sizeof(VK_TO_WCHARS_N) == 6, "VK_TO_WCHARS layout");\n\n',
	// VK_SHIFT 0x10 is KBDSHIFT 1, VK_CONTROL 0x11 KBDCTRL 2, VK_MENU 0x12 KBDALT 4.
	// Combination 0 is column 0 and 1 (Shift) column 1; the rest SHFT_INVALID, 0x0f.
	`static const VK_TO_BIT aVkToBits[] = {
	{ 0x10, 0x01 },
	{ 0x11, 0x02 },
	{ 0x12, 0x04 },
	{ 0, 0 }
};
static const MODIFIERS CharModifiers = { KP(aVkToBits), 7, { 0x00, 0x01, 0x0f, 0x0f, 0x0f, 0x0f, 0x0f, 0x0f } };

`,
	// Tab, keypad + / * -, Backspace, Cancel, Escape, Return and Space type their
	// control or ASCII character, Shift held or not.
	`static const VK_TO_WCHARS_N aVkToWchMain[] = {
	{ 0x09, 0x00, { 0x0009, 0x0009 } },
	{ 0x6b, 0x00, { 0x002b, 0x002b } },
	{ 0x6f, 0x00, { 0x002f, 0x002f } },
	{ 0x6a, 0x00, { 0x002a, 0x002a } },
	{ 0x6d, 0x00, { 0x002d, 0x002d } },
	{ 0x08, 0x00, { 0x0008, 0x0008 } },
	{ 0x03, 0x00, { 0x0003, 0x0003 } },
	{ 0x1b, 0x00, { 0x001b, 0x001b } },
	{ 0x0d, 0x00, { 0x000d, 0x000d } },
	{ 0x20, 0x00, { 0x0020, 0x0020 } },
	{ 0, 0, { 0, 0 } }
};
`,
	NUMPAD_ROWS,
	`static const VK_TO_WCHAR_TABLE aVkToWcharTable[] = {
	{ KP(aVkToWchMain), 2, sizeof(VK_TO_WCHARS_N) },
	{ KP(aVkToWchNumpad), 1, sizeof(VK_TO_WCHARS_1) },
	{ KP(0), 0, 0 }
};

`,
	// No name: two tables holding their terminator only, and no dead-key table.
	`static const VSC_LPWSTR aKeyNames[] = {
	{ 0, KP(0) }
};
static const VSC_LPWSTR aKeyNamesExt[] = {
	{ 0, KP(0) }
};

`,
	// 0x00 none, Escape, 1 to 0, - (0xbd), = (0xbb), Backspace, Tab, Q W E R T Y U I.
	`static const WORD ausVSCtoVK[128] = {
	0x00ff, 0x001b, 0x0031, 0x0032, 0x0033, 0x0034, 0x0035, 0x0036,
	0x0037, 0x0038, 0x0039, 0x0030, 0x00bd, 0x00bb, 0x0008, 0x0009,
	0x0051, 0x0057, 0x0045, 0x0052, 0x0054, 0x0059, 0x0055, 0x0049,
`,
	SCANCODES_FROM_18,
	'static const VSC_VK aE0VscToVk[] = {\n',
	E0_TO_37,
	// Right Alt is VK_RMENU.
	'\t{ 0x38, 0x01a5 },\n',
	E0_FROM_46,
	E1_TABLE,
	// KBD_VERSION 1 in the high word and no KLLF flag; no ligature; keyboard type
	// 4, sub-type 0.
	`
static const KBDTABLES KbdTables = {
	KP(&CharModifiers),
	KP(aVkToWcharTable),
	KP(0),
	KP(aKeyNames),
	KP(aKeyNamesExt),
	KP(0),
	KP(ausVSCtoVK),
	128,
	KP(aE0VscToVk),
	KP(aE1VscToVk),
	0x00010000,
	0,
	0,
	KP(0),
	4,
	0
};
`,
	EXPORT
].join('');

/** The C text of `fullModel()`. */
const FULL_C = [
	'/* ergofull.c: generated by tools/kbd-dll.cjs from the kbd tables model; do not edit. */\n',
	TYPES_AND_POINTERS,
	// Kana (8) joins Shift, Ctrl and Alt: 15, hence 16 entries.
	'typedef struct { KPTR(const VK_TO_BIT) pVkToBit; WORD wMaxModBits; BYTE ModNumber[16]; } MODIFIERS;\n',
	'typedef struct { BYTE VirtualKey; BYTE Attributes; WCHAR wch[5]; } VK_TO_WCHARS_N;\n',
	FIXED_STRUCTS,
	// LIGATUREn as wide as the longest ligature, three units.
	'typedef struct { BYTE VirtualKey; WORD ModificationNumber; WCHAR wch[3]; } LIGATURE_N;\n',
	KBDTABLES_STRUCT,
	// 2 + 5 * 2; a BYTE padded to 2, a WORD and three WCHARs.
	'_Static_assert(sizeof(VK_TO_WCHARS_N) == 12, "VK_TO_WCHARS layout");\n',
	'_Static_assert(sizeof(LIGATURE_N) == 10, "LIGATURE layout");\n\n',
	// Kana is held with VK_OEM_8 (0xdf). Columns are 0, Shift 1, Ctrl+Alt 6, Ctrl 2
	// and Kana 8, so ModNumber[1] = 1, [2] = 3, [6] = 2, [8] = 4.
	`static const VK_TO_BIT aVkToBits[] = {
	{ 0x10, 0x01 },
	{ 0x11, 0x02 },
	{ 0x12, 0x04 },
	{ 0xdf, 0x08 },
	{ 0, 0 }
};
static const MODIFIERS CharModifiers = { KP(aVkToBits), 15, { 0x00, 0x01, 0x03, 0x0f, 0x0f, 0x0f, 0x02, 0x0f, 0x04, 0x0f, 0x0f, 0x0f, 0x0f, 0x0f, 0x0f, 0x0f } };

`,
	// WCH_NONE f000, WCH_DEAD f001, WCH_LGTR f002. A row of virtual key 0xff holds
	// the dead characters of the row above, or its Caps Lock characters (SGCAPS).
	// Ctrl is the fourth column: Ctrl+Backspace types U+007F, Ctrl+Return U+000A.
	`static const VK_TO_WCHARS_N aVkToWchMain[] = {
	{ 0x41, 0x01, { 0x0061, 0x0041, 0xf002, 0xf000, 0xf001 } },
	{ 0xff, 0x00, { 0xf000, 0xf000, 0xf000, 0xf000, 0x005e } },
	{ 0x32, 0x02, { 0x00e9, 0x0032, 0xf000, 0xf000, 0xf000 } },
	{ 0xff, 0x00, { 0x00c9, 0x0032, 0xf000, 0xf000, 0xf000 } },
	{ 0x42, 0x00, { 0x0062, 0xf000, 0xf000, 0xf000, 0xf002 } },
	{ 0x20, 0x00, { 0x0020, 0x00a0, 0x005f, 0x0020, 0x202f } },
	{ 0x09, 0x00, { 0x0009, 0x0009, 0xf000, 0xf000, 0xf000 } },
	{ 0x6b, 0x00, { 0x002b, 0x002b, 0xf000, 0xf000, 0xf000 } },
	{ 0x6f, 0x00, { 0x002f, 0x002f, 0xf000, 0xf000, 0xf000 } },
	{ 0x6a, 0x00, { 0x002a, 0x002a, 0xf000, 0xf000, 0xf000 } },
	{ 0x6d, 0x00, { 0x002d, 0x002d, 0xf000, 0xf000, 0xf000 } },
	{ 0x08, 0x00, { 0x0008, 0x0008, 0xf000, 0x007f, 0xf000 } },
	{ 0x03, 0x00, { 0x0003, 0x0003, 0xf000, 0x0003, 0xf000 } },
	{ 0x1b, 0x00, { 0x001b, 0x001b, 0xf000, 0x001b, 0xf000 } },
	{ 0x0d, 0x00, { 0x000d, 0x000d, 0xf000, 0x000a, 0xf000 } },
	{ 0, 0, { 0, 0, 0, 0, 0 } }
};
`,
	NUMPAD_ROWS,
	`static const VK_TO_WCHAR_TABLE aVkToWcharTable[] = {
	{ KP(aVkToWchMain), 5, sizeof(VK_TO_WCHARS_N) },
	{ KP(aVkToWchNumpad), 1, sizeof(VK_TO_WCHARS_1) },
	{ KP(0), 0, 0 }
};

`,
	// DEADTRANS: the accent in the high word, the base in the low one; ^ then ^
	// enters the diaeresis (DKF_DEAD, 1).
	`static const DEADKEY aDeadKey[] = {
	{ 0x005e0061, 0x00e2, 0x0000 },
	{ 0x005e005e, 0x00a8, 0x0001 },
	{ 0x00a80020, 0x00a8, 0x0000 },
	{ 0x00600065, 0x00e8, 0x0000 },
	{ 0, 0, 0 }
};
`,
	// "Échap", "Maj" and "Go" in UTF-16, each with its terminator.
	`static const WCHAR aKeyNames_0[] = { 0x00c9, 0x0063, 0x0068, 0x0061, 0x0070, 0x0000 };
static const WCHAR aKeyNames_1[] = { 0x004d, 0x0061, 0x006a, 0x0000 };
static const VSC_LPWSTR aKeyNames[] = {
	{ 0x01, KP(aKeyNames_0) },
	{ 0x3a, KP(aKeyNames_1) },
	{ 0, KP(0) }
};
static const WCHAR aKeyNamesExt_0[] = { 0x0047, 0x006f, 0x0000 };
static const VSC_LPWSTR aKeyNamesExt[] = {
	{ 0x1c, KP(aKeyNamesExt_0) },
	{ 0, KP(0) }
};
`,
	// Each dead-key name starts with the dead character itself: "^Hat", "\`Bar".
	`static const WCHAR aDeadName_0[] = { 0x005e, 0x0048, 0x0061, 0x0074, 0x0000 };
static const WCHAR aDeadName_1[] = { 0x0060, 0x0042, 0x0061, 0x0072, 0x0000 };
static const DEADNAME aKeyNamesDead[] = {
	{ KP(aDeadName_0) },
	{ KP(aDeadName_1) },
	{ KP(0) }
};

`,
	// Scan code 0x10 sends A in place of Q.
	`static const WORD ausVSCtoVK[128] = {
	0x00ff, 0x001b, 0x0031, 0x0032, 0x0033, 0x0034, 0x0035, 0x0036,
	0x0037, 0x0038, 0x0039, 0x0030, 0x00bd, 0x00bb, 0x0008, 0x0009,
	0x0041, 0x0057, 0x0045, 0x0052, 0x0054, 0x0059, 0x0055, 0x0049,
`,
	SCANCODES_FROM_18,
	// E0 02 is added (VK_APPS) and right Alt sends VK_OEM_8, both extended.
	'static const VSC_VK aE0VscToVk[] = {\n\t{ 0x02, 0x015d },\n',
	E0_TO_37,
	'\t{ 0x38, 0x01df },\n',
	E0_FROM_46,
	E1_TABLE,
	// U+1F600 is the surrogate pair D83D DE00, in column 2, padded with WCH_NONE to
	// three units; B's ligature "bis" is in column 4.
	`static const LIGATURE_N aLigature[] = {
	{ 0x41, 2, { 0xd83d, 0xde00, 0xf000 } },
	{ 0x42, 4, { 0x0062, 0x0069, 0x0073 } },
	{ 0, 0, { 0, 0, 0 } }
};
`,
	// KBD_VERSION 1 and KLLF_ALTGR (1); ligatures of up to 3 units; the Japanese
	// keyboard type 7, sub-type 2.
	`
static const KBDTABLES KbdTables = {
	KP(&CharModifiers),
	KP(aVkToWcharTable),
	KP(aDeadKey),
	KP(aKeyNames),
	KP(aKeyNamesExt),
	KP(aKeyNamesDead),
	KP(ausVSCtoVK),
	128,
	KP(aE0VscToVk),
	KP(aE1VscToVk),
	0x00010001,
	3,
	sizeof(LIGATURE_N),
	KP(aLigature),
	7,
	2
};
`,
	EXPORT
].join('');

module.exports = { FULL_C, MINIMAL_C, emptyModel, fullModel, readKbdTables, readTables };
