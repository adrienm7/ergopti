// tools/test/outside_lots/releases/records/installed_profile_edit.test.cjs

/**
 * ==============================================================================
 * MODULE: Installed Settings Edit Test
 * DESCRIPTION:
 * The upgrade proof writes a user's comments into the settings the released
 * program saved, then looks for them after the upgrade. The edit must touch these
 * lines alone, stop on a file it does not read whole, and never publish over a
 * file that moved meanwhile.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { spawnSync } = require('node:child_process');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { test } = require('node:test');
const repoPaths = require('../../../../lib/repo-paths.cjs');
const {
	inspectNativePriorProfile,
	inspectSavedProfile,
	prepareInstalledUserProfile
} = require('../../../compiled-upgrade-contract.cjs');
const { currentSchemaVersion } = require('../../../desktop-ci-evidence.cjs');
const { prior, sha256 } = require('../../support/evidence_records.cjs');

const SCHEMA = prior.config_schema_version;
const HEADER = `[_meta]\nschema_version = ${SCHEMA}\n\n`;
const METRICS =
	'[metrics]\nmetrics_enabled = false\nmetrics_shortcut_typing = "Ctrl+Alt+M"\n' +
	'metrics_shortcut_apps = "Ctrl+Alt+A"\nfuture_dashboard = { keep = 9, enabled = false }\n';
const TAIL = '\n[other]\nkept = "yes" # mine\n';
const NATIVE = HEADER + METRICS + TAIL;
const EDITED =
	`${HEADER}# retained installed dashboard bindings\n[metrics]\nmetrics_enabled = false\n` +
	'metrics_shortcut_typing = "Ctrl+Alt+M" # retained typing\n' +
	'metrics_shortcut_apps = "Ctrl+Alt+A" # retained apps\n' +
	`future_dashboard = { keep = 9, enabled = false } # retained foreign extension\n${TAIL}`;
const UNTOUCHED = `${HEADER}[metrics]\nmetrics_enabled = false\n${TAIL}`;

/** Runs a case in a folder of its own, on a settings file. */
function inFolder(source, act) {
	const folder = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-profile-edit-'));
	const file = path.join(folder, 'config.toml');
	const [native, edit] = ['native.json', 'edit.json'].map((name) => path.join(folder, name));
	try {
		fs.writeFileSync(file, source);
		return act({
			folder,
			file,
			native,
			edit,
			prepare: () => prepareInstalledUserProfile(file, SCHEMA, native, edit)
		});
	} finally {
		fs.rmSync(folder, { recursive: true, force: true });
	}
}

/** The edit stops with a sentence; the settings and the folder stay as they were. */
function refusesEdit(source, message) {
	inFolder(source, ({ folder, file, prepare }) => {
		assert.throws(prepare, (error) => {
			assert.equal(error.message.split('\n')[0], message, source);
			return true;
		});
		assert.equal(fs.readFileSync(file, 'utf8'), source);
		assert.deepEqual(
			fs.readdirSync(folder).filter((name) => name.endsWith('.tmp')),
			[]
		);
	});
}

test('the comments join the three lines and nothing else moves', () => {
	for (const [name, wear] of [
		['Unix lines', (text) => text],
		['Windows lines', (text) => text.replace(/\n/g, '\r\n')],
		['a byte order mark', (text) => `\uFEFF${text}`]
	])
		inFolder(wear(NATIVE), ({ file, native, edit, prepare }) => {
			const answer = prepare();
			assert.equal(fs.readFileSync(file, 'utf8'), wear(EDITED), name);
			const [before, after] = [wear(NATIVE), wear(EDITED)].map(sha256);
			const untouched = sha256(wear(UNTOUCHED));
			const seen = {
				sha256: before,
				schema_version: SCHEMA,
				metrics_enabled: false,
				metrics_shortcut_typing: 'Ctrl+Alt+M',
				metrics_shortcut_apps: 'Ctrl+Alt+A',
				future_dashboard: { keep: 9, enabled: false },
				source_records_observed: 1
			};
			const receipt = {
				schema_version: 1,
				contract: 'offline-installed-user-edit',
				before_sha256: before,
				after_sha256: after,
				untouched_before_sha256: untouched,
				untouched_after_sha256: untouched,
				profile_schema_version: SCHEMA,
				preserved_records: 5,
				changed: true
			};
			assert.deepEqual(answer, {
				native_profile_before_edit: seen,
				installed_user_edit: receipt,
				saved_profile: { sha256: after, preserved_records: 5, schema_version: SCHEMA }
			});
			// What is kept beside the answer: both images of the file, both receipts.
			assert.equal(fs.readFileSync(`${native}.toml`, 'utf8'), wear(NATIVE));
			assert.equal(fs.readFileSync(`${edit}.toml`, 'utf8'), wear(EDITED));
			assert.equal(fs.readFileSync(native, 'utf8'), `${JSON.stringify(seen)}\n`);
			assert.equal(fs.readFileSync(edit, 'utf8'), `${JSON.stringify(receipt)}\n`);
			for (const kept of [native, `${native}.toml`, edit, `${edit}.toml`, file])
				assert.equal(fs.statSync(kept).mode & 0o777, 0o600, kept);
		});
});

