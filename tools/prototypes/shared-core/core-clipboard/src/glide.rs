//! Which word a finger drew over the keys, on any layout. Each key of a word must lie near the trace, in order, and the
//! trace near the lines between them; what the words share at their beginning is computed once. Distances are in key
//! widths. The figures were set on the public traces of FUTO: see the page on swipe typing of the touch-keyboard package.

use crate::text::plain;
use std::collections::HashMap;

/// The points a trace is cut into, at equal distances.
const POINTS: usize = 32;
/// How far a finger passes from a key, how far it strays from the line between two, and how far it starts and ends.
const KEY: f32 = 0.6;
const LINE: f32 = 0.75;
const END: f32 = 0.6;
/// What a key width of trace that a word does not explain costs, and what a point of the score of a word gives.
const EXCESS: f32 = 0.5;
const SCORE: f32 = 0.12;
/// A word this much worse than the best one found is not looked for.
const BEAM: f32 = 8.0;
const NEVER: f32 = 1e18;
/// Below this square, two keys are one place for the finger.
const SAME: f32 = 1e-6;
/// Longer words are not drawn.
pub const LONGEST: usize = 32;

/// A word found, and what it costs: the lower, the likelier.
#[derive(Clone, Debug, PartialEq)]
pub struct Found {
    pub word: String,
    pub cost: f32,
}

/// Words by their letters, in arrays: the children of a node follow one another, and end where those of the next begin.
pub struct Tree {
    letters: Vec<char>,
    children: Vec<u32>,
    /// The score of the word that ends there, 0 for none, and the best one from there on.
    scores: Vec<u8>,
    best: Vec<u8>,
}

/// Why a list of words cannot make a tree.
#[derive(Debug, PartialEq, Eq)]
pub enum TreeError {
    /// The words must come in the order of their letters, each once.
    Unsorted(usize),
    Lengths,
}

impl Tree {
    /// Words in the order of their letters, each once, with a score from 1 to 127 each (0 is no word).
    pub fn new(words: &[&str], scores: &[u8]) -> Result<Tree, TreeError> {
        if words.len() != scores.len() {
            return Err(TreeError::Lengths);
        }
        let words: Vec<Vec<char>> = words.iter().map(|w| w.chars().collect()).collect();
        for i in 1..words.len() {
            if words[i - 1] >= words[i] {
                return Err(TreeError::Unsorted(i));
            }
        }
        let shared = |a: &[char], b: &[char]| a.iter().zip(b).take_while(|(x, y)| x == y).count();
        let mut most = 1;
        for i in 0..words.len() {
            most += words[i].len() - if i == 0 { 0 } else { shared(&words[i - 1], &words[i]) };
        }
        let mut letters = vec!['\0'; most];
        let mut children = vec![0u32; most + 1];
        let mut node_scores = vec![0u8; most];
        let mut best = vec![0u8; most];
        // The words of each node, from first to last, while the tree is made from its root down.
        let mut from = vec![0usize; most];
        let mut to = vec![0usize; most];
        let mut deep = vec![0usize; most];
        to[0] = words.len();
        let mut made = 1;
        let mut n = 0;
        while n < made {
            let (mut i, end, d) = (from[n], to[n], deep[n]);
            children[n] = made as u32;
            if i < end && words[i].len() == d {
                node_scores[n] = scores[i];
                i += 1;
            }
            while i < end {
                let c = words[i][d];
                let first = i;
                while i < end && words[i][d] == c {
                    i += 1;
                }
                letters[made] = c;
                from[made] = first;
                to[made] = i;
                deep[made] = d + 1;
                made += 1;
            }
            n += 1;
        }
        children[made] = made as u32;
        for n in (0..made).rev() {
            best[n] = node_scores[n];
            for k in children[n] as usize..children[n + 1] as usize {
                best[n] = best[n].max(best[k]);
            }
        }
        Ok(Tree { letters, children, scores: node_scores, best })
    }

    fn kids(&self, node: usize) -> std::ops::Range<usize> {
        self.children[node] as usize..self.children[node + 1] as usize
    }
}

/// Where the keys are: the middle of the one that writes each letter, in key widths.
pub type Keys = HashMap<char, [f32; 2]>;

/// One search: the trace cut into points, and the costs of the word so far at each of them.
pub struct Glide<'a> {
    px: [f32; POINTS],
    py: [f32; POINTS],
    costs: Vec<[f32; POINTS]>,
    path: [char; LONGEST],
    found: Vec<Found>,
    step: f32,
    total: f32,
    limit: f32,
    most: usize,
    keys: &'a Keys,
}

/// The words this trace may be, the likeliest first.
pub fn find(x: &[f32], y: &[f32], keys: &Keys, most: usize, trees: &[&Tree]) -> Vec<Found> {
    if x.is_empty() || x.len() != y.len() || most == 0 {
        return Vec::new();
    }
    let mut g = Glide {
        px: [0.0; POINTS],
        py: [0.0; POINTS],
        costs: vec![[NEVER; POINTS]; LONGEST + 1],
        path: ['\0'; LONGEST],
        found: Vec::new(),
        step: 0.0,
        total: 0.0,
        limit: NEVER,
        most,
        keys,
    };
    g.cut(x, y);
    for tree in trees {
        for c in tree.kids(0) {
            let l = tree.letters[c];
            g.begin(tree, c, l, keys.get(&l).copied());
            let bare = plain(l);
            if bare != l {
                g.begin(tree, c, l, keys.get(&bare).copied());
            }
        }
    }
    g.sort();
    g.found.truncate(most);
    g.found
}

