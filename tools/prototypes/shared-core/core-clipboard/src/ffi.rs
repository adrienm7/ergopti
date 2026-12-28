//! The C interface of the clipboard, emoji and glide engines: UTF-8 bytes with their length in, indices, numbers or
//! UTF-8 bytes out into the caller's buffers. A handle is made and freed by the same pair of functions; nothing else
//! crosses the boundary. A text that is not UTF-8, or a buffer too small, is an answer, never a crash.

use crate::clipboard::{Clip, Filter, History, Place, Rules, Settings, Words};
use crate::{emoji, glide};
use std::slice;

/// Gives a negative count: the buffer was too small, and this is the room needed.
fn put(bytes: &[u8], out: *mut u8, capacity: usize) -> i64 {
    if bytes.len() > capacity || (out.is_null() && !bytes.is_empty()) {
        return -(bytes.len() as i64);
    }
    // SAFETY: the caller gives `capacity` writable bytes at `out`.
    unsafe { std::ptr::copy_nonoverlapping(bytes.as_ptr(), out, bytes.len()) };
    bytes.len() as i64
}

fn put_indices(found: &[usize], out: *mut u32, capacity: usize) -> i64 {
    let n = found.len().min(capacity);
    if n > 0 && out.is_null() {
        return -1;
    }
    for (i, &f) in found.iter().take(n).enumerate() {
        // SAFETY: the caller gives `capacity` writable numbers at `out`.
        unsafe { *out.add(i) = f as u32 };
    }
    n as i64
}

/// # Safety
/// `p` holds `n` readable bytes, or is null with `n` 0.
unsafe fn text<'a>(p: *const u8, n: usize) -> Option<&'a str> {
    if n == 0 {
        return Some("");
    }
    if p.is_null() {
        return None;
    }
    std::str::from_utf8(slice::from_raw_parts(p, n)).ok()
}

// ======= Clipboard =======

/// The history of copies, and the copies removed last for an undo.
pub struct ClipboardHandle {
    history: History,
    removed: Vec<Clip>,
}

/// Flags of a copy: pinned, sensitive; and, where it is made, marked sensitive by its application, a password field,
/// a private window, a locked device.
pub const CLIP_PINNED: u32 = 1;
pub const CLIP_SENSITIVE: u32 = 2;
pub const CLIP_MARKED: u32 = 4;
pub const CLIP_PASSWORD: u32 = 8;
pub const CLIP_PRIVATE: u32 = 16;
pub const CLIP_LOCKED: u32 = 32;

/// The limits, in the order of `Settings`: days, longest, most, heaviest, code minutes, sensitive minutes, private
/// (0 or 1), picture days.
pub const LIMITS: usize = 8;

fn settings(l: &[i64]) -> Settings {
    Settings {
        days: l[0] as i32,
        longest: l[1].max(0) as usize,
        most: l[2].max(0) as usize,
        heaviest: l[3].max(0) as usize,
        code_minutes: l[4] as i32,
        sensitive_minutes: l[5] as i32,
        private: l[6] != 0,
        picture_days: l[7] as i32,
    }
}

/// A history with the rules of clipboard.json and these limits. `words`: seven weekdays from Sunday, twelve months,
/// then the word a sensitive copy is found by, one per line. Null when a text is unreadable.
///
/// # Safety
/// Every pointer holds its length of readable bytes or numbers; `limits` holds LIMITS numbers.
#[no_mangle]
pub unsafe extern "C" fn ergopti_clipboard_new(
    rules: *const u8,
    rules_length: usize,
    words: *const u8,
    words_length: usize,
    limits: *const i64,
) -> *mut ClipboardHandle {
    let (Some(rules), Some(words)) = (text(rules, rules_length), text(words, words_length)) else {
        return std::ptr::null_mut();
    };
    let lines: Vec<String> = words.split('\n').map(String::from).collect();
    if lines.len() != 20 || limits.is_null() {
        return std::ptr::null_mut();
    }
    let words = Words {
        weekdays: std::array::from_fn(|i| lines[i].clone()),
        months: std::array::from_fn(|i| lines[7 + i].clone()),
        sensitive: lines[19].clone(),
    };
    let Ok(rules) = Rules::new(rules) else { return std::ptr::null_mut() };
    let history = History::new(Vec::new(), settings(slice::from_raw_parts(limits, LIMITS)), rules, words);
    Box::into_raw(Box::new(ClipboardHandle { history, removed: Vec::new() }))
}