test('settings already edited are written back as they are', () => {
	inFolder(EDITED, ({ file, prepare }) => {
		const answer = prepare();
		assert.equal(fs.readFileSync(file, 'utf8'), EDITED);
		assert.equal(answer.installed_user_edit.changed, false);
		assert.equal(answer.native_profile_before_edit.source_records_observed, 5);
	});
});

test('a section named by a quoted word, and a last line without an end, are read', () => {
	const module = '[hotstrings.modules."ext:a.b \\"c\\""]\non = true\n';
	const last = METRICS.trimEnd();
	inFolder(HEADER + module + last, ({ file, prepare }) => {
		prepare();
		const text = fs.readFileSync(file, 'utf8');
		assert.ok(text.startsWith(HEADER + module));
		assert.ok(text.endsWith('# retained foreign extension'));
	});
});

test('the section may come first, under its comment or without', () => {
	const comment = '# retained installed dashboard bindings\n';
	const rest = `[metrics]\nmetrics_enabled = false\n[_meta]\nschema_version = ${SCHEMA}\n`;
	for (const before of ['', comment])
		inFolder(before + METRICS + HEADER.trimEnd(), ({ file, prepare }) => {
			const { installed_user_edit: edit } = prepare();
			const text = fs.readFileSync(file, 'utf8');
			assert.equal(text, EDITED.slice(HEADER.length, -TAIL.length) + HEADER.trimEnd());
			assert.equal(edit.untouched_before_sha256, sha256(rest.trimEnd()));
			assert.equal(edit.untouched_after_sha256, sha256(rest.trimEnd()));
		});
});

test('the same names in another section are not the ones edited', () => {
	const other =
		'\n[other]\nmetrics_shortcut_typing = "F1"\nmetrics_shortcut_apps = "F2"\nfuture_dashboard = 1\n';
	inFolder(HEADER + METRICS + other, ({ file, prepare }) => {
		prepare();
		assert.ok(fs.readFileSync(file, 'utf8').endsWith(other));
	});
});

test('settings of another shape are left as they are', () => {
	for (const [source, message] of [
		[`${NATIVE}note = """a\nb"""\n`, 'Unsupported installed multiline source'],
		[`${NATIVE}note = '''a\nb'''\n`, 'Unsupported installed multiline source'],
		[`${NATIVE}[ spaced ]\n`, 'Unsupported installed section layout'],
		[`${NATIVE}  [indented]\n`, 'Unsupported installed section layout'],
		[`${NATIVE}[[list]]\n`, 'Unsupported installed section layout'],
		[`${NATIVE}[last] # note\n`, 'Unsupported installed section layout'],
		[
			NATIVE.replace('[metrics]', '# retained installed dashboard bindings\n\n[metrics]'),
			'Retained comment is outside its installed section'
		],
		[
			`${NATIVE}# retained installed dashboard bindings\n`,
			'Retained comment is outside its installed section'
		],
		[
			`# retained installed dashboard bindings\n# retained installed dashboard bindings\n${NATIVE}`,
			'Duplicate installed retained comment'
		],
		[
			NATIVE.replace('metrics_shortcut_typing =', '"metrics_shortcut_typing" ='),
			'Missing installed source records'
		],
		[
			NATIVE.replace(/^\[metrics\]\n((?:.*=.*\n)+)/m, (_, lines) =>
				lines.replace(/^/gm, 'metrics.').replace(/metrics\.$/, '')
			).replace(HEADER, '') + HEADER,
			'Missing installed source records'
		]
	])
		refusesEdit(source, message);
});

test('a file that is no text, or no file, is refused', () => {
	inFolder(Buffer.concat([Buffer.from(NATIVE), Buffer.from([0x23, 0xff, 0x0a])]), ({ prepare }) =>
		assert.throws(prepare, TypeError)
	);
	inFolder(NATIVE, ({ folder, file, prepare }) => {
		const real = path.join(folder, 'real.toml');
		fs.renameSync(file, real);
		fs.symlinkSync(real, file);
		assert.throws(prepare, { message: 'Installed source is not a regular file' });
		fs.unlinkSync(file);
		fs.mkdirSync(file);
		assert.throws(prepare, { message: 'Installed source is not a regular file' });
	});
});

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
	const tool = repoPaths.abs('tools', 'test', 'compiled-upgrade-contract.cjs');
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
	assert.deepEqual([folder.status, folder.stdout], [0, 'Ergoptia']);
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

test('a mark before the section itself is seen, and the edit refused', () =>
	inFolder(`\uFEFF${METRICS}${HEADER}`, ({ file, prepare }) => {
		// The comment would come before the mark, which no reader takes there.
		assert.throws(prepare, /Invalid TOML document/);
		assert.equal(fs.readFileSync(file, 'utf8'), `\uFEFF${METRICS}${HEADER}`);
	}));
