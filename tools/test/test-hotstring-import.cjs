// tools/test/test-hotstring-import.cjs

/**
 * ==============================================================================
 * MODULE: Hotstring Library Import
 * DESCRIPTION:
 * Pins _shared/ui/hotstring_import.js, which reads the libraries of other text
 * expanders for the personal hotstring editor's import preview: the format is
 * recognised from the content, folders become sections, variables are
 * translated only where an exact equivalent exists (and every translated
 * template passes the shared template validator), scripts are skipped and
 * listed, unreadable lines become warnings, CSV guard apostrophes are dropped
 * and plain braces are protected from the output grammar.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const zlib = require('node:zlib');

const UI = path.resolve(__dirname, '../../apps/ergoptia/_shared/ui');
const REGISTRY = path.resolve(
	__dirname,
	'../../packages/features/hotstrings/catalog/common/template_variables.json'
);

const context = vm.createContext({
	Blob,
	Response,
	DecompressionStream,
	TextDecoder,
	console
});
vm.runInContext(fs.readFileSync(path.join(UI, 'hotstring_import.js'), 'utf8'), context);
vm.runInContext(fs.readFileSync(path.join(UI, 'hotstring_template.js'), 'utf8'), context);
vm.runInContext(fs.readFileSync(path.join(UI, 'hotstring_template_picker.js'), 'utf8'), context);
context.registry = JSON.parse(fs.readFileSync(REGISTRY, 'utf8'));
vm.runInContext(
	'this.I = HOTSTRING_IMPORT; this.templates = HOTSTRING_TEMPLATE_PICKER.create(registry, HOTSTRING_TEMPLATE.create(registry));',
	context
);
const I = context.I;
// The editor's own validator: a translated template the editor would refuse fails here.
const templates = context.templates;

// The module's arrays come from the page realm: copy them before comparing.
const triggers = (result) => Array.from(result.entries, (e) => e.trigger);
const byTrigger = (result, trigger) => result.entries.find((e) => e.trigger === trigger);
const validTemplate = (entry) => {
	const check = templates.validate(entry.output, 'linux');
	assert.ok(check.ok, `${entry.trigger}: ${entry.output} → ${JSON.stringify(check)}`);
};

// ======= Espanso =======
{
	const yaml = [
		'# a comment',
		'global_vars:',
		'  - name: today',
		'    type: date',
		'    params:',
		'      format: "%d/%m/%Y"',
		'matches:',
		'  - trigger: ":sig"',
		'    replace: |',
		'      Best regards,',
		'      Camille',
		'  - triggers: [":hi", ":hello"]',
		'    replace: "Hello {{clipboard}} $|$!"',
		'    word: true',
		'  - trigger: ":now"',
		'    replace: "{{today}}"',
		'  - trigger: ":ip"',
		'    replace: "{{output}}"',
		'    vars:',
		'      - name: output',
		'        type: shell',
		'        params:',
		'          cmd: "curl ifconfig.me"',
		'  - trigger: ":form"',
		'    replace: "{{form1.name}}"',
		"  - trigger: ':q'",
		"    replace: 'it''s {braces}'",
		'  - replace: "no trigger"'
	].join('\n');
	assert.equal(I.detect('base.yml', yaml), I.FORMAT.espanso);
	const r = I.parse('base.yml', yaml);
	assert.deepEqual(triggers(r), [':sig', ':hi', ':hello', ':now', ':form', ':q']);
	assert.equal(byTrigger(r, ':sig').output, 'Best regards,{Enter}Camille{Enter}');
	assert.equal(byTrigger(r, ':sig').section, 'base', 'the file is the folder');
	const hi = byTrigger(r, ':hi');
	assert.equal(hi.template, true);
	assert.equal(hi.output, 'Hello {clipboard} {cursor}!');
	assert.equal(hi.is_word, true);
	assert.equal(hi.auto_expand, true);
	validTemplate(hi);
	const now = byTrigger(r, ':now');
	assert.equal(now.output, '{date:DD/MM/YYYY}');
	validTemplate(now);
	assert.equal(byTrigger(r, ':form').note, I.REASON.untranslated, 'a form stays flagged');
	assert.equal(byTrigger(r, ':q').output, "it's {{}braces{}}", 'plain braces are protected');
	assert.deepEqual(
		Array.from(r.skipped, (s) => [s.trigger, s.reason]),
		[[':ip', I.REASON.script]]
	);
	assert.equal(r.warnings.length, 1);
	assert.equal(r.warnings[0].reason, I.REASON.noTrigger);
}

// ======= AutoHotkey =======
{
	const ahk = [
		'#Requires AutoHotkey v2.0',
		'::btw::by the way',
		':*?C:Xx::exact `n line',
		':T:{b}::{literal}',
		'::enter::one{Enter}two',
		':X:run::Run "notepad"',
		'::code::',
		'  MsgBox "hi"',
		'return',
		'::multi::',
		'(',
		'first',
		'second',
		')'
	].join('\n');
	assert.equal(I.detect('mine.ahk', ahk), I.FORMAT.ahk);
	const r = I.parse('mine.ahk', ahk);
	assert.deepEqual(triggers(r), ['btw', 'Xx', '{b}', 'enter', 'multi']);
	const btw = byTrigger(r, 'btw');
	assert.equal(btw.auto_expand, false);
	assert.equal(btw.is_word, true);
	const xx = byTrigger(r, 'Xx');
	assert.deepEqual([xx.auto_expand, xx.is_word, xx.is_case_sensitive], [true, false, true]);
	assert.equal(xx.output, 'exact {Enter} line');
	assert.equal(byTrigger(r, '{b}').output, '{{}literal{}}', 'T sends braces as text');
	assert.equal(byTrigger(r, 'enter').output, 'one{Enter}two', 'a key name stays a key');
	assert.equal(byTrigger(r, 'multi').output, 'first{Enter}second');
	assert.deepEqual(
		Array.from(r.skipped, (s) => s.trigger),
		['run', 'code']
	);
}

// ======= CSV (aText, Rocket Typist, TextExpander CSV, any) =======
{
	const csv = [
		'Abbreviation;Content;Label',
		'adr;"12 rue des Lilas\n69003 Lyon";Perso',
		"'=sum;'=SUM(A1);Calc",
		'lonely',
		'tel;0601020304;'
	].join('\n');
	assert.equal(I.detect('export.csv', csv), I.FORMAT.csv);
	const r = I.parse('export.csv', csv);
	assert.deepEqual(triggers(r), ['adr', '=sum', 'tel']);
	assert.equal(byTrigger(r, 'adr').output, '12 rue des Lilas{Enter}69003 Lyon');
	assert.equal(byTrigger(r, 'adr').section, 'Perso');
	assert.equal(byTrigger(r, '=sum').output, '=SUM(A1)', 'the guard apostrophe is dropped');
	assert.equal(byTrigger(r, 'tel').section, null);
	assert.equal(r.warnings.length, 1);
	assert.equal(r.warnings[0].line, 5, 'the warning names the line (the quoted break counts)');
	// Without a header: trigger, text, folder.
	const bare = I.parse('x.csv', 'a,alpha\nb,beta,Greek\n');
	assert.deepEqual(triggers(bare), ['a', 'b']);
	assert.equal(byTrigger(bare, 'b').section, 'Greek');
}

// ======= macOS text replacements =======
{
	const plist = `<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<array>
	<dict>
		<key>phrase</key>
		<string>On my way &amp; soon</string>
		<key>shortcut</key>
		<string>omw</string>
	</dict>
	<dict>
		<key>phrase</key>
		<string></string>
		<key>shortcut</key>
		<string>empty</string>
	</dict>
</array>
</plist>`;
	assert.equal(I.detect('Text Substitutions.plist', plist), I.FORMAT.macos);
	const r = I.parse('Text Substitutions.plist', plist);
	assert.deepEqual(triggers(r), ['omw']);
	assert.equal(byTrigger(r, 'omw').output, 'On my way & soon');
	assert.equal(byTrigger(r, 'omw').auto_expand, false);
	assert.equal(r.warnings[0].reason, I.REASON.noOutput);
}

// ======= TextExpander =======
{
	const plist = `<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>groupInfo</key><dict><key>groupName</key><string>Work</string></dict>
<key>snippetsTE2</key><array>
<dict><key>abbreviation</key><string>;dt</string><key>plainText</key><string>Le %d/%m/%Y, %clipboard%|</string><key>snippetType</key><integer>0</integer></dict>
<dict><key>abbreviation</key><string>;sh</string><key>plainText</key><string>echo</string><key>snippetType</key><integer>3</integer></dict>
<dict><key>abbreviation</key><string>;k</string><key>plainText</key><string>a%key:tab%b</string><key>snippetType</key><integer>0</integer></dict>
</array></dict></plist>`;
	assert.equal(I.detect('Work.textexpander', plist), I.FORMAT.textexpander);
	const r = I.parse('Work.textexpander', plist);
	assert.deepEqual(triggers(r), [';dt', ';k']);
	const dt = byTrigger(r, ';dt');
	assert.equal(dt.output, 'Le {date:DD/MM/YYYY}, {clipboard}{cursor}');
	assert.equal(dt.section, 'Work');
	validTemplate(dt);
	assert.equal(byTrigger(r, ';k').note, I.REASON.untranslated);
	assert.deepEqual(
		Array.from(r.skipped, (s) => [s.trigger, s.reason]),
		[[';sh', I.REASON.script]]
	);
}

// ======= Alfred, Raycast, Text Blaze =======
{
	const alfred = JSON.stringify({
		alfredsnippet: { snippet: 'Due {date:dd.MM.yyyy}', keyword: 'due', dontautoexpand: true }
	});
	assert.equal(I.detect('a.json', alfred), I.FORMAT.alfred);
	const a = I.parse('a.json', alfred, 'Dates');
	assert.equal(a.entries[0].output, 'Due {date:DD.MM.YYYY}');
	assert.equal(a.entries[0].auto_expand, false, '« don’t auto expand » waits for an end key');
	assert.equal(a.entries[0].section, 'Dates');
	validTemplate(a.entries[0]);
	// A single-letter ICU day has no equivalent: flagged, not half-translated.
	assert.equal(
		I.parse('b.json', JSON.stringify({ alfredsnippet: { snippet: '{date:d MMM}', keyword: 'x' } }))
			.entries[0].note,
		I.REASON.untranslated
	);

	const raycast = JSON.stringify([
		{ name: 'Mail', text: 'Hi {cursor}, {clipboard}', keyword: '!m' },
		{ name: 'Day', text: '{date format="yyyy-MM-dd"}', keyword: '!d' },
		{ name: 'Arg', text: '{argument name="x"}', keyword: '!a' }
	]);
	assert.equal(I.detect('raycast.json', raycast), I.FORMAT.raycast);
	const rc = I.parse('raycast.json', raycast);
	assert.equal(byTrigger(rc, '!m').output, 'Hi {cursor}, {clipboard}');
	assert.equal(byTrigger(rc, '!d').output, '{date:YYYY-MM-DD}');
	assert.equal(byTrigger(rc, '!a').note, I.REASON.untranslated);
	rc.entries.filter((e) => e.template && !e.note).forEach(validTemplate);

	const blaze = JSON.stringify({
		folders: [
			{
				name: 'Support',
				snippets: [
					{ shortcut: '/ty', text: 'Thanks! {time: DD/MM}' },
					{ shortcut: '/calc', text: '{=1+1}' }
				]
			}
		]
	});
	assert.equal(I.detect('blaze.json', blaze), I.FORMAT.textblaze);
	const tb = I.parse('blaze.json', blaze);
	assert.deepEqual(triggers(tb), ['/ty']);
	assert.equal(byTrigger(tb, '/ty').output, 'Thanks! {date:DD/MM}');
	assert.equal(byTrigger(tb, '/ty').section, 'Support');
	validTemplate(byTrigger(tb, '/ty'));
	assert.equal(tb.skipped[0].reason, I.REASON.script);
}

// ======= Unknown and broken files =======
{
	const r = I.parse('notes.md', '# just notes');
	assert.equal(r.format, null);
	assert.equal(r.warnings[0].reason, I.REASON.unknownFormat);
	const broken = I.parse('x.plist', '<plist><array><dict><key>shortcut</key>');
	assert.equal(broken.entries.length, 0);
}

// ======= Ergoptia's own export round trip =======
{
	const doc = {
		format: 'ergoptia-hotstrings-library/1',
		sections: [
			{
				name: 'perso',
				description: 'Perso',
				entries: [{ trigger: 'adr★', output: '12 rue', is_word: true, auto_expand: true }]
			}
		]
	};
	const r = I.parse('library.json', JSON.stringify(doc));
	assert.equal(r.format, I.FORMAT.ergoptia);
	assert.equal(r.entries[0].section, 'Perso');
	assert.equal(r.entries[0].output, '12 rue');
}

// ======= .alfredsnippets archive (stored and deflated, with a data descriptor) =======
(async () => {
	const files = [
		{ name: 'info.plist', data: Buffer.from('<plist/>'), deflate: false },
		{
			name: 'snip [abc].json',
			data: Buffer.from(JSON.stringify({ alfredsnippet: { snippet: 'Olá', keyword: 'ola' } })),
			deflate: true
		}
	];
	const locals = [];
	const centrals = [];
	let offset = 0;
	files.forEach((f) => {
		const body = f.deflate ? zlib.deflateRawSync(f.data) : f.data;
		const name = Buffer.from(f.name);
		const local = Buffer.alloc(30);
		local.writeUInt32LE(0x04034b50, 0);
		local.writeUInt16LE(f.deflate ? 0x08 : 0, 6);
		local.writeUInt16LE(f.deflate ? 8 : 0, 8);
		// Sizes deferred to a data descriptor, as some zippers write them.
		local.writeUInt16LE(name.length, 26);
		const central = Buffer.alloc(46);
		central.writeUInt32LE(0x02014b50, 0);
		central.writeUInt16LE(f.deflate ? 8 : 0, 10);
		central.writeUInt32LE(body.length, 20);
		central.writeUInt32LE(f.data.length, 24);
		central.writeUInt16LE(name.length, 28);
		central.writeUInt32LE(offset, 42);
		locals.push(local, name, body);
		centrals.push(central, name);
		offset += local.length + name.length + body.length;
	});
	const directory = Buffer.concat(centrals);
	const end = Buffer.alloc(22);
	end.writeUInt32LE(0x06054b50, 0);
	end.writeUInt16LE(files.length, 8);
	end.writeUInt16LE(files.length, 10);
	end.writeUInt32LE(directory.length, 12);
	end.writeUInt32LE(offset, 16);
	const zip = Buffer.concat([...locals, directory, end]);
	const listed = await I.unzip(zip.buffer.slice(zip.byteOffset, zip.byteOffset + zip.length));
	assert.deepEqual(
		Array.from(listed, (f) => f.name),
		['info.plist', 'snip [abc].json']
	);
	const snippet = I.parse(listed[1].name, listed[1].text, 'Greetings');
	assert.equal(snippet.entries[0].output, 'Olá');
	assert.equal(snippet.entries[0].section, 'Greetings');
	console.log('hotstring import: ok');
})().catch((error) => {
	console.error(error);
	process.exit(1);
});