/// # Safety
/// `h` comes from `ergopti_clipboard_new` and is not used again.
#[no_mangle]
pub unsafe extern "C" fn ergopti_clipboard_free(h: *mut ClipboardHandle) {
    if !h.is_null() {
        drop(Box::from_raw(h));
    }
}

/// Changes the limits; what they no longer allow goes at the next tidy.
///
/// # Safety
/// `h` is a live handle; `limits` holds LIMITS numbers.
#[no_mangle]
pub unsafe extern "C" fn ergopti_clipboard_limits(h: *mut ClipboardHandle, limits: *const i64) {
    (*h).history.settings = settings(slice::from_raw_parts(limits, LIMITS));
}

/// The texts of a copy, one per line: application, its name, the user's name for it, group, picture file, picture
/// type, then the text, the only one that may hold a line break.
const FIELDS: usize = 7;

/// Appends a stored copy, the last one copied first. Tells whether it could be read.
///
/// # Safety
/// `h` is a live handle; `fields` holds `length` readable bytes.
#[no_mangle]
pub unsafe extern "C" fn ergopti_clipboard_put(
    h: *mut ClipboardHandle,
    at: i64,
    offset_minutes: i32,
    rank: i32,
    flags: u32,
    fields: *const u8,
    length: usize,
) -> bool {
    let Some(fields) = text(fields, length) else { return false };
    let f: Vec<&str> = fields.splitn(FIELDS, '\n').collect();
    if f.len() != FIELDS {
        return false;
    }
    (*h).history.clips.push(Clip {
        app: f[0].into(),
        label: f[1].into(),
        name: f[2].into(),
        group: f[3].into(),
        picture: f[4].into(),
        mime: f[5].into(),
        text: f[6].into(),
        at,
        offset_minutes,
        rank,
        pinned: flags & CLIP_PINNED != 0,
        sensitive: flags & CLIP_SENSITIVE != 0,
    });
    true
}

/// A copy just made: 0 when kept, else the reason it is not (1 off, 2 locked, 3 private, 4 sensitive, 5 blank,
/// 6 too long), -1 for an unreadable text. `place`: application, then its name, one per line. A picture is given by
/// its file and type, one per line, as `text` with `picture` true.
///
/// # Safety
/// `h` is a live handle; each pointer holds its length of readable bytes.
#[no_mangle]
pub unsafe extern "C" fn ergopti_clipboard_add(
    h: *mut ClipboardHandle,
    text_bytes: *const u8,
    text_length: usize,
    picture: bool,
    at: i64,
    offset_minutes: i32,
    flags: u32,
    place: *const u8,
    place_length: usize,
) -> i32 {
    let (Some(t), Some(p)) = (text(text_bytes, text_length), text(place, place_length)) else { return -1 };
    let (app, label) = p.split_once('\n').unwrap_or((p, ""));
    let place = Place {
        app: app.into(),
        label: label.into(),
        marked: flags & CLIP_MARKED != 0,
        password: flags & CLIP_PASSWORD != 0,
        private: flags & CLIP_PRIVATE != 0,
        locked: flags & CLIP_LOCKED != 0,
        offset_minutes,
    };
    let history = &mut (*h).history;
    let added = if picture {
        let (file, mime) = t.split_once('\n').unwrap_or((t, ""));
        history.add_picture(file, mime, at, &place)
    } else {
        history.add(t, at, &place)
    };
    match added {
        Ok(()) => 0,
        Err(r) => r as i32 + 1,
    }
}

/// # Safety
/// `h` is a live handle.
#[no_mangle]
pub unsafe extern "C" fn ergopti_clipboard_count(h: *const ClipboardHandle) -> u64 {
    let h = &*h;
    h.history.clips.len() as u64
}

/// When a copy was made, or -1 past the end.
///
/// # Safety
/// `h` is a live handle.
#[no_mangle]
pub unsafe extern "C" fn ergopti_clipboard_at(h: *const ClipboardHandle, i: u64) -> i64 {
    let h = &*h;
    h.history.clips.get(i as usize).map_or(-1, |k| k.at)
}

/// When a copy leaves: i64::MAX never, i64::MIN past the end of the list.
///
/// # Safety
/// `h` is a live handle.
#[no_mangle]
pub unsafe extern "C" fn ergopti_clipboard_end(h: *const ClipboardHandle, i: u64) -> i64 {
    let h = &*h;
    h.history.clips.get(i as usize).map_or(i64::MIN, |k| h.history.end(k))
}

