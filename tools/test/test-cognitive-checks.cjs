// tools/test/test-cognitive-checks.cjs

/**
 * ==============================================================================
 * MODULE: Cognitive Checks Contract
 * DESCRIPTION:
 * Proves, without a browser, that each judge of tools/test/lib/cognitive-checks.cjs
 * fails on the problem it is written for and passes its correct counterpart:
 * a navigation link moved or renamed between two pages (WCAG 3.2.3, 3.2.4),
 * a form control without a visible label or whose name drops it (3.3.2,
 * 2.5.3), a meta refresh and a notice hidden by a timer (2.2.1, 2.2.3,
 * 2.2.4), and a timer that hides something in the page scripts. Then runs
 * the static timer scan over the shared UI's page scripts: every timer that
 * hides, closes, removes or empties something has a reviewed allowlist entry
 * saying why it is not a time limit, and no entry outlives its timer. The
 * browser gates run the collectors and count the judges' problems.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const path = require('node:path');
const repoPaths = require('../lib/repo-paths.cjs');
const cognitive = require('./lib/cognitive-checks.cjs');

const ROOT = path.resolve(__dirname, '..', '..');

/**
 * The timers of the shared UI that hide or change something on a delay and
 * are not a WCAG time limit, each reviewed by hand: its file, a piece of its
 * call text and the reason. A new hiding timer fails until it is reviewed.
 */
const REVIEWED_TIMERS = Object.freeze([
	{
		file: repoPaths.rel('lab.ui', 'layout_analysis/analysis_panel.js'),
		match: 'run().finally(',
		reason:
			'A debounce: the panel recomputes once the reader stops changing a setting, and ' +
			'the boxes it removes are the previous result redrawn, not a notice timed out.'
	},
	{
		file: repoPaths.rel('lab.ui', 'layout_optimizer/optimizer_page.js'),
		match: 'useText(event.target.value)',
		reason:
			'A debounce: the text is read once the reader stops typing it, and its status line ' +
			'then says what the text now is; the message it replaces was about the older text.'
	}
]);

/** Repeated navigation: same order and names pass, a moved or renamed link fails. */
function checkNavigation() {
	const page = (route, links, lang = 'fr') => ({
		route,
		regions: { header: { lang, links: links.map(([href, name]) => ({ href, name })) } }
	});
	const home = [
		['/', 'Accueil'],
		['/ergopti', 'Ergopti'],
		['/ergoptia', 'Ergopti+']
	];
	assert.deepEqual(
		cognitive.navigationProblems([page('/', home), page('/ergopti', home)]),
		[],
		'The same links in the same order pass'
	);
	// A link only one page holds (its other language's address) is free.
	assert.deepEqual(
		cognitive.navigationProblems([
			page('/', home),
			page('/ergopti', [...home.slice(0, 2), ['/en/ergopti', 'EN'], home[2]])
		]),
		[],
		'An extra link of one page does not move the shared ones'
	);
	const moved = cognitive.navigationProblems([
		page('/', home),
		page('/ergopti', [home[1], home[0], home[2]])
	]);
	assert.equal(moved.length, 1, 'A moved link is refused (3.2.3)');
	assert.match(moved[0].problem, /another order/);
	const renamed = cognitive.navigationProblems([
		page('/', home),
		page('/ergopti', [home[0], ['/ergopti', 'La disposition'], home[2]])
	]);
	assert.equal(renamed.length, 1, 'A renamed link is refused (3.2.4)');
	assert.match(renamed[0].problem, /named « La disposition »/);
	// The settings dialog follows the visitor's Ergopti+ pages language inside
	// the French header: its link translated there is the same identification.
	const statement = (name, lang) => ({
		route: '/',
		regions: {
			header: {
				lang: 'fr',
				links: [...home, ['/accessibility', name]].map(([href, label]) => ({
					href,
					name: label,
					lang: href === '/accessibility' ? lang : 'fr'
				}))
			}
		}
	});
	assert.deepEqual(
		cognitive.navigationProblems([
			statement('Déclaration d’accessibilité', 'fr'),
			{ ...statement('Accessibility statement', 'en'), route: '/ergoptia' }
		]),
		[],
		'A link written in another language on one page is not renamed'
	);
	assert.equal(
		cognitive.navigationProblems([
			statement('Déclaration d’accessibilité', 'fr'),
			{ ...statement('Déclaration', 'fr'), route: '/ergoptia' }
		]).length,
		1,
		'A link renamed in the same language is still refused'
	);
	assert.deepEqual(
		cognitive.navigationProblems([page('/', home), { route: '/lab', regions: { header: null } }]),
		[],
		'A page may leave a repeated region out (3.2.3 asks for its order where it is repeated)'
	);
	// Each language is compared with its own first page.
	assert.deepEqual(
		cognitive.navigationProblems([
			page('/', home),
			page(
				'/en',
				[
					['/en', 'Home'],
					['/en/ergopti', 'Ergopti']
				],
				'en'
			),
			page(
				'/en/ergopti',
				[
					['/en', 'Home'],
					['/en/ergopti', 'Ergopti']
				],
				'en'
			)
		]),
		[],
		'Two languages are not compared with each other'
	);
}

