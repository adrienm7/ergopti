<!-- apps/site/src/web/lib/components/site/Questions.svelte -->

<!--
Questions, folded, each with its answer and the page that says more. An address that
names a question reaches its answer, which opens it.
-->

<script>
	import { pageTranslator } from '#lib/i18n/page.js';

	/** @type {{questions: {id: string, question: string, answer: string, more: {route: string, label: string}|null}[]}} */
	let { questions } = $props();
	const { link } = pageTranslator();
</script>

<div class="wrap questions">
	{#each questions as { id, question, answer, more }, i (id)}
		<details class="fold column" open={i === 0}>
			<summary><h2>{question}</h2></summary>
			<div {id}>
				<p>{answer}</p>
				{#if more}<a class="more" {...link(more.route)}>{more.label}</a>{/if}
			</div>
		</details>
	{/each}
</div>

<style>
	@layer components {
		.questions {
			padding-block: 2.5rem var(--band);
		}

		h2 {
			font-size: 1.25rem;
		}

		.fold > div {
			color: var(--muted);
			max-inline-size: 38rem;
			padding-block-end: 1.25rem;
		}
	}
</style>
