// tools/test/outside_lots/releases/records/installed_profile_safety.test.cjs

/**
 * ==============================================================================
 * MODULE: Installed Settings Safety Test
 * DESCRIPTION:
 * The edit of the installed settings never loses them: a file that changes, a disk
 * that is full, a copy that differs or evidence already there stop it with the
 * settings as they were. What programs saved is then read field by field.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { spawnSync } = require('node:child_process');
const fs = require('node:fs');
const path = require('node:path');
const { test } = require('node:test');
const products = require('../../../../lib/product/products.cjs');
const repoPaths = require('../../../../lib/repo-paths.cjs');
const {
	inspectNativePriorProfile,
	inspectSavedProfile
} = require('../../../compiled-upgrade-contract.cjs');
const { currentSchemaVersion } = require('../../../desktop-ci-evidence.cjs');
const { sha256 } = require('../../support/evidence_records.cjs');
const {
	EDITED,
	HEADER,
	METRICS,
	NATIVE,
	SCHEMA,
	TAIL,
	inFolder
} = require('../../support/installed_profiles.cjs');

/** Replaces a call of the file system for the time of a case. */
function during(name, port, act) {
	const real = fs[name];
	fs[name] = port(real);
	try {
		act();
	} finally {
		fs[name] = real;
	}
}

test('the staged copy stands beside the settings under a name of its own, and is closed', () => {
	inFolder(NATIVE, ({ folder, prepare }) => {
		const opened = [];
		const closed = [];
		during(
			'openSync',
			(real) =>
				(name, ...options) => {
					const descriptor = real(name, ...options);
					if (options[0] === 'wx' && name.endsWith('.tmp')) {
						assert.match(
							path.relative(folder, name),
							/^config\.toml\.installed-user-edit-[0-9a-f]{32}\.tmp$/
						);
						assert.equal(fs.fstatSync(descriptor).mode & 0o777, 0o600);
						opened.push(descriptor);
					}
					return descriptor;
				},
			() =>
				during(
					'closeSync',
					(real) => (descriptor) => {
						closed.push(descriptor);
						real(descriptor);
					},
					prepare
				)
		);
		assert.equal(opened.length, 1);
		assert.ok(closed.includes(opened[0]));
	});
});

test('settings that change between two readings are refused', () => {
	inFolder(NATIVE, ({ file, native, prepare }) => {
		let reads = 0;
		during(
			'readFileSync',
			(real) =>
				(target, ...options) => {
					const data = real(target, ...options);
					reads += target === file ? 1 : 0;
					return target === file && reads === 1
						? Buffer.concat([data, Buffer.from('# x\n')])
						: data;
				},
			() =>
				assert.throws(
					prepare,
					(error) => error.message.split('\n')[0] === 'Native profile changed before observation'
				)
		);
		assert.equal(fs.existsSync(native), false);
	});
});

test('settings that move during the edit are never overwritten', () => {
	const other = NATIVE.replace('yes', 'no');
	for (const [message, move] of [
		['Installed source changed before edit', (file) => fs.writeFileSync(file, other)],
		[
			'Installed source identity changed before edit',
			(file) => {
				fs.writeFileSync(`${file}.new`, NATIVE);
				fs.renameSync(`${file}.new`, file);
			}
		],
		[
			'Installed source identity changed before edit',
			(file) => {
				fs.renameSync(file, `${file}.moved`);
				fs.symlinkSync(`${file}.moved`, file);
			}
		]
	])
		inFolder(NATIVE, ({ folder, file, edit, prepare }) => {
			during(
				'fsyncSync',
				(real) => (descriptor) => {
					real(descriptor);
					move(file);
				},
				() =>
					assert.throws(prepare, (error) => {
						assert.equal(error.message.split('\n')[0], message);
						return true;
					})
			);
			assert.ok(!fs.readFileSync(file, 'utf8').includes('# retained'), 'nothing was published');
			assert.equal(fs.existsSync(edit), false);
			assert.deepEqual(
				fs.readdirSync(folder).filter((name) => name.endsWith('.tmp')),
				[],
				'the staged copy is gone'
			);
		});
});

