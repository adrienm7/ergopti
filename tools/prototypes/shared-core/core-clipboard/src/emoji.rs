//! The emojis of Unicode and the search among them: by the words typed, by a word that names one, by what is used the
//! most. Reads the two files of the touch-keyboard package; which emojis a font can draw is the system's to say.

use crate::text::{fold, split};
use std::cmp::Ordering;
use std::collections::{HashMap, HashSet};

/// Words of the search that stand in every sentence and would bring an emoji each time.
const VAGUE: &[&str] = &[
    "tres", "plus", "bien", "tout", "tous", "avec", "dans", "pour", "sans", "chez", "super", "comme", "fait", "bon",
    "bonne", "grand", "petit", "very", "with", "good", "well", "this", "that", "have", "from", "your", "what", "like",
    "nice", "more", "over", "open", "down", "back", "left", "right",
];
/// The least letters of a keyword that names an emoji, and of any word that names one.
const KEYWORD: usize = 4;
const SHORTEST: usize = 3;
const FIRST_TONE: u32 = 0x1f3fb;
/// After this many days, one use counts for half; the most counts kept.
pub const HALF_LIFE_DAYS: f64 = 14.0;
pub const MOST_COUNTS: usize = 100;
const DAY_MS: f64 = 86_400_000.0;

/// One emoji of the list.
#[derive(Debug, Clone)]
pub struct Emoji {
    pub text: String,
    pub name: String,
    pub tones: Vec<String>,
    pub group: usize,
    /// Its names « ; »-separated then its keywords, each padded with spaces, as the search reads them.
    names: String,
    words: String,
}

/// Why the files cannot be read.
#[derive(Debug, PartialEq, Eq)]
pub enum CatalogError {
    Line(usize),
    Words { lines: usize, emojis: usize },
}

/// The whole list: it never changes while a keyboard runs.
pub struct Catalog {
    pub groups: Vec<String>,
    pub all: Vec<Emoji>,
    /// Whether the font of this system draws each emoji, and each of its tones.
    shown: Vec<bool>,
    tone_shown: HashSet<String>,
    /// Every word that names an emoji by itself.
    naming: HashSet<String>,
    usual: Vec<String>,
    tone_names: Vec<String>,
}

impl Catalog {
    /// `list`: « emoji TAB name TAB tones » lines under « # group » ones, the first line naming the versions.
    /// `words`: one line per emoji, its names « ; »-separated, « | », then its keywords.
    /// `usual`: what most people write the most, space-separated; `tones`: the names of the five skin tones.
    pub fn new(list: &str, words: &str, usual: &str, tones: &[&str]) -> Result<Catalog, CatalogError> {
        let mut groups = Vec::new();
        let mut all = Vec::new();
        for (n, line) in list.split('\n').enumerate().skip(1) {
            if line.is_empty() {
                continue;
            }
            if let Some(group) = line.strip_prefix("# ") {
                groups.push(group.to_string());
                continue;
            }
            let mut f = line.split('\t');
            let (Some(text), Some(name)) = (f.next(), f.next()) else { return Err(CatalogError::Line(n + 1)) };
            if groups.is_empty() {
                return Err(CatalogError::Line(n + 1));
            }
            let tones = f.next().map(|t| t.split(' ').filter(|s| !s.is_empty()).map(String::from).collect());
            all.push(Emoji {
                text: text.to_string(),
                name: name.to_string(),
                tones: tones.unwrap_or_default(),
                group: groups.len() - 1,
                names: String::new(),
                words: String::new(),
            });
        }
        let lines: Vec<&str> = words.strip_suffix('\n').unwrap_or(words).split('\n').collect();
        if lines.len() != all.len() {
            return Err(CatalogError::Words { lines: lines.len(), emojis: all.len() });
        }
        for (e, l) in all.iter_mut().zip(&lines) {
            let (names, keywords) = l.split_once('|').unwrap_or((l, ""));
            e.names = format!(" {} ", names.replace(';', " ; "));
            e.words = format!(" {keywords} ");
        }
        let naming = naming(&all);
        let shown = vec![true; all.len()];
        let tone_shown = all.iter().flat_map(|e| e.tones.iter().cloned()).collect();
        Ok(Catalog {
            groups,
            all,
            shown,
            tone_shown,
            naming,
            usual: usual.split(' ').filter(|s| !s.is_empty()).map(String::from).collect(),
            tone_names: tones.iter().map(|s| s.to_string()).collect(),
        })
    }

