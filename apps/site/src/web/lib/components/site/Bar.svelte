<!-- apps/site/src/web/lib/components/site/Bar.svelte -->

<!-- A name, a bar and its value, for a row of a chart; the row reads the same without the bar. -->

<script>
	/** @type {{name: string, share: number, value: string}} The share is the bar's length in percent. */
	let { name, share, value } = $props();
</script>

<span class="name">{name}</span>
<span class="track" aria-hidden="true"><span style="--share: {share}%"></span></span>
<span class="score">{value}</span>