/// The flags of a copy, its kind from bit 8 (in the order of KINDS), its rank from bit 16; -1 past the end.
///
/// # Safety
/// `h` is a live handle.
#[no_mangle]
pub unsafe extern "C" fn ergopti_clipboard_flags(h: *const ClipboardHandle, i: u64) -> i64 {
    let history = &(*h).history;
    history.clips.get(i as usize).map_or(-1, |k| {
        let flags = (k.pinned as u32) * CLIP_PINNED | (k.sensitive as u32) * CLIP_SENSITIVE;
        (flags as i64) | ((history.kind(k) as i64) << 8) | ((k.rank as i64) << 16)
    })
}

/// The texts of a copy as `ergopti_clipboard_put` takes them; a negative count is the room needed; i64::MIN past the
/// end.
///
/// # Safety
/// `h` is a live handle; `out` holds `capacity` writable bytes.
#[no_mangle]
pub unsafe extern "C" fn ergopti_clipboard_get(h: *const ClipboardHandle, i: u64, out: *mut u8, capacity: usize) -> i64 {
    let h = &*h;
    let Some(k) = h.history.clips.get(i as usize) else { return i64::MIN };
    let all = [&k.app, &k.label, &k.name, &k.group, &k.picture, &k.mime, &k.text].map(|s| s.as_str()).join("\n");
    put(all.as_bytes(), out, capacity)
}

/// # Safety
/// `h` is a live handle.
#[no_mangle]
pub unsafe extern "C" fn ergopti_clipboard_pin(h: *mut ClipboardHandle, i: u64, pinned: bool) -> bool {
    let history = &mut (*h).history;
    let ok = (i as usize) < history.clips.len();
    if ok {
        history.pin(i as usize, pinned);
    }
    ok
}

/// Names a copy and puts it in a group, one per line; either pins it.
///
/// # Safety
/// `h` is a live handle; `sorted` holds `length` readable bytes.
#[no_mangle]
pub unsafe extern "C" fn ergopti_clipboard_sort(h: *mut ClipboardHandle, i: u64, sorted: *const u8, length: usize) -> bool {
    let history = &mut (*h).history;
    let Some(s) = text(sorted, length).filter(|_| (i as usize) < history.clips.len()) else { return false };
    let (name, group) = s.split_once('\n').unwrap_or((s, ""));
    history.sort(i as usize, name, group);
    true
}

/// # Safety
/// `h` is a live handle.
#[no_mangle]
pub unsafe extern "C" fn ergopti_clipboard_rank(h: *mut ClipboardHandle, i: u64, rank: i32) -> bool {
    let history = &mut (*h).history;
    let ok = (i as usize) < history.clips.len();
    if ok {
        history.rank(i as usize, rank);
    }
    ok
}

/// Removes these copies, kept for `ergopti_clipboard_restore`; gives how many went.
///
/// # Safety
/// `h` is a live handle; `at` holds `count` readable numbers.
#[no_mangle]
pub unsafe extern "C" fn ergopti_clipboard_remove(h: *mut ClipboardHandle, at: *const u32, count: usize) -> u64 {
    let at: Vec<usize> = if count == 0 { Vec::new() } else { slice::from_raw_parts(at, count).iter().map(|&i| i as usize).collect() };
    let h = &mut *h;
    h.removed = h.history.remove(&at);
    h.removed.len() as u64
}

/// Removes everything but the pinned copies, kept for `ergopti_clipboard_restore`.
///
/// # Safety
/// `h` is a live handle.
#[no_mangle]
pub unsafe extern "C" fn ergopti_clipboard_clear(h: *mut ClipboardHandle) -> u64 {
    let h = &mut *h;
    h.removed = h.history.clear();
    h.removed.len() as u64
}

/// Puts back what was removed last.
///
/// # Safety
/// `h` is a live handle.
#[no_mangle]
pub unsafe extern "C" fn ergopti_clipboard_restore(h: *mut ClipboardHandle) {
    let h = &mut *h;
    let removed = std::mem::take(&mut h.removed);
    h.history.restore(removed);
}

/// Forgets what has reached its end; tells whether something went.
///
/// # Safety
/// `h` is a live handle.
#[no_mangle]
pub unsafe extern "C" fn ergopti_clipboard_tidy(h: *mut ClipboardHandle, now: i64) -> bool {
    (*h).history.tidy(now)
}

