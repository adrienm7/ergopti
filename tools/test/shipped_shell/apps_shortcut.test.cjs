// tools/test/shipped_shell/apps_shortcut.test.cjs

/**
 * ==============================================================================
 * MODULE: App Cloner Shortcuts
 * DESCRIPTION:
 * make_shortcut.sh puts an application of its own on the desktop, through
 * reserve_bundle.sh: never over something that is there, with an identity of its
 * own, and removed whole when it could not be finished.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { openCases } = require('../lib/planted-cases.cjs');
const { linuxOnly } = require('./lib/linux_only.cjs');
const { IDENTIFIER, icon, plantApp } = require('./lib/apps_world.cjs');
const { REVERSE_DNS } = require('./lib/product_names.cjs');

linuxOnly('App Cloner Shortcuts');

const cases = openCases('app cloner shortcuts');
const { check, plant, finish } = cases;
const plantCloner = () => {
	const at = plantApp(cases, 'App Cloner', ['make_shortcut.sh', 'reserve_bundle.sh']);
	at.desktop = path.join(at.home, 'Desktop');
	at.make = (name = 'my folder', options) =>
		at.run('make_shortcut.sh', [name, '/the target', '/Apps/Code.app', '#123456', 'MF'], options);
	/** What the desktop holds. */
	at.found = () => (fs.existsSync(at.desktop) ? fs.readdirSync(at.desktop).sort() : []);
	return at;
};
const value = (plist, key) =>
	new RegExp(`<key>${key}</key>\\s*<string>([^<]*)</string>`).exec(plist)[1];

