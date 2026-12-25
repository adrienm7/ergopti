// apps/site/src/web/lib/js/siteNavigation.js

/**
 * ==============================================================================
 * MODULE: Site Navigation Map
 * DESCRIPTION:
 * Single source of the site's structure: Ergopti is the project and its three
 * products each own a section of the site. The header menu, the home page
 * cards, the local navigation of the Disposition Ergopti and Ergoptia pages
 * and the redirects of the former addresses all read this map, so a page
 * moves in one place.
 * ==============================================================================
 */

import { COMPARER_LINK_PARAMS } from './comparerLink.js';

/** The three products, in the header and home page order (maintainer, 2026-11-14). */
export const PRODUCTS = Object.freeze([
	Object.freeze({
		id: 'disposition',
		route: '/ergopti',
		menuLabel: 'Ergopti',
		name: 'Disposition Ergopti',
		icon: 'img/logo/logo.svg',
		// The « français, anglais et code » wording stays on the layout's own pages.
		summary:
			'La disposition clavier ergonomique qui rend la frappe plus fluide, plus rapide et plus confortable.'
	}),
	Object.freeze({
		id: 'ergoptia',
		route: '/ergoptia',
		menuLabel: 'Ergoptia',
		name: 'Ergoptia',
		icon: 'img/logo/logo_simple.svg',
		summary:
			'Le logiciel qui accélère la frappe : expansions de texte, touches tap-hold, raccourcis, statistiques de frappe et IA locale.'
	}),
	Object.freeze({
		id: 'lab',
		route: '/lab',
		menuLabel: 'Lab',
		name: 'Ergopti Lab',
		icon: 'img/logo/studio.svg',
		summary: 'L’éditeur pour créer, modifier et exporter sa propre disposition de clavier.'
	})
]);

/**
 * Sub-pages of the Disposition Ergopti section; the first one is the overview.
 * « Essayer » is Ergopti Lab's tab, opened on Ergopti (query, maintainer
 * 2026-11-21).
 */
export const LAYOUT_PAGES = Object.freeze([
	Object.freeze({ route: '/ergopti', label: 'Aperçu', summary: '' }),
	Object.freeze({
		route: '/ergopti/presentation',
		label: 'Présentation',
		summary: 'La disposition et ses principes : distances, SFBs, alternance, roulements, symboles.'
	}),
	Object.freeze({
		route: '/lab/essayer',
		query: 'layout=ergopti',
		label: 'Essayer',
		summary: 'Taper avec la disposition dans le navigateur, dans Ergopti Lab.'
	})
]);

/** What changed in each version of the layout. */
export const LAYOUT_VERSIONS = '/fr/learn/blog/what-changed-in-each-ergopti-version';

/** Sub-pages of the Ergoptia section (French source labels, translated by its i18n). */
export const ERGOPTIA_PAGES = Object.freeze([
	Object.freeze({ route: '/ergoptia', label: 'Aperçu', summary: '' }),
	Object.freeze({
		route: '/ergoptia/presentation',
		label: 'Présentation',
		summary: 'Pour qui, ce qu’il ajoute à la disposition Ergopti et comment il se compare.'
	}),
	Object.freeze({
		route: '/ergoptia/fonctionnalites',
		label: 'Fonctionnalités',
		summary: 'Tap-holds, raccourcis, gestes trackpad et métriques de frappe.'
	}),
	Object.freeze({
		route: '/ergoptia/installation',
		label: 'Installation',
		summary: 'Démarrer en quelques étapes et télécharger pour Windows, macOS ou Linux.'
	})
]);

/**
 * Tabs of Ergopti Lab: the editor, the layout comparison, the layout
 * optimizer and the typing try (maintainer, 2026-11-21).
 */
export const LAB_PAGES = Object.freeze([
	// Each tab's icon: the app window's (layout_editor_window/index.html), a
	// 24 × 24 stroke path, decorative beside the tab's text.
	Object.freeze({
		route: '/lab',
		label: 'Éditer',
		icon: 'M4 20h4L19 9l-4-4L4 16zM13.5 6.5l4 4'
	}),
	Object.freeze({
		route: '/lab/comparer',
		label: 'Analyser',
		icon: 'M4 20V11M10 20V4M16 20v-7M2 20h20'
	}),
	Object.freeze({
		route: '/lab/optimiser',
		label: 'Optimiser',
		// A tab of the analyser's own bar, inside the frame: the Lab's bar shows
		// the analyser as the current tab on this address, which stays its own.
		within: '/lab/comparer',
		icon: 'M11 3l1.8 4.7L17.5 9.5l-4.7 1.8L11 16l-1.8-4.7L4.5 9.5l4.7-1.8zM18 14l.9 2.1 2.1.9-2.1.9-.9 2.1-.9-2.1-2.1-.9 2.1-.9z'
	}),
	Object.freeze({
		route: '/lab/essayer',
		label: 'Essayer',
		// A keyboard: its frame, two rows of keys and the space bar.
		icon: 'M3 7h18v10H3zM6 10h1M9 10h1M12 10h1M15 10h1M18 10h1M8 14h8'
	}),
	Object.freeze({
		route: '/lab/ergotype',
		// The typing trainer is a product of its own: the tab shows its name
		// from manifest/products.json (../+layout.svelte), never typed here.
		product: 'trainer',
		// A stopwatch: its dial, its hand and its button.
		icon: 'M12 21a8 8 0 1 0 0-16 8 8 0 0 0 0 16zM12 9v4l2.5 2.5M10 2h4'
	})
]);