/// The places of the copies asked, the pinned ones first. `ask`: words, application, group, one per line, an empty
/// line asking for all; `to` 0 asks for every moment. Gives how many were written.
///
/// # Safety
/// `h` is a live handle; `ask` holds `length` readable bytes, `out` `capacity` writable numbers.
#[no_mangle]
pub unsafe extern "C" fn ergopti_clipboard_search(
    h: *const ClipboardHandle,
    ask: *const u8,
    length: usize,
    from: i64,
    to: i64,
    out: *mut u32,
    capacity: usize,
) -> i64 {
    let Some(ask) = text(ask, length) else { return -1 };
    let f: Vec<&str> = ask.splitn(3, '\n').collect();
    let some = |i: usize| f.get(i).filter(|s| !s.is_empty()).map(|s| s.to_string());
    let filter = Filter { words: f[0].to_string(), app: some(1), group: some(2), from, to };
    put_indices(&(*h).history.search(&filter), out, capacity)
}

/// The sensitive copies still in their time.
///
/// # Safety
/// `h` is a live handle; `out` holds `capacity` writable numbers.
#[no_mangle]
pub unsafe extern "C" fn ergopti_clipboard_secrets(h: *const ClipboardHandle, now: i64, out: *mut u32, capacity: usize) -> i64 {
    put_indices(&(*h).history.secrets(now), out, capacity)
}

/// The applications copied from, the one used the most first, one per line.
///
/// # Safety
/// `h` is a live handle; `out` holds `capacity` writable bytes.
#[no_mangle]
pub unsafe extern "C" fn ergopti_clipboard_apps(h: *const ClipboardHandle, out: *mut u8, capacity: usize) -> i64 {
    put((*h).history.apps().join("\n").as_bytes(), out, capacity)
}

/// The groups, in the order of the alphabet, one per line.
///
/// # Safety
/// `h` is a live handle; `out` holds `capacity` writable bytes.
#[no_mangle]
pub unsafe extern "C" fn ergopti_clipboard_groups(h: *const ClipboardHandle, out: *mut u8, capacity: usize) -> i64 {
    put((*h).history.groups().join("\n").as_bytes(), out, capacity)
}

/// The kind of a whole copy, in the order of KINDS, or -1 for an unreadable text.
///
/// # Safety
/// `h` is a live handle; `t` holds `length` readable bytes.
#[no_mangle]
pub unsafe extern "C" fn ergopti_clipboard_kind(h: *const ClipboardHandle, t: *const u8, length: usize) -> i32 {
    text(t, length).map_or(-1, |t| (*h).history.rules().kind(t) as i32)
}

/// The parts of a text, « kind TAB text » one per line.
///
/// # Safety
/// `h` is a live handle; `t` holds `length` readable bytes, `out` `capacity` writable ones.
#[no_mangle]
pub unsafe extern "C" fn ergopti_clipboard_parts(h: *const ClipboardHandle, t: *const u8, length: usize, out: *mut u8, capacity: usize) -> i64 {
    let Some(t) = text(t, length) else { return i64::MIN };
    let parts = (*h).history.rules().parts(t);
    let lines: Vec<String> = parts.iter().map(|p| format!("{}\t{}", p.kind.id(), &t[p.from..p.to])).collect();
    put(lines.join("\n").as_bytes(), out, capacity)
}

/// The text with its links cleaned of their trackers.
///
/// # Safety
/// `h` is a live handle; `t` holds `length` readable bytes, `out` `capacity` writable ones.
#[no_mangle]
pub unsafe extern "C" fn ergopti_clipboard_clean(h: *const ClipboardHandle, t: *const u8, length: usize, out: *mut u8, capacity: usize) -> i64 {
    let Some(t) = text(t, length) else { return i64::MIN };
    put((*h).history.rules().clean(t).as_bytes(), out, capacity)
}

// ======= Emoji =======

/// The list of emojis and how often the user writes each.
pub struct EmojiHandle {
    catalog: emoji::Catalog,
    uses: emoji::Uses,
}

