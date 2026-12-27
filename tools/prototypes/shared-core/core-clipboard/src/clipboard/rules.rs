//! The rules of clipboard.json, read once: what a copy is, the parts it holds, and the trackers of its links.

use fancy_regex::Regex;
use serde_json::Value;

/// What a copy is, in the order the system names them.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Kind {
    Text,
    Link,
    Mail,
    Color,
    Code,
    Phone,
    Date,
    Amount,
    Picture,
    Image,
}

pub const KINDS: [&str; 10] = ["text", "link", "mail", "color", "code", "phone", "date", "amount", "picture", "image"];

impl Kind {
    pub fn id(self) -> &'static str {
        KINDS[self as usize]
    }

    fn of(id: &str) -> Option<Kind> {
        use Kind::*;
        [Text, Link, Mail, Color, Code, Phone, Date, Amount, Picture, Image].into_iter().find(|k| k.id() == id)
    }
}

/// A part of a copy: its kind and its place, in bytes of the text given.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Part {
    pub kind: Kind,
    pub from: usize,
    pub to: usize,
}

/// Why clipboard.json cannot be read.
#[derive(Debug)]
pub struct RulesError(pub String);

/// A site as clipboard.json writes it: « amazon.* » is that site in every country.
struct Site(String);

impl Site {
    fn is(&self, host: &str) -> bool {
        let h = format!(".{host}");
        let s = format!(".{}", self.0);
        let Some(stem) = s.strip_suffix('*') else { return h.ends_with(&s) };
        let Some(at) = h.rfind(stem) else { return false };
        country(&h[at + stem.len()..])
    }
}

/// [a-z]{2,3}(\.[a-z]{2})?
fn country(t: &str) -> bool {
    let low = |s: &str, n: std::ops::RangeInclusive<usize>| n.contains(&s.len()) && s.bytes().all(|b| b.is_ascii_lowercase());
    match t.split_once('.') {
        None => low(t, 2..=3),
        Some((a, b)) => low(a, 2..=3) && low(b, 2..=2),
    }
}

/// Names of parameters: one ending with « * » names all those that begin so.
struct Names(Vec<String>);

impl Names {
    fn has(&self, name: &str) -> bool {
        self.0.iter().any(|s| match s.strip_suffix('*') {
            Some(start) => name.starts_with(start),
            None => name == s,
        })
    }
}

pub struct Rules {
    pub(super) names: Vec<String>,
    whole: Vec<(Kind, Pattern)>,
    parts: Vec<(Kind, Pattern, bool)>,
    pub(super) recognized_up_to: usize,
    parts_most: usize,
    parts_up_to: usize,
    everywhere: Names,
    sites: Vec<(Site, Names)>,
    paths: Vec<(Site, Pattern)>,
    redirects: Vec<(Site, String, Vec<String>)>,
    link: usize,
    address: Regex,
}

/// Java's \d and \w are ASCII: the same patterns mean the same everywhere.
fn java(pattern: &str) -> String {
    let mut out = String::with_capacity(pattern.len());
    let (mut inside, mut chars) = (false, pattern.chars().peekable());
    while let Some(c) = chars.next() {
        match c {
            '\\' => {
                let Some(n) = chars.next() else { break };
                let class = match n {
                    'd' => Some("0-9"),
                    'w' => Some("0-9A-Za-z_"),
                    _ => None,
                };
                match class {
                    Some(c) if inside => out.push_str(c),
                    Some(c) => {
                        out.push('[');
                        out.push_str(c);
                        out.push(']');
                    }
                    None => {
                        out.push('\\');
                        out.push(n);
                    }
                }
            }
            '[' if !inside => {
                inside = true;
                out.push(c);
                if chars.peek() == Some(&'^') {
                    out.push(chars.next().unwrap());
                }
                if chars.peek() == Some(&']') {
                    out.push(chars.next().unwrap());
                }
            }
            ']' if inside => {
                inside = false;
                out.push(c);
            }
            c => out.push(c),
        }
    }
    out
}

