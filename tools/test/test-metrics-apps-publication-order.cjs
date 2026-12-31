/**
 * tools/test/test-metrics-apps-publication-order.cjs
 * ==============================================================================
 * MODULE: Metrics Apps Publication Ordering
 * DESCRIPTION:
 * Runs the actual dashboard bridge and observes its private applied state.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const repoPaths = require('../lib/repo-paths.cjs');
const vm = require('node:vm');
const { spawnSync } = require('node:child_process');

const { loadMetricsAppsPage, loadMetricsTypingPage } = require('./support/metrics-apps-page.cjs');
const cases = [];
let passed = 0;
let failed = 0;

function fixture() {
	const { context } = loadMetricsAppsPage();
	vm.runInContext('initDashboard = function() {}; renderDashboard = function() {};', context);
	return {
		context,
		bootstrap: context.window.publishMetricsAppsData,
		categories: context.window.publishMetricsAppsCategories,
		state: () =>
			JSON.parse(
				vm.runInContext('JSON.stringify([manifestData, userCategories, appIcons])', context)
			)
	};
}

function test(name, callback) {
	cases.push({ name, callback });
}

function run({ name, callback }) {
	try {
		callback();
		passed++;
		console.log(`ok ${name}`);
	} catch (error) {
		failed++;
		console.error(`FAIL ${name}: ${error.message}`);
	}
}

const revision = (manifest, categories) => ({
	manifest_revision: manifest,
	categories_revision: categories
});

test('cache can paint a fresh page and page watermarks are isolated', () => {
	const first = fixture();
	first.bootstrap({ first: 1 }, { first: 1 }, { first: 1 }, revision(9, 9));
	const second = fixture();
	second.bootstrap({ cache: 1 }, { cache: 1 }, { cache: 1 }, revision(0, 0));
	assert.deepEqual(second.state(), [{ cache: 1 }, { cache: 1 }, { cache: 1 }]);
	assert.deepEqual(first.state(), [{ first: 1 }, { first: 1 }, { first: 1 }]);
});

test('a submitted but unexecuted fresh publication cannot suppress cache paint', () => {
	const f = fixture();
	const submitted = () => f.bootstrap({ fresh: 1 }, { fresh: 1 }, { fresh: 1 }, revision(1, 1));
	f.bootstrap({ cache: 1 }, { cache: 1 }, { cache: 1 }, revision(0, 0));
	assert.deepEqual(f.state(), [{ cache: 1 }, { cache: 1 }, { cache: 1 }]);
	submitted();
	assert.deepEqual(f.state(), [{ fresh: 1 }, { fresh: 1 }, { fresh: 1 }]);
});

test('late cache cannot roll back either fresh component', () => {
	const f = fixture();
	assert.equal(f.bootstrap({ fresh: 1 }, { edited: 1 }, { fresh: 1 }, revision(2, 2)), true);
	assert.equal(f.bootstrap({ cache: 1 }, { cache: 1 }, { cache: 1 }, revision(0, 0)), false);
	assert.deepEqual(f.state(), [{ fresh: 1 }, { edited: 1 }, { fresh: 1 }]);
});

test('manifest and category revisions advance independently', () => {
	const f = fixture();
	assert.equal(f.categories({ edited: 1 }, 5), true);
	assert.equal(f.bootstrap({ fresh: 1 }, { stale: 1 }, { icon: 1 }, revision(2, 1)), true);
	assert.deepEqual(f.state(), [{ fresh: 1 }, { edited: 1 }, { icon: 1 }]);
	assert.equal(f.bootstrap({ stale: 1 }, { newest: 1 }, { stale: 1 }, revision(1, 6)), true);
	assert.deepEqual(f.state(), [{ fresh: 1 }, { newest: 1 }, { icon: 1 }]);
});

test('duplicate and reordered category callbacks cannot replace the applied edit', () => {
	const f = fixture();
	assert.equal(f.categories({ newest: 1 }, 3), true);
	assert.equal(f.categories({ duplicate: 1 }, 3), false);
	assert.equal(f.categories({ older: 1 }, 2), false);
	assert.deepEqual(f.state()[1], { newest: 1 });
});

for (const value of [undefined, null, -1, 1.5, Infinity, Number.MAX_SAFE_INTEGER + 1]) {
	test(`invalid category revision preserves state: ${String(value)}`, () => {
		const f = fixture();
		f.context.window.updateUserCategories({ initial: 1 });
		assert.throws(() => f.categories({ invalid: 1 }, value), /revision/i);
		assert.deepEqual(f.state()[1], { initial: 1 });
		f.categories({ accepted: 1 }, 0);
		assert.deepEqual(f.state()[1], { accepted: 1 });
	});
}

for (const metadata of [
	undefined,
	null,
	{},
	revision(-1, 0),
	revision(1, NaN),
	revision(1, Infinity),
	revision(Number.MAX_SAFE_INTEGER + 1, 1),
	revision(1, 1.5)
]) {
	test(`invalid metadata refuses every component: ${JSON.stringify(metadata)}`, () => {
		const f = fixture();
		f.context.window.bootstrapMetricsAppsData({ valid: 1 }, { valid: 1 }, { valid: 1 });
		assert.throws(
			() => f.bootstrap({ invalid: 1 }, { invalid: 1 }, { invalid: 1 }, metadata),
			/revision/i
		);
		assert.deepEqual(f.state(), [{ valid: 1 }, { valid: 1 }, { valid: 1 }]);
		f.bootstrap({ accepted: 1 }, { accepted: 1 }, { accepted: 1 }, revision(0, 0));
		assert.deepEqual(f.state(), [{ accepted: 1 }, { accepted: 1 }, { accepted: 1 }]);
	});
}

test('render failure cannot undo an already applied revision', () => {
	const f = fixture();
	vm.runInContext(
		'initDashboard = function() { throw new Error("synthetic render refusal"); };',
		f.context
	);
	assert.throws(
		() => f.bootstrap({ fresh: 1 }, { fresh: 1 }, { fresh: 1 }, revision(2, 2)),
		/synthetic render refusal/
	);
	assert.deepEqual(f.state(), [{ fresh: 1 }, { fresh: 1 }, { fresh: 1 }]);
	vm.runInContext('initDashboard = function() {};', f.context);
	f.bootstrap({ stale: 1 }, { stale: 1 }, { stale: 1 }, revision(1, 1));
	assert.deepEqual(f.state(), [{ fresh: 1 }, { fresh: 1 }, { fresh: 1 }]);
});

test('a reentrant render applies a newer category without later rollback', () => {
	const f = fixture();
	f.context.newerCategory = () => f.categories({ newest: 1 }, 3);
	vm.runInContext(
		'renderDashboard = function() { renderDashboard = function() {}; newerCategory(); };',
		f.context
	);
	f.categories({ first: 1 }, 1);
	f.categories({ older: 1 }, 2);
	assert.deepEqual(f.state()[1], { newest: 1 });
});

test('untagged Windows and Linux calls retain their replacement behavior', () => {
	const f = fixture();
	f.context.window.bootstrapMetricsAppsData({ first: 1 }, { first: 1 }, { first: 1 });
	f.context.window.bootstrapMetricsAppsData({ second: 1 }, { second: 1 }, { second: 1 });
	f.context.window.updateUserCategories({ edited: 1 });
	assert.deepEqual(f.state(), [{ second: 1 }, { edited: 1 }, { second: 1 }]);
});

test('met-11: an incomplete macOS manifest says so until a complete one lands', () => {
	const f = fixture();
	const marks = [];
	f.context.window.metrics_freshness = {
		mark_incomplete: (part, incomplete) => marks.push([part, incomplete])
	};
	f.bootstrap({}, {}, {}, { ...revision(1, 1), manifest_incomplete: true });
	f.bootstrap({ stale: 1 }, {}, {}, { ...revision(0, 0), manifest_incomplete: false });
	f.bootstrap({ full: 1 }, {}, {}, revision(2, 2));
	assert.deepEqual(
		marks,
		[
			['manifest', true],
			['manifest', false]
		],
		'each admitted manifest states its read, an older one changes nothing'
	);
});

test('actual Lua fresh then cache JavaScript executes without rolling back state', () => {
	const luaInput = `package.path='./?.lua;./?/init.lua;../common/?.lua;../common/?/init.lua;'..package.path
local json=require('core.text.engine.json')
require('tests.support.metrics.delivery_fixture')(true,function(dashboard,state,evaluations,errors,successes,pending)
 evaluations[1].done('function')
 local cached=evaluations[2].code
 package.loaded['hs.json'].encode=json.encode
 dashboard._app_icon_cache={Editor=false}
 package.loaded['metrics.engine.reader.sqlite_reader'].read_manifest=function()
  return {['2026-01-01']={Editor={app_time_ms=10}}},true
 end
 assert(dashboard.push_live_update())
 pending[#pending]()
 evaluations[#evaluations].done('function')
 print('PUBLICATIONS='..json.encode({cached,evaluations[#evaluations].code}))
 local results=os.getenv('ERGOPTI_METRICS_TEST_RESULTS')
 if results then
  results=json.decode(results)
  local discarded=0
  package.loaded['core.logger.engine.logger'].debug=function() discarded=discarded+1 end
  evaluations[#evaluations].done(results[1])
  evaluations[2].done(results[2])
  assert(#errors==0, 'valid JavaScript results must not report failure')
  assert(#successes==1, 'only the applied fresh publication reports success')
  assert(discarded==1, 'the stale publication reports one debug discard')
  print('COMPLETIONS=verified')
 end
end)
	`;
	const options = {
		cwd: path.resolve(__dirname, '../../apps/ergoptia/src/macos'),
		encoding: 'utf8',
		input: luaInput
	};
	const lua = spawnSync('lua', ['-'], options);
	assert.equal(lua.status, 0, lua.stderr + lua.stdout);
	const line = lua.stdout.split(/\r?\n/).find((value) => value.startsWith('PUBLICATIONS='));
	assert.ok(line, 'the actual Lua controller must emit both publications');
	const [cached, fresh] = JSON.parse(line.slice('PUBLICATIONS='.length));
	const pendingFresh = fixture();
	// Both native calls were submitted above, but only this cached script executes.
	assert.equal(vm.runInContext(cached, pendingFresh.context), true);
	assert.deepEqual(pendingFresh.state()[0], {});
	assert.equal(vm.runInContext(fresh, pendingFresh.context), true);
	assert.deepEqual(pendingFresh.state()[0], { '2026-01-01': { Editor: { app_time_ms: 10 } } });
	const f = fixture();
	const freshResult = vm.runInContext(fresh, f.context);
	assert.equal(freshResult, true);
	assert.deepEqual(f.state()[0], { '2026-01-01': { Editor: { app_time_ms: 10 } } });
	const cacheResult = vm.runInContext(cached, f.context);
	assert.equal(cacheResult, false);
	assert.deepEqual(f.state()[0], { '2026-01-01': { Editor: { app_time_ms: 10 } } });
	const completed = spawnSync('lua', ['-'], {
		...options,
		env: {
			...process.env,
			ERGOPTI_METRICS_TEST_RESULTS: JSON.stringify([freshResult, cacheResult])
		}
	});
	assert.equal(completed.status, 0, completed.stderr + completed.stdout);
	assert.ok(completed.stdout.includes('COMPLETIONS=verified'));
});

test('actual Lua category edit survives an older bootstrap and fresh responses stay ordered', () => {
	const lua = spawnSync('lua', ['-'], {
		cwd: path.resolve(__dirname, '../../apps/ergoptia/src/macos'),
		encoding: 'utf8',
		input: `package.path='./?.lua;./?/init.lua;../common/?.lua;../common/?/init.lua;'..package.path
local json=require('core.text.engine.json')
require('tests.support.metrics.delivery_fixture')(true,function(dashboard,state,evaluations,errors,successes,pending)
 package.loaded['hs.json'].encode=json.encode
 dashboard._app_icon_cache={Editor=false}
 local duration=10
 package.loaded['metrics.engine.reader.sqlite_reader'].read_manifest=function()
  return {['2026-01-01']={Editor={app_time_ms=duration}}},true
 end
 package.loaded['metrics.engine.journal.log_manager'].get_db_rev=function() return duration end
 local function fresh()
  assert(dashboard.push_live_update())
  pending[#pending]()
  evaluations[#evaluations].done('function')
  return evaluations[#evaluations].code
 end
 local older=fresh()
 local choose
 hs.chooser={new=function(callback)
  choose=callback
  local chooser={}
  for _,method in ipairs({'placeholderText','choices','searchSubText','show','delete'}) do
   chooser[method]=function(self) return self end
  end
  return chooser
 end}
 package.loaded['core.ui.engine.dialog_util'].text_prompt=function() return 'button.ok','1' end
 local saved='{}'
 package.loaded['hs.json'].decode=json.decode
 package.loaded['core.fs.adapters.file_system'].read_with_status=function() return saved,'ok' end
 package.loaded['core.fs.adapters.file_system'].write_if_unchanged=function(_,content)
  saved=content
  return true
 end
 assert(dashboard.prompt_category('Editor','Old',0))
 choose({_kind='pick',_value='Edited'})
 local category=evaluations[#evaluations].code
 duration=20
 local newer=fresh()
 print('PUBLICATIONS='..json.encode({older,category,newer}))
end)
`
	});
	assert.equal(lua.status, 0, lua.stderr + lua.stdout);
	const line = lua.stdout.split(/\r?\n/).find((value) => value.startsWith('PUBLICATIONS='));
	assert.ok(line, 'the actual category producer must emit its publication');
	const [older, category, newer] = JSON.parse(line.slice('PUBLICATIONS='.length));
	const f = fixture();
	assert.equal(vm.runInContext(category, f.context), true);
	assert.deepEqual(f.state()[1], { Editor: { type: 'Edited', score: 1 } });
	assert.equal(vm.runInContext(older, f.context), true);
	assert.deepEqual(f.state()[0], { '2026-01-01': { Editor: { app_time_ms: 10 } } });
	assert.deepEqual(f.state()[1], { Editor: { type: 'Edited', score: 1 } });
	const reordered = fixture();
	assert.equal(vm.runInContext(newer, reordered.context), true);
	assert.equal(vm.runInContext(older, reordered.context), false);
	assert.deepEqual(reordered.state()[0], { '2026-01-01': { Editor: { app_time_ms: 20 } } });
});

test('actual Lua application dictionaries retain prototype-named keys in the loaded page', () => {
	const lua = spawnSync('lua', ['-'], {
		cwd: path.resolve(__dirname, '../../apps/ergoptia/src/macos'),
		encoding: 'utf8',
		input: `package.path='./?.lua;./?/init.lua;../common/?.lua;../common/?/init.lua;'..package.path
local json=require('core.text.engine.json')
require('tests.support.metrics.delivery_fixture')(true,function(dashboard,state,evaluations,errors,successes,pending)
 local names={'Editor','constructor','toString','__proto__'}
 package.loaded['hs.json'].encode=json.encode
 package.loaded['hs.json'].decode=json.decode
 local day,categories={},{}
 for index,name in ipairs(names) do
  day[name]={app_time_ms=index*60000,chars=index,category='Productivity'}
  categories[name]={type='Original',score=1}
  dashboard._app_icon_cache[name]='data:image/png;base64,'..name
 end
 local saved=json.encode(categories)
 local files=package.loaded['core.fs.adapters.file_system']
 files.read_with_status=function() return saved,'ok' end
 files.write_if_unchanged=function(_,content) saved=content; return true end
 package.loaded['metrics.engine.reader.sqlite_reader'].read_manifest=function()
  return {['2026-10-20']=day},true
 end
 assert(dashboard.push_live_update())
 pending[#pending]()
 evaluations[#evaluations].done('function')
 local publication=evaluations[#evaluations].code
 local choose
 hs.chooser={new=function(callback)
  choose=callback
  local chooser={}
  for _,method in ipairs({'placeholderText','choices','searchSubText','show','delete'}) do
   chooser[method]=function(self) return self end
  end
  return chooser
 end}
 package.loaded['core.ui.engine.dialog_util'].text_prompt=function() return 'button.ok','2' end
 assert(dashboard.prompt_category('__proto__','Original',1))
 choose({_kind='pick',_value='Edited'})
 print('PUBLICATIONS='..json.encode({publication,evaluations[#evaluations].code}))
end)
`
	});
	assert.equal(lua.status, 0, lua.stderr + lua.stdout);
	const line = lua.stdout.split(/\r?\n/).find((value) => value.startsWith('PUBLICATIONS='));
	assert.ok(line, 'the real Lua host must emit its actual native scripts');
	const [publication, edit] = JSON.parse(line.slice('PUBLICATIONS='.length));
	const page = loadMetricsAppsPage('macos');
	// These deliberately inert image URLs fail asynchronously at the browser port.
	page.context.Image = class {
		set src(_value) {
			queueMicrotask(() => this.onerror());
		}
	};
	vm.runInContext(
		"currentPeriod='all'; currentWeekdayFilter=new Set([0,1,2,3,4,5,6]); currentCategoryFilter=null;",
		page.context
	);
	assert.equal(vm.runInContext(publication, page.context), true);
	const received = JSON.parse(
		vm.runInContext('JSON.stringify([manifestData,userCategories,appIcons])', page.context)
	);
	for (const name of ['Editor', 'constructor', 'toString', '__proto__']) {
		assert.ok(
			Object.hasOwn(received[0]['2026-10-20'], name),
			`native manifest retains own application key ${name}`
		);
		assert.ok(
			Object.hasOwn(received[1], name),
			`native categories retain own application key ${name}`
		);
		assert.ok(Object.hasOwn(received[2], name), `native icons retain own application key ${name}`);
	}
	assert.equal(
		page.elements.get('apps-tbody').children.length,
		4,
		'the real renderer shows every application'
	);
	assert.equal(vm.runInContext(edit, page.context), true);
	assert.deepEqual(
		{ ...page.context.getAppCategory('__proto__', 'Productivity') },
		{ type: 'Edited', score: 2 }
	);
	assert.ok(
		Object.hasOwn(
			JSON.parse(vm.runInContext('JSON.stringify(userCategories)', page.context)),
			'__proto__'
		)
	);
});

test('loaded HTML admits the exact Lua readiness query and paints normal native publications', () => {
	const f = loadMetricsAppsPage();
	assert.equal(
		f.scripts.length,
		29,
		'all twenty-eight external scripts (a11y_prefs.js, page_locale.js, metrics_chart_values.js and the generated identifiers.js included) and the actual inline script execute'
	);
	assert.equal(f.scripts.includes('script.js'), false, 'the legacy dashboard is not loaded');
	const lua = fs.readFileSync(
		path.resolve(__dirname, '../../apps/ergoptia/src/macos/metrics/ui/metrics_apps/init.lua'),
		'utf8'
	);
	const query =
		/return submit_javascript\(generation, webview, "(typeof window\.[A-Za-z_$][A-Za-z0-9_$]*)"/.exec(
			lua
		);
	assert.ok(query, 'readiness is extracted from the actual native controller');
	assert.ok(
		lua.includes('if kind == "function" then'),
		'the native controller requires a function'
	);
	assert.equal(vm.runInContext(query[1], f.context), 'function');
	assert.equal(typeof f.context.publishMetricsAppsCategories, 'function');
	const manifest = {
		'2026-10-01': { Editor: { app_time_ms: 60000, chars: 10, category: 'Productivity' } }
	};
	assert.equal(f.context.publishMetricsAppsData(manifest, {}, {}, revision(1, 1)), true);
	const body = f.elements.get('apps-tbody');
	assert.equal(body.children.length, 1, 'the actual renderer paints the accepted application');
	assert.match(body.children[0].children[0].innerHTML, /Editor/);
	assert.equal(body.children[0].children[2].textContent, '1\u00A0min');
	assert.equal(
		f.context.publishMetricsAppsCategories({ Editor: { type: 'Productivity', score: 2 } }, 2),
		true
	);
	assert.equal(f.context.getAppCategory('Editor').score, 2);
	assert.equal(f.diagnostics.filter(({ level }) => level === 'error').length, 0);
});

test('loaded native publications invalidate projections without changing selected filters', () => {
	const f = fixture();
	const manifest = {
		'2026-10-01': { Editor: { app_time_ms: 1000, chars: 10, category: 'Utilities' } }
	};
	f.bootstrap(manifest, {}, {}, revision(1, 1));
	vm.runInContext(
		"currentPeriod='all';currentCategoryFilter=new Set([getAppCategory('Editor', 'Utilities').type]);",
		f.context
	);
	const selected = vm.runInContext('JSON.stringify([...currentCategoryFilter])', f.context);
	const first = f.context.getAggregatedData();
	f.categories({ Editor: { type: 'Utilities', score: 1 } }, 2);
	const edited = f.context.getAggregatedData();
	assert.notStrictEqual(edited, first);
	assert.equal(edited.rich.prod_split.positive_ms, 1000);
	assert.equal(f.context.getAppCategory('Editor').score, 1);
	assert.equal(vm.runInContext('JSON.stringify([...currentCategoryFilter])', f.context), selected);
	f.bootstrap(
		{ '2026-10-01': { Editor: { app_time_ms: 2000, chars: 20 } } },
		{},
		{},
		revision(2, 1)
	);
	const updated = f.context.getAggregatedData();
	assert.notStrictEqual(updated, edited);
	assert.equal(updated.apps.Editor.chars, 20);
	assert.equal(f.context.getAppCategory('Editor').score, 1);
});

for (const host of ['windows', 'linux']) {
	test(`actual ${host} HTML transport retains untagged replacement behavior`, () => {
		const f = loadMetricsAppsPage(host);
		const first = { '2026-10-01': { Editor: { app_time_ms: 60000, chars: 10 } } };
		const second = { '2026-10-01': { Browser: { app_time_ms: 120000, chars: 20 } } };
		const send = (manifest, categories) => {
			const payload = { metrics_manifest: manifest, user_categories: categories, app_icons: {} };
			if (host === 'windows') {
				const listener = f.messageListeners.find(({ name }) => name === 'message');
				assert.ok(listener, 'actual inline WebView2 message handler is installed');
				listener.callback({ data: { type: 'prefetch', blob: payload } });
			} else {
				assert.equal(typeof f.context.__hostBridgeResponse, 'function');
				f.context.__hostBridgeResponse(
					'metrics_apps_bridge',
					false,
					encodeURIComponent(JSON.stringify(payload))
				);
			}
		};
		send(first, { Editor: { type: 'Productivity', score: 1 } });
		send(second, { Browser: { type: 'Utilities', score: 2 } });
		assert.equal(f.context.getAppCategory('Browser').score, 2);
		assert.equal(
			f.elements
				.get('apps-tbody')
				.children.some((row) => /Browser/.test(row.children[0].innerHTML)),
			true
		);
		assert.equal(f.diagnostics.filter(({ level }) => level === 'error').length, 0);
	});
}

for (const host of ['windows', 'macos', 'linux']) {
	test(`${host} says the daily goal it stores, first and after a change it kept or refused`, () => {
		const f = loadMetricsAppsPage(host);
		f.elements.set('kpi-goal-value', f.context.document.createElement('div'));
		const shown = () => f.elements.get('kpi-goal-value').textContent;
		const manifest = { '2026-10-01': { Editor: { app_time_ms: 60000, chars: 10 } } };
		const payload = { metrics_manifest: manifest };
		const hear = (data) => f.messageListeners[0].callback({ data });
		const say = {
			windows: (minutes) => hear({ type: 'goal', minutes }),
			macos: (minutes) => f.context.takeDailyGoal(minutes),
			linux: (minutes) =>
				f.context.__hostBridgeResponse(
					'metrics_apps_bridge',
					false,
					encodeURIComponent(JSON.stringify({ ...payload, goal_minutes: minutes }))
				)
		}[host];
		if (host === 'windows') hear({ type: 'prefetch', blob: payload });
		if (host === 'macos')
			f.context.publishMetricsAppsData(
				manifest,
				{},
				{},
				{
					manifest_revision: 1,
					categories_revision: 1,
					goal_minutes: 90
				}
			);
		else say(90);
		const heard = [shown(), ...[45, undefined].map((minutes) => (say(minutes), shown()))];
		assert.deepEqual(heard, ['90\u00A0min', '45\u00A0min', '45\u00A0min']);
	});
}

test('defensive order control exposes native publishers only after the final external script', () => {
	const phases = [];
	const page = loadMetricsAppsPage('macos', (name, context) => {
		phases.push({
			name,
			data: typeof context.publishMetricsAppsData,
			categories: typeof context.publishMetricsAppsCategories,
			ownsData: Object.prototype.hasOwnProperty.call(context, 'publishMetricsAppsData'),
			ownsCategories: Object.prototype.hasOwnProperty.call(context, 'publishMetricsAppsCategories'),
			privateStateExposed: Object.prototype.hasOwnProperty.call(context, 'metricsAppsPublications'),
			dependencies: [
				context.initDashboard,
				context.renderDashboard,
				context.renderHourWeekdayHeatmap,
				context.openAppDrilldown
			].every((value) => typeof value === 'function')
		});
	});
	const external = phases.filter(({ name }) => name !== '#inline');
	// a11y_prefs.js leads the head (the reading preferences apply before the first
	// paint) and page_locale.js sets the root language and direction.
	assert.equal(external.length, 28);
	assert.equal(external[external.length - 1].name, 'modal.js');
	for (const phase of external.slice(0, -1)) {
		assert.equal(
			phase.ownsData,
			false,
			`data readiness must not precede dependencies: ${phase.name}`
		);
		assert.equal(
			phase.ownsCategories,
			false,
			`category readiness must not precede dependencies: ${phase.name}`
		);
	}
	for (const phase of phases) assert.equal(phase.privateStateExposed, false);
	for (const phase of phases.slice(phases.findIndex(({ name }) => name === 'modal.js'))) {
		assert.equal(phase.data, 'function');
		assert.equal(phase.categories, 'function');
		assert.equal(phase.dependencies, true);
	}
	assert.equal(page.scripts.includes('script.js'), false);
});

/**
 * The body's computed style as a browser resolves theme.css for one reading,
 * at a 16px body: theme.css is the one source of the reading values.
 */
