// tools/test/mutation/tools/build/ios-project.test.js

/**
 * ==============================================================================
 * MODULE: iOS Keyboard Project Tests
 * DESCRIPTION:
 * Runs make-project.mjs ({ergoptia.ios}/tools) on a small repository: the names,
 * the version and the team that the project of Xcode gets.
 *
 * ROOT CAUSE ENCODED:
 * Xcode takes a name without a value as an empty one, and builds an application
 * that no phone installs. The build must stop before Xcode starts.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';

import { runModule, sandbox, toolOf } from './lib/phone-tools.js';

const IOS = 'ergoptia.ios';
const OUT = `${IOS}/out`;

/** make-project.mjs, from this description of the project. */
async function project(t, { text = 'id: ${APP_ID}\nteam: "${APP_TEAM}"\n', argv, env = {} } = {}) {
	const box = sandbox(t);
	box.plant(`${IOS}/project.yml`, text);
	box.plant(`${IOS}/data/release.json`, { name: '1.2.3', code: 45 });
	const calls = [];
	const manifest = {
		reverse_dns: { current: 'org.example' },
		products: { app: { current: { display: 'Shown', asset_stem: 'shown' } } }
	};
	const names = await runModule(t, toolOf('ios', 'app-names.mjs'), {
		env: { GITHUB_RUN_NUMBER: '', ...env },
		fakes: { '#paths': { default: box.paths }, '#products': { default: { manifest } } }
	});
	const said = await runModule(t, toolOf('ios', 'make-project.mjs'), {
		...{ argv, env },
		fakes: {
			'node:child_process': { execFileSync: (...call) => calls.push(call) },
			'#paths': { default: box.paths },
			'./app-names.mjs': names.module,
			'./make-icon.mjs': { ICON: 'Icon', writeIcon: async (folder) => calls.push(['icon', folder]) }
		}
	});
	return { ...said, box, calls };
}

test('the project of Xcode gets the names, the version and the team of its environment', async (t) => {
	const text =
		'${APP_ID} ${APP_GROUP} ${APP_NAME} ${APP_VERSION} ${APP_BUILD} ${APP_ICON} [${APP_TEAM}] ${APP_ROOT}';
	const { error, box, calls } = await project(t, { text });
	assert.equal(error, undefined);
	const id = 'org.example.clavier';
	assert.equal(box.read(`${OUT}/project.yml`), `${id} group.${id} Shown 1.2.3 45 Icon [] ..`);
	assert.equal(box.read(`${OUT}/app-id.txt`), `${id}\n`, 'the simulator finds the app by it');
	const asked = ['generate', '--spec', box.at(OUT, 'project.yml'), '--project', box.at(OUT)];
	assert.deepEqual(calls, [
		['icon', box.at(OUT, 'App.xcassets')],
		['xcodegen', asked, { stdio: 'inherit' }]
	]);
	const signed = await project(t, { argv: ['/my/xcodegen'], env: { APPLE_TEAM_ID: 'TEAM' } });
	assert.match(signed.box.read(`${OUT}/project.yml`), /^team: "TEAM"$/m);
	assert.equal(signed.calls[1][0], '/my/xcodegen');
	const numbered = { text: '${APP_BUILD}', env: { GITHUB_RUN_NUMBER: '7' } };
	const { box: run } = await project(t, numbered);
	assert.equal(run.read(`${OUT}/project.yml`), '45.7', 'who tries an app can say which one');
});

test('a name of the project without a value stops before Xcode', async (t) => {
	const { error, calls } = await project(t, { text: '${APP_COLOR}' });
	assert.equal(error.message, 'project.yml: APP_COLOR has no value');
	assert.ok(!calls.some(([program]) => program === 'xcodegen'));
});
