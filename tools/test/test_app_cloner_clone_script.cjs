// tools/test/test_app_cloner_clone_script.cjs

/**
 * ==============================================================================
 * MODULE: The Whole Clone Script Of App Cloner
 * DESCRIPTION:
 * Runs the shipped clone_app.sh from its first line to its last, under zsh as
 * on a Mac, over a source application, a Dock and a home folder made here.
 *
 * ROOT CAUSE ENCODED: the other App Cloner checks run the parts of this script
 * a bash can read, or search its text. Its family detection uses zsh patterns,
 * so nothing before this check executed the profile folder, the icon, the
 * bundle, the launcher and the Dock entry it writes in the user's home, nor
 * proved that a clone that fails half-way leaves nothing behind.
 *
 * Linux has no zsh by default: without one the check says so and stops there.
 * It is part of macOS, where the check runs too.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const zlib = require('node:zlib');
const repoPaths = require('../lib/repo-paths.cjs');
const { findProgram, quote, runScenarios } = require('./lib/macos_script_host.cjs');

const RESOURCES = repoPaths.abs('ergoptia.macos', 'apps/App Cloner.app/Contents/Resources');
const ZSH = findProgram('zsh');
if (!ZSH) {
	console.log('[SKIP] clone_app.sh is a zsh script and this host has no zsh; macOS has one.');
	process.exit(0);
}

const LAUNCH_SERVICES =
	'/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister';
// The Dock step of the script writes the same path as two Python strings.
const LAUNCH_SERVICES_IN_PYTHON = LAUNCH_SERVICES.replace(
	/^(.*\.framework)(\/Frameworks\/Launch.*)$/,
	`"$1"\n${' '.repeat(16)}"$2"`
);
const IDENTITY = '6D1F0C52-9B1E-4C7E-8E55-0123456789AB';
const CLONE_ID = `fr.ergopti.clone.${IDENTITY}`;
// The colors the icons of the fixture are painted with.
const SHADES = {
	source: [200, 40, 40],
	small: [40, 200, 40],
	chosen: [250, 250, 0],
	finder: [0, 120, 250],
	drawn: [136, 136, 136]
};
const TARGET_COLOR = `#${['11', '22', 'ee'].join('')}`;

/** One chunk of a PNG file. */
function chunk(type, data) {
	const body = Buffer.concat([Buffer.from(type), data]);
	const size = Buffer.alloc(4);
	const check = Buffer.alloc(4);
	size.writeUInt32BE(data.length);
	check.writeUInt32BE(zlib.crc32(body));
	return Buffer.concat([size, body, check]);
}

/** A PNG of one pixel. */
function pixel([red, green, blue]) {
	const header = Buffer.from([0, 0, 0, 1, 0, 0, 0, 1, 8, 2, 0, 0, 0]);
	return Buffer.concat([
		Buffer.from([137, 80, 78, 71, 13, 10, 26, 10]),
		chunk('IHDR', header),
		chunk('IDAT', zlib.deflateSync(Buffer.from([0, red, green, blue]))),
		chunk('IEND', Buffer.alloc(0))
	]);
}

/** The color of a PNG of one pixel. */
function shadeOf(file) {
	const png = fs.readFileSync(file);
	const at = png.indexOf('IDAT');
	const size = png.readUInt32BE(at - 4);
	return [...zlib.inflateSync(png.subarray(at + 4, at + 4 + size)).subarray(1, 4)];
}

