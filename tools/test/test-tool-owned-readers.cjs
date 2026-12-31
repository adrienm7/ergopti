// tools/test/test-tool-owned-readers.cjs

/**
 * ==============================================================================
 * MODULE: Readers And Owners The Tools Share
 * DESCRIPTION:
 * The small helpers that open what the tools read: a descriptor closed exactly
 * once, the Python the tests run, the menu source, the application names a
 * shell script spells, the command constants of the menu and the memory of the
 * publication guards. Their failures are what matters: an interpreter that
 * answers for another one, or a close whose error hides the first.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const {
	readOwnedDescriptor,
	runWithOwnedCleanup
} = require('../lib/host/owned-descriptor-read.cjs');
const { pythonExecutable } = require('../lib/host/python.cjs');
const menuSource = require('../lib/menu/menu-source.cjs');
const { expandIdentifiers } = require('../lib/product/shell-identifiers.cjs');
const commands = require('../lib/menu/menu-command-constant.cjs');
const { publicationReaders } = require('../lib/menu/menu-publication-readers.cjs');
const ConfigKeys = require('../codegen/settings/codegen-config-keys.cjs');
const { catalog, MENU_SOURCE_REL } = require('../lib/paths.cjs');

// =================================
// ======= 1/ One cleanup =======
// =================================

/** Runs an owned operation whose two steps answer or throw, and tells what came of it. */
function owned(run, operation, cleanup) {
	const calls = [];
	const step = (name, outcome) => () => {
		calls.push(name);
		if (outcome instanceof Error) throw outcome;
		return outcome;
	};
	let result;
	try {
		result = { value: run(step('operation', operation), step('cleanup', cleanup)) };
	} catch (error) {
		result = { error };
	}
	assert.deepEqual(calls, ['operation', 'cleanup'], 'each step runs once, in order');
	return result;
}
const [first, second] = [new Error('first'), new Error('second')];
const closing = [];
for (const [run, message] of [
	[runWithOwnedCleanup, 'Owned operation and cleanup refused.'],
	[
		(operation, cleanup) =>
			readOwnedDescriptor(7, operation, (descriptor) => {
				closing.push(descriptor);
				return cleanup();
			}),
		'Owned descriptor read and close refused.'
	]
]) {
	assert.deepEqual(owned(run, 'read', 'closed'), { value: 'read' });
	assert.equal(owned(run, first, 'closed').error, first);
	assert.equal(owned(run, 'read', second).error, second);
	const { error } = owned(run, first, second);
	assert.ok(error instanceof AggregateError);
	assert.deepEqual([error.errors, error.message], [[first, second], message]);
}
assert.deepEqual(closing, [7, 7, 7, 7], 'the descriptor read is the one closed');
let thrown = 'nothing';
try {
	runWithOwnedCleanup(
		() => {
			throw undefined;
		},
		() => {}
	);
} catch (error) {
	thrown = error;
}
assert.equal(thrown, undefined, 'an operation that throws no value has still failed');

// =================================
// ======= 2/ The interpreter =======
// =================================