test('a staged copy that differs, or cannot be flushed, is not published', () => {
	for (const [message, port] of [
		[
			'Offline edit staging differs',
			(real) => (descriptor) => {
				fs.writeSync(descriptor, 'x');
				real(descriptor);
			}
		],
		[
			'disk full',
			() => () => {
				throw new Error('disk full');
			}
		]
	])
		inFolder(NATIVE, ({ folder, file, prepare }) => {
			const closed = [];
			let staged;
			const flush = (real) => (descriptor) => {
				staged = descriptor;
				port(real)(descriptor);
			};
			during(
				'closeSync',
				(real) => (descriptor) => {
					closed.push(descriptor);
					real(descriptor);
				},
				() =>
					during('fsyncSync', flush, () =>
						assert.throws(prepare, (error) => {
							assert.equal(error.message.split('\n')[0], message);
							return true;
						})
					)
			);
			assert.ok(closed.includes(staged), 'the staged copy is closed');
			assert.equal(fs.readFileSync(file, 'utf8'), NATIVE);
			assert.deepEqual(
				fs.readdirSync(folder).filter((name) => name.endsWith('.tmp')),
				[]
			);
		});
});

test('a published copy that differs is refused', () => {
	for (const [message, reads] of [
		['Offline edit publication differs', 1],
		['Edited source changed before retained evidence', 3]
	])
		inFolder(NATIVE, ({ file, prepare }) => {
			let seen = 0;
			during(
				'readFileSync',
				(real) =>
					(target, ...options) => {
						const data = real(target, ...options);
						if (target !== file || !data.includes('# retained typing')) return data;
						seen += 1;
						return seen === reads ? Buffer.concat([data, Buffer.from('# more\n')]) : data;
					},
				() =>
					assert.throws(prepare, (error) => {
						assert.equal(error.message.split('\n')[0], message);
						return true;
					})
			);
		});
});

test('evidence already there is never replaced', () => {
	for (const name of ['native.json', 'native.json.toml', 'edit.json', 'edit.json.toml'])
		inFolder(NATIVE, ({ folder, prepare }) => {
			const kept = path.join(folder, name);
			fs.writeFileSync(kept, 'mine');
			assert.throws(prepare, { code: 'EEXIST' });
			assert.equal(fs.readFileSync(kept, 'utf8'), 'mine');
		});
});

test('what the released program saved is read field by field', () => {
	const inspect = (source, schema = SCHEMA) =>
		inFolder(source, ({ file }) => inspectNativePriorProfile(file, schema));
	for (const [source, message, schema] of [
		[NATIVE, 'Installed prior registry is not the pinned schema', SCHEMA + 1],
		[NATIVE.replace(`= ${SCHEMA}`, '= 19'), 'Native prior profile schema differs'],
		[NATIVE.replace(HEADER, ''), 'Native prior profile schema differs'],
		[
			NATIVE.replace('enabled = false\n', 'enabled = 1\n'),
			'Native prior Metrics enabled value differs'
		],
		[HEADER, 'Native prior Metrics enabled value differs']
	])
		assert.throws(
			() => inspect(source, schema),
			(error) => {
				assert.equal(error.message.split('\n')[0], message);
				return true;
			}
		);
	for (const [from, to] of [
		['"Ctrl+Alt+M"', '"Ctrl+Alt+B"'],
		['"Ctrl+Alt+A"', '"Ctrl+Alt+B"']
	])
		assert.throws(() => inspect(NATIVE.replace(from, to)), assert.AssertionError);
	const seen = inspect(EDITED.replace(' # retained apps', '').replace(/\n/g, '\r\n'));
	assert.equal(seen.source_records_observed, 4, 'the lines are compared without their ends');
	assert.equal(
		inspect(`\uFEFF[metrics]\n${METRICS.slice(10)}${HEADER}`).source_records_observed,
		1
	);
});

