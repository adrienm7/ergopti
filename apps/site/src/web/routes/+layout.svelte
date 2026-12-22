<!-- apps/site/src/web/routes/+layout.svelte -->

<!-- Each section brings its own shell: (site)/+layout.svelte for the pages, LegacyShell for the tools. -->

<script>
	let { children } = $props();
</script>

{@render children()}
