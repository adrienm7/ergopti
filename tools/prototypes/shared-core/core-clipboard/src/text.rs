//! Words of a text, as every engine of the core reads them: lower case, without accents.

use unicode_normalization::char::is_combining_mark;
use unicode_normalization::UnicodeNormalization;

/// A text in lower case, without its marks, œ written oe and æ ae: how a typed word is compared with a list.
pub fn fold(text: &str) -> String {
    let small = text.to_lowercase();
    if small.is_ascii() {
        return small;
    }
    let mut out = String::with_capacity(small.len());
    for c in small.nfd() {
        match c {
            'œ' => out.push_str("oe"),
            'æ' => out.push_str("ae"),
            c if is_combining_mark(c) => {}
            c => out.push(c),
        }
    }
    out
}

/// The letter a key without accent writes for this one: é gives e, a letter of ASCII itself.
pub fn plain(letter: char) -> char {
    if letter.is_ascii() {
        return letter;
    }
    let mut buffer = [0u8; 4];
    fold(letter.encode_utf8(&mut buffer)).chars().next().unwrap_or(letter)
}

/// The words of a text: its letters and digits, folded, ß written ss; everything else separates them.
pub fn split(text: &str) -> Vec<String> {
    let small = text.to_lowercase();
    let mut words = Vec::new();
    let mut word = String::new();
    let push = |c: char, word: &mut String, words: &mut Vec<String>| {
        if c.is_alphabetic() || c.is_numeric() {
            word.push(c);
        } else if !word.is_empty() {
            words.push(std::mem::take(word));
        }
    };
    for c in small.chars() {
        match c {
            'œ' => word.push_str("oe"),
            'æ' => word.push_str("ae"),
            'ß' => word.push_str("ss"),
            c => {
                for d in c.nfd() {
                    if !is_combining_mark(d) {
                        push(d, &mut word, &mut words);
                    }
                }
            }
        }
    }
    if !word.is_empty() {
        words.push(word);
    }
    words
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn folds_and_splits() {
        assert_eq!(fold("Œuvre ÉTÉ"), "oeuvre ete");
        assert_eq!(plain('é'), 'e');
        assert_eq!(plain('a'), 'a');
        assert_eq!(split("L’Œuvre ÉTÉ-2027!"), ["l", "oeuvre", "ete", "2027"]);
        assert!(split("  ").is_empty());
    }
}
