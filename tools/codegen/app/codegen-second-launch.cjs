// tools/codegen/app/codegen-second-launch.cjs

/**
 * ==============================================================================
 * MODULE: Second Launch Codegen
 * DESCRIPTION:
 * Projects the `second_launch.*` sentences of every locale to
 * windows/_generated/second_launch.ahk, read when a second copy of the
 * application is refused.
 *
 * The same file lists the names a running copy may carry, from
 * manifest/products.json: a release of before a rename is still this
 * application, and a copy of today asks it to quit too.
 *
 * WHY A GENERATED TABLE:
 * The Windows single-owner gate runs before the bundle is extracted, so no
 * locale file can be read there. The sentences still live in
 * _shared/core/i18n/data/locales/*.json, translated like every other string.
 * macOS reads the same keys from its bundle, and Linux gets the ones it shows
 * through codegen-linux-shell-messages.cjs.
 *
 * FAIL FAST:
 * An empty or multi-line value, a key one locale lacks, or a placeholder left
 * unfilled stops the generator before anything is written.
 *
 * USAGE:  node {tools.codegen}/app/codegen-second-launch.cjs
 * ==============================================================================
 */

'use strict';

const fs = require('fs');
const path = require('path');
const { fillCatalogue, manifest } = require('../../lib/product/products.cjs');

const repoPaths = require('../../lib/repo-paths.cjs');

const LOCALES_DIR = repoPaths.abs('i18n', 'data', 'locales');
const OUTPUT = repoPaths.abs('ergoptia.windows', '_generated', 'second_launch.ahk');
const PREFIX = 'second_launch.';
const SOURCE_LOCALE = 'en';

/**
 * The second-launch sentences of one locale.
 * @param {string} code Locale code.
 * @returns {Object<string,string>} name -> sentence.
 */
function messagesOf(code) {
	const catalogue = fillCatalogue(
		JSON.parse(fs.readFileSync(path.join(LOCALES_DIR, `${code}.json`), 'utf8'))
	);
	const out = {};
	for (const [key, value] of Object.entries(catalogue)) {
		if (!key.startsWith(PREFIX)) continue;
		if (typeof value !== 'string' || value === '' || /[\r\n{}]/.test(value))
			throw new Error(`${code}.json ${key}: expected one non-empty line with no placeholder left`);
		out[key.slice(PREFIX.length)] = value;
	}
	return out;
}

/**
 * An AutoHotkey string literal.
 * @param {string} text
 * @returns {string}
 */
function literal(text) {
	return `"${text.replace(/[`";]/g, (character) => '`' + character)}"`;
}

const order = JSON.parse(
	fs.readFileSync(repoPaths.abs('i18n', 'data', 'locale_order.json'), 'utf8')
).order;
const names = Object.keys(messagesOf(SOURCE_LOCALE)).sort();
if (names.length === 0) throw new Error(`${SOURCE_LOCALE}.json has no ${PREFIX} message`);
const rows = order.map((code) => {
	const messages = messagesOf(code);
	if (Object.keys(messages).sort().join() !== names.join())
		throw new Error(`${code}.json: its ${PREFIX}* keys differ from ${SOURCE_LOCALE}.json`);
	const entries = names.map((name) => `\t\t\t"${name}", ${literal(messages[name])}`);
	return `\t\t"${code}", Map(\n${entries.join(',\n')})`;
});

// The application's own names, newest first. A folder_only entry names no release.
const { app } = manifest.products;
const releases = [app.current, ...app.former.filter((entry) => !entry.folder_only)];
const list = (values) => `[${[...new Set(values)].map(literal).join(', ')}]`;

// The UTF-8 BOM is the first character: AutoHotkey sources carry it.
const ahk = `\uFEFF; _generated/second_launch.ahk
; AUTO-GENERATED from _shared/core/i18n/data/locales/*.json (${PREFIX}* keys).
; DO NOT EDIT BY HAND — run \`npm run codegen:second-launch\` to refresh.
#Requires AutoHotkey v2.0

; ==============================================================================
; MODULE: Second Launch Data (Windows)
; DESCRIPTION:
; What a refused second launch tells the user, in every locale, and the names a
; running copy may carry. The single-owner gate runs before the bundle holding
; the locale files is extracted.
; ==============================================================================

; The product name in the version resource of every release, newest first.
SecondLaunchProductNames() {
	return ${list(releases.map((entry) => entry.display))}
}

; The entry script of every release run from source, newest first.
SecondLaunchEntryScripts() {
	return ${list(releases.map((entry) => `${entry.file_stem}.ahk`))}
}

; The name of each sentence, for the code that picks one. The prefix keeps clear
; of the members every class has, such as Clone.
class SecondLaunchText {
${names.map((name) => `\tstatic REASON_${name.toUpperCase()} := "${name}"`).join('\n')}
}

/**
 * One sentence in one language, or in English for a language without catalogue.
 * @param {String} Language ISO 639 code, such as NativeSystemUiLanguageCode's.
 * @param {String} Name The key after "${PREFIX}".
 * @returns {String}
 */
SecondLaunchMessage(Language, Name) {
	static Messages := Map(
${rows.join(',\n')})
	Code := StrLower(SubStr(Language, 1, 2))
	; The shipped Norwegian catalogue covers both written forms.
	if Code == "nb" || Code == "nn"
		Code := "no"
	return Messages[Messages.Has(Code) ? Code : "${SOURCE_LOCALE}"][Name]
}
`;
fs.writeFileSync(OUTPUT, ahk);
console.log(`[OK] ${path.relative(repoPaths.REPO_ROOT, OUTPUT)} (${order.length} locale(s))`);
