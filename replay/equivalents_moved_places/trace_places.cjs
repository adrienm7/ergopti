'use strict';
// Usage, from the checkout, this file standing outside it: OUT=trace.json node <path>/trace_places.cjs <configuration name> [...]
// Needs the full history. « drifted » gives the right number; « line gone or edited » is to be read. Not for go.
// For every equivalent: the place it named in the commit that wrote it, against the place it names today.
const fs = require('node:fs'), path = require('node:path'), os = require('node:os'), { execFileSync } = require('node:child_process');
const git = (...a) => execFileSync('git', a, { encoding: 'utf8', maxBuffer: 1 << 29 });
const { readConfig } = require(path.join(process.cwd(), 'tools/mutation/config.cjs'));
const { LISTERS } = require(path.join(process.cwd(), 'tools/mutation/lanes.cjs'));
const LANG = { '.lua': 'lua', '.ahk': 'ahk' }; let tick = 0;
// a lister that reads a file gets a copy of the old text
const today = (src, ext, name) => { if (!['.py', '.go', '.ps1', '.sh'].includes(ext)) return LISTERS[ext](src, name); const f = path.join(tmp, `t${tick++}${ext}`); fs.writeFileSync(f, src); return LISTERS[ext](src, f); };
const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'drift-'));
const listers = new Map(), trees = new Map(), sources = new Map(), lists = new Map(), maps = new Map();
const lister = (c) => { if (!listers.has(c)) { const d = path.join(tmp, c); fs.mkdirSync(d); execFileSync('bash', ['-c', `git archive ${c} tools/mutation tools/lib | tar -x -C ${d}`]);
	let f = today; try { const l = require(path.join(d, 'tools/mutation/mutants.cjs')).listMutants; f = (src, ext, name) => (LANG[ext] ? l(src, LANG[ext]) : today(src, ext, name)); } catch (e) { console.log(`lister of ${c} not loadable: ${e.message.split('\n')[0]}`); } listers.set(c, f); } return listers.get(c); };
const tree = (c) => { if (!trees.has(c)) { const m = new Map(); for (const f of git('ls-tree', '-r', '--name-only', c).split('\n')) { const b = path.posix.basename(f); m.set(b, [...(m.get(b) || []), f]); } trees.set(c, m); } return trees.get(c); };
const parts = (f) => f.replaceAll('/_shared/', '/common/').split('/').reverse();
const at = (c, file) => { const mine = parts(file); let best = null, most = -1;
	for (const f of tree(c).get(path.posix.basename(file)) || []) { const p = parts(f); let n = 0; while (n < p.length && p[n] === mine[n]) n++; if (n > most) { most = n; best = f; } } return best; };
const listed = (f, src, id, ext) => { if (!lists.has(id)) { const lines = src.split('\n'), m = new Map(); for (const x of f(src, ext, id.replace(/^[0-9a-f]+:/, ''))) { const text = lines[x.line - 1].trim(), k = [text, x.original, x.replacement].join('\0'); m.set(k, [...(m.get(k) || []), x]); } lists.set(id, m); } return lists.get(id); };
// old line -> new line, for the lines the diff keeps
const lineMap = (a, b, id) => { if (!maps.has(id)) { const pa = path.join(tmp, 'a'), pb = path.join(tmp, 'b'); fs.writeFileSync(pa, a); fs.writeFileSync(pb, b); let out = '';
	try { out = execFileSync('diff', ['--unchanged-line-format=%dn ', '--old-line-format=- ', '--new-line-format=', pa, pb], { encoding: 'utf8' }); } catch (e) { out = e.stdout; }
	// %dn is the input line number of the old file; the new number is counted from a second pass
	let news = ''; try { news = execFileSync('diff', ['--unchanged-line-format=%dn ', '--old-line-format=', '--new-line-format=', pb, pa], { encoding: 'utf8' }); } catch (e) { news = e.stdout; }
	const kept = out.trim().split(' ').filter((x) => x && x !== '-'), to = news.trim().split(' ').filter(Boolean), m = new Map(); if (kept.length !== to.length) throw new Error('diff sides differ ' + id); kept.forEach((k, i) => m.set(Number(k), Number(to[i]))); maps.set(id, m); } return maps.get(id); };
const all = [];
for (const name of process.argv.slice(2)) {
	const file = `tools/mutation/modules/${name}.mutation.json`, tail = (f) => f.replace(/^\{[^}]*\}/, '').split('/').pop();
	const key = (e) => [tail(e.file), e.source, e.original, e.replacement, e.occurrence || 0, e.reason].join('\0');
	const commits = git('log', '--reverse', '--topo-order', '--full-history', '-m', '--first-parent', '--format=%h', '--', file).trim().split('\n').filter((c, i, l) => l.indexOf(c) === i);
	let born = new Map();
	for (const c of commits) { let rows; try { rows = JSON.parse(git('show', `${c}:${file}`)).equivalents || []; } catch { continue; } const next = new Map(); for (const e of rows) next.set(key(e), born.get(key(e)) || c); born = next; }
	const raw = JSON.parse(fs.readFileSync(file, 'utf8')).equivalents, own = readConfig(file).equivalents, n = {};
	const say = (kind, e, extra) => { n[kind] = (n[kind] || 0) + 1; if (kind !== 'same') all.push({ config: name, kind, ...e, ...extra }); };
	raw.forEach((r, i) => { if (!r.occurrence) return; const e = own[i], c = born.get(key(r)); if (!c) return say('no birth', e);
		const was = at(c, e.file); if (!was) return say('no old file', e, { born: c });
		const id = `${c}:${was}`; if (!sources.has(id)) sources.set(id, git('show', id)); const old = sources.get(id), now = fs.readFileSync(e.file, 'utf8'); if (!sources.has(e.file)) sources.set(e.file, now);
		const look = [e.source, e.original, e.replacement].join('\0'), a = listed(lister(c), old, id, path.extname(e.file)).get(look) || [], b = listed(today, now, e.file, path.extname(e.file)).get(look) || [];
		if (!e.occurrence && (a.length > 1 || b.length > 1)) return say('broad', e, { born: c, then: a.length, now: b.length });
		const k = (e.occurrence || 1) - 1, x = a[k], y = b[k]; if (!x) return say('named nothing then', e, { born: c, then: a.length, now: b.length }); if (!y) return say('names nothing now', e, { born: c });
		const line = lineMap(old, now, `${id}>${e.file}`).get(x.line); if (!line) return say('line gone or edited', e, { born: c, was: x.line, names: y.line });
		const inA = a.filter((m) => m.line === x.line).indexOf(x), right = b.filter((m) => m.line === line)[inA];
		if (right === y) return say('same', e); say('drifted', e, { born: c, was: x.line, should: line, names: y.line, right: right ? b.indexOf(right) + 1 : 0 }); });
	console.log(name, raw.length, JSON.stringify(n));
}
fs.writeFileSync(path.join(__dirname, process.env.OUT || 'trace.json'), JSON.stringify(all, null, 1)); fs.rmSync(tmp, { recursive: true });