// What stands for the native commands. An .icns of the fixture is a text: one
// line per picture, its name and its shade.
const ICONUTIL = `
[ "$1" = -c ] && [ "$4" = -o ] || exit 90
if [ "$2" = iconset ]; then
	[ -z "\${ICONUTIL_REFUSES:-}" ] || { echo 'Invalid Iconset.' >&2; exit 1; }
	mkdir -p "$5"
	while read -r name shade; do cp "$SHADES/$shade.png" "$5/$name.png" || exit 91; done < "$3"
	exit 0
fi
[ -z "\${ICNS_REFUSES:-}" ] || exit 1
[ -d "$3" ] || exit 92
cp "$3/icon_512x512@2x.png" "$SEEN/final.png" 2>/dev/null
(cd "$3" && for file in *; do printf '%s %s\\n' "$file" "$(cat "$file" | head -c 20 | grep -a '^at ' || echo picture)"; done) > "$5"`;
const PLIST_BUDDY = `
import os, plistlib, sys
flag, command, path = sys.argv[1:]
if os.environ.get('BUDDY_REFUSES', 'nothing') in command: sys.exit('Parse Error')
assert flag == '-c'
with open(path, 'rb') as source: data = plistlib.load(source)
verb, key, *rest = command.split(' ')
*parents, leaf = key.lstrip(':').split(':')
node = data
for parent in parents: node = node[parent]
if verb == 'Print':
    if leaf not in node: sys.exit('Print: Entry, "%s", Does Not Exist' % key)
    print(node[leaf]); sys.exit(0)
if verb == 'Add':
    if leaf in node: sys.exit('Add: Entry Already Exists')
    kind, value = rest[0], ' '.join(rest[1:])
    node[leaf] = {'dict': {}, 'string': value, 'bool': value == 'true'}[kind]
else:
    assert verb == 'Set'
    if leaf not in node: sys.exit('Set: Entry Does Not Exist')
    node[leaf] = ' '.join(rest)
with open(path, 'wb') as target: plistlib.dump(data, target)
`;
const PLUTIL = `
import json, plistlib, sys
if sys.argv[1] == '-lint':
    with open(sys.argv[2], 'rb') as source: plistlib.load(source)
    print(sys.argv[2] + ': OK')
else:
    assert sys.argv[1:5] == ['-convert', 'json', '-o', '-']
    with open(sys.argv[5], 'rb') as source: print(json.dumps(plistlib.load(source)))
`;
const DEFAULTS = `
import plistlib, sys
assert sys.argv[1] == 'read'
with open(sys.argv[2], 'rb') as source: value = plistlib.load(source).get(sys.argv[3])
if value is None: sys.exit('The domain/default pair does not exist')
print(value)
`;
// Cocoa as far as the script goes: a picture is read, drawn and written.
const COCOA = `
import os, shutil
class Thing:
    def __getattr__(self, name): return self
    def __call__(self, *args): return self
class Size:
    width = height = 64
class Picture(Thing):
    shade = None
    def size(self): return Size
    def pixelsWide(self): return 64
    def pixelsHigh(self): return 64
    def representations(self): return [self]
class Drawn(Thing):
    def writeToFile_atomically_(self, path, _):
        shutil.copyfile(os.environ['SHADES'] + '/' + current + '.png', path)
current = None
class Images(Thing):
    def initWithContentsOfFile_(self, path):
        global current
        with open(path, 'rb') as source:
            if source.read(5) == b'wrong': return None
        current = 'chosen'
        return Picture()
class Finder(Thing):
    def iconForFile_(self, path):
        global current
        if os.environ.get('FINDER_REFUSES'): return None
        current = 'finder'
        return Picture()
class Bitmaps(Thing):
    def __getattr__(self, name):
        return (lambda *args: Drawn()) if name.startswith('representation') else self
NSImage, NSWorkspace, NSBitmapImageRep = Images(), Finder(), Bitmaps()
NSGraphicsContext = NSColor = NSBezierPath = Thing()
NSPNGFileType = NSCompositingOperationSourceOver = NSCompositingOperationCopy = 0
NSDeviceRGBColorSpace = 'NSDeviceRGBColorSpace'
`;
const FOUNDATION = `
import os
NSMakeRect = NSMakeSize = lambda *values: values
class NSURL:
    def __init__(self, path): self.path = path
    @staticmethod
    def fileURLWithPath_(path): return NSURL(path)
    def bookmarkDataWithOptions_includingResourceValuesForKeys_relativeToURL_error_(self, *_):
        return (b'bookmark of ' + self.path.encode(), None)
`;

/** Writes a property list from JSON through Python. */
function plist(host, file, value) {
	host.write(file, '');
	const made = host.run(
		host.python,
		[
			'-c',
			'import json, plistlib, sys\nwith open(sys.argv[1], "wb") as out: plistlib.dump(json.load(sys.stdin), out)',
			file
		],
		{},
		{ input: JSON.stringify(value) }
	);
	assert.equal(made.status, 0, made.stderr);
}

/** Reads a property list as JSON; its bytes come back as text. */
function readPlist(host, file) {
	const read = host.run(host.python, [
		'-c',
		'import json, plistlib, sys\nwith open(sys.argv[1], "rb") as src: print(json.dumps(plistlib.load(src), default=bytes.decode))',
		file
	]);
	assert.equal(read.status, 0, read.stderr);
	return JSON.parse(read.stdout);
}

