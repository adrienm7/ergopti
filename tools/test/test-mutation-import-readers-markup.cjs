// tools/test/test-mutation-import-readers-markup.cjs

/**
 * ==============================================================================
 * MODULE: Import Property List and Markup Test
 * DESCRIPTION:
 * Parses property lists as macOS writes them, truncated and malformed ones,
 * character references and the rich text of snippets.
 *
 * ROOT CAUSE ENCODED:
 * A truncated export accepted imports part of a library without a word. The
 * text of a CDATA section is literal: decoding its references changed what the
 * hotstring types.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { loadReaders, plain } = require('./support/mutation-import-readers.cjs');

const { parts, Import } = loadReaders();
const list = (xml) => plain(Import.parsePlist(xml));
const reads = (xml, value) => assert.deepEqual(list(xml), value, xml);

// ====================================
// ======= 1/ Property lists ==========
// ====================================

const DOCTYPE =
	'<?xml version="1.0" encoding="UTF-8"?>\n' +
	'<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">\n';
reads(
	`${DOCTYPE}<plist version="1.0">\n<array>\n\t<dict>\n\t\t<key>shortcut</key>\n\t\t<string>omw</string>
\t\t<key>phrase</key>\n\t\t<string>On my way!</string>\n\t</dict>\n</array>\n</plist>\n`,
	[{ shortcut: 'omw', phrase: 'On my way!' }]
);
reads(
	'<plist><dict><key>a</key><true/><key>b</key><false/><key>c</key><integer>-12</integer>' +
		'<key>d</key><real>1.5</real><key>e</key><string/><key>f</key><dict/><key>g</key><array/>' +
		'<key>h</key><date>2026-03-05T10:00:00Z</date><key>i</key><string></string>' +
		'<key>j</key><data>QUI=</data><key>k</key><integer/></dict></plist>',
	{
		a: true,
		b: false,
		c: -12,
		d: 1.5,
		e: '',
		f: {},
		g: [],
		h: '2026-03-05T10:00:00Z',
		i: '',
		j: 'QUI=',
		k: ''
	}
);
reads('<true></true>', true);
reads('<array><string>a</string><array><integer>2</integer></array></array>', ['a', [2]]);
reads('<string>  two\n  lines </string>', '  two\n  lines ');
reads('<string>a &lt;b&gt; &amp;amp; &#233;</string>', 'a <b> &amp; é');
reads('<dict><key>a&amp;b</key><string>x</string></dict>', { 'a&b': 'x' });
reads('<string><![CDATA[a <b> &amp; </c>]]></string>', 'a <b> &amp; </c>');
reads('<string><![CDATA[&lt;]]> &lt; <![CDATA[b]]></string>', '&lt; < b');
reads('<!-- a > b <string>no</string> -->\n<string>yes</string>', 'yes');
reads('<!----><string>yes</string>', 'yes');
reads('<array><!-- x --><string>a</string><?pi x?></array>', ['a']);

// ====================================
// ======= 2/ Refused lists ===========
// ====================================

const refused = (xml, why) => assert.throws(() => list(xml), { message: why }, xml);
refused('', /^plist: tag expected at character 0$/);
refused('plain text', /^plist: tag expected at character 0$/);
refused('<plist><array><string>a</string>', /^plist: tag expected at character 32$/);
refused('<dict><key>a</key>', /^plist: tag expected/);
refused('<string>cut', /^plist: <\/string> expected at character 8$/);
refused('<dict><key>cut', /^plist: <\/key> expected/);
refused('<dict><string>a</string></dict>', /^plist: <key> expected/);
refused('<plist><true/><true/></plist>', /^plist: <\/plist> expected/);
refused('<!-- never closed', /^plist: /);
refused('  <!-- never closed -> <true/>', /^plist: unterminated declaration at character 2$/);
refused('<?xml never closed', /^plist: unterminated declaration at character 0$/);
refused('bplist00\u00d1\u0001\u0002', /^plist: tag expected/);

// ====================================
// ======= 3/ Character references ====
// ====================================

const entity = (text, expected, more) =>
	assert.equal(parts.decodeEntities(text, more), expected, text);
entity('&lt;&gt;&amp;&quot;&apos;', '<>&"\'');
entity('&LT;&Amp;', '<&');
entity('&#233;&#xe9;&#XE9;&#x1F600;', 'ééé😀');
entity('&#10;', '\n');
entity('&nbsp;&eacute;', '&nbsp;&eacute;');
entity('&nbsp;', '\u00a0', { nbsp: '\u00a0' });
entity('a & b &; &#; &#xg;', 'a & b &; &#; &#xg;');
entity('100 < 200 # &x', '100 < 200 # &x');

// ====================================
// ======= 4/ Rich text ===============
// ====================================

const flat = (html, expected) => assert.equal(Import.htmlToText(html), expected, html);
flat('<p>Hello</p><p>World</p>', 'Hello\nWorld');
flat('a<br>b<br/>c<BR />d', 'a\nb\nc\nd');
flat('<ul><li>one</li><li class="x">two</li></ul>', '• one\n• two');
flat('<head><title>No</title></head><style>p{}</style><script>x()</script>yes', 'yes');
flat('<a href="https://a.test/x">the <b>site</b></a>', 'the site (https://a.test/x)');
flat("<a class='c' href = 'https://a.test'>https://a.test</a>", 'https://a.test');
flat('<a href="https://a.test"><img src="i"></a>', 'https://a.test');
flat('1&nbsp;000 &amp;lt;', '1\u00a0000 &lt;');
flat('<div>a</div><div><br></div><div><br></div><div>b</div>', 'a\n\nb');
flat('\n<h1>T</h1>\n', 'T');
flat('<table><tr><td>a</td></tr><tr><td>b</td></tr></table>', 'a\nb');

console.log('ok - import property lists and markup');