function shortcuts() {
	check('a shortcut is an application of its own, with its icon and its target', () => {
		const at = plantCloner();
		const run = at.make();
		const made = path.join(at.desktop, 'My Folder.app');
		assert.deepEqual([run.status, run.stdout, run.stderr], [0, `${made}\n`, '']);
		assert.deepEqual(Object.keys(at.files(made)).sort(), [
			'Contents/Info.plist',
			'Contents/MacOS/open_target',
			'Contents/Resources/icon.icns'
		]);
		const plist = fs.readFileSync(path.join(made, 'Contents', 'Info.plist'), 'utf8');
		assert.equal(value(plist, 'CFBundleIdentifier'), `${REVERSE_DNS}.shortcut.${IDENTIFIER}`);
		for (const key of ['CFBundleName', 'CFBundleDisplayName'])
			assert.equal(value(plist, key), 'My Folder');
		const launcher = path.join(made, 'Contents', 'MacOS', 'open_target');
		assert.ok(fs.statSync(launcher).mode & 0o100, 'it runs');
		const text = fs.readFileSync(launcher, 'utf8');
		assert.match(text, /^#!\S*\/zsh\n/);
		assert.match(text, /^APP_PATH=\/Apps\/Code\.app\nTARGET=\/the\\ target\n\nif command -v code/m);
		const drawn = fs.readFileSync(path.join(made, 'Contents', 'Resources', 'icon.icns'), 'utf8');
		assert.equal(drawn, icon('image of <?xml v'));
		assert.deepEqual(fs.readdirSync(at.temporary), []);
	});
	check('its icon bears the color and the letters that were chosen', () => {
		const at = plantCloner();
		at.hook('qlmanage', `cp "$6" '${at.base}/drawing'`);
		assert.equal(at.make().status, 0);
		const drawing = fs.readFileSync(path.join(at.base, 'drawing'), 'utf8');
		assert.equal(drawing.split('fill="#123456"').length, 3);
		assert.ok(drawing.includes('>MF</text>'));
	});
	for (const [given, name] of [
		['  spaced  ', 'Spaced'],
		['project.app', 'Project'],
		['project.APP', 'Project'],
		['\t project.app \t', 'Project'],
		['a/b', 'A-B'],
		['a:b*c?d', 'A B C D'],
		['two__words___here', 'Two Words Here'],
		['--_edge_--', 'Edge'],
		['(draft) v1.2', '(Draft) V1.2'],
		['LOUD name', 'Loud Name'],
		['***', 'Raccourci'],
		['.app', 'Raccourci'],
		['snapp', 'Snapp']
	])
		check(`the name « ${given} » becomes « ${name} »`, () => {
			const at = plantCloner();
			assert.equal(at.make(given).stdout, `${path.join(at.desktop, `${name}.app`)}\n`);
		});
	check('a name already taken gets a number, and what was there stays', () => {
		const at = plantCloner();
		plant(path.join(at.desktop, 'My Folder.app', 'keep'));
		plant(path.join(at.desktop, 'My Folder_1.app'));
		assert.equal(at.make().stdout, `${path.join(at.desktop, 'My Folder_2.app')}\n`);
		assert.deepEqual(fs.readdirSync(path.join(at.desktop, 'My Folder.app')), ['keep']);
		assert.equal(
			fs.readFileSync(path.join(at.desktop, 'My Folder_1.app'), 'utf8'),
			'My Folder_1.app\n'
		);
	});
}

/** The tools that draw may refuse: the shortcut is made all the same. */
function drawings() {
	check('a size that cannot be drawn is no obstacle to the shortcut', () => {
		for (let size = 1; size <= 9; size++) {
			const at = plantCloner();
			at.hook('sips', 'echo noise >&2; exit 1', size);
			const run = at.make();
			assert.deepEqual([run.status, run.stderr], [0, '']);
			assert.equal(at.calls('sips').length, 9);
		}
	});
	check('a drawing that is there counts, whatever its tool answers', () => {
		const at = plantCloner();
		at.stub('qlmanage', 'echo "image" > "$5/drawn.png"; exit 1');
		const run = at.make();
		assert.deepEqual([run.status, run.stderr, at.found()], [0, '', ['My Folder.app']]);
	});
	check('the finished shortcut is touched last, so that the Finder reads its icon again', () => {
		const at = plantCloner();
		at.stub('touch');
		assert.equal(at.make().status, 0);
		assert.deepEqual(at.calls('touch'), [[path.join(at.desktop, 'My Folder.app')]]);
	});
	for (const program of ['iconutil', 'cp'])
		check(`an icon that ${program} refuses is no obstacle either`, () => {
			const at = plantCloner();
			at.stub(program, 'echo noise; echo noise >&2; exit 1');
			const run = at.make();
			assert.deepEqual([run.status, run.stderr, run.stdout.split('\n').length], [0, '', 2]);
		});
}

const failed = (name, arrange, status, said, options) =>
	check(name, () => {
		const at = plantCloner();
		arrange(at);
		const run = at.make('my folder', options);
		assert.deepEqual([run.status, run.stdout], [status, '']);
		assert.match(run.stderr, said);
		assert.deepEqual([at.found(), fs.readdirSync(at.temporary)], [[], []]);
	});

/** Nothing half made stays on the desktop. */
function failures() {
	const IDENTITY = 'Error: shortcut bundle identity generation failed\n$';
	failed(
		'an identity that cannot be made stops before the desktop',
		(at) => at.stub('uuidgen', `echo ${IDENTIFIER}; exit 3`),
		3,
		new RegExp(`^Error: native bundle identifier generation failed \\(exit=3\\)\n${IDENTITY}`)
	);
	for (const [name, answer] of [
		['nothing', ':'],
		['a word', 'echo word'],
		['two', `echo ${IDENTIFIER}; echo ${IDENTIFIER}`],
		['one without its line end', `printf ${IDENTIFIER}`]
	])
		failed(
			`an identity that is ${name} stops before the desktop`,
			(at) => at.stub('uuidgen', answer),
			1,
			new RegExp(`^Error: invalid native bundle identifier receipt\n${IDENTITY}`)
		);
	check('a call without its letters stops before the desktop', () => {
		const at = plantCloner();
		const run = at.run('make_shortcut.sh', ['name', '/the target', '/Apps/Code.app', '#123456']);
		assert.notEqual(run.status, 0);
		assert.deepEqual([run.stdout, fs.existsSync(at.desktop)], ['', false]);
	});
	failed(
		'a drawing that fails removes the shortcut',
		(at) => at.stub('qlmanage', 'exit 0'),
		1,
		/^Erreur: aucune image PNG produite\n$/
	);
	failed(
		'a description that cannot be written removes the shortcut',
		(at) => at.hook('cat', 'exit 5', 3),
		5,
		/^$/
	);
	failed(
		'a program that cannot be made runnable removes the shortcut',
		(at) => at.stub('chmod', 'exit 6'),
		6,
		/^$/
	);
	failed(
		'a work folder that cannot be made removes the shortcut',
		(at) => at.stub('mktemp', 'exit 7'),
		7,
		/^$/
	);
}

/** What fails around the making: the announcement, the desktop, a stop. */
function lateFailures() {
	check('a shortcut that is made but cannot be announced is told by the status', () => {
		const at = plantCloner();
		at.stub(
			'cat',
			'case "$(readlink /proc/$$/fd/1)" in pipe*|socket*) exit 8 ;; esac; exec cat "$@"'
		);
		assert.equal(at.make().status, 8);
		assert.deepEqual(at.found(), ['My Folder.app'], 'it is whole');
	});
	check('a desktop where nothing can be made is told', () => {
		const at = plantCloner();
		fs.mkdirSync(at.desktop, { mode: 0o500 });
		const run = at.make();
		assert.equal(run.status, 1);
		assert.match(
			run.stderr,
			/^Error: cannot reserve bundle directory: .*My Folder\.app \(errno=13\)\n$/
		);
		assert.deepEqual(fs.readdirSync(at.temporary), []);
	});
	for (const [name, status] of [
		['HUP', 129],
		['INT', 130],
		['TERM', 143]
	])
		failed(
			`a stop by ${name} removes the shortcut`,
			(at) => at.hook('qlmanage', `kill -${name} "$PPID"; exit 0`),
			status,
			/^$/
		);
}

const NAME = ['My Folder.app'];

/** What is removed is what was made, or nothing. */
function ownership() {
	const CHANGED = 'Error: reserved bundle ownership changed; refusing cleanup: ';
	/** A shortcut that fails after its place on the desktop was changed by a hook. */
	const changed = (name, script, said, left, arrange = () => {}) =>
		check(name, () => {
			const at = plantCloner();
			const place = path.join(at.desktop, 'My Folder.app');
			plant(path.join(at.home, 'other', 'keep'));
			at.hook('qlmanage', `place='${place}'; ${script(at)}; exit 0`);
			arrange(at);
			const run = at.make();
			assert.equal(run.status, 1);
			assert.equal(
				run.stderr,
				`Erreur: aucune image PNG produite\n${said ? `${said}${place}\n` : ''}`
			);
			assert.deepEqual(at.found(), left);
			assert.ok(fs.existsSync(path.join(at.home, 'other', 'keep')));
			assert.deepEqual(fs.readdirSync(at.temporary), []);
		});
	changed('a shortcut already gone needs no removal', () => 'rm -r "$place"', '', []);
	changed(
		'a link in its place is left',
		(at) => `rm -r "$place"; ln -s '${at.home}/other' "$place"`,
		CHANGED,
		NAME
	);
	changed(
		'a dangling link in its place is left',
		() => 'rm -r "$place"; ln -s nowhere "$place"',
		CHANGED,
		NAME
	);
	changed('a file in its place is left', () => 'rm -r "$place"; echo x > "$place"', CHANGED, NAME);
	changed(
		'another folder in its place is left',
		(at) => `mv "$place" '${at.home}/moved'; mkdir "$place"`,
		CHANGED,
		NAME
	);
	changed(
		'a place nobody can look at is left',
		() => ':',
		'Error: cannot inspect reserved bundle ownership; refusing cleanup: ',
		NAME,
		(at) => at.hook('stat', 'exit 1', 2)
	);
	check('a place that is no folder is not built in', () => {
		const at = plantCloner();
		plant(path.join(at.home, 'other', 'keep'));
		at.stub(
			'perl',
			`case "$1" in -MErrno*) mkdir -p '${at.desktop}'; ln -s '${at.home}/other' '${at.desktop}/x.app'; echo '${at.desktop}/x.app'; exit 0 ;; esac; exec perl "$@"`
		);
		const run = at.make();
		assert.equal(run.status, 1);
		assert.match(
			run.stderr,
			/^Error: reserved bundle is not a directory: .*x\.app\nError: reserved bundle ownership changed; refusing cleanup: /
		);
		assert.deepEqual(fs.readdirSync(path.join(at.home, 'other')), ['keep']);
	});
	check('a place that cannot be identified is told, and left', () => {
		const at = plantCloner();
		at.hook('stat', 'exit 4', 1);
		const run = at.make();
		assert.equal(run.status, 4);
		assert.match(
			run.stderr,
			/^Error: cannot capture reserved bundle ownership: .*\nError: reserved bundle ownership changed; refusing cleanup: /
		);
		assert.deepEqual(at.found(), NAME);
	});
}

function leftovers() {
	check('a shortcut that is made but leaves its work behind is told', () => {
		const at = plantCloner();
		at.stub('rm', 'exit 1');
		const run = at.make();
		assert.equal(run.status, 1);
		assert.deepEqual(at.found(), NAME, 'what was announced stays');
	});
	check('a shortcut that cannot be removed keeps its first failure', () => {
		const at = plantCloner();
		at.stub('chmod', 'exit 6');
		at.stub('rm', 'exit 1');
		assert.equal(at.make().status, 6);
	});
}

/** The three functions with an argument of their own. */
function functions() {
	const call = (at, line) => {
		fs.writeFileSync(
			path.join(at.resources, 'call.sh'),
			`source "\${0%/*}/reserve_bundle.sh"\n${line}\n`
		);
		const { status, stdout, stderr } = at.run('call.sh');
		return [status, stdout, stderr];
	};
	check('an identity is of one known kind', () => {
		const at = plantCloner();
		const ONE = 'Error: one bundle identifier kind is required\n';
		assert.deepEqual(call(at, 'new_bundle_identifier'), [1, '', ONE]);
		assert.deepEqual(call(at, 'new_bundle_identifier clone more'), [1, '', ONE]);
		assert.deepEqual(call(at, 'new_bundle_identifier other'), [
			1,
			'',
			'Error: invalid bundle identifier kind\n'
		]);
		assert.deepEqual(call(at, 'new_bundle_identifier clone'), [
			0,
			`${REVERSE_DNS}.clone.${IDENTIFIER}\n`,
			''
		]);
		assert.deepEqual(at.calls('uuidgen').length, 1);
	});
	check('an answer is one path, whatever it holds', () => {
		const at = plantCloner();
		const ONE = 'Error: one bundle receipt path is required\n';
		assert.deepEqual(call(at, 'write_bundle_receipt'), [1, '', ONE]);
		assert.deepEqual(call(at, 'write_bundle_receipt a b'), [1, '', ONE]);
		assert.deepEqual(call(at, "write_bundle_receipt 'a $b\\c'"), [0, 'a $b\\c\n', '']);
		assert.deepEqual(call(at, 'write_bundle_receipt a >&-'), [1, '', '']);
	});
}

try {
	shortcuts();
	drawings();
	failures();
	lateFailures();
	ownership();
	leftovers();
	functions();
} finally {
	finish();
}
