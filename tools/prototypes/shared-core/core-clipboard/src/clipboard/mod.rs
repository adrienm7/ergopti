//! The history of copies: what is kept, for how long, and what a search finds. Where it is stored, and how a sensitive
//! copy is encrypted, is each system's own; the rules are here, the same for all.

mod rules;

pub use rules::{Kind, Part, Rules, RulesError, KINDS};

use crate::text::split;

const MINUTE_MS: i64 = 60_000;
const DAY_MS: i64 = 86_400_000;
/// No code with the spaces around it is longer.
const CODE_LONGEST: usize = 64;
/// Kept as long as any other copy, and never kept, for the minutes of the codes and of the sensitive copies.
pub const LIKE_OTHERS: i32 = -1;
pub const NEVER: i32 = 0;
/// The beginnings of the files of the pictures copied in other applications.
const IMAGES: [&str; 2] = ["image-", "sealed-"];

/// Every limit of the history, each a setting; clipboard.json gives their defaults.
#[derive(Clone, Debug, PartialEq)]
pub struct Settings {
    /// Days a copy is kept: 0 keeps everything, less than 0 nothing.
    pub days: i32,
    /// The longest copy kept, in characters (Unicode scalar values).
    pub longest: usize,
    /// The most copies (0 for no limit), and the most characters they hold together, pinned ones aside.
    pub most: usize,
    pub heaviest: usize,
    /// Minutes a code and a sensitive copy are kept: LIKE_OTHERS, NEVER, or a count.
    pub code_minutes: i32,
    pub sensitive_minutes: i32,
    /// Whether the copies of a private window are kept, as sensitive ones.
    pub private: bool,
    /// Days a picture copied in another application is kept; 0 as long as the others.
    pub picture_days: i32,
}

/// One copy.
#[derive(Clone, Debug, PartialEq, Default)]
pub struct Clip {
    pub text: String,
    /// When it was copied, in milliseconds since 1970 (UTC), and the offset of local time then, in minutes.
    pub at: i64,
    pub offset_minutes: i32,
    pub pinned: bool,
    /// What the user calls it and the group they put it in: either pins it.
    pub name: String,
    pub group: String,
    /// Its place among the pinned ones once the user has ordered them, from 1; a new one is 0 and comes before.
    pub rank: i32,
    /// The package or bundle of the application, and its name then.
    pub app: String,
    pub label: String,
    /// The file and the type of a picture; empty for a text.
    pub picture: String,
    pub mime: String,
    /// A password or the like: kept for its own time, stored encrypted, found only as « sensible ».
    pub sensitive: bool,
}

/// Where the user is when something is copied.
#[derive(Clone, Debug, Default)]
pub struct Place {
    pub app: String,
    pub label: String,
    /// The application marks the copy as sensitive.
    pub marked: bool,
    /// A password field, a private window.
    pub password: bool,
    pub private: bool,
    /// The device is locked: nothing is kept.
    pub locked: bool,
    pub offset_minutes: i32,
}

/// Why a copy was not kept.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Refused {
    Off,
    Locked,
    Private,
    Sensitive,
    Blank,
    TooLong,
}

/// What the user asks among the copies; empty fields ask for everything.
#[derive(Clone, Debug, Default)]
pub struct Filter {
    pub words: String,
    pub app: Option<String>,
    pub group: Option<String>,
    /// The moments asked, from the first included to the last excluded; `to` 0 asks for every moment.
    pub from: i64,
    pub to: i64,
}

/// The words a search reads that are not in the copy: the days, the months, and what a sensitive copy is called.
#[derive(Clone, Debug)]
pub struct Words {
    /// Sunday first.
    pub weekdays: [String; 7],
    pub months: [String; 12],
    pub sensitive: String,
}

/// The copies, the last one first.
pub struct History {
    pub clips: Vec<Clip>,
    pub settings: Settings,
    rules: Rules,
    words: Words,
}

fn chars(text: &str) -> usize {
    text.chars().count()
}

impl History {
    pub fn new(clips: Vec<Clip>, settings: Settings, rules: Rules, words: Words) -> History {
        History { clips, settings, rules, words }
    }

    pub fn rules(&self) -> &Rules {
        &self.rules
    }

    pub fn kind(&self, clip: &Clip) -> Kind {
        if clip.picture.is_empty() {
            self.rules.kind(&clip.text)
        } else if IMAGES.iter().any(|i| clip.picture.starts_with(i)) {
            Kind::Image
        } else {
            Kind::Picture
        }
    }

    /// Whether what is copied there has something to hide, though the application did not say so.
    fn hides(&self, place: &Place) -> bool {
        place.password || (place.private && self.settings.private)
    }

