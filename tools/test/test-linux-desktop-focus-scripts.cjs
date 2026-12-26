// tools/test/test-linux-desktop-focus-scripts.cjs

/**
 * ==============================================================================
 * MODULE: Linux Desktop Focus Scripts
 * DESCRIPTION:
 * Runs the GNOME Shell extension and the KWin script that tell the daemon which
 * window has the focus, inside stand-ins of the desktop they are loaded by.
 *
 * FEATURES & RATIONALE:
 * 1. Nothing else executes these two files outside a real desktop: a call with a
 *    wrong argument, or a signal left connected, would only show as rules that
 *    never apply under GNOME or KDE.
 * 2. The extension is imported as the module it is, its four desktop imports
 *    answered here. KWin evaluates a script in a context of its own, so the
 *    KWin script is evaluated the same way, once per case.
 * 3. A signal refuses to disconnect what it does not hold, as GObject does.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const { registerHooks } = require('node:module');
const path = require('node:path');
const test = require('node:test');
const { pathToFileURL } = require('node:url');
const vm = require('node:vm');
const { linux_desktop: desktop } = require('../lib/product/identifiers.cjs');
const { REPO_ROOT, rel } = require('../lib/repo-paths.cjs');

const DRIVER = path.join(REPO_ROOT, rel('ergoptia.linux'));
const SCRIPTS = path.join(DRIVER, 'platform', 'desktop_focus');
const EXTENSION = path.join(SCRIPTS, 'gnome', 'extension.js');
const KWIN_SCRIPT = path.join(SCRIPTS, 'kwin', 'contents', 'code', 'main.js');
const FOCUS_OWNER = path.join(DRIVER, 'platform', 'focus', 'compositor_focus.lua');
const HOST_SCHEME = 'desktop-host:';
const FLAGS = { watch: 'watch without starting', call: 'call without starting' };
const OWNER = ':1.50';

/** The bus name, path and interface the daemon owns. */
const daemon = (() => {
	const owner = fs.readFileSync(FOCUS_OWNER, 'utf8');
	const constant = (name) => new RegExp(`^M\\.${name} = "([^"]+)"$`, 'm').exec(owner)[1];
	return ['BUS_NAME', 'OBJECT_PATH', 'INTERFACE'].map(constant);
})();

// ===============================
// ===============================
// ======= 1/ GNOME Shell ========
// ===============================
// ===============================

/** A GObject's signals: each handler has its number until it is disconnected. */
class Signals {
	constructor(values = {}) {
		Object.assign(this, values);
		this.handlers = new Map();
		this.last = 0;
	}

	connect(name, handler) {
		this.last += 1;
		this.handlers.set(this.last, { name, handler });
		return this.last;
	}

	disconnect(id) {
		assert.ok(this.handlers.delete(id), `handler ${id} is not connected`);
	}

	emit(name) {
		for (const { name: own, handler } of [...this.handlers.values()]) if (own === name) handler();
	}
}

/** A Mutter window. */
function shellWindow({ id, wmClass, title, pid }) {
	return new Signals({
		get_id: () => id,
		get_wm_class: () => wmClass,
		get_title: () => title,
		get_pid: () => pid
	});
}

/** The parts of the Shell the extension uses, with what it did to them. */
function newShell() {
	const shell = { calls: [], watches: [], exported: [], sources: {}, display: new Signals() };
	const session = {
		call: (...args) => shell.calls.push(args)
	};
	shell.session = session;
	shell.Gio = {
		DBus: { session },
		BusNameWatcherFlags: { NONE: FLAGS.watch },
		DBusCallFlags: { NO_AUTO_START: FLAGS.call },
		bus_watch_name_on_connection(connection, name, flags, appeared, vanished) {
			assert.deepEqual([connection === session, name, flags], [true, daemon[0], FLAGS.watch]);
			return shell.watches.push({ appeared, vanished, open: true });
		},
		bus_unwatch_name(id) {
			assert.ok(shell.watches[id - 1].open, 'a name is given up once');
			shell.watches[id - 1].open = false;
		},
		DBusExportedObject: {
			wrapJSObject: (xml, methods) => ({
				export: (connection, where) =>
					shell.exported.push({ session: connection === session, xml, methods, where }),
				unexport: () => shell.exported.pop()
			})
		}
	};
	shell.GLib = {
		Variant: class {
			constructor(type, value) {
				Object.assign(this, { type, value });
			}
		}
	};
	shell.appears = () => shell.watches.at(-1).appeared(session, daemon[0], OWNER);
	return shell;
}