/// The same pattern without its lookarounds, its backreferences matching anything: it finds every place where the
/// pattern can match, and more, with the quick engine.
fn loose(pattern: &str) -> String {
    let b: Vec<char> = pattern.chars().collect();
    let mut out = String::new();
    let mut i = 0;
    while i < b.len() {
        let c = b[i];
        if c == '\\' && i + 1 < b.len() {
            if b[i + 1].is_ascii_digit() && b[i + 1] != '0' {
                out.push_str("(?s:.*?)");
            } else {
                out.push(c);
                out.push(b[i + 1]);
            }
            i += 2;
            continue;
        }
        let around = c == '(' && b.get(i + 1) == Some(&'?') && {
            let n = b.get(i + 2).copied();
            n == Some('=') || n == Some('!') || (n == Some('<') && matches!(b.get(i + 3), Some('=') | Some('!')))
        };
        if around {
            let (mut depth, mut j, mut class) = (0, i, false);
            while j < b.len() {
                match b[j] {
                    '\\' => j += 1,
                    '[' if !class => class = true,
                    ']' if class => class = false,
                    '(' if !class => depth += 1,
                    ')' if !class => {
                        depth -= 1;
                        if depth == 0 {
                            break;
                        }
                    }
                    _ => {}
                }
                j += 1;
            }
            i = j + 1;
            continue;
        }
        out.push(c);
        i += 1;
    }
    out
}

/// A pattern of clipboard.json, and its quick superset.
pub(super) struct Pattern {
    strict: Regex,
    quick: regex::Regex,
}

/// One match: its whole place, and that of the group « it » when there is one.
pub(super) struct Found {
    pub start: usize,
    pub end: usize,
    pub it: Option<(usize, usize)>,
}

impl Pattern {
    fn new(pattern: &str, whole: bool) -> Result<Pattern, RulesError> {
        let p = java(pattern);
        let (strict, quick) = if whole { (format!("^(?:{p})$"), format!("^(?:{})$", loose(&p))) } else { (p.clone(), loose(&p)) };
        Ok(Pattern {
            strict: Regex::new(&strict).map_err(|e| RulesError(format!("{pattern}: {e}")))?,
            quick: regex::Regex::new(&quick).map_err(|e| RulesError(format!("{pattern} (quick): {e}")))?,
        })
    }

    pub(super) fn is_match(&self, t: &str) -> bool {
        self.quick.is_match(t) && self.strict.is_match(t).unwrap_or(false)
    }

    /// Every match from the left, as Java's Matcher.find gives them.
    pub(super) fn all(&self, t: &str) -> Vec<Found> {
        let mut found = Vec::new();
        let mut pos = 0;
        while pos <= t.len() {
            let Some(q) = self.quick.find_at(t, pos) else { break };
            let Ok(Some(c)) = self.strict.captures_from_pos(t, q.start()) else { break };
            let m = c.get(0).unwrap();
            found.push(Found { start: m.start(), end: m.end(), it: c.name("it").map(|i| (i.start(), i.end())) });
            pos = if m.end() > m.start() { m.end() } else { m.end() + t[m.end()..].chars().next().map_or(1, char::len_utf8) };
        }
        found
    }

    pub(super) fn replace_all(&self, t: &str) -> String {
        let mut out = String::new();
        let mut last = 0;
        for f in self.all(t) {
            out.push_str(&t[last..f.start]);
            last = f.end;
        }
        out.push_str(&t[last..]);
        out
    }
}

fn regex(pattern: &str, whole: bool) -> Result<Pattern, RulesError> {
    Pattern::new(pattern, whole)
}

fn strings(v: &Value, what: &str) -> Result<Vec<String>, RulesError> {
    v.as_array()
        .ok_or_else(|| RulesError(format!("{what}: no list")))?
        .iter()
        .map(|s| s.as_str().map(String::from).ok_or_else(|| RulesError(format!("{what}: not a text"))))
        .collect()
}

fn text<'a>(v: &'a Value, what: &str) -> Result<&'a str, RulesError> {
    v.as_str().ok_or_else(|| RulesError(format!("{what}: not a text")))
}

fn count(v: &Value, what: &str) -> Result<usize, RulesError> {
    v.as_u64().map(|n| n as usize).ok_or_else(|| RulesError(format!("{what}: not a count")))
}

/// What any text of a kind holds: most copies have no digit, no « @ », no link, and need no pattern tried.
fn may_be(kind: Kind, text: &str) -> bool {
    match kind {
        Kind::Code | Kind::Phone | Kind::Date | Kind::Amount => text.bytes().any(|b| b.is_ascii_digit()),
        Kind::Mail => text.contains('@'),
        Kind::Link => text.contains("://") || text.as_bytes().windows(4).any(|w| w.eq_ignore_ascii_case(b"www.")),
        Kind::Color => text.contains('#'),
        _ => true,
    }
}

