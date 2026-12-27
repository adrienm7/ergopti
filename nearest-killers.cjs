'use strict';
// Faster Lua mutation runs: short passes, the tests that killed the nearest lines first.
// Loaded before the tool, from the root of the checkout, the tool itself unchanged:
//   node -r <absolute path>/nearest-killers.cjs tools/mutation/run.cjs <usual options>
// Same tests, same sandboxes: a mutant survives only when all its tests pass.
const path = require('node:path');
const tool = path.join(process.cwd(), 'tools/mutation');
const { LuaLane } = require(path.join(tool, 'lua-lane.cjs'));
const { nearness } = require(path.join(tool, 'kill-order.cjs'));
const kills = [];
LuaLane.prototype.judge = async function (worker, testFiles, _expected, mutant) {
	const near = kills
		.filter((k) => k.file === mutant.file)
		.map((k, at) => ({ ...k, at, far: Math.abs(k.line - mutant.line) }))
		.sort((a, b) => a.far - b.far || b.at - a.at);
	const rank = new Map();
	for (const { test } of near) if (!rank.has(test)) rank.set(test, rank.size);
	const ms = (f) => this.coverage.get(f).ms;
	const cold = (a, b) => nearness(mutant.file, b) - nearness(mutant.file, a) || ms(a) - ms(b);
	const sorted = [
		...testFiles.filter((f) => rank.has(f)).sort((a, b) => rank.get(a) - rank.get(b)),
		...testFiles.filter((f) => !rank.has(f)).sort(cold)
	];
	const hook = { LUA_INIT: `@${path.join(tool, 'failfast.lua')}` };
	for (let from = 0, step = 0; from < sorted.length; step += 1) {
		const chunk = sorted.slice(from, from + ([1, 2, 4, 8][step] || 10));
		from += chunk.length;
		const usual = chunk.reduce((sum, f) => sum + ms(f), 0);
		const result = await this.launch(worker, chunk, hook, Math.max(15000, usual * 12));
		if (result.timedOut) return { state: 'timeout', tests: chunk };
		if (result.status !== 0) {
			const last = [...result.output.matchAll(/>>> Loading (\S+)/g)].pop();
			const killer = last && chunk.find((f) => path.basename(f, '.lua') === last[1].split('.').pop());
			if (killer) kills.push({ file: mutant.file, line: mutant.line, test: killer });
			return { state: 'killed', tests: chunk };
		}
	}
	return { state: 'survived', tests: testFiles };
};