const imports = {
	'gi://Gio': 'export default new Proxy({}, { get: (_, name) => globalThis.shell.Gio[name] });',
	'gi://GLib': 'export default new Proxy({}, { get: (_, name) => globalThis.shell.GLib[name] });',
	'resource:///org/gnome/shell/extensions/extension.js':
		'export class Extension { constructor(metadata) { this.metadata = metadata; } }',
	'resource:///org/gnome/shell/ui/status/keyboard.js':
		'export const getInputSourceManager = () => ({ inputSources: globalThis.shell.sources });'
};
registerHooks({
	resolve: (name, context, next) =>
		imports[name]
			? { url: HOST_SCHEME + encodeURIComponent(name), format: 'module', shortCircuit: true }
			: next(name, context),
	load: (url, context, next) =>
		url.startsWith(HOST_SCHEME)
			? {
					format: 'module',
					source: imports[decodeURIComponent(url.slice(HOST_SCHEME.length))],
					shortCircuit: true
				}
			: next(url, context)
});

const editor = () => shellWindow({ id: 7, wmClass: 'Editor', title: 'Notes', pid: 42 });

/** Loads the extension in a new Shell and enables it. */
async function enabled(window) {
	const shell = newShell();
	shell.display.focus_window = window;
	globalThis.shell = shell;
	globalThis.global = shell;
	const { default: Extension } = await import(pathToFileURL(EXTENSION).href);
	const extension = new Extension({ name: 'Focus' });
	extension.enable();
	return { shell, extension };
}

/** The reports sent so far, emptied: method and values, « null » without any. */
function reports(shell) {
	return shell.calls
		.splice(0)
		.map(([, , , method, parameters]) => [method, parameters && parameters.value]);
}

const NOTES = ['Activated', ['Editor', 'Notes', '42', '7']];
const CLEARED = ['Cleared', null];

test('the extension tells the window to the daemon alone, once it is there', async () => {
	const { shell } = await enabled(editor());
	assert.deepEqual(reports(shell), [], 'nobody owns the name yet');
	shell.appears();
	const [call] = shell.calls;
	assert.deepEqual(call.slice(0, 4), [OWNER, daemon[1], daemon[2], 'Activated']);
	assert.equal(call[4].type, '(ssss)');
	assert.deepEqual(call.slice(5, 9), [null, FLAGS.call, 1000, null]);
	assert.deepEqual(reports(shell), [NOTES]);
	shell.watches[0].vanished();
	shell.display.focus_window.emit('notify::title');
	assert.deepEqual(reports(shell), [], 'the daemon left');
	shell.appears();
	assert.deepEqual(reports(shell), [NOTES], 'a daemon started again asks nothing');
});

test('the extension follows the focus, the title and the class', async () => {
	const first = editor();
	const { shell } = await enabled(first);
	shell.appears();
	reports(shell);
	first.emit('notify::title');
	first.emit('notify::wm-class');
	assert.deepEqual(reports(shell), [NOTES, NOTES]);
	shell.display.focus_window = shellWindow({ id: 8, wmClass: null, title: null, pid: 0 });
	shell.display.emit('notify::focus-window');
	assert.deepEqual(
		reports(shell),
		[['Activated', ['', '', '', '8']]],
		'what a window does not say is empty'
	);
	assert.equal(first.handlers.size, 0, 'the window that lost the focus is no longer listened to');
	shell.display.focus_window = shellWindow({ id: 9, wmClass: 'A', title: 'B', pid: 1 });
	shell.display.emit('notify::focus-window');
	assert.deepEqual(reports(shell), [['Activated', ['A', 'B', '1', '9']]]);
	shell.display.focus_window = null;
	shell.display.emit('notify::focus-window');
	assert.deepEqual(reports(shell), [CLEARED]);
	shell.display.emit('notify::focus-window');
	assert.deepEqual(reports(shell), [CLEARED], 'no window after no window');
});

test('the extension gives everything back when it is disabled, and can start again', async () => {
	const window = editor();
	const { shell, extension } = await enabled(window);
	shell.appears();
	reports(shell);
	extension.disable();
	assert.deepEqual(reports(shell), [CLEARED], 'the daemon does not keep the last window');
	const held = () => [window.handlers.size, shell.display.handlers.size, shell.exported.length];
	assert.deepEqual([...held(), shell.watches[0].open], [0, 0, 0, false]);
	extension.disable();
	assert.deepEqual(reports(shell), [], 'nothing is left to give back or to say');
	extension.enable();
	assert.deepEqual([...held(), shell.watches[1].open], [2, 1, 1, true]);
	assert.deepEqual(reports(shell), []);
	shell.appears();
	assert.deepEqual(reports(shell), [NOTES]);
});