impl Rules {
    /// Reads clipboard.json.
    pub fn new(json: &str) -> Result<Rules, RulesError> {
        let v: Value = serde_json::from_str(json).map_err(|e| RulesError(e.to_string()))?;
        let kinds = &v["kinds"];
        let mut names = Vec::new();
        for id in KINDS {
            names.push(text(&kinds[id]["name"], id)?.to_string());
        }
        let mut whole = Vec::new();
        for id in ["link", "mail", "color", "code"] {
            whole.push((Kind::of(id).unwrap(), regex(text(&kinds[id]["pattern"], id)?, true)?));
        }
        let mut parts = Vec::new();
        for p in v["parts"].as_array().ok_or_else(|| RulesError("parts".into()))? {
            let id = text(&p["kind"], "parts")?;
            let kind = Kind::of(id).ok_or_else(|| RulesError(format!("parts: no kind {id}")))?;
            let pattern = text(&p["pattern"], id)?;
            parts.push((kind, regex(pattern, false)?, pattern.contains("(?<it>")));
            whole.push((kind, regex(pattern, true)?));
        }
        let t = &v["trackers"];
        let mut sites = Vec::new();
        for s in t["sites"].as_array().ok_or_else(|| RulesError("sites".into()))? {
            sites.push((Site(text(&s["site"], "sites")?.into()), Names(strings(&s["names"], "sites")?)));
        }
        let mut paths = Vec::new();
        for s in t["paths"].as_array().ok_or_else(|| RulesError("paths".into()))? {
            paths.push((Site(text(&s["site"], "paths")?.into()), regex(text(&s["pattern"], "paths")?, false)?));
        }
        let mut redirects = Vec::new();
        for s in t["redirects"].as_array().ok_or_else(|| RulesError("redirects".into()))? {
            let names = strings(&s["names"], "redirects")?;
            redirects.push((Site(text(&s["site"], "redirects")?.into()), text(&s["path"], "redirects")?.into(), names));
        }
        let link = parts.iter().position(|p| p.0 == Kind::Link).ok_or_else(|| RulesError("no link part".into()))?;
        Ok(Rules {
            names,
            whole,
            parts,
            recognized_up_to: count(&v["recognizedUpTo"], "recognizedUpTo")?,
            parts_most: count(&v["partsMost"], "partsMost")?,
            parts_up_to: count(&v["partsUpTo"], "partsUpTo")?,
            everywhere: Names(strings(&t["everywhere"], "everywhere")?),
            sites,
            paths,
            redirects,
            link,
            address: Regex::new(r"(?i)^((?:https?://)?([^/?#]+))([^?#]*)(?:\?([^#]*))?(?:#(.*))?$").unwrap(),
        })
    }

    /// The name of a kind, as a search finds it.
    pub fn name(&self, kind: Kind) -> &str {
        &self.names[kind as usize]
    }

    /// What a whole text copied is, without the white space around it.
    pub fn kind(&self, text: &str) -> Kind {
        if text.chars().nth(self.recognized_up_to).is_some() {
            return Kind::Text;
        }
        let t = text.trim_matches(char::is_whitespace);
        self.whole.iter().find(|(k, r)| may_be(*k, t) && r.is_match(t)).map_or(Kind::Text, |(k, _)| *k)
    }

    /// The parts of a text worth pasting alone, the codes first, then in their order; none when the text is one.
    pub fn parts(&self, text: &str) -> Vec<Part> {
        let mut l: Vec<Part> = Vec::new();
        if text.chars().nth(self.parts_up_to).is_some() {
            return l;
        }
        let all = text.trim_matches(char::is_whitespace);
        let start = all.as_ptr() as usize - text.as_ptr() as usize;
        for (kind, re, inside) in &self.parts {
            if !may_be(*kind, all) {
                continue;
            }
            for f in re.all(all) {
                if l.len() >= self.parts_most {
                    break;
                }
                let place = if *inside { f.it } else { Some((f.start, f.end)) };
                let Some((from, to)) = place else { continue };
                if all[from..to].chars().count() == all.chars().count() {
                    return Vec::new();
                }
                let p = Part { kind: *kind, from: start + from, to: start + to };
                let free = l.iter().all(|o| !(p.from < o.to && o.from < p.to) && text[o.from..o.to] != text[p.from..p.to]);
                if free {
                    l.push(p);
                }
            }
        }
        l.sort_by_key(|p| (p.kind != Kind::Code, p.from));
        l
    }

