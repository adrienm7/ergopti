// packages/analysis/analyzer/src/web/board/board_image.js

/**
 * ==============================================================================
 * MODULE: Board Images
 * DESCRIPTION:
 * Saves a drawn keyboard (the editor's board, the Comparer's heatmaps) as an
 * SVG or a PNG image, to share a layout or a heatmap outside the Studio. In
 * the app the file goes through the host's download path (the Downloads
 * folder on Windows, macOS and Linux, LAYOUT_ANALYSIS_HOST.saveBinary); on the
 * site the browser downloads it.
 *
 * FEATURES & RATIONALE:
 * 1. The image is the board keyviz drew (its exportSvg and exportPng: the
 *    SVG with its resolved colours, the PNG it rasterises), so the file
 *    matches the screen in either theme and no second drawing of a board exists.
 * 2. Fail fast: a board not drawn yet or a save the host refuses rejects with
 *    a code the page words.
 * ==============================================================================
 */

// A classic script's top-level var is a global of the page.
// eslint-disable-next-line no-unused-vars
var LAYOUT_BOARD_IMAGE = (function () {
	'use strict';

	// A file name the hosts write: ASCII letters, digits, « - », at most this long.
	const MAX_SLUG = 60;
	const FORMATS = Object.freeze({ png: 'image/png', svg: 'image/svg+xml' });

	/**
	 * A file name the hosts write (ASCII letters, digits and dashes).
	 * @param {string[]} words - Its parts (a layout name, « heatmap », a metric).
	 * @param {string} format - 'png' or 'svg'.
	 * @returns {string}
	 */
	function fileName(words, format) {
		const slug = words
			.join('-')
			.normalize('NFKD')
			.replace(/[̀-ͯ]/g, '')
			.toLowerCase()
			.replace(/[^a-z0-9]+/g, '-')
			.replace(/^-+|-+$/g, '')
			.slice(0, MAX_SLUG)
			.replace(/-+$/, '');
		return `${slug || 'keyboard'}.${format}`;
	}

	/** A browser download (the site). */
	function download(name, bytes, mime) {
		const url = URL.createObjectURL(new Blob([bytes], { type: mime }));
		const link = document.createElement('a');
		link.href = url;
		link.download = name;
		document.body.append(link);
		link.click();
		link.remove();
		setTimeout(() => URL.revokeObjectURL(url), 0);
	}

	/**
	 * Saves a keyviz board: through the app host's download path when it has
	 * one (LAYOUT_ANALYSIS_HOST.saveBinary), else as a browser download.
	 * @param {{exportSvg: function(): string, exportPng: function(): Promise<Blob>}} keyboard -
	 *   The board's keyviz controller.
	 * @param {'png'|'svg'} format
	 * @param {{words: string[]}} options - The file name's words.
	 * @returns {Promise<{name: string, path: (string|null)}>} path: where the host wrote it.
	 */
	async function save(keyboard, format, options) {
		if (!FORMATS[format]) throw new Error(`board_image: unknown format ${format}`);
		if (!keyboard || typeof keyboard.exportSvg !== 'function')
			throw new Error('board_image: the board is not drawn');
		const bytes =
			format === 'svg'
				? new TextEncoder().encode(keyboard.exportSvg())
				: new Uint8Array(await (await keyboard.exportPng()).arrayBuffer());
		const name = fileName(options.words, format);
		const host = window.LAYOUT_ANALYSIS_HOST || {};
		if (typeof host.saveBinary === 'function')
			return { name, path: await host.saveBinary(name, bytes, FORMATS[format]) };
		download(name, bytes, FORMATS[format]);
		return { name, path: null };
	}

	/**
	 * Two buttons (PNG, SVG) that save a board, and the status they report in.
	 * @param {{keyboard: function(): object, options: function(): {words: string[]}, id: string}} spec
	 *   keyboard finds the board's keyviz controller when clicked; options gives
	 *   the file name's words.
	 * @returns {HTMLElement} The group.
	 */
	function buttons(spec) {
		const t = window.LAYOUT_ANALYSIS_INFO.t;
		const group = document.createElement('div');
		group.className = 'la-image-buttons';
		group.setAttribute('role', 'group');
		group.setAttribute('aria-label', t('layout_analysis.image.label'));
		// An output: the status of the save it reports, said politely.
		const status = document.createElement('output');
		status.className = 'la-image-status';
		const label = document.createElement('span');
		label.className = 'la-image-label';
		label.textContent = t('layout_analysis.image.label');
		label.setAttribute('aria-hidden', 'true');
		group.append(label);
		for (const format of Object.keys(FORMATS)) {
			const button = document.createElement('button');
			button.type = 'button';
			button.className = 'la-image-save';
			button.id = `${spec.id}-${format}`;
			button.textContent = t(`layout_analysis.image.${format}`);
			button.addEventListener('click', async () => {
				button.disabled = true;
				try {
					const saved = await save(spec.keyboard(), format, spec.options());
					status.textContent = saved.path
						? t('layout_analysis.image.saved_at', { path: saved.path })
						: t('layout_analysis.image.saved', { name: saved.name });
				} catch (error) {
					// The error is English detail: the console keeps it.
					console.error(error);
					status.textContent = t('layout_analysis.image.failed', {
						reason: t('common.reason.unexpected')
					});
				} finally {
					button.disabled = false;
				}
			});
			group.append(button);
		}
		group.append(status);
		return group;
	}

	return { fileName, save, buttons, FORMATS };
})();