test('the extension switches the layout the daemon names', async () => {
	const { shell } = await enabled(null);
	const [{ session, xml, methods, where }] = shell.exported;
	assert.deepEqual([session, where], [true, desktop.gnome_switch_path]);
	const tags = [...xml.matchAll(/<(\/?\w+)([^>]*?)\/?>/g)].map(([, name, attributes]) => [
		name,
		Object.fromEntries(
			[...attributes.matchAll(/(\w+)="([^"]*)"/g)].map(([, key, value]) => [key, value])
		)
	]);
	assert.deepEqual(tags, [
		['node', {}],
		['interface', { name: desktop.gnome_switch_interface }],
		['method', { name: 'Activate' }],
		['arg', { type: 's', direction: 'in', name: 'id' }],
		['arg', { type: 'b', direction: 'out', name: 'switched' }],
		['/method', {}],
		['/interface', {}],
		['/node', {}]
	]);
	const activated = [];
	const source = (type, id) => ({
		type,
		id,
		activate: (interactive) => activated.push([type, id, interactive])
	});
	shell.sources = { 0: source('ibus', 'fr'), 1: source('xkb', 'fr'), 2: source('xkb', 'fr') };
	assert.equal(methods.Activate('xkb:fr'), true);
	assert.deepEqual(activated, [['xkb', 'fr', true]], 'one source, as the Shell itself switches');
	assert.equal(methods.Activate('xkb:de'), false);
	assert.equal(activated.length, 1);
});

test('the extension takes a daemon that stops in the middle of a report', async (context) => {
	const { shell } = await enabled(editor());
	shell.appears();
	const finish = shell.calls[0][9];
	const said = context.mock.method(console, 'debug', () => {});
	const taken = [];
	finish({ call_finish: (result) => taken.push(result) }, 'answer');
	assert.deepEqual([taken, said.mock.callCount()], [['answer'], 0]);
	finish({
		call_finish() {
			throw new Error('the peer left');
		}
	});
	assert.deepEqual(said.mock.calls[0].arguments, [
		'Focus: Activated not delivered (the peer left)'
	]);
});

// ==========================
// ==========================
// ======= 2/ KWin ==========
// ==========================
// ==========================

/** A Qt signal: disconnecting a handler it does not hold is an error. */
class QtSignal {
	constructor() {
		this.handlers = [];
	}

	connect(handler) {
		this.handlers.push(handler);
	}

	disconnect(handler) {
		const place = this.handlers.indexOf(handler);
		assert.ok(place >= 0, 'the handler is not connected');
		this.handlers.splice(place, 1);
	}

	emit(...args) {
		for (const handler of [...this.handlers]) handler(...args);
	}
}

const kwinSource = fs.readFileSync(KWIN_SCRIPT, 'utf8');

/** Loads the script in a KWin with this workspace; gives the calls it made. */
function loadedInKwin(workspace) {
	const calls = [];
	vm.runInNewContext(
		kwinSource,
		{
			workspace,
			callDBus(...args) {
				assert.deepEqual(args.slice(0, 3), daemon);
				calls.push(args.slice(3));
			}
		},
		{ filename: pathToFileURL(KWIN_SCRIPT).href }
	);
	return () => calls.splice(0);
}

const kwinEditor = () => ({
	resourceClass: 'editor',
	caption: 'Notes',
	pid: 42,
	internalId: { toString: () => '{7}' },
	captionChanged: new QtSignal()
});
const KWIN_NOTES = ['Activated', 'editor', 'Notes', '42', '{7}'];

test('the KWin script reports the window at its start and at each activation', () => {
	for (const [signal, current] of [
		['windowActivated', 'activeWindow'],
		['clientActivated', 'activeClient']
	]) {
		const activation = new QtSignal();
		const calls = loadedInKwin({ [signal]: activation, [current]: kwinEditor() });
		assert.deepEqual(calls(), [KWIN_NOTES], current);
		activation.emit({ pid: 1 });
		assert.deepEqual(
			calls(),
			[['Activated', '', '', '1', '']],
			'a window with no text and no caption signal'
		);
		activation.emit({ pid: 0 });
		assert.deepEqual(calls(), [['Activated', '', '', '', '']]);
		activation.emit(null);
		activation.emit(undefined);
		assert.deepEqual(calls(), [['Cleared'], ['Cleared']]);
	}
});

test('the KWin script says at once that no window is active', () => {
	const other = kwinEditor();
	const calls = loadedInKwin({
		windowActivated: new QtSignal(),
		activeWindow: null,
		activeClient: other
	});
	assert.deepEqual(calls(), [['Cleared']], 'no window is an answer');
});

test('the KWin script follows the caption of the active window only', () => {
	const activation = new QtSignal();
	const first = kwinEditor();
	const second = { ...kwinEditor(), captionChanged: new QtSignal() };
	const calls = loadedInKwin({ windowActivated: activation, activeWindow: first });
	calls();
	first.caption = 'Notes (changed)';
	first.captionChanged.emit();
	assert.deepEqual(calls(), [['Activated', 'editor', 'Notes (changed)', '42', '{7}']]);
	activation.emit(second);
	calls();
	first.captionChanged.emit();
	assert.deepEqual(calls(), [], 'the first window is no longer listened to');
	activation.emit(null);
	assert.equal(second.captionChanged.handlers.length, 0);
});