    /// The text with every link cleaned of what only tells who follows whom.
    pub fn clean(&self, text: &str) -> String {
        if text.chars().nth(self.parts_up_to).is_some() || !(text.contains("://") || text.contains("www.")) {
            return text.to_string();
        }
        let mut out = String::with_capacity(text.len());
        let mut last = 0;
        for f in self.parts[self.link].1.all(text) {
            out.push_str(&text[last..f.start]);
            out.push_str(&self.link_clean(&text[f.start..f.end], 3));
            last = f.end;
        }
        out.push_str(&text[last..]);
        out
    }

    fn link_clean(&self, address: &str, deep: u32) -> String {
        let Ok(Some(c)) = self.address.captures(address) else { return address.to_string() };
        let get = |i: usize| c.get(i).map(|m| m.as_str());
        let (start, site, mut path) = (get(1).unwrap_or(""), get(2).unwrap_or("").to_lowercase(), get(3).unwrap_or("").to_string());
        let (asked, place) = (get(4), get(5));
        if deep > 0 {
            if let Some(behind) = self.behind(&site, &path, asked) {
                return self.link_clean(&behind, deep - 1);
            }
        }
        for (s, re) in &self.paths {
            if s.is(&site) {
                path = re.replace_all(&path);
            }
        }
        let left = asked.map(|a| self.kept(&site, a)).unwrap_or_default();
        let end = place.map(|p| if p.contains('=') { self.kept(&site, p) } else { p.to_string() });
        let mut out = format!("{start}{path}");
        if let Some(a) = asked {
            if !(left.is_empty() && !a.is_empty()) {
                out.push('?');
                out.push_str(&left);
            }
        }
        if let (Some(e), Some(p)) = (end, place) {
            if !(e.is_empty() && !p.is_empty()) {
                out.push('#');
                out.push_str(&e);
            }
        }
        out
    }

    /// Java's split drops the empty texts at the end.
    fn pieces(asked: &str) -> Vec<&str> {
        let mut l: Vec<&str> = asked.split('&').collect();
        while l.len() > 1 && l.last() == Some(&"") {
            l.pop();
        }
        if l == [""] && asked.is_empty() {
            return l;
        }
        if l.iter().all(|s| s.is_empty()) {
            return Vec::new();
        }
        l
    }

    fn kept(&self, site: &str, asked: &str) -> String {
        Rules::pieces(asked)
            .into_iter()
            .filter(|one| !self.follows(site, &one.split('=').next().unwrap_or("").to_lowercase()))
            .collect::<Vec<_>>()
            .join("&")
    }

    fn follows(&self, site: &str, name: &str) -> bool {
        self.everywhere.has(name) || self.sites.iter().any(|(s, n)| s.is(site) && n.has(name))
    }

    /// The address a page that only leads there carries.
    fn behind(&self, site: &str, path: &str, asked: Option<&str>) -> Option<String> {
        let asked = asked?;
        for (s, p, names) in &self.redirects {
            if !s.is(site) || path != p {
                continue;
            }
            for name in names {
                for one in Rules::pieces(asked) {
                    let Some((n, value)) = one.split_once('=') else { continue };
                    if n != name {
                        continue;
                    }
                    if let Some(to) = decoded(value) {
                        let low = to.to_ascii_lowercase();
                        let web = low.starts_with("http://") || low.starts_with("https://");
                        let rest = to.split_once("://").map_or("", |r| r.1);
                        if web && !rest.is_empty() && !to.contains(char::is_whitespace) {
                            return Some(to);
                        }
                    }
                }
            }
        }
        None
    }
}

/// A value of a form: « + » is a space, « %41 » a byte; a lone « % » is no value.
fn decoded(s: &str) -> Option<String> {
    let b = s.as_bytes();
    let mut out = Vec::with_capacity(b.len());
    let mut i = 0;
    while i < b.len() {
        match b[i] {
            b'+' => out.push(b' '),
            b'%' => {
                let hex = |c: u8| (c as char).to_digit(16);
                let (Some(h), Some(l)) = (b.get(i + 1).and_then(|&c| hex(c)), b.get(i + 2).and_then(|&c| hex(c))) else {
                    return None;
                };
                out.push((h * 16 + l) as u8);
                i += 2;
            }
            c => out.push(c),
        }
        i += 1;
    }
    Some(String::from_utf8_lossy(&out).into_owned())
}