    /// Keeps only what the font draws: a test of each emoji and of each skin tone.
    pub fn draw(&mut self, draws: impl Fn(&str) -> bool) {
        for (i, e) in self.all.iter().enumerate() {
            self.shown[i] = draws(&e.text);
        }
        self.tone_shown = self.all.iter().flat_map(|e| e.tones.iter()).filter(|t| draws(t)).cloned().collect();
    }

    pub fn is_shown(&self, at: usize) -> bool {
        self.shown[at]
    }

    /// The place of the emoji itself, when the font draws it.
    pub fn get(&self, text: &str) -> Option<usize> {
        self.all.iter().position(|e| e.text == text).filter(|&i| self.shown[i])
    }

    /// The emoji without skin tone, then each of its tones that the font draws; none when it has no tone.
    pub fn tones(&self, at: usize) -> Vec<String> {
        let e = &self.all[at];
        let mut l: Vec<String> = e.tones.iter().filter(|t| self.tone_shown.contains(*t)).cloned().collect();
        if !l.is_empty() {
            l.insert(0, e.text.clone());
        }
        l
    }

    /// The name of the emoji as written, with its skin tones.
    pub fn named_as(&self, at: usize, written: &str) -> String {
        let mut b = self.all[at].name.clone();
        for c in written.chars() {
            let tone = (c as u32).wrapping_sub(FIRST_TONE) as usize;
            if let Some(name) = self.tone_names.get(tone) {
                b.push_str(", ");
                b.push_str(name);
            }
        }
        b
    }

    /// The rank of an emoji among the usual ones, after all of them when it is not one.
    fn usual(&self, text: &str) -> usize {
        self.usual.iter().position(|u| u == text).unwrap_or(self.usual.len())
    }

    /// The emojis that have every word typed, or words that begin so. Whole words come first, then what is used the
    /// most, then the usual ones in their order, then those whose name says little else, then the order of Unicode.
    pub fn find(&self, typed: &str, uses: &Uses, now_ms: f64) -> Vec<usize> {
        let asked = split(typed);
        if asked.is_empty() {
            return Vec::new();
        }
        let starts: Vec<String> = asked.iter().map(|w| format!(" {w}")).collect();
        let wholes: Vec<String> = starts.iter().map(|w| format!("{w} ")).collect();
        let mut found = Vec::new();
        for (i, e) in self.all.iter().enumerate() {
            if !self.shown[i] {
                continue;
            }
            // A whole word is also a beginning: most emojis fail the cheaper test first.
            if !e.has(&starts) {
                continue;
            }
            let whole = e.has(&wholes);
            {
                found.push((whole, uses.score(&e.text, now_ms), self.usual(&e.text), e.length(&asked, whole), i));
            }
        }
        found.sort_by(|a, b| {
            b.0.cmp(&a.0)
                .then(b.1.partial_cmp(&a.1).unwrap_or(Ordering::Equal))
                .then(a.2.cmp(&b.2))
                .then(a.3.cmp(&b.3))
                .then(a.4.cmp(&b.4))
        });
        found.into_iter().map(|f| f.4).collect()
    }

    /// The emojis a word names by itself, the usual ones first; none for a word that says too little.
    pub fn named(&self, word: &str, uses: &Uses, now_ms: f64, most: usize) -> Vec<usize> {
        let w = fold(word);
        if w.chars().count() < SHORTEST || !self.naming.contains(&w) || VAGUE.contains(&w.as_str()) {
            return Vec::new();
        }
        let long = w.chars().count() >= KEYWORD;
        let (inside, first, last, keyword) = (format!("; {w} ;"), format!(" {w} ;"), format!("; {w} "), format!(" {w} "));
        self.find(&w, uses, now_ms)
            .into_iter()
            .filter(|&i| {
                let e = &self.all[i];
                e.names.contains(&inside)
                    || e.names.starts_with(&first)
                    || e.names.ends_with(&last)
                    || (long && e.words.contains(&keyword))
            })
            .take(most)
            .collect()
    }
}