const answers = (executable) => ({ status: 0, stdout: JSON.stringify({ executable }) });
/** A host whose interpreters answer as given; every other name is missing. */
function host(interpreters) {
	const asked = [];
	return {
		asked,
		spawnSync(name, args, options) {
			asked.push(name);
			assert.equal(args.length, 2);
			assert.equal(args[0], '-c');
			assert.match(args[1], /CPython[\s\S]*3, 8[\s\S]*sys\.executable/);
			assert.equal(options.encoding, 'utf8');
			assert.equal(options.timeout, 10000);
			return interpreters[name] || { error: new Error('ENOENT'), status: null };
		},
		isAbsolute: (file) => file.startsWith('/'),
		statSync(file) {
			if (file === '/gone') throw new Error('ENOENT');
			return { isFile: () => file !== '/folder' };
		}
	};
}
{
	const both = host({ python3: answers('/usr/python3'), python: answers('/usr/python') });
	assert.equal(pythonExecutable({}, both), '/usr/python3');
	assert.deepEqual(both.asked, ['python3']);
	assert.equal(
		pythonExecutable({ PYTHON: 'mine' }, host({ mine: answers('/m'), python3: answers('/3') })),
		'/m'
	);
}
assert.throws(
	() => pythonExecutable({ PYTHON: '/no/such/python' }),
	{ message: 'Configured PYTHON does not provide CPython 3.8 or later.' },
	'without a planted host, the real one answers'
);
const UNUSABLE = {
	'a failed probe': { status: 1, stdout: JSON.stringify({ executable: '/usr/python3' }) },
	'a killed probe': { ...answers('/usr/python3'), error: new Error('ETIMEDOUT') },
	'a banner': { status: 0, stdout: 'Python was not found' },
	'no receipt': { status: 0, stdout: 'null' },
	'no name': { status: 0, stdout: '{"executable": 3}' },
	'a relative name': answers('python3'),
	'a missing file': answers('/gone'),
	'a folder': answers('/folder')
};
for (const [name, answer] of Object.entries(UNUSABLE)) {
	const native = host({ python3: answer, python: answers('/usr/python') });
	assert.equal(pythonExecutable({}, native), '/usr/python', name);
	assert.deepEqual(native.asked, ['python3', 'python']);
	const explicit = host({ mine: answer, python3: answers('/3'), python: answers('/2') });
	assert.throws(
		() => pythonExecutable({ PYTHON: 'mine' }, explicit),
		{ message: 'Configured PYTHON does not provide CPython 3.8 or later.' },
		`${name}: another interpreter never answers for the one asked`
	);
	assert.deepEqual(explicit.asked, ['mine']);
}
assert.throws(() => pythonExecutable({}, host({})), {
	message: 'CPython 3.8 or later is required.'
});
for (const PYTHON of ['', 'a\0b', undefined, 3])
	assert.throws(() => pythonExecutable({ PYTHON }, host({ python3: answers('/3') })), {
		message: 'Configured PYTHON must name one executable.'
	});

// =================================
// ======= 3/ The menu source =======
// =================================

assert.equal(menuSource.MENU_SOURCE_PATH, catalog(MENU_SOURCE_REL));
assert.equal(
	menuSource.readMenuSource(),
	fs.readFileSync(menuSource.MENU_SOURCE_PATH, 'utf8'),
	'the text as written'
);
const menu = { a: 1 };
assert.equal(
	menuSource.readMenuTables((text) => {
		assert.equal(text, menuSource.readMenuSource());
		return { menu };
	}),
	menu
);
for (const parsed of [null, undefined, {}, { menu: null }, { menu: 'a' }])
	assert.throws(() => menuSource.readMenuTables(() => parsed), {
		message: `${MENU_SOURCE_REL} declares no [menu] tables`
	});

// =================================
// ======= 4/ Shell names =======
// =================================