/** Visible labels: owned or adjacent text in the name passes; none, or a name without it, fails. */
function checkLabels() {
	const row = (name, labels) => ({ control: 'input#x', name, labels });
	const pass = [
		row('Nom', [{ source: 'label', text: 'Nom :' }]),
		row('Rechercher une action', [{ source: 'labelledby', text: 'Rechercher' }]),
		row('Activer', [{ source: 'content', text: 'Activer' }]),
		row('Date de début', [{ source: 'adjacent', text: 'Date de début' }]),
		row('Sélectionner sig★', [{ source: 'adjacent', text: 'sig ★' }])
	];
	assert.deepEqual(cognitive.labelProblems(pass), [], 'Visible labels held by the name pass');
	const fail = [
		// aria-label or placeholder only: nothing on screen names the field.
		row('Rechercher', []),
		// The name drops the visible label (2.5.3).
		row('Champ 1', [{ source: 'label', text: 'Prénom' }]),
		// The text beside it is something else, and nothing else names it.
		row('Valeur', [{ source: 'adjacent', text: 'Réglages avancés' }])
	];
	const problems = cognitive.labelProblems(fail);
	assert.equal(problems.length, 3, 'Each unlabelled or misnamed control is refused');
	assert.match(problems[0], /no visible label/);
	assert.match(problems[1], /does not hold its visible label « Prénom »/);
	assert.match(problems[2], /text beside it/);
	assert.equal(cognitive.normalizeLabel('  Nom  du   fichier : * '), 'nom du fichier');
}

/** Time limits: a meta refresh and a notice a timer hid are refused. */
function checkDismissals() {
	assert.deepEqual(cognitive.dismissalProblems({ dismissed: [], refresh: [] }), []);
	const problems = cognitive.dismissalProblems({
		dismissed: [{ notice: 'output#save-toast « Enregistré »', delayMs: 1400, kind: 'setTimeout' }],
		refresh: ['5; url=/']
	});
	assert.equal(problems.length, 2, 'A refresh and a timed dismissal are both refused');
	assert.match(problems[0], /meta refresh/);
	assert.match(problems[1], /hidden by a setTimeout of 1400 ms/);
	assert.ok(cognitive.MIN_TIMED_MS >= 1000, 'A deferral to the next task is not a time limit');
	for (const selector of ['[role="alert"]', '[role="status"]', 'dialog', '[class*="toast"]'])
		assert.ok(cognitive.NOTICE_SELECTOR.includes(selector), 'Watched: ' + selector);
}

/** The static scan finds a hiding timer, inline or named, and leaves the others. */
function checkTimerScan() {
	const source = [
		"setTimeout(() => toast.classList.remove('show'), 3000);",
		'setTimeout(() => field.focus(), 80);',
		'window.setTimeout(closeNotice, 5000);',
		'function closeNotice() {',
		'\tnotice.hidden = true;',
		'}',
		'setInterval(tick, 1000);',
		'function tick() {',
		'\tclock.textContent = now();',
		'}',
		'setTimeout(() => closeNotice(), 5000);',
		'setTimeout(async () => void closeNotice().then(tick), 5000);',
		'setTimeout(() => tick(), 5000);'
	].join('\n');
	const timers = cognitive.dismissingTimers(source, 'a.js');
	assert.deepEqual(
		timers.map((timer) => timer.line),
		[1, 3, 11, 12],
		'The inline, the named and the called hiding timers are found, the focus and clock ones are not'
	);
	const judged = cognitive.timerProblems(timers, [
		{ file: 'a.js', match: 'closeNotice', reason: 'reviewed' },
		{ file: 'a.js', match: 'goneTimer', reason: 'reviewed' }
	]);
	assert.equal(judged.unreviewed.length, 1, 'An unreviewed hiding timer is refused');
	assert.match(judged.unreviewed[0], /^a\.js:1 /);
	assert.equal(judged.stale.length, 1, 'An entry that matches no timer is refused');
}

/** The shared UI's hiding timers are all reviewed, and every review still applies. */
function checkSharedUi() {
	const scripts = cognitive.sharedUiScripts(ROOT);
	assert.ok(scripts.length > 50, 'The shared UI page scripts are read: ' + scripts.length);
	for (const entry of REVIEWED_TIMERS)
		assert.ok(entry.reason.length > 60, 'Reviewed timer explained: ' + entry.match);
	const timers = scripts.flatMap((script) =>
		cognitive.dismissingTimers(script.source, script.file)
	);
	const { unreviewed, stale } = cognitive.timerProblems(timers, REVIEWED_TIMERS);
	assert.deepEqual(
		unreviewed,
		[],
		'A timer hides or closes something in the shared UI: keep it until the reader acts, ' +
			'or review it in REVIEWED_TIMERS (WCAG 2.2.1, 2.2.3, 2.2.4)'
	);
	assert.deepEqual(stale, [], 'A reviewed timer is gone: remove its entry');
}

checkNavigation();
checkLabels();
checkDismissals();
checkTimerScan();
checkSharedUi();
console.log(
	'ok - cognitive checks: navigation order and names, visible labels and label in name, ' +
		'meta refresh and timed dismissals, and the reviewed timers of the shared UI'
);