/// A catalog of the two files of the touch-keyboard package, with the usual emojis (space-separated) and the names of
/// the skin tones (one per line), and the counts of uses as `ergopti_emoji_uses` writes them. Null when unreadable.
///
/// # Safety
/// Every pointer holds its length of readable bytes.
#[no_mangle]
pub unsafe extern "C" fn ergopti_emoji_new(
    list: *const u8,
    list_length: usize,
    words: *const u8,
    words_length: usize,
    usual: *const u8,
    usual_length: usize,
    tones: *const u8,
    tones_length: usize,
    uses: *const u8,
    uses_length: usize,
) -> *mut EmojiHandle {
    let all = (text(list, list_length), text(words, words_length), text(usual, usual_length), text(tones, tones_length));
    let (Some(list), Some(words), Some(usual), Some(tones)) = all else { return std::ptr::null_mut() };
    let tones: Vec<&str> = tones.split('\n').collect();
    let Ok(catalog) = emoji::Catalog::new(list, words, usual, &tones) else { return std::ptr::null_mut() };
    let Some(Ok(uses)) = text(uses, uses_length).map(emoji::Uses::parse) else { return std::ptr::null_mut() };
    Box::into_raw(Box::new(EmojiHandle { catalog, uses }))
}

/// # Safety
/// `h` comes from `ergopti_emoji_new` and is not used again.
#[no_mangle]
pub unsafe extern "C" fn ergopti_emoji_free(h: *mut EmojiHandle) {
    if !h.is_null() {
        drop(Box::from_raw(h));
    }
}

/// What the font draws: one byte per emoji of the list, then one per skin tone of each, in order; 0 is not drawn.
///
/// # Safety
/// `h` is a live handle; `drawn` holds `length` readable bytes.
#[no_mangle]
pub unsafe extern "C" fn ergopti_emoji_draw(h: *mut EmojiHandle, drawn: *const u8, length: usize) -> bool {
    let c = &mut (*h).catalog;
    let needed = c.all.len() + c.all.iter().map(|e| e.tones.len()).sum::<usize>();
    if length != needed || drawn.is_null() {
        return false;
    }
    let flags = slice::from_raw_parts(drawn, length);
    let mut texts = std::collections::HashSet::new();
    let mut at = c.all.len();
    for (i, e) in c.all.iter().enumerate() {
        if flags[i] != 0 {
            texts.insert(e.text.clone());
        }
        for t in &e.tones {
            if flags[at] != 0 {
                texts.insert(t.clone());
            }
            at += 1;
        }
    }
    c.draw(|t| texts.contains(t));
    true
}

/// The places in the list of the emojis a search finds, the best first.
///
/// # Safety
/// `h` is a live handle; `t` holds `length` readable bytes, `out` `capacity` writable numbers.
#[no_mangle]
pub unsafe extern "C" fn ergopti_emoji_find(h: *const EmojiHandle, t: *const u8, length: usize, now: f64, out: *mut u32, capacity: usize) -> i64 {
    let Some(t) = text(t, length) else { return -1 };
    put_indices(&(*h).catalog.find(t, &(*h).uses, now), out, capacity)
}

/// The places of the emojis a typed word names by itself.
///
/// # Safety
/// `h` is a live handle; `t` holds `length` readable bytes, `out` `capacity` writable numbers.
#[no_mangle]
pub unsafe extern "C" fn ergopti_emoji_named(h: *const EmojiHandle, t: *const u8, length: usize, now: f64, out: *mut u32, capacity: usize) -> i64 {
    let Some(t) = text(t, length) else { return -1 };
    put_indices(&(*h).catalog.named(t, &(*h).uses, now, capacity), out, capacity)
}

/// The most used emojis, completed by the usual ones.
///
/// # Safety
/// `h` is a live handle; `out` holds `capacity` writable numbers.
#[no_mangle]
pub unsafe extern "C" fn ergopti_emoji_most(h: *const EmojiHandle, now: f64, out: *mut u32, capacity: usize) -> i64 {
    put_indices(&(*h).uses.most(&(*h).catalog, now, capacity), out, capacity)
}

/// Counts a use of this emoji, written without its skin tone.
///
/// # Safety
/// `h` is a live handle; `t` holds `length` readable bytes.
#[no_mangle]
pub unsafe extern "C" fn ergopti_emoji_use(h: *mut EmojiHandle, t: *const u8, length: usize, now: f64) -> bool {
    let Some(t) = text(t, length) else { return false };
    (*h).uses.use_one(t, now);
    true
}

/// The counts of uses, for the system to keep.
///
/// # Safety
/// `h` is a live handle; `out` holds `capacity` writable bytes.
#[no_mangle]
pub unsafe extern "C" fn ergopti_emoji_uses(h: *const EmojiHandle, now: f64, out: *mut u8, capacity: usize) -> i64 {
    put((*h).uses.write(now).as_bytes(), out, capacity)
}