const APP = ERGOPTIA_PAGES[0].route;

/** The app's former French sub-pages, by the English page that replaced each. */
const REPLACED_APP_PAGES = Object.freeze({
	hotstrings: `${APP}/text-expansion`,
	ia: `${APP}/ai`,
	configuration: `${APP}/settings`,
	faq: `${APP}/help`
});

/**
 * Anchors of the former one-page app site and the Ergoptia sub-page that
 * now holds each of them. The overview keeps #ep-demo and #ep-promesses.
 */
const ERGOPTI_PLUS_ANCHORS = Object.freeze({
	'ep-pourqui': '/ergoptia/presentation',
	'ep-ergopti': '/ergoptia/presentation',
	'ep-comparatif': '/ergoptia/presentation',
	'ep-hotstrings': `${APP}/text-expansion`,
	'ep-perso-hotstrings': `${APP}/text-expansion`,
	'ep-ia': `${APP}/ai`,
	'ep-tapholds': '/ergoptia/fonctionnalites',
	'ep-raccourcis': '/ergoptia/fonctionnalites',
	'ep-trackpad': '/ergoptia/fonctionnalites',
	'ep-metriques': '/ergoptia/fonctionnalites',
	'ep-personnalisation': `${APP}/settings`,
	'ep-confidentialite': `${APP}/settings`,
	'ep-demarrer': '/ergoptia/installation',
	'ep-telecharger': '/ergoptia/installation',
	'ep-faq': `${APP}/help`
});

/** The former French pages about the layout, whose French pages of the new site say the same. */
const FORMER_BENCHMARKS = Object.freeze({
	target: '/fr/compare',
	anchors: Object.freeze({}),
	// The page framed the Comparer, and a comparison was shared as its address: the settings of
	// such a link still open the same comparison, on the text and the keyboard the page began with.
	shared: Object.freeze({
		target: '/lab/comparer',
		settings: COMPARER_LINK_PARAMS,
		defaults: 'corpus=fr_nemolivier&keyboard=iso'
	})
});
const FORMER_INFORMATIONS = Object.freeze({
	target: '/fr/learn/layouts/ergopti',
	anchors: Object.freeze({
		changelog: LAYOUT_VERSIONS,
		licence: '/fr/learn/blog/ergopti-license-and-contact'
	})
});

/** The former installation page: its systems are the cards of the layout on the download page. */
const FORMER_INSTALLATION = Object.freeze({
	target: '/fr/download#layout',
	anchors: Object.freeze({
		'windows-solutions': '/fr/download/windows#problems',
		'macos-solutions': '/fr/download/macos#problems',
		'linux-solutions': '/fr/download/linux#problems'
	})
});

/**
 * Former top-level pages: the default target, then the anchors that moved to
 * another sub-page. An anchor not listed follows the default target. A target may name an anchor
 * of its own: a moved anchor becomes it, any other visited anchor replaces it. `shared` is where an
 * address with one of these settings goes instead, its own settings before the defaults.
 */
