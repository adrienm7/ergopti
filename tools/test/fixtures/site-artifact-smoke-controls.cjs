// tools/test/fixtures/site-artifact-smoke-controls.cjs

/** Portable resolver and recorded browser controls; these do not qualify a real site or browser. */
'use strict';

const assert = require('node:assert/strict');
const path = require('node:path');
const smoke = require('../browser/site-artifact-smoke.playwright.cjs');

/** Run the actual pure helpers and assertion body with finite recording ports only. */
async function run() {
	let checks = 0;
	const check = async (name, body) => {
		await body();
		checks += 1;
		console.log('[OK] site-artifact-smoke portable: ' + name);
	};
	await check('root and dev have distinct mounted URLs', () => {
		assert.equal(smoke.requestPath('/', ''), '/');
		assert.equal(smoke.requestPath('/dev/', '/dev'), '/');
		assert.equal(smoke.requestPath('/dev/utilisation?x=1', '/dev'), '/utilisation');
		assert.throws(() => smoke.requestPath('/utilisation', '/dev'), /outside artifact mount/);
		assert.throws(() => smoke.requestPath('/developer/', '/dev'), /outside artifact mount/);
	});
	await check('raw traversal and encoded path ambiguity refuse', () => {
		for (const raw of [
			'/../index.html',
			'/a/./b',
			'/%2e%2e/index.html',
			'/%2Findex.html',
			'/a%5cb',
			'//host/path',
			'/a//b',
			'/a\\b',
			'/%00',
			'/bad%xx'
		])
			assert.throws(() => smoke.requestPath(raw, ''));
	});
	const root = path.resolve('owned-site-port');
	const files = (entries) => ({
		lstatSync(file) {
			const type = entries[path.relative(root, file).split(path.sep).join('/')];
			if (!type) throw Object.assign(new Error('missing recorded file'), { code: 'ENOENT' });
			return {
				isDirectory: () => type === 'directory',
				isFile: () => type === 'file',
				isSymbolicLink: () => type === 'link'
			};
		}
	});
	await check('real layout selects one HTML file and declared resource MIME', () => {
		const port = files({
			'': 'directory',
			'index.html': 'file',
			'utilisation.html': 'file',
			_app: 'directory',
			'_app/start.js': 'file'
		});
		assert.deepEqual(smoke.resolveRequest(root, '/dev', '/dev/', port), {
			file: path.join(root, 'index.html'),
			mime: 'text/html; charset=utf-8'
		});
		assert.equal(
			smoke.resolveRequest(root, '', '/utilisation', port).file,
			path.join(root, 'utilisation.html')
		);
		assert.equal(
			smoke.resolveRequest(root, '', '/_app/start.js', port).mime,
			'text/javascript; charset=utf-8'
		);
	});
	await check('missing hotstrings and ambiguous generated HTML refuse', () => {
		const port = files({
			'': 'directory',
			'index.html': 'file',
			'utilisation.html': 'file',
			utilisation: 'directory',
			'utilisation/index.html': 'file'
		});
		assert.throws(() => smoke.resolveRequest(root, '', '/utilisation', port), /ambiguous/);
		for (const name of ['magic', 'magickey'])
			assert.throws(
				() => smoke.resolveRequest(root, '', '/hotstrings/' + name + '.toml', port),
				/Missing/
			);
		assert.throws(
			() => smoke.resolveRequest(root, '/dev', '/hotstrings/magickey.toml', port),
			/outside/
		);
	});
	await check('symlink root/file/parent and unknown MIME refuse', () => {
		for (const [url, entries] of [
			['/', { '': 'link' }],
			['/', { '': 'directory', 'index.html': 'link' }],
			['/assets/start.js', { '': 'directory', assets: 'link' }],
			['/unknown.bin', { '': 'directory', 'unknown.bin': 'file' }]
		])
			assert.throws(() => smoke.resolveRequest(root, '', url, files(entries)));
	});
	await check('only the four declared inert GitHub API routes exist', () => {
		const repo = 'https://api.github.com/repos/adrienm7/ergopti';
		assert.equal(smoke.githubFixture(repo).stargazers_count, 123);
		assert.equal(smoke.githubFixture(repo + '/releases/latest').prerelease, false);
		assert.equal(smoke.githubFixture(repo + '/releases?per_page=100&page=1')[0].prerelease, true);
		const changelog = smoke.githubFixture(repo + '/releases?per_page=20');
		assert.ok(
			Array.isArray(changelog),
			'the authored changelog releases endpoint has an inert fixture'
		);
		assert.deepEqual(
			changelog.map((release) => release.prerelease),
			[false, true],
			'the actual embedded changelog receives both channels'
		);
		assert.notEqual(
			changelog[0].tag_name,
			changelog[1].tag_name,
			'release identities stay distinct'
		);
		for (const url of [
			repo + '/releases?per_page=100&page=2',
			repo + '/releases?per_page=21',
			repo + '/releases?per_page=20&page=1',
			'https://foreign.invalid/',
			'http://127.0.0.1/hotstrings/magickey.toml'
		])
			assert.equal(smoke.githubFixture(url), null);
	});
	function pagePort({
		unhydrated = false,
		http = false,
		invisible = false,
		foreignNavigation = false,
		reload = false,
		wrongDownload = false,
		missingDownload = false,
		emulationState = 'ready',
		emulationDisabled = false,
		emulationBusy = 'false',
		readinessGate = Promise.resolve()
	} = {}) {
		let visible = false,
			url,
			navigationWait,
			navigationTarget,
			navigated = false;
		const routes = [],
			clicks = [],
			heads = [];
		let disposed = 0;
		const readinessWaits = [];
		let entered;
		const readinessEntered = new Promise((resolve) => {
			entered = resolve;
		});
		return {
			routes,
			clicks,
			heads,
			readinessWaits,
			readinessEntered,
			get disposed() {
				return disposed;
			},
			url: () => url,
			// The fake page embeds no frame: settleFrames has nothing to wait for,
			// and the emulator's frame answers as the page itself.
			mainFrame: () => null,
			frames: () => [],
			frameLocator(selector) {
				assert.equal(selector, smoke.EMULATION_FRAME);
				return { locator: (inner) => this.locator(inner) };
			},
			async evaluate() {
				return reload && navigated ? 18 : 17;
			},
			waitForURL(target) {
				navigationTarget = target;
				return new Promise((resolve) => {
					navigationWait = resolve;
				});
			},
			request: {
				async head(target) {
					heads.push(target);
					return {
						ok: () => !missingDownload,
						async dispose() {
							disposed += 1;
						}
					};
				}
			},
			async goto(target) {
				routes.push(target);
				url = target;
				visible = false;
				return { ok: () => !http };
			},
			locator(selector) {
				return {
					first() {
						return this;
					},
					async isVisible() {
						return visible;
					},
					async click() {
						clicks.push(selector);
						if (selector === smoke.NAVIGATION_LINK) {
							url = navigationTarget;
							navigated = true;
							navigationWait();
						} else if (!unhydrated) visible = !visible;
					},
					async getAttribute(name) {
						if (selector === '#input-text') {
							assert.ok(['data-emulation-state', 'aria-busy'].includes(name));
							return name === 'data-emulation-state' ? emulationState : emulationBusy;
						}
						if (selector === smoke.NAVIGATION_LINK)
							return foreignNavigation ? '/foreign' : '../lab/essayer?layout=ergopti';
						if (wrongDownload) return '#';
						// Release binaries are absolute; local documents render relative
						// to the two-level installation page, as SvelteKit writes them.
						const exact = selector.match(/href="([^"]+)"/);
						return exact ? exact[1] : '..' + selector.match(/href\$="([^"]+)"/)[1];
					},
					async isEnabled() {
						assert.equal(selector, '#input-text');
						return !emulationDisabled;
					},
					async waitFor({ state }) {
						if (selector.startsWith('#input-text[')) {
							assert.equal(
								selector,
								'#input-text[data-emulation-state="ready"]:not(:disabled)[aria-busy="false"]'
							);
							assert.equal(state, 'visible');
							readinessWaits.push(url);
							entered();
							await readinessGate;
							assert.equal(emulationState, 'ready', 'Emulation is not ready');
							assert.equal(emulationDisabled, false, 'Emulation is disabled');
							assert.equal(emulationBusy, 'false', 'Emulation is busy');
							return;
						}
						if (selector === '#clavier-ref') assert.equal(visible, state === 'visible');
						else assert.equal(invisible, false);
					}
				};
			}
		};
	}
	await check(
		'actual browser assertion body visits all authored routes and toggles twice',
		async () => {
			const page = pagePort();
			await smoke.exercisePage(page, 'http://127.0.0.1:12345', '/dev', { local: [], page: [] });
			assert.deepEqual(
				page.routes,
				smoke.SITE_ROUTES.map((route) => 'http://127.0.0.1:12345/dev' + route)
			);
			assert.equal(
				page.clicks.length,
				smoke.SITE_ROUTES.filter(smoke.isLayoutRoute).length * 2 + 1,
				'the reference keyboard toggles twice on each layout page, plus one navigation'
			);
		}
	);
	await check('client navigation retains the target prefix and document identity', async () => {
		for (const base of ['', '/dev']) {
			const page = pagePort();
			await page.goto('http://127.0.0.1:1' + base + smoke.NAVIGATION_FROM);
			await smoke.exerciseNavigation(page, 'http://127.0.0.1:1', base);
			assert.equal(page.url(), 'http://127.0.0.1:1' + base + smoke.EMULATION_TARGET);
		}
		for (const options of [{ foreignNavigation: true }, { reload: true }]) {
			const page = pagePort(options);
			await page.goto('http://127.0.0.1:1/dev' + smoke.NAVIGATION_FROM);
			await assert.rejects(() => smoke.exerciseNavigation(page, 'http://127.0.0.1:1', '/dev'));
		}
	});
	await check(
		'emulation readiness precedes hard navigation and refuses incomplete owners',
		async () => {
			for (const base of ['', '/dev']) {
				let release;
				const readinessGate = new Promise((resolve) => {
					release = resolve;
				});
				const page = pagePort({ readinessGate });
				let completed = false;
				const visit = smoke
					.exercisePage(page, 'http://127.0.0.1:1', base, { local: [], page: [] })
					.then(() => {
						completed = true;
					});
				await Promise.race([
					page.readinessEntered,
					visit.then(() => {
						throw new Error('Readiness was bypassed before document retirement');
					})
				]);
				assert.equal(completed, false);
				const beforeNavigation = smoke.SITE_ROUTES.slice(
					0,
					smoke.SITE_ROUTES.indexOf(smoke.NAVIGATION_FROM) + 1
				);
				assert.deepEqual(
					page.routes,
					beforeNavigation.map((route) => 'http://127.0.0.1:1' + base + route)
				);
				release();
				await visit;
				assert.equal(
					page.readinessWaits.length,
					2,
					'SPA and direct utilisation both await readiness'
				);
				assert.equal(completed, true);
			}
			for (const options of [
				{ emulationState: 'loading' },
				{ emulationState: 'error' },
				{ emulationState: null },
				{ emulationDisabled: true },
				{ emulationBusy: 'true' }
			]) {
				const page = pagePort(options);
				await page.goto('http://127.0.0.1:1' + smoke.NAVIGATION_FROM);
				await assert.rejects(
					() => smoke.exerciseNavigation(page, 'http://127.0.0.1:1', ''),
					/Emulation/
				);
			}
		}
	);
	await check('rendered fixture downloads and local HEAD refusals remain distinct', async () => {
		for (const base of ['', '/dev']) {
			const page = pagePort();
			await page.goto('http://127.0.0.1:1' + base + smoke.LAYOUT_DOWNLOADS_ROUTE);
			await smoke.exerciseDownloads(page, 'http://127.0.0.1:1', base, smoke.LAYOUT_DOWNLOADS_ROUTE);
			assert.equal(page.heads.length, 2);
			assert.equal(page.disposed, 2);
			assert.ok(
				page.heads.every((url) => url.startsWith('http://127.0.0.1:1' + base + '/documents/'))
			);
			await smoke.exerciseDownloads(page, 'http://127.0.0.1:1', base, smoke.PLUS_DOWNLOADS_ROUTE);
			assert.equal(page.heads.length, 2, 'remote binaries are never fetched');
		}
		for (const options of [{ wrongDownload: true }, { missingDownload: true }]) {
			const page = pagePort(options);
			await page.goto('http://127.0.0.1:1' + smoke.LAYOUT_DOWNLOADS_ROUTE);
			await assert.rejects(() =>
				smoke.exerciseDownloads(page, 'http://127.0.0.1:1', '', smoke.LAYOUT_DOWNLOADS_ROUTE)
			);
			assert.equal(page.disposed, options.missingDownload ? 1 : 0);
		}
	});
	await check('unhydrated/absent UI, HTTP, page and resource errors cannot qualify', async () => {
		for (const options of [{ unhydrated: true }, { http: true }, { invisible: true }])
			await assert.rejects(() =>
				smoke.exercisePage(pagePort(options), 'http://127.0.0.1:1', '', { local: [], page: [] })
			);
		await assert.rejects(
			() =>
				smoke.exercisePage(pagePort(), 'http://127.0.0.1:1', '', {
					local: ['missing magic.toml'],
					page: []
				}),
			/Local resource/
		);
		await assert.rejects(
			() =>
				smoke.exercisePage(pagePort(), 'http://127.0.0.1:1', '', {
					local: [],
					page: ['hydration error']
				}),
			/Browser failures/
		);
	});
	await check('embedded frames finish loading before the page is left', async () => {
		const waited = [];
		const frame = (name, url = 'http://127.0.0.1:1/' + name) => ({
			url: () => url,
			async waitForLoadState(state) {
				waited.push([name, state]);
			}
		});
		const main = frame('main');
		await smoke.settleFrames({
			mainFrame: () => main,
			frames: () => [
				main,
				frame('changelog'),
				frame('lazy-unstarted', ''),
				frame('blank', 'about:blank'),
				frame('hotstring_editor')
			]
		});
		assert.deepEqual(waited, [
			['changelog', 'load'],
			['hotstring_editor', 'load']
		]);
		const sentinel = new Error('frame never loaded');
		await assert.rejects(
			() =>
				smoke.settleFrames({
					mainFrame: () => main,
					frames: () => [
						main,
						{
							url: () => 'http://127.0.0.1:1/stalled',
							async waitForLoadState() {
								throw sentinel;
							}
						}
					]
				}),
			(error) => error === sentinel
		);
	});
	await check('local requests settle before the page is left', async () => {
		const request = {
			url: () => 'http://127.0.0.1:1/ergopti_plus/_shared/ui/markdown.js',
			frame: () => ({ page: () => ({ isClosed: () => false }) })
		};
		const inflight = new Set([request]);
		let settled = false;
		const settle = smoke.settleNetwork(inflight, { quietMs: 40, timeoutMs: 2000 }).then(() => {
			settled = true;
		});
		await new Promise((resolve) => setTimeout(resolve, 150));
		assert.equal(settled, false, 'a request in flight holds the page');
		inflight.delete(request);
		await settle;
		assert.equal(settled, true);
		await assert.rejects(
			() => smoke.settleNetwork(new Set([request]), { quietMs: 40, timeoutMs: 120 }),
			/never settled: .*markdown\.js/
		);
	});
	await check('a request its closed page cut off does not hold the next page', async () => {
		// Playwright reports no requestfinished or requestfailed for it.
		const page = { closed: false, isClosed: () => page.closed };
		const cutOff = {
			url: () => 'http://127.0.0.1:1/dev/img/logo/logo.svg',
			frame: () => ({ page: () => page })
		};
		await assert.rejects(
			() => smoke.settleNetwork(new Set([cutOff]), { quietMs: 40, timeoutMs: 120 }),
			/never settled: .*logo\.svg/,
			'an open page still holds its request'
		);
		page.closed = true;
		const inflight = new Set([cutOff]);
		await smoke.settleNetwork(inflight, { quietMs: 40, timeoutMs: 2000 });
		assert.equal(inflight.size, 0, 'the closed page request left the set');
	});
	await check('owned browser retirement runs on success and assertion failure', async () => {
		for (const failure of [false, true]) {
			let closed = 0;
			const sentinel = new Error('controlled assertion failure');
			const engine = {
				async launch() {
					return {
						async close() {
							closed += 1;
						}
					};
				}
			};
			const invoke = () =>
				smoke.withBrowser(engine, async () => {
					if (failure) throw sentinel;
					return 7;
				});
			if (failure) await assert.rejects(invoke, (error) => error === sentinel);
			else assert.equal(await invoke(), 7);
			assert.equal(closed, 1);
		}
	});
	await check(
		'actual CLI orders both verifications and publishes exclusively after completion',
		async () => {
			const fs = require('node:fs');
			const acorn = require('acorn');
			const source = fs.readFileSync(
				path.join(__dirname, '../browser/site-artifact-smoke.playwright.cjs'),
				'utf8'
			);
			const ast = acorn.parse(source, { ecmaVersion: 'latest' });
			const functions = ast.body.filter(
				(node) => node.type === 'FunctionDeclaration' && node.id.name === 'main'
			);
			assert.equal(functions.length, 1, 'actual CLI entry must be unique');
			const body = source.slice(functions[0].start, functions[0].end);
			for (const fault of [null, 'verify-before', 'browser', 'verify-after', 'record', 'write']) {
				const events = [],
					writes = [];
				const sentinel = new Error('controlled CLI failure');
				const context = { base_path: '/dev' },
					build = {},
					browsers = [];
				let verifications = 0;
				const mark = (stage) => {
					events.push(stage);
					if (fault === stage) throw sentinel;
				};
				const filePort = {
					realpathSync: (value) => value,
					writeFileSync(file, text, options) {
						assert.deepEqual(options, { flag: 'wx' });
						mark('write');
						writes.push({ file, text });
					}
				};
				const artifactPort = {
					ciContext() {
						mark('context');
						return context;
					},
					readReceipt() {
						mark('build');
						return build;
					},
					fileHash() {
						mark('cname');
						return { content: Buffer.from('ergopti.fr\n') };
					},
					verify(site, received, receiving) {
						assert.equal(received, build);
						assert.equal(receiving, context);
						mark(++verifications === 1 ? 'verify-before' : 'verify-after');
					},
					recordTestbuild(received, receiving, observed) {
						assert.equal(received, build);
						assert.equal(receiving, context);
						assert.equal(observed, browsers);
						mark('record');
						return 'recorded proof';
					},
					canonical: (value) => value
				};
				const entry = new Function(
					'assert',
					'path',
					'fs',
					'artifact',
					'runBrowsers',
					'require',
					'console',
					'process',
					body + '\nreturn main;'
				)(
					assert,
					path,
					filePort,
					artifactPort,
					async () => {
						mark('browser');
						return browsers;
					},
					(name) => {
						assert.equal(name, 'playwright');
						return {};
					},
					{ log() {} },
					{ env: {}, cwd: () => path.resolve('owned-source') }
				);
				const args = ['owned/site', 'owned/build.json', 'owned/testbuild.json'];
				if (fault) {
					await assert.rejects(
						() => entry(args),
						(error) => error === sentinel
					);
					assert.equal(writes.length, 0, 'no proof after failed observation');
				} else {
					await entry(args);
					assert.deepEqual(events, [
						'context',
						'build',
						'cname',
						'verify-before',
						'browser',
						'verify-after',
						'record',
						'write'
					]);
					assert.deepEqual(writes, [{ file: path.resolve(args[2]), text: 'recorded proof' }]);
				}
			}
		}
	);
	await check('encoded filename spaces serve actual owned bytes in GET and HEAD', () => {
		const fs = require('node:fs'),
			os = require('node:os');
		const root = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-site-smoke-space-'));
		const bytes = Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x00, 0xff]);
		try {
			fs.writeFileSync(path.join(root, 'image name.png'), bytes, { flag: 'wx' });
			for (const base of ['', '/dev']) {
				assert.equal(
					smoke.resolveRequest(root, base, base + '/image%20name.png').file,
					path.join(root, 'image name.png')
				);
				for (const method of ['GET', 'HEAD']) {
					const errors = [],
						responses = [];
					smoke.serveRequest(
						root,
						base,
						{ method, url: base + '/image%20name.png' },
						{
							writeHead(status, headers) {
								responses.push({ status, headers });
							},
							end(body) {
								responses.push(body);
							}
						},
						errors
					);
					assert.deepEqual(errors, []);
					assert.deepEqual(responses[0], {
						status: 200,
						headers: {
							'Content-Type': 'image/png',
							'Cache-Control': 'no-store'
						}
					});
					assert.deepEqual(responses[1], method === 'GET' ? bytes : undefined);
				}
			}
			for (const raw of [
				'/image name.png',
				'/%2e%2e/image%20name.png',
				'/image%00name.png',
				'/image%09name.png',
				'/image%1fname.png',
				'/image%7fname.png'
			])
				assert.throws(() => smoke.resolveRequest(root, '', raw));
		} finally {
			assert.equal(path.dirname(root), path.resolve(os.tmpdir()));
			assert.ok(path.basename(root).startsWith('ergopti-site-smoke-space-'));
			fs.rmSync(root, { recursive: true });
		}
	});
	await check('actual browser context admits the declared desktop Header navigation', async () => {
		const fs = require('node:fs'),
			acorn = require('acorn');
		const sourceFile = path.join(__dirname, '../browser/site-artifact-smoke.playwright.cjs');
		const source = fs.readFileSync(sourceFile, 'utf8');
		const ast = acorn.parse(source, { ecmaVersion: 'latest' });
		const owners = ast.body.filter(
			(node) => node.type === 'FunctionDeclaration' && node.id.name === 'runBrowsers'
		);
		assert.equal(owners.length, 1, 'one actual browser context owner');
		const calls = [];
		function visit(node) {
			if (!node || typeof node !== 'object') return;
			if (
				node.type === 'CallExpression' &&
				node.callee.type === 'MemberExpression' &&
				node.callee.object.name === 'browser' &&
				node.callee.property.name === 'newContext'
			)
				calls.push(node);
			for (const value of Object.values(node)) {
				if (Array.isArray(value)) value.forEach(visit);
				else if (value && typeof value === 'object') visit(value);
			}
		}
		visit(owners[0]);
		assert.equal(calls.length, 1, 'one executable newContext call');
		const execute = new Function('browser', 'return ' + source.slice(calls[0].start, calls[0].end));
		let closed = 0,
			options;
		await smoke.withBrowser(
			{
				async launch() {
					return {
						async newContext(value) {
							options = value;
							return {};
						},
						async close() {
							closed += 1;
						}
					};
				}
			},
			execute
		);
		assert.equal(closed, 1, 'actual withBrowser retires the recording context owner');
		assert.deepEqual(options, { serviceWorkers: 'block', viewport: { width: 1440, height: 900 } });
		const sourceRoot = path.resolve(path.dirname(sourceFile), '../../..');
		const header = fs.readFileSync(
			path.join(sourceRoot, 'apps/site/src/web/lib/components/Header.svelte'),
			'utf8'
		);
		assert.match(header, /@media\s*\(max-width:\s*1280px\)/);
		assert.match(
			header,
			/header \.menu-btn:not\(\[aria-expanded='true'\]\) ~ #menu\s*\{\s*height: 0;/
		);
		assert.ok(
			options.viewport.width > 1280,
			'desktop navigation stays outside the closed mobile menu'
		);
	});
	await check(
		'complete browser transport admits only exact authored external fixtures',
		async () => {
			const fs = require('node:fs');
			const { createRequire } = require('node:module');
			const sourceFile = path.join(__dirname, '../browser/site-artifact-smoke.playwright.cjs');
			const source = fs.readFileSync(sourceFile, 'utf8');
			const sourceRoot = path.resolve(path.dirname(sourceFile), '../../..');
			// The shared template, then what LegacyShell adds to the former pages.
			const html = ['app.html', 'lib/legacy-head.html']
				.map((file) => fs.readFileSync(path.join(sourceRoot, 'apps/site/src/web', file), 'utf8'))
				.join('');
			const resources = [
				[
					'https://fonts.googleapis.com/css2?family=Noto+Sans:wght@100..900&display=swap',
					'text/css',
					'/* Inert smoke fixture; live fonts are unqualified. */'
				],
				[
					'https://fonts.googleapis.com/css2?family=Noto+Sans+Symbols:wght@100..900&display=swap',
					'text/css',
					'/* Inert smoke fixture; live fonts are unqualified. */'
				],
				[
					'https://www.googletagmanager.com/gtag/js?id=G-KG5MR2RZSH',
					'text/javascript',
					'/* Inert smoke fixture; live analytics are unqualified. */'
				]
			];
			const { startTags } = require('../lib/html-scan.cjs');
			const authored = [];
			for (const element of startTags(html, ['link', 'script'])) {
				const attribute = (name) => {
					const values = [
						...element.tag.matchAll(new RegExp('\\b' + name + '\\s*=\\s*(["\'])(.*?)\\1', 'g'))
					];
					assert.ok(values.length <= 1, 'authored resource attribute must be unique');
					return values[0]?.[2];
				};
				const url =
					element.name === 'script'
						? attribute('src')
						: attribute('rel') === 'stylesheet'
							? attribute('href')
							: null;
				if (url && /^https?:\/\//.test(url)) authored.push(url);
			}
			assert.deepEqual(
				authored,
				resources.map(([url]) => url),
				'closed external script/style roster: only the former pages load any'
			);
			const unknown = [
				...resources.flatMap(([url]) => [
					url + '&extra=1',
					url.replace('https:', 'http:'),
					url.replace('.com/', '.com.foreign.invalid/'),
					url.replace('?', '/extra?'),
					url.replace('?', '?unknown=1&')
				]),
				'https://fonts.gstatic.com/foreign.woff2',
				'https://www.googletagmanager.com/gtag/js?id=G-FOREIGN',
				'https://fonts.googleapis.com/css2?family=Foreign&display=swap'
			];
			const realRequire = createRequire(sourceFile);
			for (const fault of [
				null,
				...unknown,
				'console-error',
				'page-error',
				'local-http-error',
				'local-request-failed'
			]) {
				const events = [],
					fulfilled = [],
					continued = [],
					aborted = [];
				let transport,
					injected = false;
				const origin = 'http://127.0.0.1:12345';
				const server = {
					listening: false,
					once(name) {
						assert.equal(name, 'error');
						return this;
					},
					listen(port, host, ready) {
						assert.equal(port, 0);
						assert.equal(host, '127.0.0.1');
						this.listening = true;
						events.push('server-listen');
						ready();
					},
					address() {
						return { port: 12345 };
					},
					close(done) {
						this.listening = false;
						events.push('server-close');
						done();
					}
				};
				const loaded = { exports: {} };
				const requirePort = (name) =>
					name === 'node:http'
						? {
								createServer(handler) {
									assert.equal(typeof handler, 'function');
									events.push('server-create');
									return server;
								}
							}
						: realRequire(name);
				// Compile the complete actual module, with only HTTP replaced by a finite non-listening port.
				new Function('require', 'module', 'exports', '__filename', '__dirname', source)(
					requirePort,
					loaded,
					loaded.exports,
					sourceFile,
					path.dirname(sourceFile)
				);
				const engine = {
					async launch(options) {
						assert.deepEqual(options, { headless: true });
						events.push('launch');
						return {
							async newContext(options) {
								assert.deepEqual(options, {
									serviceWorkers: 'block',
									viewport: { width: 1440, height: 900 }
								});
								return {
									async newPage() {
										const page = pagePort(),
											handlers = {};
										const goto = page.goto;
										return {
											...page,
											setDefaultTimeout(value) {
												assert.equal(value, 15000);
											},
											on(name, handler) {
												assert.equal(handlers[name], undefined);
												handlers[name] = handler;
											},
											async route(pattern, handler) {
												assert.equal(pattern, '**/*');
												transport = handler;
											},
											async goto(url) {
												assert.ok(
													transport,
													'the complete runBrowsers must register its actual transport'
												);
												const requests = [
													origin + '/dev/_app/start.js',
													...resources.map(([url]) => url)
												];
												if (fault && !injected) {
													injected = true;
													if (fault === 'console-error')
														handlers.console({
															type: () => 'error',
															text: () => 'controlled console error'
														});
													else if (fault === 'page-error')
														handlers.pageerror(new Error('controlled page error'));
													else if (fault === 'local-http-error')
														handlers.response({
															url: () => origin + '/dev/missing.json',
															status: () => 404
														});
													else if (fault === 'local-request-failed')
														handlers.requestfailed({
															url: () => origin + '/dev/missing.json',
															failure: () => ({ errorText: 'net::ERR_ABORTED' })
														});
													else requests.push(fault);
												}
												for (const request of requests)
													await transport({
														request: () => ({ url: () => request }),
														async continue() {
															continued.push(request);
														},
														async fulfill(response) {
															fulfilled.push({ url: request, response });
														},
														async abort() {
															aborted.push(request);
														}
													});
												return goto(url);
											}
										};
									},
									async close() {
										events.push('context-close');
									}
								};
							},
							async close() {
								events.push('browser-close');
							}
						};
					}
				};
				const invoke = () =>
					loaded.exports.runBrowsers('recorded-site', '/dev', { chromium: engine, webkit: engine });
				if (fault)
					await assert.rejects(invoke, (error) => {
						assert.match(error.message, /Browser failures|Local resource failures/);
						if (fault === 'local-request-failed')
							assert.match(error.message, /transport: net::ERR_ABORTED/);
						return true;
					});
				else {
					const result = await invoke();
					assert.deepEqual(
						result.map((row) => row.name),
						['chromium', 'webkit']
					);
					assert.equal(fulfilled.length, resources.length * smoke.SITE_ROUTES.length * 2);
					assert.equal(continued.length, smoke.SITE_ROUTES.length * 2);
				}
				for (const { url, response } of fulfilled) {
					const resource = resources.find(([value]) => value === url);
					assert.ok(resource, 'no foreign fixture response');
					assert.deepEqual(response, { status: 200, contentType: resource[1], body: resource[2] });
				}
				assert.ok(continued.length > 0, 'actual local route must remain live');
				assert.ok(continued.every((url) => new URL(url).origin === origin));
				assert.deepEqual(aborted, unknown.includes(fault) ? [fault] : []);
				assert.equal(events.filter((event) => event === 'context-close').length, fault ? 1 : 2);
				assert.equal(events.filter((event) => event === 'browser-close').length, fault ? 1 : 2);
				assert.equal(events.at(-1), 'server-close');
				assert.equal(server.listening, false);
			}
		}
	);

	return checks;
}

module.exports = { run };
if (require.main === module)
	run().catch((error) => {
		console.error(error);
		process.exitCode = 1;
	});