impl Emoji {
    /// Whether each of these texts is in the names or in the words.
    fn has(&self, asked: &[String]) -> bool {
        asked.iter().all(|w| self.names.contains(w.as_str()) || self.words.contains(w.as_str()))
    }

    /// How many words the shortest name with all these words has.
    fn length(&self, asked: &[String], whole: bool) -> usize {
        self.names
            .split(';')
            .filter(|n| {
                asked.iter().all(|w| {
                    let needle = if whole { format!(" {w} ") } else { format!(" {w}") };
                    n.contains(&needle)
                })
            })
            .map(|n| n.split(' ').filter(|s| !s.is_empty()).count())
            .min()
            .unwrap_or(usize::MAX)
    }
}

/// Every word that names an emoji by itself: a whole name, or a keyword of four letters or more.
fn naming(all: &[Emoji]) -> HashSet<String> {
    let mut found = HashSet::new();
    for e in all {
        for name in e.names.split(';') {
            let name = name.trim();
            if !name.is_empty() && !name.contains(' ') {
                found.insert(name.to_string());
            }
        }
        for w in e.words.split(' ') {
            if w.chars().count() >= KEYWORD {
                found.insert(w.to_string());
            }
        }
    }
    found
}

/// How often each emoji is written: a count that fades by half every 14 days, kept as its value at a day.
#[derive(Debug, Default, Clone)]
pub struct Uses {
    counts: HashMap<String, (f64, f64)>,
}

/// Java compares texts by their UTF-16 units: so do the ties, so that every system ranks them alike.
fn utf16_cmp(a: &str, b: &str) -> Ordering {
    a.encode_utf16().cmp(b.encode_utf16())
}

impl Uses {
    /// Reads « emoji score day; » records, the day counted from 1970; an unreadable record is an error.
    pub fn parse(text: &str) -> Result<Uses, usize> {
        let mut counts = HashMap::new();
        for (n, record) in text.split(';').enumerate() {
            if record.is_empty() {
                continue;
            }
            let f: Vec<&str> = record.split(' ').collect();
            let (Some(score), Some(day)) = (f.get(1).and_then(|s| s.parse().ok()), f.get(2).and_then(|s| s.parse().ok()))
            else {
                return Err(n);
            };
            counts.insert(f[0].to_string(), (score, day));
        }
        Ok(Uses { counts })
    }

    /// The records, the strongest first, as `parse` reads them.
    pub fn write(&self, now_ms: f64) -> String {
        self.ranked(now_ms / DAY_MS)
            .iter()
            .map(|e| {
                let (score, day) = self.counts[e];
                format!("{e} {score:?} {day:?};")
            })
            .collect()
    }

    pub fn score(&self, emoji: &str, now_ms: f64) -> f64 {
        self.at(emoji, now_ms / DAY_MS)
    }

    fn at(&self, emoji: &str, day: f64) -> f64 {
        self.counts.get(emoji).map_or(0.0, |&(score, at)| score * 2f64.powf((at - day) / HALF_LIFE_DAYS))
    }

    /// Counts one use of the emoji, without its skin tone; the ones that faded the most are forgotten.
    pub fn use_one(&mut self, emoji: &str, now_ms: f64) {
        let day = now_ms / DAY_MS;
        let score = self.at(emoji, day) + 1.0;
        self.counts.insert(emoji.to_string(), (score, day));
        for gone in self.ranked(day).into_iter().skip(MOST_COUNTS) {
            self.counts.remove(&gone);
        }
    }

    fn ranked(&self, day: f64) -> Vec<String> {
        let mut l: Vec<String> = self.counts.keys().cloned().collect();
        l.sort_by(|a, b| {
            self.at(b, day).partial_cmp(&self.at(a, day)).unwrap_or(Ordering::Equal).then_with(|| utf16_cmp(a, b))
        });
        l
    }

    /// The most used emojis that the catalog shows, completed by the usual ones.
    pub fn most(&self, catalog: &Catalog, now_ms: f64, count: usize) -> Vec<usize> {
        let mut seen = HashSet::new();
        let mut l = Vec::new();
        for text in self.ranked(now_ms / DAY_MS).iter().chain(catalog.usual.iter()) {
            if l.len() == count {
                break;
            }
            if let Some(i) = catalog.get(text) {
                if seen.insert(i) {
                    l.push(i);
                }
            }
        }
        l
    }
}