fn hypot(a: f32, b: f32) -> f32 {
    (a as f64).hypot(b as f64) as f32
}

impl Glide<'_> {
    fn begin(&mut self, tree: &Tree, node: usize, letter: char, key: Option<[f32; 2]>) {
        let Some(key) = key else { return };
        self.costs[0] = [NEVER; POINTS];
        self.costs[0][0] = self.near(0, key, END);
        self.path[0] = letter;
        self.walk(tree, node, key, 1, 0.0);
    }

    /// `length` is that of the lines between the keys so far.
    fn walk(&mut self, tree: &Tree, node: usize, key: [f32; 2], deep: usize, length: f32) {
        let score = tree.scores[node];
        if score > 0 && deep > 1 {
            let d = &self.costs[deep - 1];
            let c = d[POINTS - 1] + self.near(POINTS - 1, key, END) + EXCESS * (self.total - length).abs()
                - SCORE * score as f32;
            if c < self.limit {
                let word: String = self.path[..deep].iter().collect();
                self.keep(word, c);
            }
        }
        if deep == LONGEST {
            return;
        }
        let least = self.costs[deep - 1].iter().copied().fold(NEVER, f32::min);
        for c in tree.kids(node) {
            if least - SCORE * tree.best[c] as f32 > self.limit {
                continue;
            }
            let l = tree.letters[c];
            let bare_letter = plain(l);
            self.path[deep] = l;
            let own = self.keys.get(&l).copied();
            let bare = if bare_letter == l { None } else { self.keys.get(&bare_letter).copied() };
            // A sign without a key, like an apostrophe, is not drawn.
            if own.is_none() && bare.is_none() {
                self.costs[deep] = self.costs[deep - 1];
                self.walk(tree, c, key, deep + 1, length);
                continue;
            }
            if let Some(own) = own {
                self.line(tree, c, key, own, deep, length);
            }
            if let Some(bare) = bare {
                self.line(tree, c, key, bare, deep, length);
            }
        }
    }

    /// The finger goes from one key to another.
    fn line(&mut self, tree: &Tree, node: usize, from: [f32; 2], to: [f32; 2], deep: usize, length: f32) {
        let sx = to[0] - from[0];
        let sy = to[1] - from[1];
        let square = sx * sx + sy * sy;
        // A letter doubled is one place for the finger.
        if square < SAME {
            self.costs[deep] = self.costs[deep - 1];
            self.walk(tree, node, to, deep + 1, length);
            return;
        }
        let mut low = NEVER;
        let mut sum = 0.0f32;
        let most = self.limit + SCORE * tree.best[node] as f32;
        let mut any = false;
        for i in 0..POINTS {
            let x = self.px[i] - from[0];
            let y = self.py[i] - from[1];
            let t = 0.0f32.max(1.0f32.min((x * sx + y * sy) / square));
            let a = x - t * sx;
            let b = y - t * sy;
            sum += ((a * a + b * b) / (2.0 * LINE * LINE)) * self.step;
            low = low.min(self.costs[deep - 1][i] - sum);
            let e = low + sum + self.near(i, to, KEY);
            self.costs[deep][i] = e;
            any |= e < most;
        }
        if any {
            self.walk(tree, node, to, deep + 1, length + (square as f64).sqrt() as f32);
        }
    }

    fn near(&self, i: usize, key: [f32; 2], wide: f32) -> f32 {
        let a = self.px[i] - key[0];
        let b = self.py[i] - key[1];
        (a * a + b * b) / (2.0 * wide * wide)
    }

    fn keep(&mut self, word: String, cost: f32) {
        if let Some(i) = self.found.iter().position(|f| f.word == word) {
            if self.found[i].cost <= cost {
                return;
            }
            self.found.remove(i);
        }
        self.found.push(Found { word, cost });
        self.limit = self.limit.min(cost + BEAM);
        if self.found.len() < 4 * self.most {
            return;
        }
        self.sort();
        self.found.truncate(self.most);
        self.limit = self.limit.min(self.found[self.most - 1].cost);
    }

    /// Stable, as Java's sort is: words of one cost keep the order they were found in.
    fn sort(&mut self) {
        self.found.sort_by(|a, b| a.cost.total_cmp(&b.cost));
    }

    /// The same trace with points at equal distances.
    fn cut(&mut self, x: &[f32], y: &[f32]) {
        let n = x.len();
        self.total = 0.0;
        for i in 1..n {
            self.total += hypot(x[i] - x[i - 1], y[i] - y[i - 1]);
        }
        self.step = self.total / (POINTS - 1) as f32;
        self.px[0] = x[0];
        self.py[0] = y[0];
        let mut j = 1;
        let mut gone = 0.0f32;
        for i in 1..n {
            let len = hypot(x[i] - x[i - 1], y[i] - y[i - 1]);
            while j < POINTS && len > 0.0 && gone + len >= j as f32 * self.step {
                let t = (j as f32 * self.step - gone) / len;
                self.px[j] = x[i - 1] + t * (x[i] - x[i - 1]);
                self.py[j] = y[i - 1] + t * (y[i] - y[i - 1]);
                j += 1;
            }
            gone += len;
        }
        while j < POINTS {
            self.px[j] = x[n - 1];
            self.py[j] = y[n - 1];
            j += 1;
        }
    }
}
