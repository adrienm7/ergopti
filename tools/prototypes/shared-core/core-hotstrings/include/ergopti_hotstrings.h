/* tools/prototypes/shared-core/core-hotstrings/include/ergopti_hotstrings.h */

/*
 * The hotstring engine of the shared core, for C,
 * Swift, Java (through JNI), AutoHotkey (DllCall), Lua and WebAssembly.
 *
 * Texts are UTF-8 with their byte length. A call that writes a result into
 * the caller's buffer returns ERGOPTI_HS_WRITTEN, ERGOPTI_HS_NONE when nothing
 * fired, ERGOPTI_HS_ERROR for a bad argument, or the negated byte size it
 * needs when the buffer is too small; ergopti_hotstrings_take then writes the
 * kept result into a larger one. The engine has no file, clock, network or
 * thread of its own, and one handle is used from one thread at a time.
 */

#ifndef ERGOPTI_HOTSTRINGS_H
#define ERGOPTI_HOTSTRINGS_H

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

#define ERGOPTI_HS_NONE 0
#define ERGOPTI_HS_WRITTEN 1
#define ERGOPTI_HS_ERROR INT32_MIN

/* Flags of a catalogue line: trigger TAB output TAB flags TAB priority [TAB languages]. */
#define ERGOPTI_HS_WORD_START 1u
#define ERGOPTI_HS_IMMEDIATE 2u
#define ERGOPTI_HS_CASE_SENSITIVE 4u
#define ERGOPTI_HS_CASE_STRICT 8u
#define ERGOPTI_HS_FINAL_RESULT 16u
#define ERGOPTI_HS_ACTION 32u
#define ERGOPTI_HS_KEEP_TRIGGER 64u
#define ERGOPTI_HS_OPAQUE 128u
#define ERGOPTI_HS_PRIVATE 256u
#define ERGOPTI_HS_PERSONAL 512u
#define ERGOPTI_HS_PLACEHOLDERS 1024u

/* Options of a key. */
#define ERGOPTI_HS_KEY_TERMINATOR 1u
#define ERGOPTI_HS_KEY_CONSUMED 2u

/* Flags of an expansion. */
#define ERGOPTI_HS_RESULT_END_CHAR 1u
#define ERGOPTI_HS_RESULT_CONSUMED 2u
#define ERGOPTI_HS_RESULT_FINAL 4u
#define ERGOPTI_HS_RESULT_ACTION 8u
#define ERGOPTI_HS_RESULT_ERASE_TRIGGER 16u
#define ERGOPTI_HS_RESULT_OPAQUE 32u
#define ERGOPTI_HS_RESULT_PRIVATE 64u
#define ERGOPTI_HS_RESULT_NO_UNDO 128u

typedef struct ErgoptiHotstrings ErgoptiHotstrings;

/* An expansion for the computers; its texts follow one another in the buffer:
 * the replacement, the end character typed back, the trigger as typed. */
typedef struct {
	uint32_t source;
	uint32_t erase;
	uint32_t erase_utf16;
	uint32_t replacement_bytes;
	uint32_t replay_bytes;
	uint32_t typed_bytes;
	uint32_t flags;
	uint32_t steps;
	int64_t gap_ms;
} ErgoptiExpansion;

/* An edit of the text before the caret for the phones and the site; its texts
 * follow one another in the buffer: what to insert, then what a Backspace
 * just after gives back. */
typedef struct {
	uint32_t source;
	uint32_t remove_utf16;
	uint32_t insert_bytes;
	uint32_t restore_bytes;
} ErgoptiTextEdit;

ErgoptiHotstrings *ergopti_hotstrings_new(const uint8_t *catalogue, size_t len, int32_t *error_line);
void ergopti_hotstrings_free(ErgoptiHotstrings *h);
int32_t ergopti_hotstrings_entries(ErgoptiHotstrings *h);

/* Settings: 0 buffer capacity in scalars, 1 languages in force (bits),
 * 2 only the user's own entries (0 or 1), 3 the text session's cascade arrows (0: none). */
int32_t ergopti_hotstrings_set(ErgoptiHotstrings *h, uint32_t setting, uint64_t value);
int32_t ergopti_hotstrings_set_keys(ErgoptiHotstrings *h, const uint8_t *terminators, size_t terminators_len,
	const uint8_t *consumed, size_t consumed_len, const uint8_t *magic, size_t magic_len);

