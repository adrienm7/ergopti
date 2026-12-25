// apps/site/src/web/static/js/film.js

/**
 * ==============================================================================
 * MODULE: Film Player
 * DESCRIPTION:
 * Puts the player in the place of the film's poster when the visitor asks for it.
 * Until then nothing of the film is fetched, neither the file nor its captions. When
 * the latest release has no film, the poster comes back with a sentence that says so.
 * ==============================================================================
 */

const link = document.querySelector('.film a');
const status = document.querySelector('.film [role=status]');

/** The captions of one language; those of the page's language are shown at once. */
function track({ lang, label, src }) {
	return Object.assign(document.createElement('track'), {
		kind: 'captions',
		srclang: lang,
		label,
		src,
		default: lang === document.documentElement.lang
	});
}

function play(event) {
	// A click that opens a tab or saves the file keeps its own meaning.
	if (event.ctrlKey || event.metaKey || event.shiftKey || event.altKey) return;
	event.preventDefault();
	status.textContent = '';
	const video = Object.assign(document.createElement('video'), {
		controls: true,
		playsInline: true,
		poster: link.querySelector('img').src,
		src: link.href
	});
	video.setAttribute('aria-label', link.dataset.name);
	video.append(...JSON.parse(link.dataset.captions).map(track));
	video.addEventListener(
		'error',
		() => {
			console.warn('[film] The latest release has no film to play:', link.href);
			video.replaceWith(link);
			status.textContent = link.dataset.failed;
			link.focus();
		},
		{ once: true }
	);
	link.replaceWith(video);
	video.focus();
	// A browser that refuses to start leaves the player ready, with its own button.
	video.play().catch(() => {});
}

link.addEventListener('click', play);