function readingStyle(font, spacing) {
	const css = fs.readFileSync(
		path.resolve(__dirname, '../../apps/ergoptia/src/common/ui/theme.css'),
		'utf8'
	);
	const rule = (attribute, value) => {
		const match = new RegExp(
			`:root\\[data-a11y-${attribute}='${value}'\\] :is\\(body, body \\*\\) \\{([^}]*)\\}`
		).exec(css);
		assert.ok(match, `theme.css styles data-a11y-${attribute}='${value}'`);
		return (name) => new RegExp(`${name}:\\s*([^;]+?)\\s*!important`).exec(match[1])[1];
	};
	const size = 16;
	const style = {
		fontFamily: 'system-ui, sans-serif',
		fontSize: `${size}px`,
		lineHeight: 'normal',
		letterSpacing: 'normal',
		wordSpacing: '0px'
	};
	if (font) style.fontFamily = rule('font', font)('font-family');
	if (spacing) {
		const wide = rule('spacing', spacing);
		style.lineHeight = `${parseFloat(wide('line-height')) * size}px`;
		style.letterSpacing = `${parseFloat(wide('letter-spacing')) * size}px`;
		style.wordSpacing = `${parseFloat(wide('word-spacing')) * size}px`;
	}
	return style;
}

/**
 * Loads the typing page, the window that still draws on a canvas, and runs the
 * work its chart values wait for the parsed page to do.
 */