/* Phones and site: the text before the caret, then the key. */
int32_t ergopti_hotstrings_edit(ErgoptiHotstrings *h, const uint8_t *before, size_t before_len, const uint8_t *key,
	size_t key_len, ErgoptiTextEdit *info, uint8_t *out, size_t capacity);
int32_t ergopti_hotstrings_forget(ErgoptiHotstrings *h);

/* Computers: the engine owns its buffer. time_ms -1 when unknown, max_arrows 0 for none. */
int32_t ergopti_hotstrings_key(ErgoptiHotstrings *h, const uint8_t *key, size_t key_len, uint32_t options,
	int64_t time_ms, uint32_t max_arrows, ErgoptiExpansion *info, uint8_t *out, size_t capacity);
int32_t ergopti_hotstrings_apply(ErgoptiHotstrings *h);
/* 0 Backspace, 1 reset at a word start, 2 reset elsewhere, 3 reset at an empty line's start,
 * 4 forget a final output, 5 a pause (1 when something was forgotten), 6 forget the hand-typed run. */
int32_t ergopti_hotstrings_buffer_op(ErgoptiHotstrings *h, uint32_t op);
int32_t ergopti_hotstrings_restore(ErgoptiHotstrings *h, const uint8_t *text, size_t len, bool at_boundary,
	int64_t time_ms);
int32_t ergopti_hotstrings_buffer(ErgoptiHotstrings *h, uint8_t *out, size_t capacity);

/* A result that did not fit: info is the ErgoptiExpansion or ErgoptiTextEdit of that call. */
int32_t ergopti_hotstrings_take(ErgoptiHotstrings *h, void *info, uint8_t *out, size_t capacity);

/* Typography while typing (typography.json, a language of it, the switches). */
#define ERGOPTI_HS_TYPO_APOSTROPHE 1u
#define ERGOPTI_HS_TYPO_QUOTES 2u
#define ERGOPTI_HS_TYPO_SPACES 4u
#define ERGOPTI_HS_TYPO_ELLIPSIS 8u
#define ERGOPTI_HS_TYPO_DASHES 16u

typedef struct ErgoptiTypography ErgoptiTypography;

/* An edit; its texts follow one another in the buffer: what to erase (it ends
 * with the scalar just typed), then what to insert. kind: 0 apostrophe,
 * 1 quotes, 2 spaces, 3 ellipsis, 4 dashes, 5 a conversion taken back. */
typedef struct {
	uint32_t kind;
	uint32_t undoable;
	uint32_t erase_bytes;
	uint32_t erase_utf16;
	uint32_t insert_bytes;
} ErgoptiTypographyEdit;

ErgoptiTypography *ergopti_typography_new(const uint8_t *data, size_t data_len, const uint8_t *language,
	size_t language_len, uint32_t switches);
void ergopti_typography_free(ErgoptiTypography *t);
int32_t ergopti_typography_typed(ErgoptiTypography *t, const uint8_t *key, size_t key_len, const uint8_t *before,
	size_t before_len, bool start_known, ErgoptiTypographyEdit *info, uint8_t *out, size_t capacity);
/* 0 hold the text a reset forgets, 1 Backspace undid the edit whose erase is text,
 * 2 Backspace erased text (one scalar, or none), 3 the caret moved elsewhere. */
int32_t ergopti_typography_note(ErgoptiTypography *t, uint32_t what, const uint8_t *text, size_t len);

/* CapsWord's auto-off policy. The catalogue: one line per row, « key TAB scalar
 * TAB scalar… », « - » for a separator. The settings: JSON with
 * idle_timeout_seconds, terminators, pointer, key_kinds and pointer_kinds. */
typedef struct ErgoptiCapsWord ErgoptiCapsWord;

ErgoptiCapsWord *ergopti_caps_word_new(const uint8_t *catalogue, size_t catalogue_len, const uint8_t *settings,
	size_t settings_len, uint8_t *reason, size_t reason_capacity);
void ergopti_caps_word_free(ErgoptiCapsWord *p);
/* what: 0 typed text, 1 a named key with mods (names separated by spaces), 2 a chord of mods,
 * 3 a catalogue action, 4 a pointer kind, 5 a command. 1 ends the word, 0 does not. */
int32_t ergopti_caps_word_ends(ErgoptiCapsWord *p, uint32_t what, const uint8_t *name, size_t name_len,
	const uint8_t *mods, size_t mods_len);
int32_t ergopti_caps_word_idle_expired(ErgoptiCapsWord *p, int64_t last_ms, int64_t now_ms);

#ifdef __cplusplus
}
#endif

#endif