    /// Whether a copy made there may be kept at all.
    fn takes(&self, place: &Place) -> Result<(), Refused> {
        if self.settings.days < 0 {
            return Err(Refused::Off);
        }
        if place.locked {
            return Err(Refused::Locked);
        }
        if place.private && !self.hides(place) {
            return Err(Refused::Private);
        }
        if (place.marked || self.hides(place)) && self.settings.sensitive_minutes == NEVER {
            return Err(Refused::Sensitive);
        }
        Ok(())
    }

    /// Keeps a text just copied, once and first; one copied again keeps what the user made of it.
    pub fn add(&mut self, text: &str, at: i64, place: &Place) -> Result<(), Refused> {
        self.takes(place)?;
        if text.chars().all(char::is_whitespace) {
            return Err(Refused::Blank);
        }
        if chars(text) > self.settings.longest {
            return Err(Refused::TooLong);
        }
        let mut clip = self.begin(at, place);
        clip.text = text.to_string();
        if let Some(i) = self.clips.iter().position(|k| k.text == text) {
            let before = self.clips.remove(i);
            (clip.pinned, clip.name, clip.group, clip.rank) = (before.pinned, before.name, before.group, before.rank);
            clip.sensitive |= before.sensitive;
        }
        self.clips.insert(0, clip);
        self.bound();
        Ok(())
    }

    /// Keeps a picture, named by the system that stores it.
    pub fn add_picture(&mut self, file: &str, mime: &str, at: i64, place: &Place) -> Result<(), Refused> {
        self.takes(place)?;
        let mut clip = self.begin(at, place);
        clip.picture = file.to_string();
        clip.mime = mime.to_string();
        self.clips.insert(0, clip);
        self.bound();
        Ok(())
    }

    fn begin(&self, at: i64, place: &Place) -> Clip {
        Clip {
            at,
            offset_minutes: place.offset_minutes,
            app: place.app.clone(),
            label: place.label.clone(),
            sensitive: place.marked || self.hides(place),
            ..Clip::default()
        }
    }

    /// Forgets the oldest copies once there are too many, or too heavy together, pinned ones aside.
    fn bound(&mut self) {
        let (mut count, mut heavy) = (0usize, 0usize);
        let (most, heaviest) = (self.settings.most, self.settings.heaviest);
        self.clips.retain(|k| {
            if k.pinned {
                return true;
            }
            count += 1;
            heavy += chars(&k.text);
            (count <= most || most == 0) && heavy <= heaviest
        });
    }

    /// The moment a copy leaves: i64::MAX for one that stays, i64::MIN for one already gone.
    pub fn end(&self, k: &Clip) -> i64 {
        let s = &self.settings;
        let after = |minutes: i32| if minutes == NEVER { i64::MIN } else { k.at + minutes as i64 * MINUTE_MS };
        if s.days < 0 {
            return i64::MIN;
        }
        if k.pinned {
            return i64::MAX;
        }
        let mut end = if s.days > 0 { k.at + s.days as i64 * DAY_MS } else { i64::MAX };
        if k.sensitive && s.sensitive_minutes != LIKE_OTHERS {
            return after(s.sensitive_minutes);
        }
        if s.picture_days > 0 && self.kind(k) == Kind::Image {
            end = end.min(k.at + s.picture_days as i64 * DAY_MS);
        }
        if s.code_minutes != LIKE_OTHERS && chars(&k.text) < CODE_LONGEST && self.kind(k) == Kind::Code {
            end = end.min(after(s.code_minutes));
        }
        end
    }

    /// Forgets what has reached its end; tells whether something went.
    pub fn tidy(&mut self, now: i64) -> bool {
        let before = self.clips.len();
        let ends: Vec<i64> = self.clips.iter().map(|k| self.end(k)).collect();
        let mut i = 0;
        self.clips.retain(|_| {
            i += 1;
            now < ends[i - 1]
        });
        self.clips.len() < before
    }

    /// Removes these copies, given by their place, and gives them back so that the removal can be undone.
    pub fn remove(&mut self, at: &[usize]) -> Vec<Clip> {
        let mut gone = Vec::new();
        let mut i = 0;
        self.clips.retain(|k| {
            let keep = !at.contains(&i);
            i += 1;
            if !keep {
                gone.push(k.clone());
            }
            keep
        });
        gone
    }

    /// Removes everything but the pinned copies, and gives what it removed.
    pub fn clear(&mut self) -> Vec<Clip> {
        let at: Vec<usize> = (0..self.clips.len()).filter(|&i| !self.clips[i].pinned).collect();
        self.remove(&at)
    }

    /// Puts back what was removed, at its place in time.
    pub fn restore(&mut self, clips: Vec<Clip>) {
        self.clips.extend(clips);
        self.clips.sort_by(|a, b| b.at.cmp(&a.at));
    }