test('what an upgraded program saved keeps each line once', () => {
	const inspect = (source) => inFolder(source, ({ file }) => inspectSavedProfile(file, SCHEMA));
	const lost = 'An installed retired Metrics source record was lost or duplicated';
	const healthy = { sha256: sha256(EDITED), preserved_records: 5, schema_version: SCHEMA };
	assert.deepEqual(inspect(EDITED), healthy);
	assert.equal(inspect(EDITED.replace(/\n/g, '\r\n')).preserved_records, 5);
	assert.equal(inspect(`\uFEFF${EDITED.replace(HEADER, '')}${HEADER}`).preserved_records, 5);
	// The five lines are there, but one of them belongs to another section by now.
	const [name, ...lines] = EDITED.slice(HEADER.length, -TAIL.length).trimEnd().split('\n');
	const [, , ...values] = lines;
	for (const [index, moved] of values.entries()) {
		const kept = lines.filter((line) => line !== moved).join('\n');
		assert.throws(
			() => inspect(`${HEADER}${name}\n${kept}\n[moved]\n${moved}\n`),
			(error) => error.expected === ['Ctrl+Alt+M', 'Ctrl+Alt+A', 9][index],
			moved
		);
	}
	const [comment, , , typing, apps, dashboard] = EDITED.slice(HEADER.length).split('\n');
	for (const line of [comment, '[metrics]', typing, apps, dashboard])
		assert.throws(
			() => inspect(EDITED.replace(`${line}\n`, `${line} \n`)),
			(error) => error.message.split('\n')[0] === lost,
			line
		);
	assert.throws(
		() => inspect(EDITED.replace(`= ${SCHEMA}`, '= 19')),
		(error) => error.message.split('\n')[0] === 'Installed schema did not advance'
	);
});

test('the command prepares, inspects and names the application folder', () => {
	const tool = repoPaths.abs('tools.test', 'compiled-upgrade-contract.cjs');
	const run = (...words) => spawnSync(process.execPath, [tool, ...words], { encoding: 'utf8' });
	inFolder(NATIVE, ({ folder, file, native, edit }) => {
		const registry = path.join(folder, 'registry.toml');
		fs.writeFileSync(registry, `[registry]\ncurrent_version = ${SCHEMA}\n`);
		const prepare = ['prepare-installed-user-profile', file, registry, native, edit];
		for (const words of [prepare.slice(0, -1), [...prepare, 'more']])
			assert.equal(run(...words).status, 1);
		assert.equal(fs.readFileSync(file, 'utf8'), NATIVE);
		assert.deepEqual([run(...prepare).status, fs.readFileSync(file, 'utf8')], [0, EDITED]);
		const output = path.join(folder, 'saved.json');
		const inspect = ['inspect-profile', file, registry, output];
		for (const words of [
			inspect.slice(0, -1),
			[...inspect, 'more'],
			['inspect', ...inspect.slice(1)]
		])
			assert.equal(run(...words).status, 1);
		assert.equal(fs.existsSync(output), false);
		assert.equal(run(...inspect).status, 0);
		assert.equal(
			fs.readFileSync(output, 'utf8'),
			`${JSON.stringify({ sha256: sha256(EDITED), preserved_records: 5, schema_version: SCHEMA })}\n`
		);
		assert.equal(run(...inspect).status, 1, 'a verdict is written once');
	});
	const folder = run('app-folder');
	assert.deepEqual([folder.status, folder.stdout], [0, products.name('app', 'file_stem')]);
	assert.equal(run('app-folder', 'more').status, 1);
	assert.ok(Number.isSafeInteger(currentSchemaVersion()));
});

test(
	'the edit leaves no file open, even when it stops',
	{ skip: process.platform !== 'linux' },
	() => {
		const open = () => fs.readdirSync('/proc/self/fd').length;
		const { fsyncSync } = fs;
		for (const fails of [false, true])
			inFolder(NATIVE, ({ prepare }) => {
				const before = open();
				if (fails)
					fs.fsyncSync = () => {
						throw new Error('full');
					};
				try {
					if (fails) assert.throws(prepare, { message: 'full' });
					else prepare();
				} finally {
					fs.fsyncSync = fsyncSync;
				}
				assert.equal(open(), before);
			});
	}
);

test('the dashboard that is asked for is the one of the metrics', () => {
	const elsewhere = `${EDITED.replace(
		/^future_dashboard = .*$/m,
		'[x]\n$&\n[metrics.future_dashboard]\nkeep = 9\nenabled = true'
	)}`;
	inFolder(elsewhere, ({ file }) =>
		assert.throws(() => inspectSavedProfile(file, SCHEMA), assert.AssertionError)
	);
});