/** The Mac of one scenario: the doubles, a source application and a Dock. */
function prepare(host, { executable = 'Notes', icon = 'icon', pictures } = {}) {
	const shades = host.folder('shades');
	for (const [name, shade] of Object.entries(SHADES))
		host.write(path.join(shades, `${name}.png`), pixel(shade));
	host.folder('seen');
	const register = host.double(
		'lsregister',
		`[ "$1" != -dump ] || printf 'other\\nidentifier: ${CLONE_ID}\\npath: here\\n'\n[ -z "\${REGISTER_REFUSES:-}" ] || exit 5`
	);
	const natives = {
		'/usr/bin/stat': host.pythonDouble(
			'stat',
			'import os, sys\nassert sys.argv[1:3] == ["-f", "%d:%i"]\nseen = os.lstat(sys.argv[3])\nprint(f"{seen.st_dev}:{seen.st_ino}")\n'
		),
		'/usr/bin/uuidgen': host.double(
			'uuidgen',
			`[ -z "\${UUID_REFUSES:-}" ] || exit 7\necho ${IDENTITY}`
		),
		'/usr/libexec/PlistBuddy': host.pythonDouble('PlistBuddy', PLIST_BUDDY),
		'/usr/bin/plutil': host.pythonDouble('plutil', PLUTIL),
		[LAUNCH_SERVICES_IN_PYTHON]: register,
		[LAUNCH_SERVICES]: register
	};
	host.pythonDouble('defaults', DEFAULTS);
	host.double('iconutil', ICONUTIL);
	// The picture keeps its shade behind a first line that says its size.
	host.double(
		'sips',
		'[ -z "${SIPS_REFUSES:-}" ] || exit 1\n[ "$1" = -z ] && [ "$5" = --out ] || exit 93\n{ printf \'at %sx%s\\n\' "$2" "$3"; cat "$4"; } > "$6"'
	);
	host.double(
		'qlmanage',
		'cp "$6" "$SEEN/drawn.svg"\n[ -z "${QUICKLOOK_REFUSES:-}" ] || exit 1\ncp "$SHADES/drawn.png" "$5/drawn.svg.png"'
	);
	host.double(
		'codesign',
		'[ "$1" = -dv ] && echo "Signature=adhoc" >&2\n[ "$1" = -dv ] || touch -t 200001010000 "$4"\n[ -z "${SIGN_REFUSES:-}" ] || exit 3'
	);
	host.double('killall');
	host.double(
		'mktemp',
		`folder=$(/usr/bin/mktemp -d "$TMPDIR/work.XXXXXX") && echo "$folder" >> "$SEEN/workspaces" && echo "$folder"`
	);
	// The managed Python, with Cocoa, and no two seconds of wait before the Dock.
	const modules = host.folder('modules');
	host.write(path.join(modules, 'AppKit.py'), COCOA);
	host.write(path.join(modules, 'Foundation.py'), FOUNDATION);
	host.write(path.join(modules, 'sitecustomize.py'), 'import time\ntime.sleep = lambda _: None\n');
	const managed = host.write(
		'managed/python3',
		`#!/bin/sh\n[ -z "\${PYTHON_REFUSES:-}" ] || exit 9\nPYTHONPATH='${modules}' exec '${host.python}' "$@"\n`,
		0o755
	);
	const scripts = host.port(
		['clone_app.sh', 'reserve_bundle.sh', 'quote_launcher_values.py'].map((name) =>
			path.join(RESOURCES, name)
		),
		'Resources',
		natives
	);
	const source = path.join(host.root, 'Source.app');
	host.write(path.join(source, 'Contents/MacOS', executable), '#!/bin/sh\n', 0o755);
	plist(host, path.join(source, 'Contents/Info.plist'), {
		CFBundleExecutable: executable,
		CFBundleIdentifier: 'org.fixture.source',
		...(icon ? { CFBundleIconFile: icon } : {})
	});
	if (pictures !== null)
		host.write(
			path.join(source, 'Contents/Resources/icon.icns'),
			pictures || 'icon_256x256 small\nicon_512x512 source\n'
		);
	const dock = path.join(host.home, 'Library/Preferences/com.apple.dock.plist');
	plist(host, dock, { 'persistent-apps': [{ 'tile-data': { 'file-label': 'Mail' } }] });
	const log = host.write('run.log', '');
	const environment = {
		ERGOPTI_CLONER_PYTHON: managed,
		SHADES: shades,
		SEEN: path.join(host.root, 'seen')
	};
	return {
		dock,
		log,
		source,
		managed,
		scripts,
		applications: path.join(host.home, 'Applications'),
		profiles: path.join(host.home, 'Library/Application Support/AppCloner'),
		/** Runs the script with its arguments by name. */
		clone(given = {}, extra = {}) {
			const wanted = {
				source,
				name: 'My Notes',
				color: TARGET_COLOR,
				open: '',
				mode: 'tint',
				picture: '',
				web: '0',
				log,
				...given
			};
			const args = given.args || Object.values(wanted).slice(0, 8);
			return host.run(
				ZSH,
				['-f', path.join(scripts, 'clone_app.sh'), ...args],
				{ ...environment, ...extra },
				{ input: '' }
			);
		},
		final: () => shadeOf(path.join(host.root, 'seen/final.png')),
		/** The temporary folders the run made that still exist. */
		leftWork: () => {
			const list = path.join(host.root, 'seen/workspaces');
			const made = fs.existsSync(list) ? fs.readFileSync(list, 'utf8').trim().split('\n') : [];
			return made.filter((folder) => fs.existsSync(folder));
		}
	};
}

/** Requires a refused run to leave neither a bundle, nor a work folder, nor a Dock entry. */
function leavesNothing(host, mac) {
	const made = fs.existsSync(mac.applications) ? fs.readdirSync(mac.applications) : [];
	assert.deepEqual(made, [], 'no half-made application stays');
	assert.deepEqual(mac.leftWork(), [], 'the work folder is removed');
	assert.equal(readPlist(host, mac.dock)['persistent-apps'].length, 1, 'the Dock is untouched');
}

/** The assignments and arguments a launcher gives its application. */
function launch(host, mac, app) {
	const file = path.join(app, 'Contents/MacOS/launcher');
	assert.equal(fs.statSync(file).mode & 0o111, 0o100, 'the launcher runs, for its owner alone');
	const text = fs
		.readFileSync(file, 'utf8')
		.replaceAll('/usr/sbin/sysctl', quote(host.double('sysctl', 'echo 1')))
		.replaceAll(
			'/usr/bin/arch',
			quote(host.double('arch', 'printf "%s" "$__CFBundleIdentifier" > "$SEEN/identity"'))
		)
		.replaceAll('/usr/bin/open', quote(host.double('open')));
	host.double('sleep');
	const ported = host.write('launcher', text, 0o755);
	const run = host.run(ZSH, ['-f', ported], { SEEN: path.join(host.root, 'seen') });
	assert.equal(run.status, 0, run.stderr);
	assert.equal(fs.readFileSync(path.join(host.root, 'seen/identity'), 'utf8'), CLONE_ID);
	return { started: host.calls('arch')[0], opened: host.calls('open') };
}

/** A log without what changes from one run to the next. */
function stable(host, text) {
	return text
		.replaceAll(host.root, '<root>')
		.replace(/^(=== AppCloner \(stub mode\) —|=== Post-create diagnostic —) .*$/gm, '$1 <date>')
		.replace(/^\S+(\t<root>\/home\/Applications\/.*\.app)$/gm, '<size>$1')
		.replace(/^(total) .*$/gm, '$1 <blocks>')
		.replace(/^(-[rwx-]{9}|d[rwx-]{9})\S*\s.*\s(\S+)$/gm, '$1 $2')
		.replace(/work\.\w{6}/g, '<work>');
}