function chartReadingPage(style) {
	const page = loadMetricsTypingPage('macos');
	assert.ok(
		page.scripts.includes('../metrics_chart_values.js'),
		'the typing dashboard loads metrics_chart_values.js'
	);
	const context = page.context;
	context.getComputedStyle = (node) => {
		assert.equal(node, context.document.body, 'the chart text reads the page body');
		return style;
	};
	const reading = page.listeners.filter(({ callback }) => callback?.name === 'applyReading');
	assert.equal(reading.length, 1, 'the reading waits for the page body');
	reading[0].callback();
	const plugin = context.Chart.registry.plugins.get('ergoptiChartReading');
	assert.ok(plugin, 'the reading plugin is registered with Chart.js');
	const spaced = (hook) => {
		const chart = { ctx: {} };
		plugin[hook](chart);
		return chart.ctx;
	};
	return { defaults: context.Chart.defaults.font, spaced };
}

test('the screen-time window draws every text in the page font', () => {
	const { html, scripts } = loadMetricsAppsPage('macos');
	assert.doesNotMatch(html, /<canvas\b/, 'a canvas would not follow the reading font by itself');
	assert.equal(scripts.includes('../vendor/chart.umd.js'), false, 'no chart library to load');
	const ui = repoPaths.abs('lab.ui');
	for (const file of ['metrics_apps/charts.js', 'activity_maps.js', 'card_charts.js'])
		assert.doesNotMatch(
			fs.readFileSync(path.join(ui, file), 'utf8'),
			/font-family|letter-spacing/,
			`${file} leaves the font to the page, where theme.css sets the reading one`
		);
});