export const LEGACY_PAGES = Object.freeze({
	'/benchmarks': FORMER_BENCHMARKS,
	'/ergopti/benchmarks': FORMER_BENCHMARKS,
	'/editeur': Object.freeze({ target: '/lab', anchors: Object.freeze({}) }),
	'/ergopti-plus-old': Object.freeze({ target: '/ergoptia', anchors: Object.freeze({}) }),
	'/informations': FORMER_INFORMATIONS,
	'/ergopti/informations': FORMER_INFORMATIONS,
	'/ergopti/installation': FORMER_INSTALLATION,
	'/utilisation': Object.freeze({
		target: FORMER_INSTALLATION.target,
		anchors: Object.freeze({
			...FORMER_INSTALLATION.anchors,
			keyboard_emulation: '/lab/essayer?layout=ergopti',
			'input-text': '/lab/essayer?layout=ergopti'
		})
	}),
	// The former « Essayer » page: Ergopti Lab's tab, on Ergopti (maintainer,
	// 2026-11-21); its anchors name the tab's text area and keyboard.
	'/ergopti/utilisation': Object.freeze({
		target: '/lab/essayer?layout=ergopti',
		anchors: Object.freeze({})
	}),
	// Ergopti Studio became Ergopti Lab for v1.2.0 (maintainer, 2026-12-14): each
	// tab's former address keeps its query (« ?layout=ergopti ») on the way.
	'/studio': Object.freeze({ target: '/lab', anchors: Object.freeze({}) }),
	'/studio/comparer': Object.freeze({ target: '/lab/comparer', anchors: Object.freeze({}) }),
	'/studio/optimiser': Object.freeze({ target: '/lab/optimiser', anchors: Object.freeze({}) }),
	'/studio/essayer': Object.freeze({ target: '/lab/essayer', anchors: Object.freeze({}) }),
	// The app was renamed Ergoptia for v1.2.0 (maintainer, 2026-12-14); the
	// layout variant keeps its name. The overview's former address
	// also sends the anchors of the one-page site to the sub-page holding them.
	'/ergopti-plus': Object.freeze({ target: '/ergoptia', anchors: ERGOPTI_PLUS_ANCHORS }),
	// Pages whose English version replaced them on the new site.
	...Object.fromEntries(
		Object.entries(REPLACED_APP_PAGES).flatMap(([former, target]) =>
			[`${APP}/`, '/ergopti-plus/'].map((section) => [
				section + former,
				Object.freeze({ target, anchors: Object.freeze({}) })
			])
		)
	),
	...Object.fromEntries(
		ERGOPTIA_PAGES.slice(1).map((entry) => [
			entry.route.replace(/^\/ergoptia\//, '/ergopti-plus/'),
			Object.freeze({ target: entry.route, anchors: Object.freeze({}) })
		])
	)
});

/**
 * The inline script a former address's page forwards with. It replaces the
 * location before anything renders, carries the visited query and anchor
 * along, and sends an anchor that moved to another sub-page to that sub-page.
 * The base path ('' or '/dev') is read from the address itself, so the script
 * does not depend on how the page was reached (with or without a trailing
 * slash, which a relative URL would not survive). It sets
 * window.__ergoptiLegacyRedirect so the component's mount fallback stays idle.
 * @param {string} from - LEGACY_PAGES key, the former address.
 * @returns {string} One inline script element.
 */
export function legacyForwardScript(from) {
	const legacy = LEGACY_PAGES[from];
	if (!legacy) throw new Error('legacyForwardScript: unknown former page ' + from);
	const { shared } = legacy;
	const sharedForward = shared
		? 'if(/[?&](?:' +
			shared.settings.join('|') +
			')=/.test(l.search)){window.__ergoptiLegacyRedirect=true;return l.replace(b+' +
			JSON.stringify(shared.target) +
			'+l.search+' +
			JSON.stringify('&' + shared.defaults) +
			'+l.hash)}'
		: '';
	return (
		'<scr' +
		'ipt>(function(){var p=' +
		JSON.stringify(from) +
		',t=' +
		JSON.stringify(legacy.target) +
		',a=' +
		JSON.stringify(legacy.anchors) +
		',l=location,b=l.pathname.replace(/\\/+$/,"");b=b.slice(0,b.length-p.length);' +
		sharedForward +
		'var h=l.hash.slice(1),k=h;try{k=decodeURIComponent(h)}catch(e){}' +
		'var m=h&&Object.prototype.hasOwnProperty.call(a,k)?a[k]:"",d=m||t,i=d.indexOf("#"),e=i<0?"":d.slice(i),q=l.search;if(e)d=d.slice(0,i);' +
		'if(q&&d.indexOf("?")>=0)q="&"+q.slice(1);' +
		'window.__ergoptiLegacyRedirect=true;l.replace(b+d+q+(m&&e||l.hash||e))})();</scr' +
		'ipt>'
	);
}

/**
 * A site address with its query: the route resolved (base path), the query kept.
 * @param {string} target - A route, with or without a query (« /lab/essayer?layout=ergopti »).
 * @param {function(string): string} resolveRoute - $app/paths resolve.
 * @returns {string}
 */
export function resolveWithQuery(target, resolveRoute) {
	const at = target.indexOf('?');
	return at < 0 ? resolveRoute(target) : resolveRoute(target.slice(0, at)) + target.slice(at);
}

/**
 * Whether a pathname is the given section route or one of its sub-pages.
 * @param {string} pathname - Current URL pathname, base path included.
 * @param {string} sectionPath - Resolved section path, base path included.
 * @returns {boolean}
 */
export function isInSection(pathname, sectionPath) {
	const path = pathname.replace(/\/$/, '') || '/';
	return path === sectionPath || path.startsWith(sectionPath + '/');
}

/**
 * Pick the address an old URL's anchor now lives at.
 * @param {{target: string, anchors: Record<string, string>}} legacy - LEGACY_PAGES entry.
 * @param {string} hash - location.hash, with or without its leading '#'.
 * @returns {string} Route (without base path) followed by the anchor, if any.
 */
export function legacyTarget(legacy, hash) {
	const raw = String(hash).replace(/^#/, '');
	let anchor;
	try {
		anchor = decodeURIComponent(raw);
	} catch (error) {
		if (!(error instanceof URIError)) throw error;
		// A badly escaped address is the visitor's own: keep it as written, as
		// the inline script does.
		anchor = raw;
	}
	if (!anchor) return legacy.target;
	const moved = Object.hasOwn(legacy.anchors, anchor) ? legacy.anchors[anchor] : undefined;
	if (moved?.includes('#')) return moved;
	return (moved ?? legacy.target).split('#')[0] + '#' + encodeURIComponent(anchor);
}