{
	const { readFileSync } = fs;
	const serve = (text) => {
		fs.readFileSync = (file, ...rest) =>
			String(file).endsWith('identifiers.sh') ? text : readFileSync(file, ...rest);
	};
	try {
		serve(
			[
				'# ERGOPTI_COMMENT="no"',
				'ERGOPTI_APP_1="One app"',
				'ERGOPTI_EMPTY=""',
				'export ERGOPTI_EXPORTED="no"',
				'ERGOPTI_TAIL="no" # note',
				'ERGOPTI_BARE=no',
				'OTHER="no"',
				'ERGOPTI_LAST="last"'
			].join('\n')
		);
		const EXPANDED = {
			'open $ERGOPTI_APP_1.': 'open One app.',
			'"${ERGOPTI_APP_1}s"': '"One apps"',
			'$ERGOPTI_LAST $ERGOPTI_LAST': 'last last',
			'[$ERGOPTI_EMPTY]': '[]',
			'$ERGOPTI_VERSION ${ERGOPTI_VERSION}': '$ERGOPTI_VERSION ${ERGOPTI_VERSION}',
			'$ERGOPTI_COMMENT $ERGOPTI_EXPORTED': '$ERGOPTI_COMMENT $ERGOPTI_EXPORTED',
			'$ERGOPTI_TAIL $ERGOPTI_BARE $OTHER': '$ERGOPTI_TAIL $ERGOPTI_BARE $OTHER',
			'ERGOPTI_LAST $ERGOPTI_LASTx': 'ERGOPTI_LAST lastx'
		};
		for (const [text, expected] of Object.entries(EXPANDED))
			assert.equal(expandIdentifiers(text), expected, text);
		serve('# nothing\n');
		assert.throws(() => expandIdentifiers('a'), {
			message: 'identifiers.sh declares no ERGOPTI_ assignment'
		});
	} finally {
		fs.readFileSync = readFileSync;
	}
}
assert.equal(expandIdentifiers('${ERGOPTI_APP_EXE}').endsWith('.exe'), true, 'the shipped file');

// =================================
// ======= 5/ Command constants =======
// =================================

const [[name, id], [otherName]] = ConfigKeys.collect().COMMAND;
const NAMED = [
	[`x = COMMAND.${name}`, '.lua', true],
	[`x := MenuCommand.${name}`, '.ahk', true],
	[`x := MenuCommand.${name}`, '.lua', false],
	[`x = COMMAND.${name}`, '.ahk', false],
	[`x = COMMAND.${name}`, '.js', false],
	[`x = undefined.${name}`, '.js', false],
	[`x = COMMAND.${name}_MORE`, '.lua', false],
	[`x = MYCOMMAND.${name}`, '.lua', false],
	[`x = COMMAND_${name}`, '.lua', false],
	[`x = COMMAND.${otherName}`, '.lua', false]
];
for (const [source, extension, expected] of NAMED)
	assert.equal(commands.namesCommandConstant(source, id, extension), expected, source);
assert.equal(commands.namesCommandConstant('x = COMMAND.undefined', 'no such id', '.lua'), false);
assert.equal(commands.commandConstantId('.lua', 'COMMAND', name), id);
assert.equal(commands.commandConstantId('.ahk', 'MenuCommand', name), id);
assert.equal(commands.commandConstantId('.ahk', 'COMMAND', name), undefined);
assert.equal(commands.commandConstantId('.lua', 'COMMAND', 'no such name'), undefined);

// =================================
// ======= 6/ Publication readers =======
// =================================

{
	const parsed = [];
	const readerOf = publicationReaders((source, extension) => {
		parsed.push([source, extension]);
		return (section) => `${extension} ${section}`;
	});
	assert.equal(readerOf('.js'), undefined);
	const lua = readerOf('.lua');
	const reader = lua('reads menu_a');
	assert.equal(reader.mentions('menu_a'), true);
	assert.equal(reader.mentions('menu_b'), false);
	assert.equal(reader.mentions('menu_b'), false);
	assert.deepEqual(parsed, [], 'a file that only has to mention a section is not parsed');
	assert.equal(reader.matches('menu_a'), '.lua menu_a');
	assert.equal(lua('reads menu_a').matches('menu_b'), '.lua menu_b');
	assert.deepEqual(parsed, [['reads menu_a', '.lua']], 'one source is parsed once');
	assert.equal(readerOf('.ahk')('reads menu_a').matches('menu_a'), '.ahk menu_a');
	assert.equal(parsed.length, 2, 'each language reads it apart');
	const other = 'x'.repeat(100000);
	lua(other).matches('menu_a');
	lua('reads menu_a').matches('menu_a');
	lua(other).matches('menu_a');
	assert.equal(parsed.length, 3, 'a whole driver fits the memory of the readers');
}

console.log('tool readers: ok');
