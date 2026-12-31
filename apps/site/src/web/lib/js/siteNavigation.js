// apps/site/src/web/lib/js/siteNavigation.js

/**
 * ==============================================================================
 * MODULE: Former Addresses
 * DESCRIPTION:
 * Every address the site no longer has, and where its content is now. A link or a
 * bookmark of any age still opens the page it named, with its query and its anchor.
 * ==============================================================================
 */

import { COMPARER_LINK_PARAMS } from './comparerLink.js';

/** What changed in each version of the layout. */
const LAYOUT_VERSIONS = '/fr/learn/what-changed-in-each-ergopti-version';
const APP = '/ergoptia';
/** Its address before it took its own name. */
const FORMER_APP = '/ergopti-plus';

/** Where each anchor of the app's former pages is now; the overview keeps the others. */
const APP_ANCHORS = Object.freeze({
	'ep-pourqui': APP,
	'ep-ergopti': '/ergopti/plus',
	'ep-comparatif': '/compare/text-expanders',
	'ep-hotstrings': `${APP}/text-expansion`,
	'ep-perso-hotstrings': `${APP}/text-expansion`,
	'ep-ia': `${APP}/ai`,
	'ep-tapholds': `${APP}/keys#tap-holds`,
	'ep-raccourcis': `${APP}/actions`,
	'ep-trackpad': `${APP}/keys#gestures`,
	'ep-metriques': `${APP}/statistics`,
	'ep-personnalisation': `${APP}/settings`,
	'ep-confidentialite': `${APP}/settings`,
	'ep-demarrer': '/download',
	'ep-telecharger': '/download',
	'ep-faq': `${APP}/help`
});

/** The app's former French sub-pages, by the page that replaced each. */
const FORMER_APP_PAGES = Object.freeze({
	presentation: APP,
	hotstrings: `${APP}/text-expansion`,
	ia: `${APP}/ai`,
	fonctionnalites: `${APP}/keys`,
	configuration: `${APP}/settings`,
	installation: '/download',
	faq: `${APP}/help`
});