    pub fn pin(&mut self, at: usize, pinned: bool) {
        self.clips[at].pinned = pinned;
    }

    /// Names a copy or puts it in a group: it is then one to keep.
    pub fn sort(&mut self, at: usize, name: &str, group: &str) {
        let k = &mut self.clips[at];
        k.name = name.trim().to_string();
        k.group = group.trim().to_string();
        if !k.name.is_empty() || !k.group.is_empty() {
            k.pinned = true;
        }
    }

    pub fn rank(&mut self, at: usize, rank: i32) {
        self.clips[at].rank = rank;
    }

    /// What a search finds a copy by: its name, its group, its text (a word for a sensitive one), its kind, its
    /// application, its day and its month.
    pub fn words(&self, clip: &Clip) -> Vec<String> {
        let local = clip.at + clip.offset_minutes as i64 * MINUTE_MS;
        let days = local.div_euclid(DAY_MS);
        let weekday = &self.words.weekdays[(days + 4).rem_euclid(7) as usize];
        let month = &self.words.months[month_of(days) - 1];
        let kind = self.rules.name(self.kind(clip));
        let of = if clip.sensitive { &self.words.sensitive } else { &clip.text };
        split(&format!("{} {} {of} {kind} {} {weekday} {month}", clip.name, clip.group, clip.label))
    }

    /// The places of the copies asked, the pinned ones first in their ranks.
    pub fn search(&self, filter: &Filter) -> Vec<usize> {
        let asked = split(&filter.words);
        let keeps = |k: &Clip| {
            if filter.to != 0 && (k.at < filter.from || k.at >= filter.to) {
                return false;
            }
            if filter.app.as_ref().is_some_and(|a| *a != k.app) || filter.group.as_ref().is_some_and(|g| *g != k.group) {
                return false;
            }
            if asked.is_empty() {
                return true;
            }
            let words = self.words(k);
            asked.iter().all(|w| words.iter().any(|x| x.starts_with(w.as_str())))
        };
        let kept: Vec<usize> = (0..self.clips.len()).filter(|&i| keeps(&self.clips[i])).collect();
        let mut pinned: Vec<usize> = kept.iter().copied().filter(|&i| self.clips[i].pinned).collect();
        pinned.sort_by_key(|&i| self.clips[i].rank);
        pinned.extend(kept.iter().copied().filter(|&i| !self.clips[i].pinned));
        pinned
    }

    /// The applications copied from, the one used the most first, each once.
    pub fn apps(&self) -> Vec<String> {
        let mut l: Vec<(String, usize)> = Vec::new();
        for k in &self.clips {
            if k.app.is_empty() {
                continue;
            }
            match l.iter_mut().find(|(a, _)| *a == k.app) {
                Some(found) => found.1 += 1,
                None => l.push((k.app.clone(), 1)),
            }
        }
        l.sort_by(|a, b| b.1.cmp(&a.1));
        l.into_iter().map(|(a, _)| a).collect()
    }

    /// The names of the groups, in the order of the alphabet: accents and capitals only part two that are alike.
    pub fn groups(&self) -> Vec<String> {
        let mut l: Vec<String> = Vec::new();
        for k in &self.clips {
            if !k.group.is_empty() && !l.contains(&k.group) {
                l.push(k.group.clone());
            }
        }
        l.sort_by(|a, b| crate::text::fold(a).cmp(&crate::text::fold(b)).then(a.cmp(b)));
        l
    }

    /// The sensitive copies still in their time, the last one first: a password field offers them.
    pub fn secrets(&self, now: i64) -> Vec<usize> {
        (0..self.clips.len()).filter(|&i| self.clips[i].sensitive && now < self.end(&self.clips[i])).collect()
    }
}

/// The month, from 1, of a day counted from 1970 (the civil calendar of Howard Hinnant).
fn month_of(days: i64) -> usize {
    let z = days + 719_468;
    let era = z.div_euclid(146_097);
    let doe = z - era * 146_097;
    let yoe = (doe - doe / 1460 + doe / 36_524 - doe / 146_096) / 365;
    let doy = doe - (365 * yoe + yoe / 4 - yoe / 100);
    let mp = (5 * doy + 2) / 153;
    (if mp < 10 { mp + 3 } else { mp - 9 }) as usize
}

#[cfg(test)]
mod tests {
    use super::month_of;

    #[test]
    fn months() {
        assert_eq!(month_of(0), 1);
        assert_eq!(month_of(1_798_761_600_000 / 86_400_000), 1);
        assert_eq!(month_of(59), 3);
        assert_eq!(month_of(-1), 12);
    }
}
