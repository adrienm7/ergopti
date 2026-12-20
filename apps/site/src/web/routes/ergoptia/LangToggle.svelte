<!-- apps/site/src/web/routes/ergoptia/LangToggle.svelte -->

<!--
==============================================================================
MODULE: Ergoptia Page — Language Selector
DESCRIPTION:
A compact language switch with a sliding highlight, mirroring the OS toggle's
look. It renders one button per entry in AVAILABLE_LANGS, so exposing a new
language never requires touching this component.
==============================================================================
-->

<script>
	import { i18n, setLang, AVAILABLE_LANGS } from './i18n.svelte.js';

	let index = $derived(
		Math.max(
			0,
			AVAILABLE_LANGS.findIndex((l) => l.code === i18n.lang)
		)
	);
</script>

<div
	class="lang-toggle"
	role="group"
	aria-label="Language / Langue"
	style="--n: {AVAILABLE_LANGS.length};"
>
	<span class="lang-slider" style="--i: {index};" aria-hidden="true"></span>
	{#each AVAILABLE_LANGS as l}
		<button
			type="button"
			class:active={i18n.lang === l.code}
			aria-pressed={i18n.lang === l.code}
			onclick={() => setLang(l.code)}
		>
			{l.label}
		</button>
	{/each}
</div>

<style>
	/* One equal column per language, as wide as the widest label or the 44 px
	   target (accessibility.css), whichever is larger: a fixed width held two
	   44 px buttons in 84 px, so they ran past the border and, at 200 % text,
	   each label ran over its neighbour. The slider's width and step read
	   these equal columns. */
	.lang-toggle {
		background: var(--surface);
		border: 1px solid var(--border);
		border-radius: 999px;
		display: inline-grid;
		gap: 0;
		grid-auto-columns: 1fr;
		grid-auto-flow: column;
		padding: 3px;
		position: relative;
	}

	.lang-slider {
		background: rgba(255, 255, 255, 0.13);
		border-radius: 999px;
		bottom: 3px;
		left: 3px;
		position: absolute;
		top: 3px;
		transform: translateX(calc(var(--i, 0) * 100%));
		transition: transform 0.28s var(--ease-out, ease);
		width: calc((100% - 6px) / var(--n, 2));
		z-index: 0;
	}

	.lang-toggle button {
		background: transparent;
		border: 0;
		border-radius: 999px;
		color: var(--ink-soft);
		cursor: pointer;
		font: inherit;
		font-size: 0.78rem;
		font-weight: 700;
		letter-spacing: 0.04em;
		padding: 5px 8px;
		position: relative;
		transition: color 0.25s var(--ease, ease);
		z-index: 1;
	}

	.lang-toggle button:hover {
		color: var(--ink);
	}

	.lang-toggle button.active {
		color: var(--ink);
	}

	@media (prefers-reduced-motion: reduce) {
		.lang-slider {
			transition: none;
		}
	}
</style>
