// apps/site/src/web/lib/islands/playground/index.js

import { mount } from 'svelte';
import Playground from './Playground.svelte';

/**
 * Put the live playground in the page.
 * @param {HTMLElement} target The box it fills.
 * @param {{words: object, board: HTMLElement, layout: string, language: string}} props
 *   The page's words, its drawing of the layout, the layout to start with and the page's language.
 */
export function start(target, props) {
	target.replaceChildren();
	mount(Playground, { target, props });
}
