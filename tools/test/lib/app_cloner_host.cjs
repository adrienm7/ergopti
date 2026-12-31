// tools/test/lib/app_cloner_host.cjs

/**
 * ==============================================================================
 * MODULE: App Cloner On A Private Mac
 * DESCRIPTION:
 * The shipped clone_app.sh over a source application, a Dock and a home folder made
 * here. An .icns of the fixture is a text, one line per picture, and each picture is
 * one pixel, so a test reads the color of the icon that was built.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const zlib = require('node:zlib');
const { manifest } = require('../../lib/product/products.cjs');
const repoPaths = require('../../lib/repo-paths.cjs');
const { findProgram, quote } = require('./macos_script_host.cjs');

const RESOURCES = repoPaths.abs('ergoptia.macos', 'apps/App Cloner.app/Contents/Resources');
const ZSH = findProgram('zsh');
const LAUNCH_SERVICES =
	'/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister';
// The Dock step of the script writes the same path as two Python strings.
const LAUNCH_SERVICES_IN_PYTHON = LAUNCH_SERVICES.replace(
	/^(.*\.framework)(\/Frameworks\/Launch.*)$/,
	`"$1"\n${' '.repeat(16)}"$2"`
);
const IDENTITY = '6D1F0C52-9B1E-4C7E-8E55-0123456789AB';
const CLONE_ID = `${manifest.reverse_dns.current}.clone.${IDENTITY}`;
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
// PlistBuddy reads quotes in its command, and refuses one that is not closed.
const PLIST_BUDDY = `
import os, plistlib, shlex, sys
flag, command, path = sys.argv[1:]
if os.environ.get('BUDDY_REFUSES', 'nothing') in command: sys.exit('Parse Error')
assert flag == '-c'
with open(path, 'rb') as source: data = plistlib.load(source)
try: verb, key, *rest = shlex.split(command)
except ValueError: sys.exit('Parse Error: Unclosed Quotes')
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
import json, os, plistlib, sys
if sys.argv[1] == '-lint':
    with open(sys.argv[2], 'rb') as source: plistlib.load(source)
    print(sys.argv[2] + ': OK')
elif sys.argv[1] == '-replace':
    _, _, key, kind, value, path = sys.argv
    assert kind == '-string'
    if os.environ.get('PLUTIL_REFUSES') == key: sys.exit('Could not modify plist')
    with open(path, 'rb') as source: data = plistlib.load(source)
    data[key] = value
    with open(path, 'wb') as target: plistlib.dump(data, target)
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

/** The doubles of the commands only a Mac has, and the managed Python. */
function nativeCommands(host) {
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
	return { natives, managed };
}

/** An application to clone; `pictures` lists what its icon holds, null for none. */
function sourceApplication(host, { executable, icon, pictures }) {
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
	return source;
}

/** The Mac of one scenario: the doubles, a source application and a Dock. */
function prepare(host, { executable = 'Notes', icon = 'icon', pictures } = {}) {
	const shades = host.folder('shades');
	for (const [name, shade] of Object.entries(SHADES))
		host.write(path.join(shades, `${name}.png`), pixel(shade));
	host.folder('seen');
	const { natives, managed } = nativeCommands(host);
	const scripts = host.port(
		['clone_app.sh', 'reserve_bundle.sh', 'quote_launcher_values.py'].map((name) =>
			path.join(RESOURCES, name)
		),
		'Resources',
		natives
	);
	const source = sourceApplication(host, { executable, icon, pictures });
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

module.exports = {
	chunk,
	CLONE_ID,
	launch,
	leavesNothing,
	plist,
	prepare,
	readPlist,
	SHADES,
	TARGET_COLOR,
	ZSH
};