/// The name of an emoji of the list as written, with its skin tones.
///
/// # Safety
/// `h` is a live handle; `t` holds `length` readable bytes, `out` `capacity` writable ones.
#[no_mangle]
pub unsafe extern "C" fn ergopti_emoji_name(h: *const EmojiHandle, at: u32, t: *const u8, length: usize, out: *mut u8, capacity: usize) -> i64 {
    let c = &(*h).catalog;
    let Some(t) = text(t, length).filter(|_| (at as usize) < c.all.len()) else { return i64::MIN };
    put(c.named_as(at as usize, t).as_bytes(), out, capacity)
}

// ======= Glide =======

/// The words of one dictionary, ready for traces.
pub struct GlideTree(glide::Tree);
/// Where the keys of one layout are.
pub struct GlideKeys(glide::Keys);

/// A tree of words, one per line in the order of their UTF-16 units, each with its score. Null when unreadable.
///
/// # Safety
/// `words` holds `length` readable bytes, `scores` `count` readable ones.
#[no_mangle]
pub unsafe extern "C" fn ergopti_glide_tree(words: *const u8, length: usize, scores: *const u8, count: usize) -> *mut GlideTree {
    let Some(words) = text(words, length) else { return std::ptr::null_mut() };
    let list: Vec<&str> = if words.is_empty() { Vec::new() } else { words.split('\n').collect() };
    let scores = if count == 0 { &[][..] } else { slice::from_raw_parts(scores, count) };
    glide::Tree::new(&list, scores).map_or(std::ptr::null_mut(), |t| Box::into_raw(Box::new(GlideTree(t))))
}

/// # Safety
/// `t` comes from `ergopti_glide_tree` and is not used again.
#[no_mangle]
pub unsafe extern "C" fn ergopti_glide_tree_free(t: *mut GlideTree) {
    if !t.is_null() {
        drop(Box::from_raw(t));
    }
}

/// The middles of the keys: one letter each in `letters`, with its x and y in key widths. Null when unreadable.
///
/// # Safety
/// `letters` holds `length` readable bytes; `x` and `y` one number per letter.
#[no_mangle]
pub unsafe extern "C" fn ergopti_glide_keys(letters: *const u8, length: usize, x: *const f32, y: *const f32) -> *mut GlideKeys {
    let Some(letters) = text(letters, length) else { return std::ptr::null_mut() };
    let n = letters.chars().count();
    if n > 0 && (x.is_null() || y.is_null()) {
        return std::ptr::null_mut();
    }
    let (x, y) = if n == 0 { (&[][..], &[][..]) } else { (slice::from_raw_parts(x, n), slice::from_raw_parts(y, n)) };
    let keys = letters.chars().enumerate().map(|(i, c)| (c, [x[i], y[i]])).collect();
    Box::into_raw(Box::new(GlideKeys(keys)))
}

/// # Safety
/// `k` comes from `ergopti_glide_keys` and is not used again.
#[no_mangle]
pub unsafe extern "C" fn ergopti_glide_keys_free(k: *mut GlideKeys) {
    if !k.is_null() {
        drop(Box::from_raw(k));
    }
}

/// The words a trace may be, the likeliest first, one per line in `out`, their costs in `costs`; gives how many, or
/// a negative count when `out` is too small.
///
/// # Safety
/// Live handles; `x` and `y` hold `points` numbers, `trees` `count` handles, `costs` `most` writable numbers.
#[no_mangle]
pub unsafe extern "C" fn ergopti_glide_find(
    keys: *const GlideKeys,
    trees: *const *const GlideTree,
    count: usize,
    x: *const f32,
    y: *const f32,
    points: usize,
    most: usize,
    out: *mut u8,
    capacity: usize,
    costs: *mut f32,
) -> i64 {
    if points == 0 || x.is_null() || y.is_null() || (count > 0 && trees.is_null()) {
        return 0;
    }
    let trees: Vec<&glide::Tree> = slice::from_raw_parts(trees, count).iter().map(|t| &(**t).0).collect();
    let found = glide::find(slice::from_raw_parts(x, points), slice::from_raw_parts(y, points), &(*keys).0, most, &trees);
    let words: Vec<&str> = found.iter().map(|f| f.word.as_str()).collect();
    let written = put(words.join("\n").as_bytes(), out, capacity);
    if written < 0 {
        return written;
    }
    for (i, f) in found.iter().enumerate() {
        *costs.add(i) = f.cost;
    }
    found.len() as i64
}