test('loaded page draws the chart text in the reading font and spacing', () => {
	const style = readingStyle('dyslexic', 'wide');
	const page = chartReadingPage(style);
	assert.equal(page.defaults.family, style.fontFamily, 'the chart font is the reading font');
	assert.ok(Math.abs(page.defaults.lineHeight - 1.5) < 1e-9, 'the chart lines are spaced');
	for (const hook of ['beforeUpdate', 'beforeDraw']) {
		const ctx = page.spaced(hook);
		assert.ok(Math.abs(parseFloat(ctx.letterSpacing) - 0.12) < 1e-9, `${hook}: letters`);
		assert.match(ctx.letterSpacing, /em$/, `${hook}: letters follow each label's size`);
		assert.ok(Math.abs(parseFloat(ctx.wordSpacing) - 0.16) < 1e-9, `${hook}: words`);
	}
	const plain = chartReadingPage(readingStyle(null, null));
	assert.equal(plain.defaults.family, 'system-ui, sans-serif', 'the chart font is the page font');
	assert.equal(plain.defaults.lineHeight, 1.2, 'no spacing keeps the Chart.js line height');
	assert.deepEqual(
		{ ...plain.spaced('beforeDraw') },
		{ letterSpacing: '0em', wordSpacing: '0em' },
		'no spacing preference draws unspaced text'
	);
});

const only = process.argv.find((value) => value.startsWith('--only='))?.slice(7);
const indexArg = process.argv.find((value) => value.startsWith('--case-index='));
const caseIndex = indexArg === undefined ? null : Number(indexArg.slice(13));
assert.ok(
	caseIndex === null || (Number.isSafeInteger(caseIndex) && caseIndex >= 0),
	'valid case index'
);
const selected = cases.filter(
	({ name }, index) =>
		(only === undefined || name === only) && (caseIndex === null || index === caseIndex)
);
assert.ok(selected.length > 0, 'the selected test must exist');
if (process.argv.includes('--reverse')) selected.reverse();
for (const entry of selected) run(entry);

console.log(`metrics publication ordering: ${passed} passed, ${failed} failed`);
process.exitCode = failed ? 1 : 0;