runScenarios('app cloner script', [
	[
		'a clone gets its own identity, profile, icon, launcher and Dock entry',
		(host) => {
			const mac = prepare(host);
			const run = mac.clone({ open: '/Users/me/My folder' });
			assert.equal(run.status, 0, run.stdout + run.stderr);
			const app = path.join(mac.applications, 'My Notes.app');
			assert.equal(run.stdout.split('\n').at(-2), app, 'the last line is the new application');
			assert.ok(run.stdout.endsWith(`${app}\n`));
			const info = readPlist(host, path.join(app, 'Contents/Info.plist'));
			assert.equal(info.CFBundleIdentifier, CLONE_ID);
			assert.equal(info.CFBundleExecutable, 'launcher');
			assert.equal(info.CFBundleName, 'My Notes');
			assert.deepEqual(fs.readdirSync(mac.profiles).sort(), ['.dock-update.lock', 'My Notes']);
			assert.deepEqual(mac.leftWork(), []);
			assert.ok(Date.now() - fs.statSync(app).mtimeMs < 1e8, 'the Finder is told it changed');
			assert.equal(fs.statSync(app).mode & 0o777, 0o700, 'the clone is private to its user');
			// A red icon takes the hue of the chosen color and keeps its light.
			const [red, green, blue] = mac.final();
			assert.ok(blue === 200 && red < 80 && green < 80, `tinted as ${[red, green, blue]}`);
			assert.deepEqual(
				fs.readFileSync(path.join(app, 'Contents/Resources/AppIcon.icns'), 'utf8').split('\n'),
				[
					'icon_128x128.png at 128x128',
					'icon_128x128@2x.png at 256x256',
					'icon_16x16.png at 16x16',
					'icon_16x16@2x.png at 32x32',
					'icon_256x256.png at 256x256',
					'icon_256x256@2x.png at 512x512',
					'icon_32x32.png at 32x32',
					'icon_32x32@2x.png at 64x64',
					'icon_512x512.png at 512x512',
					'icon_512x512@2x.png picture',
					''
				]
			);
			const [mail, tile] = readPlist(host, mac.dock)['persistent-apps'];
			assert.equal(mail['tile-data']['file-label'], 'Mail', 'the other tiles stay');
			assert.equal(tile['tile-data']['bundle-identifier'], CLONE_ID);
			assert.equal(tile['tile-data'].book, `bookmark of ${app}`);
			assert.deepEqual(host.calls('killall'), [['Dock']]);
			assert.deepEqual(host.calls('plutil')[0], ['-lint', path.join(app, 'Contents/Info.plist')]);
			assert.deepEqual(host.calls('codesign')[0], ['--force', '--sign', '-', app]);
			assert.deepEqual(host.calls('lsregister').slice(0, 3), [
				['-f', app],
				['-u', app],
				['-f', '-r', app]
			]);
			const executable = path.join(mac.source, 'Contents/MacOS/Notes');
			const { started, opened } = launch(host, mac, app);
			assert.deepEqual(started, ['-arm64', executable, '/Users/me/My folder']);
			assert.deepEqual(opened, []);
		}
	],
	[
		'the log tells every step, with the bundle as it was written',
		(host) => {
			const mac = prepare(host);
			const run = mac.clone();
			assert.equal(run.status, 0, run.stdout + run.stderr);
			const app = path.join(mac.applications, 'My Notes.app');
			const bar = '='.repeat(60);
			const title = (name) => `── ${name} `.padEnd(60, '─');
			const file = (name) => fs.readFileSync(path.join(app, 'Contents', name), 'utf8').trimEnd();
			const written = stable(host, fs.readFileSync(mac.log, 'utf8'));
			const expected = [
				bar,
				'=== AppCloner (stub mode) — <date>',
				'=== SOURCE=<root>/Source.app',
				`=== NAME=My Notes  COLOR=${TARGET_COLOR}  ARG=`,
				'=== ICON_MODE=tint  ICON_PATH=  PWA=0',
				bar,
				'SRC_EXE=<root>/Source.app/Contents/MacOS/Notes',
				'DEST=<root>/home/Applications/My Notes.app',
				`UNIQUE_ID=${CLONE_ID}`,
				'APP_FAMILY=native',
				'USER_DATA_DIR=<root>/home/Library/Application Support/AppCloner/My Notes',
				'SRC_ICNS=<root>/Source.app/Contents/Resources/icon.icns',
				'PNG: icon_512x512',
				'icns built',
				'launcher written (direct exec of <root>/Source.app/Contents/MacOS/Notes)',
				'stub signed',
				'',
				bar,
				'=== Post-create diagnostic — <date>',
				bar,
				'',
				title('Stub bundle'),
				'DEST=<root>/home/Applications/My Notes.app',
				'<size>\t<root>/home/Applications/My Notes.app',
				'',
				title('Info.plist'),
				...stable(host, file('Info.plist')).split('\n'),
				'',
				title('launcher'),
				...stable(host, file('MacOS/launcher')).split('\n'),
				'',
				title('Resources'),
				'total <blocks>',
				'drwx------ .',
				'drwx------ ..',
				'-rw------- AppIcon.icns',
				'',
				title('codesign -dv'),
				'Signature=adhoc',
				'',
				title('LaunchServices registration'),
				`identifier: ${CLONE_ID}`,
				'path: here',
				'',
				'=== End of diagnostic ==='
			];
			// What the commands print reaches the log through a pipe, at any time.
			const piped = [
				/^icon OK mode=tint/,
				/^Space assignment/,
				/^Tip: /,
				/^Added to Dock: /,
				/^<root>\/home\/Applications\/My Notes\.app$/
			];
			const lines = written.trimEnd().split('\n');
			assert.deepEqual(
				lines.filter((line) => !piped.some((shape) => shape.test(line))),
				expected
			);
			for (const shape of piped)
				assert.ok(
					lines.some((line) => shape.test(line)),
					`the log keeps ${shape}`
				);
		}
	],
	[
		'the log is only ever the private file the launcher made',
		(host) => {
			const mac = prepare(host);
			const target = host.write('elsewhere.txt', 'mine');
			const link = path.join(host.root, 'link.log');
			fs.symlinkSync(target, link);
			const absent = path.join(host.root, 'absent.log');
			const closed = host.write('closed.log', '', 0o444);
			for (const log of [link, absent, closed]) {
				const run = mac.clone({ log });
				assert.equal(run.status, 0, run.stdout + run.stderr);
				assert.doesNotMatch(run.stdout, /no such file|denied/i);
			}
			assert.equal(fs.readFileSync(target, 'utf8'), 'mine', 'a link is never written through');
			assert.equal(fs.existsSync(absent), false);
			assert.equal(fs.readFileSync(closed, 'utf8'), '');
		}
	],
	[
		'four arguments are enough: a tinted clone without a log',
		(host) => {
			const mac = prepare(host);
			const run = mac.clone({ args: [mac.source, 'Bare', TARGET_COLOR, ''] });
			assert.equal(run.status, 0, run.stdout + run.stderr);
			assert.ok(mac.final()[2] === 200 && mac.final()[0] < 80, 'the icon is tinted');
			assert.match(run.stdout, /icon OK mode=tint /);
			const launcher = path.join(mac.applications, 'Bare.app/Contents/MacOS/launcher');
			assert.match(fs.readFileSync(launcher, 'utf8'), /^APP_FAMILY=native$/m);
		}
	],
	[
		'a source that is missing, unnamed or without an executable is refused',
		(host) => {
			const mac = prepare(host);
			const none = mac.clone({ args: [] });
			assert.equal(none.status, 1);
			assert.equal(none.stdout, 'Error: SOURCE_APP missing\n');
			const gone = mac.clone({ source: '/nowhere/Gone.app' });
			assert.equal(gone.status, 1);
			assert.match(gone.stdout, /Error: source not found: \/nowhere\/Gone\.app/);
			assert.equal(fs.existsSync(mac.applications), false, 'nothing was started');
			const executable = path.join(mac.source, 'Contents/MacOS/Notes');
			fs.rmSync(executable);
			const hollow = mac.clone();
			assert.equal(hollow.status, 1);
			assert.ok(hollow.stdout.includes(`Error: cannot resolve source executable (${executable})`));
			leavesNothing(host, mac);
			plist(host, path.join(mac.source, 'Contents/Info.plist'), { CFBundleName: 'Notes' });
			const unnamed = mac.clone();
			assert.equal(unnamed.status, 1);
			assert.match(unnamed.stdout, /Error: cannot resolve source executable \(.*MacOS\/\)/);
			leavesNothing(host, mac);
		}
	],
	[
		'without the managed Python nothing is created',
		(host) => {
			const mac = prepare(host);
			const none = mac.clone({}, { ERGOPTI_CLONER_PYTHON: undefined });
			assert.notEqual(none.status, 0);
			assert.match(none.stdout, /App Cloner needs the managed Python link/);
			for (const python of ['python3', '/usr/bin/python3.11', '/usr/bin/']) {
				const run = mac.clone({}, { ERGOPTI_CLONER_PYTHON: python });
				assert.equal(run.status, 64, `${python}: ${run.stdout}`);
				assert.match(run.stdout, /managed Python link is not an absolute python3 path/);
			}
			const broken = mac.clone({}, { PYTHON_REFUSES: '1' });
			assert.equal(broken.status, 9, 'an interpreter that does not start is found first');
			assert.equal(fs.existsSync(mac.applications), false);
			const helper = path.join(mac.scripts, 'quote_launcher_values.py');
			fs.renameSync(helper, `${helper}.away`);
			const unquoted = mac.clone();
			assert.equal(unquoted.status, 1);
			assert.match(unquoted.stdout, /Error: launcher literal helper missing/);
			assert.equal(fs.existsSync(mac.applications), false);
		}
	],
	[
		'without an identity of its own no bundle is created',
		(host) => {
			const mac = prepare(host);
			const run = mac.clone({}, { UUID_REFUSES: '1' });
			assert.equal(run.status, 7, 'the status of the generator is kept');
			assert.match(run.stdout, /Error: clone bundle identity generation failed/);
			assert.equal(fs.existsSync(mac.applications), false);
		}
	],
	[
		'a name becomes one file name, and a taken one gets a number and a profile of its own',
		(host) => {
			const mac = prepare(host);
			const cases = [
				['  a/b:c <&> "d"  ', 'a-b-c <&> "d"'],
				['   ', 'Clone'],
				['Twice', 'Twice'],
				['Twice', 'Twice_1']
			];
			for (const [name, expected] of cases) {
				const run = mac.clone({ name });
				assert.equal(run.status, 0, run.stdout + run.stderr);
				const app = path.join(mac.applications, `${expected}.app`);
				assert.ok(run.stdout.endsWith(`${app}\n`), run.stdout);
				const profile = path.join(mac.profiles, expected);
				assert.ok(fs.statSync(profile).isDirectory(), `the profile ${expected}`);
				const launcher = fs.readFileSync(path.join(app, 'Contents/MacOS/launcher'), 'utf8');
				assert.ok(launcher.includes(`USER_DATA_DIR=${quote(profile)}`), launcher);
			}
			const info = readPlist(
				host,
				path.join(mac.applications, 'a-b-c <&> "d".app/Contents/Info.plist')
			);
			assert.equal(info.CFBundleDisplayName, 'a-b-c <&> "d"');
		}
	],
	[
		'each family of applications starts with its own profile arguments',
		(host) => {
			const frameworks = 'Contents/Frameworks';
			const cases = [
				['Notes', [], 'native'],
				['Unknown', [`${frameworks}/Electron Framework.framework`], 'electron'],
				['Unknown', [`${frameworks}/Chromium Embedded Framework.framework`], 'electron'],
				['Unknown', [`${frameworks}/Other.framework`], 'native'],
				['Slack', [], 'electron'],
				['Google Chrome', [], 'chromium'],
				['firefox', [`${frameworks}/Electron Framework.framework`], 'firefox'],
				['Code', [], 'vscode'],
				['Code - Insiders', [], 'vscode'],
				['Electron', ['Contents/Resources/app/bin/code'], 'vscode']
			];
			for (const [index, [executable, extras, family]] of cases.entries()) {
				const mac = prepare(host, { executable });
				for (const extra of extras) {
					if (extra.endsWith('.framework')) host.folder('Source.app', extra);
					else host.write(path.join('Source.app', extra), '');
				}
				const run = mac.clone({ name: `App ${index}`, open: 'https://site.example/page' });
				assert.equal(run.status, 0, run.stdout + run.stderr);
				host.forget();
				const { started, opened } = launch(
					host,
					mac,
					path.join(mac.applications, `App ${index}.app`)
				);
				const profile = path.join(mac.profiles, `App ${index}`);
				const url = 'https://site.example/page';
				const extensions = executable.includes('Insiders') ? '.vscode-insiders' : '.vscode';
				const expected = {
					native: [],
					electron: ['--user-data-dir', profile],
					chromium: ['--user-data-dir', profile, url],
					firefox: ['--no-remote', '--profile', profile, url],
					vscode: [
						'--user-data-dir',
						profile,
						'--extensions-dir',
						path.join(host.home, extensions, 'extensions'),
						'--new-window'
					]
				}[family];
				assert.deepEqual(started.slice(2), expected, `${executable} is ${family}`);
				const itself = ['chromium', 'firefox'].includes(family);
				assert.deepEqual(opened, itself ? [] : [['-a', mac.source, url]], executable);
				fs.rmSync(mac.source, { recursive: true });
			}
		}
	],
	[
		'a clone of VS Code shares the settings and extensions of its own variant',
		(host) => {
			const cases = [
				['code', 'Code', '.vscode'],
				['code-insiders', 'Code - Insiders', '.vscode-insiders'],
				['codium', 'VSCodium', '.vscode-oss']
			];
			const support = path.join(host.home, 'Library/Application Support');
			for (const [cli, settings, extensions] of cases) {
				const mac = prepare(host, { executable: 'Electron' });
				host.write(`Source.app/Contents/Resources/app/bin/${cli}`, '');
				// Without settings yet, nothing is linked.
				assert.equal(mac.clone({ name: `${cli} early` }).status, 0);
				assert.deepEqual(fs.readdirSync(path.join(mac.profiles, `${cli} early`)), []);
				const user = path.join(support, settings, 'User');
				fs.mkdirSync(user, { recursive: true });
				const run = mac.clone({ name: cli });
				assert.equal(run.status, 0, run.stdout + run.stderr);
				assert.equal(fs.readlinkSync(path.join(mac.profiles, cli, 'User')), user);
				assert.match(fs.readFileSync(mac.log, 'utf8'), /^Symlinked User\/ → main VSCode/m);
				const launcher = path.join(mac.applications, `${cli}.app/Contents/MacOS/launcher`);
				assert.ok(
					fs
						.readFileSync(launcher, 'utf8')
						.includes(`SHARED_EXT_DIR=${quote(path.join(host.home, extensions, 'extensions'))}`)
				);
				// The settings a former clone of that name kept are its own.
				const kept = path.join(mac.profiles, 'Kept', 'User');
				host.write(path.join(kept, 'settings.json'), cli);
				fs.rmSync(path.join(mac.applications, 'Kept.app'), { recursive: true, force: true });
				assert.equal(mac.clone({ name: 'Kept' }).status, 0);
				assert.deepEqual(fs.readdirSync(kept), ['settings.json'], 'no link inside it');
				fs.rmSync(mac.source, { recursive: true });
			}
			const mac = prepare(host);
			assert.equal(mac.clone({ name: 'Plain' }).status, 0);
			assert.deepEqual(fs.readdirSync(path.join(mac.profiles, 'Plain')), [], 'only VS Code links');
		}
	],
	[
		'the icon comes from the best picture the application has',
		(host) => {
			const cases = [
				// name in Info.plist, its .icns, another .icns, what is drawn
				['icon.icns', 'icon_256x256 small\nicon_512x512 source\n', null, 'source'],
				['icon', 'icon_256x256 small\nicon_512x512@2x source\n', null, 'source'],
				['icon', 'icon_256x256@2x source\nicon_256x256 small\n', null, 'source'],
				['icon', 'icon_512x512@2x source\nicon_512x512 small\n', null, 'source'],
				['icon', 'icon_256x256 source\n', 'icon_512x512 small\n', 'source'],
				['absent', 'icon_256x256 source\n', null, 'source'],
				[null, 'icon_256x256 source\n', null, 'source'],
				['icon', 'icon_16x16 small\n', null, 'finder'],
				['icon', null, null, 'finder']
			];
			for (const [icon, pictures, other, shade] of cases) {
				const mac = prepare(host, { icon, pictures });
				if (other) host.write('Source.app/Contents/Resources/zz_other.icns', other);
				host.double('find', 'exec /usr/bin/find "$@"');
				host.forget();
				const run = mac.clone({ mode: 'custom' });
				assert.equal(run.status, 0, run.stdout + run.stderr);
				const named = icon && icon !== 'absent' && pictures;
				assert.equal(host.calls('find').length, named ? 0 : 1, 'a named icon is not searched');
				assert.deepEqual(mac.final(), SHADES[shade], `${icon} with ${pictures}`);
				const said = /^No \.icns found/m.test(fs.readFileSync(mac.log, 'utf8'));
				assert.equal(said, shade === 'finder');
				fs.rmSync(mac.source, { recursive: true });
			}
		}
	],
	[
		'an application whose icon nothing can read gets one drawn from its name',
		(host) => {
			const mac = prepare(host);
			const run = mac.clone({ mode: 'custom' }, { ICONUTIL_REFUSES: '1', FINDER_REFUSES: '1' });
			assert.equal(run.status, 0, run.stdout + run.stderr);
			assert.deepEqual(mac.final(), SHADES.drawn);
			const drawn = fs.readFileSync(path.join(host.root, 'seen/drawn.svg'), 'utf8');
			assert.match(drawn, />So<\/text>/, 'the first two letters of the application');
			assert.match(fs.readFileSync(mac.log, 'utf8'), /^Fallback generic icon$/m);
			fs.rmSync(path.join(mac.applications, 'My Notes.app'), { recursive: true });
			plist(host, mac.dock, { 'persistent-apps': [{}] });
			const blind = mac.clone(
				{},
				{ ICONUTIL_REFUSES: '1', FINDER_REFUSES: '1', QUICKLOOK_REFUSES: '1' }
			);
			assert.notEqual(blind.status, 0, 'a clone without any icon is refused');
			assert.match(fs.readFileSync(mac.log, 'utf8'), /^Tint failed — using base PNG$/m);
			leavesNothing(host, mac);
		}
	],
	[
		'a chosen picture is used as it is, and a wrong one gives the source icon back',
		(host) => {
			const mac = prepare(host);
			const said = () => fs.readFileSync(mac.log, 'utf8');
			const cases = [
				['chosen.png', 'a picture', 'chosen'],
				['chosen.ICNS', 'icon_16x16 small\nicon_256x256 small\nicon_512x512 chosen\n', 'chosen'],
				['wrong.png', 'wrong bytes', 'source'],
				['wrong.icns', 'icon_16x16 small\n', 'source']
			];
			for (const [name, content, shade] of cases) {
				const picture = host.write(`pictures/${name}`, content);
				fs.writeFileSync(mac.log, '');
				const run = mac.clone({ mode: 'custom', picture });
				assert.equal(run.status, 0, run.stdout + run.stderr);
				assert.deepEqual(mac.final(), SHADES[shade], name);
				assert.doesNotMatch(run.stdout, /No such file/);
				assert.doesNotMatch(said(), /^Tint failed/m);
				assert.equal(said().includes(`Custom icon source: ${picture}\n`), shade === 'chosen');
				assert.equal(/^Custom icon conversion failed/m.test(said()), shade === 'source');
				assert.match(said(), /^Icon mode: custom \(no processing\)$/m);
				assert.doesNotMatch(run.stdout, /icon OK/);
			}
			// iconutil refusing the chosen one is no reason to stop either.
			const picture = host.write('pictures/refused.icns', 'icon_512x512 chosen\n');
			const refused = mac.clone({ mode: 'custom', picture }, { ICONUTIL_REFUSES: '1' });
			assert.equal(refused.status, 0, refused.stdout + refused.stderr);
			assert.deepEqual(mac.final(), SHADES.finder);
			// No picture, or one that is gone.
			for (const missing of ['', '/nowhere/picture.png']) {
				fs.writeFileSync(mac.log, '');
				assert.equal(mac.clone({ mode: 'custom', picture: missing }).status, 0);
				assert.deepEqual(mac.final(), SHADES.source);
				assert.doesNotMatch(said(), /^Custom icon/m);
			}
			// A picture without the custom mode is not the one that counts.
			const chosen = host.write('pictures/chosen.png', 'a picture');
			assert.equal(mac.clone({ mode: 'bw', picture: chosen }).status, 0);
			assert.deepEqual(mac.final(), Array(3).fill(Math.round(0.2126 * 200 + 0.7874 * 40)));
		}
	],
	[
		'(app-cloner-tint-fallback) an icon that cannot be tinted is kept as it is',
		(host) => {
			const mac = prepare(host);
			// A picture with a palette: valid, but its rows are not the tint's.
			const header = Buffer.from([0, 0, 0, 1, 0, 0, 0, 1, 8, 3, 0, 0, 0]);
			const palette = Buffer.concat([
				Buffer.from([137, 80, 78, 71, 13, 10, 26, 10]),
				chunk('IHDR', header),
				chunk('PLTE', Buffer.from(SHADES.source)),
				chunk('IDAT', zlib.deflateSync(Buffer.from([0, 0]))),
				chunk('IEND', Buffer.alloc(0))
			]);
			host.write('shades/source.png', palette);
			const run = mac.clone();
			assert.equal(run.status, 0, run.stdout + run.stderr);
			assert.match(fs.readFileSync(mac.log, 'utf8'), /^Tint failed — using base PNG$/m);
			assert.deepEqual(fs.readFileSync(path.join(host.root, 'seen/final.png')), palette);
		}
	],
	[
		'a picture sips cannot resize, a signature or a registration refused do not stop the clone',
		(host) => {
			const mac = prepare(host);
			const run = mac.clone({}, { SIPS_REFUSES: '1', SIGN_REFUSES: '1', REGISTER_REFUSES: '1' });
			assert.equal(run.status, 0, run.stdout + run.stderr);
			const icon = path.join(mac.applications, 'My Notes.app/Contents/Resources/AppIcon.icns');
			assert.equal(fs.readFileSync(icon, 'utf8'), 'icon_512x512@2x.png picture\n');
			const log = fs.readFileSync(mac.log, 'utf8');
			assert.match(log, /^stub signed$/m);
			assert.match(log, /^=== End of diagnostic ===$/m);
			assert.ok(log.includes(`identifier: ${CLONE_ID}`));
		}
	],
	[
		'a clone that fails late leaves neither its bundle nor its work folder',
		(host) => {
			const mac = prepare(host);
			assert.notEqual(mac.clone({}, { ICNS_REFUSES: '1' }).status, 0);
			leavesNothing(host, mac);
			fs.rmSync(mac.dock);
			const run = mac.clone();
			assert.notEqual(run.status, 0, 'a Dock that cannot be read is an error');
			assert.deepEqual(fs.readdirSync(mac.applications), []);
			assert.deepEqual(mac.leftWork(), []);
			assert.deepEqual(host.calls('killall'), [], 'and the Dock is not restarted');
		}
	],
	[
		'the web mode hosts the page itself, with the managed Python',
		(host) => {
			const mac = prepare(host);
			const run = mac.clone({ web: '1', open: 'https://site.example/it\'s "here"' });
			assert.equal(run.status, 0, run.stdout + run.stderr);
			const app = path.join(mac.applications, 'My Notes.app');
			const info = readPlist(host, path.join(app, 'Contents/Info.plist'));
			assert.match(info.NSCameraUsageDescription, /^My Notes a besoin de la caméra/);
			assert.match(info.NSMicrophoneUsageDescription, /^My Notes a besoin du micro/);
			assert.deepEqual(info.NSAppTransportSecurity, { NSAllowsArbitraryLoads: true });
			const launcher = path.join(app, 'Contents/MacOS/launcher');
			assert.equal(fs.statSync(launcher).mode & 0o111, 0o100);
			const text = fs.readFileSync(launcher, 'utf8');
			assert.doesNotMatch(text, /APP_FAMILY/, 'the source application is not started');
			assert.ok(text.includes(`CLONE_PYTHON=${quote(mac.managed)}`), text);
			// Started, it hands the page to the managed Python.
			const page = host.write(
				path.join(app, 'Contents/Resources/pwa_launcher.py'),
				fs
					.readFileSync(path.join(app, 'Contents/Resources/pwa_launcher.py'), 'utf8')
					.split('\nimport os\n')[0] + '\nprint(OPEN_ARG, CLONE_NAME, SOURCE_APP, sep="|")\n'
			);
			assert.ok(page);
			assert.equal(
				host.run(ZSH, ['-f', launcher], { SEEN: path.join(host.root, 'seen') }).status,
				0
			);
			const [folder] = mac.leftWork();
			assert.ok(
				fs
					.readFileSync(path.join(folder, 'pwa.log'), 'utf8')
					.includes(`https://site.example/it's "here"|My Notes|${mac.source}\n`)
			);
			const log = fs.readFileSync(mac.log, 'utf8');
			assert.match(log, /^PWA mode: WKWebView launcher \(no external browser\)$/m);
			assert.match(
				log,
				/^PWA Python launcher written → .*\/MacOS\/launcher \(no compilation needed\)$/m
			);
			assert.match(log, /^PWA WKWebView launcher ready — URL=https:\/\/site\.example\//m);
		}
	],
	[
		'a web clone without its camera reasons is refused, one without the network key is not',
		(host) => {
			const mac = prepare(host);
			const web = { web: '1', open: 'https://site.example/' };
			for (const key of ['NSCameraUsageDescription', 'NSMicrophoneUsageDescription']) {
				// macOS ends an application that asks for a device without saying why.
				assert.notEqual(mac.clone(web, { BUDDY_REFUSES: key }).status, 0, key);
				leavesNothing(host, mac);
			}
			const run = mac.clone(web, { BUDDY_REFUSES: 'NSAppTransportSecurity' });
			assert.equal(run.status, 0, run.stdout + run.stderr);
		}
	],
	[
		'a log says the mode it was not told, and a copy that fails costs one size only',
		(host) => {
			const mac = prepare(host);
			assert.equal(mac.clone({ web: '' }).status, 0);
			assert.match(fs.readFileSync(mac.log, 'utf8'), /PWA=0$/m);
			host.refusing('cp')('*/tinted.png *.iconset/*');
			const run = mac.clone({ name: 'Small' });
			assert.equal(run.status, 0, run.stdout + run.stderr);
		}
	],
	[
		'a name that cannot be read stops the clone before anything is made',
		(host) => {
			const mac = prepare(host);
			host.double('tr', 'exit 1');
			assert.notEqual(mac.clone().status, 0);
			assert.equal(fs.existsSync(mac.applications), false);
		}
	]
]);