/** The former French pages about the layout, whose French pages of the new site say the same. */
const FORMER_BENCHMARKS = Object.freeze({
	target: '/fr/compare',
	anchors: Object.freeze({}),
	// The page framed the Comparer, and a comparison was shared as its address: the settings of
	// such a link still open the same comparison, on the text and the keyboard the page began with.
	shared: Object.freeze({
		target: '/fr/lab/comparer',
		settings: COMPARER_LINK_PARAMS,
		defaults: 'corpus=fr_nemolivier&keyboard=iso'
	})
});
const FORMER_INFORMATIONS = Object.freeze({
	target: '/fr/learn/layouts/ergopti',
	anchors: Object.freeze({
		changelog: LAYOUT_VERSIONS,
		licence: '/fr/learn/ergopti-license-and-contact'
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
	'/editeur': Object.freeze({ target: '/fr/lab', anchors: Object.freeze({}) }),
	'/ergopti-plus-old': Object.freeze({ target: '/ergoptia', anchors: Object.freeze({}) }),
	'/informations': FORMER_INFORMATIONS,
	'/ergopti/informations': FORMER_INFORMATIONS,
	'/ergopti/installation': FORMER_INSTALLATION,
	'/utilisation': Object.freeze({
		target: FORMER_INSTALLATION.target,
		anchors: Object.freeze({
			...FORMER_INSTALLATION.anchors,
			keyboard_emulation: '/fr/lab/essayer?layout=ergopti',
			'input-text': '/fr/lab/essayer?layout=ergopti'
		})
	}),
	// The former « Essayer » page: Ergopti Lab's tab, on Ergopti (maintainer,
	// 2026-11-21); its anchors name the tab's text area and keyboard.
	'/ergopti/utilisation': Object.freeze({
		target: '/fr/lab/essayer?layout=ergopti',
		anchors: Object.freeze({})
	}),
	// Ergopti Studio became Ergopti Lab for v1.2.0 (maintainer, 2026-12-14): each
	// tab's former address keeps its query (« ?layout=ergopti ») on the way.
	'/studio': Object.freeze({ target: '/fr/lab', anchors: Object.freeze({}) }),
	'/studio/comparer': Object.freeze({ target: '/fr/lab/comparer', anchors: Object.freeze({}) }),
	'/studio/optimiser': Object.freeze({ target: '/fr/lab/optimiser', anchors: Object.freeze({}) }),
	'/studio/essayer': Object.freeze({ target: '/fr/lab/essayer', anchors: Object.freeze({}) }),
	// The app was renamed Ergoptia for v1.2.0 (maintainer, 2026-12-14); the
	// layout variant keeps its name. The overview's former address
	// also sends the anchors of the one-page site to the sub-page holding them.
	[FORMER_APP]: Object.freeze({ target: APP, anchors: APP_ANCHORS }),
	...Object.fromEntries(
		Object.entries(FORMER_APP_PAGES).flatMap(([former, target]) =>
			[APP, FORMER_APP].map((section) => [
				`${section}/${former}`,
				Object.freeze({ target, anchors: APP_ANCHORS })
			])
		)
	),
	'/ergopti/presentation': Object.freeze({ target: '/fr/ergopti', anchors: Object.freeze({}) }),
	'/accessibilite': Object.freeze({ target: '/fr/accessibility', anchors: Object.freeze({}) })
});

/** The route file that serves every former address of the blog. */
export const FORMER_BLOG_ROUTE = '/(former)/[[lang=language]]/learn/blog/[[slug]]';

/**
 * The texts the blog held before it joined the articles (maintainer, 2026-12-29). The list is
 * closed: a text written since never had an address there.
 */
export const FORMER_POSTS = Object.freeze([
	'column-composition',
	'corpora-decide-layouts',
	'dead-keys-1dfh-and-direct-accents',
	'dvorak-claims-and-the-fable-of-the-keys',
	'engram-measured-preferences',
	'ergopti-altgr-symbols-and-direct-numbers',
	'ergopti-known-compromises-in-key-placement',
	'ergopti-license-and-contact',
	'finger-strength-weights',
	'generated-or-hand-made-layouts',
	'how-ergopti-began',
	'how-ergopti-scores-a-layout',
	'how-the-ergopti-layout-was-built',
	'how-we-measure-sfb',
	'keeping-shortcuts-on-the-left',
	'magic-keys-adaptive-keys-and-combos',
	'reading-a-layout-readme-critically',
	'redirects-and-bad-redirects-sturdy',
	'reproducing-lillian-malts-1977-tables',
	'rolls-or-alternation',
	'row-stagger-canary-apt-angle-mod',
	'same-finger-skipgrams-after-sfb',
	'scissors-four-definitions',
	'sfb-versus-effort',
	'symbol-layers-for-programmers',
	'testing-a-layout-analyzer',
	'the-afnor-2019-azerty-standard',
	'thumbs-that-type-letters',
	'what-changed-in-each-ergopti-version',
	'what-ergopti-is-not-built-for',
	'what-ergopti-plus-adds',
	'what-french-needs-from-a-layout',
	'why-colemak-dh-moved-d-and-h',
	'why-ergopti-puts-e-where-it-is'
]);

/** An address of the Learn section, in the language of these parameters. */
const learnAddress = (section, { lang, slug }) =>
	(lang ? `/${lang}` : '') + section + (slug ? `/${slug}` : '');

/**
 * The former address of the blog's list, or of one of its texts.
 * @param {{lang?: string, slug?: string}} params The parameters of its route.
 * @returns {string} Such as « /fr/learn/blog/how-ergopti-began ».
 */
export const blogAddress = (params) => learnAddress('/learn/blog', params);

/** Where each former address of the blog leads: the same text among the articles. */
const FORMER_BLOG = Object.freeze(
	Object.fromEntries(
		[undefined, 'fr'].flatMap((lang) =>
			[undefined, ...FORMER_POSTS].map((slug) => [
				blogAddress({ lang, slug }),
				Object.freeze({
					target: learnAddress('/learn', { lang, slug }),
					anchors: Object.freeze({})
				})
			])
		)
	)
);

/**
 * What a former address became.
 * @param {string|null|undefined} from The address.
 * @returns {{target: string, anchors: Record<string, string>, shared?: object}|undefined} Nothing
 *   when the site never had that address, or still has it.
 */
export function formerPage(from) {
	return [LEGACY_PAGES, FORMER_BLOG].find((pages) => Object.hasOwn(pages, from ?? ''))?.[from];
}

/**
 * The former address a page stands at.
 * @param {string|null} id The id of its route.
 * @param {{lang?: string, slug?: string}} [params] The parameters of its route.
 * @returns {string|undefined} Nothing for a page of the site.
 */
export function formerAddress(id, params = {}) {
	const address = id === FORMER_BLOG_ROUTE ? blogAddress(params) : id;
	return formerPage(address) ? address : undefined;
}

/**
 * The inline script a former address's page forwards with. It replaces the
 * location before anything renders, carries the visited query and anchor
 * along, and sends an anchor that moved to another sub-page to that sub-page.
 * The base path ('' or '/dev') is read from the address itself, so the script
 * does not depend on how the page was reached (with or without a trailing
 * slash, which a relative URL would not survive).
 * @param {string} from - A former address.
 * @returns {string} One inline script element.
 */
export function legacyForwardScript(from) {
	const legacy = formerPage(from);
	if (!legacy) throw new Error('legacyForwardScript: unknown former page ' + from);
	const { shared } = legacy;
	const sharedForward = shared
		? 'if(/[?&](?:' +
			shared.settings.join('|') +
			')=/.test(l.search)){return l.replace(b+' +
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
		'l.replace(b+d+q+(m&&e||l.hash||e))})();</scr' +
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
