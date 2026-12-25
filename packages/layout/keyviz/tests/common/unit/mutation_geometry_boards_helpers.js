// packages/layout/keyviz/tests/common/unit/mutation_geometry_boards_helpers.js

/**
 * The normative table of every shipped board: each key's position, size, finger,
 * legend, rotation and L notch, reviewed against the real board's design, plus
 * the physical facts that hold independently of it (row widths, mirrored split
 * halves, the touch-typing home row).
 *
 * Notation, one key per entry, `;` or a line break between entries:
 * `id[~ no code | =code][:legend] x,y[,w,h] finger [@r,rx,ry] [_bottomX,bottomW]`
 * with finger L/R + p(inky) r(ing) m(iddle) i(ndex) t(humb), `-` for a key the
 * chart assigns to no finger, and `?` for a finger left unpinned because the
 * current assignment is doubtful (the Fn right of a 75 % space bar, and the
 * Command and right Shift of the Ergo board's thumb row).
 */

import { MORE_BOARDS } from './mutation_geometry_boards_table.js';

export const BOARDS = {
	iso: {
		name: 'ISO',
		family: 'row_staggered',
		keys: `
Backquote 0,0 Lp; Digit1 1,0 Lp; Digit2 2,0 Lr; Digit3 3,0 Lm; Digit4 4,0 Li
Digit5 5,0 Li; Digit6 6,0 Ri; Digit7 7,0 Ri; Digit8 8,0 Rm; Digit9 9,0 Rr
Digit0 10,0 Rp; Minus 11,0 Rp; Equal 12,0 Rp; Backspace:backspace 13,0,2,1 Rp
Tab:tab 0,1,1.5,1 Lp; KeyQ 1.5,1 Lp; KeyW 2.5,1 Lr; KeyE 3.5,1 Lm; KeyR 4.5,1 Li
KeyT 5.5,1 Li; KeyY 6.5,1 Ri; KeyU 7.5,1 Ri; KeyI 8.5,1 Rm; KeyO 9.5,1 Rr
KeyP 10.5,1 Rp; BracketLeft 11.5,1 Rp; BracketRight 12.5,1 Rp; Enter:enter 13.5,1,1.5,2 Rp _13.75,1.25
CapsLock:caps_lock 0,2,1.75,1 Lp; KeyA 1.75,2 Lp; KeyS 2.75,2 Lr; KeyD 3.75,2 Lm; KeyF 4.75,2 Li
KeyG 5.75,2 Li; KeyH 6.75,2 Ri; KeyJ 7.75,2 Ri; KeyK 8.75,2 Rm; KeyL 9.75,2 Rr
Semicolon 10.75,2 Rp; Quote 11.75,2 Rp; Backslash 12.75,2 Rp
ShiftLeft:shift 0,3,1.25,1 Lp; IntlBackslash 1.25,3 Lp; KeyZ 2.25,3 Lp; KeyX 3.25,3 Lr; KeyC 4.25,3 Lm
KeyV 5.25,3 Li; KeyB 6.25,3 Li; KeyN 7.25,3 Ri; KeyM 8.25,3 Ri; Comma 9.25,3 Rm
Period 10.25,3 Rr; Slash 11.25,3 Rp; ShiftRight:shift 12.25,3,2.75,1 Rp
ControlLeft:control 0,4,1.25,1 Lp; MetaLeft:meta 1.25,4,1.25,1 Lp; AltLeft:alt 2.5,4,1.25,1 Lt; Space:space 3.75,4,6.25,1 Lt; AltRight:alt_graph 10,4,1.25,1 Rt
MetaRight:meta 11.25,4,1.25,1 Rp; ContextMenu:menu 12.5,4,1.25,1 Rp; ControlRight:control 13.75,4,1.25,1 Rp
`
	},
	ansi: {
		name: 'ANSI',
		family: 'row_staggered',
		keys: `
Backquote 0,0 Lp; Digit1 1,0 Lp; Digit2 2,0 Lr; Digit3 3,0 Lm; Digit4 4,0 Li
Digit5 5,0 Li; Digit6 6,0 Ri; Digit7 7,0 Ri; Digit8 8,0 Rm; Digit9 9,0 Rr
Digit0 10,0 Rp; Minus 11,0 Rp; Equal 12,0 Rp; Backspace:backspace 13,0,2,1 Rp
Tab:tab 0,1,1.5,1 Lp; KeyQ 1.5,1 Lp; KeyW 2.5,1 Lr; KeyE 3.5,1 Lm; KeyR 4.5,1 Li
KeyT 5.5,1 Li; KeyY 6.5,1 Ri; KeyU 7.5,1 Ri; KeyI 8.5,1 Rm; KeyO 9.5,1 Rr
KeyP 10.5,1 Rp; BracketLeft 11.5,1 Rp; BracketRight 12.5,1 Rp; Backslash 13.5,1,1.5,1 Rp
CapsLock:caps_lock 0,2,1.75,1 Lp; KeyA 1.75,2 Lp; KeyS 2.75,2 Lr; KeyD 3.75,2 Lm; KeyF 4.75,2 Li
KeyG 5.75,2 Li; KeyH 6.75,2 Ri; KeyJ 7.75,2 Ri; KeyK 8.75,2 Rm; KeyL 9.75,2 Rr
Semicolon 10.75,2 Rp; Quote 11.75,2 Rp; Enter:enter 12.75,2,2.25,1 Rp
ShiftLeft:shift 0,3,2.25,1 Lp; KeyZ 2.25,3 Lp; KeyX 3.25,3 Lr; KeyC 4.25,3 Lm; KeyV 5.25,3 Li
KeyB 6.25,3 Li; KeyN 7.25,3 Ri; KeyM 8.25,3 Ri; Comma 9.25,3 Rm; Period 10.25,3 Rr
Slash 11.25,3 Rp; ShiftRight:shift 12.25,3,2.75,1 Rp
ControlLeft:control 0,4,1.25,1 Lp; MetaLeft:meta 1.25,4,1.25,1 Lp; AltLeft:alt 2.5,4,1.25,1 Lt; Space:space 3.75,4,6.25,1 Lt; AltRight:alt_graph 10,4,1.25,1 Rt
MetaRight:meta 11.25,4,1.25,1 Rp; ContextMenu:menu 12.5,4,1.25,1 Rp; ControlRight:control 13.75,4,1.25,1 Rp
`
	},
	abnt: {
		name: 'ABNT',
		family: 'row_staggered',
		keys: `
Backquote 0,0 Lp; Digit1 1,0 Lp; Digit2 2,0 Lr; Digit3 3,0 Lm; Digit4 4,0 Li
Digit5 5,0 Li; Digit6 6,0 Ri; Digit7 7,0 Ri; Digit8 8,0 Rm; Digit9 9,0 Rr
Digit0 10,0 Rp; Minus 11,0 Rp; Equal 12,0 Rp; Backspace:backspace 13,0,2,1 Rp
Tab:tab 0,1,1.5,1 Lp; KeyQ 1.5,1 Lp; KeyW 2.5,1 Lr; KeyE 3.5,1 Lm; KeyR 4.5,1 Li
KeyT 5.5,1 Li; KeyY 6.5,1 Ri; KeyU 7.5,1 Ri; KeyI 8.5,1 Rm; KeyO 9.5,1 Rr
KeyP 10.5,1 Rp; BracketLeft 11.5,1 Rp; BracketRight 12.5,1 Rp; Enter:enter 13.5,1,1.5,2 Rp _13.75,1.25
CapsLock:caps_lock 0,2,1.75,1 Lp; KeyA 1.75,2 Lp; KeyS 2.75,2 Lr; KeyD 3.75,2 Lm; KeyF 4.75,2 Li
KeyG 5.75,2 Li; KeyH 6.75,2 Ri; KeyJ 7.75,2 Ri; KeyK 8.75,2 Rm; KeyL 9.75,2 Rr
Semicolon 10.75,2 Rp; Quote 11.75,2 Rp; Backslash 12.75,2 Rp
ShiftLeft:shift 0,3,1.25,1 Lp; IntlBackslash 1.25,3 Lp; KeyZ 2.25,3 Lp; KeyX 3.25,3 Lr; KeyC 4.25,3 Lm
KeyV 5.25,3 Li; KeyB 6.25,3 Li; KeyN 7.25,3 Ri; KeyM 8.25,3 Ri; Comma 9.25,3 Rm
Period 10.25,3 Rr; Slash 11.25,3 Rp; IntlRo 12.25,3 Rp; ShiftRight:shift 13.25,3,1.75,1 Rp
ControlLeft:control 0,4,1.25,1 Lp; MetaLeft:meta 1.25,4,1.25,1 Lp; AltLeft:alt 2.5,4,1.25,1 Lt; Space:space 3.75,4,6.25,1 Lt; AltRight:alt_graph 10,4,1.25,1 Rt
MetaRight:meta 11.25,4,1.25,1 Rp; ContextMenu:menu 12.5,4,1.25,1 Rp; ControlRight:control 13.75,4,1.25,1 Rp
`
	},
	jis: {
		name: 'JIS',
		family: 'row_staggered',
		keys: `
Backquote 0,0 Lp; Digit1 1,0 Lp; Digit2 2,0 Lr; Digit3 3,0 Lm; Digit4 4,0 Li
Digit5 5,0 Li; Digit6 6,0 Ri; Digit7 7,0 Ri; Digit8 8,0 Rm; Digit9 9,0 Rr
Digit0 10,0 Rp; Minus 11,0 Rp; Equal 12,0 Rp; IntlYen 13,0 Rp; Backspace:backspace 14,0 Rp
Tab:tab 0,1,1.5,1 Lp; KeyQ 1.5,1 Lp; KeyW 2.5,1 Lr; KeyE 3.5,1 Lm; KeyR 4.5,1 Li
KeyT 5.5,1 Li; KeyY 6.5,1 Ri; KeyU 7.5,1 Ri; KeyI 8.5,1 Rm; KeyO 9.5,1 Rr
KeyP 10.5,1 Rp; BracketLeft 11.5,1 Rp; BracketRight 12.5,1 Rp; Enter:enter 13.5,1,1.5,2 Rp _13.75,1.25
CapsLock:eisu 0,2,1.75,1 Lp; KeyA 1.75,2 Lp; KeyS 2.75,2 Lr; KeyD 3.75,2 Lm; KeyF 4.75,2 Li
KeyG 5.75,2 Li; KeyH 6.75,2 Ri; KeyJ 7.75,2 Ri; KeyK 8.75,2 Rm; KeyL 9.75,2 Rr
Semicolon 10.75,2 Rp; Quote 11.75,2 Rp; Backslash 12.75,2 Rp
ShiftLeft:shift 0,3,2.25,1 Lp; KeyZ 2.25,3 Lp; KeyX 3.25,3 Lr; KeyC 4.25,3 Lm; KeyV 5.25,3 Li
KeyB 6.25,3 Li; KeyN 7.25,3 Ri; KeyM 8.25,3 Ri; Comma 9.25,3 Rm; Period 10.25,3 Rr
Slash 11.25,3 Rp; IntlRo 12.25,3 Rp; ShiftRight:shift 13.25,3,1.75,1 Rp
ControlLeft:control 0,4,1.25,1 Lp; MetaLeft:meta 1.25,4 Lp; AltLeft:alt 2.25,4,1.25,1 Lt; NonConvert:non_convert 3.5,4 Lt; Space:space 4.5,4,4.5,1 Lt
Convert:convert 9,4,1.25,1 Rt; KanaMode:kana 10.25,4,1.25,1 Rt; AltRight:alt_graph 11.5,4,1.25,1 Rt; ContextMenu:menu 12.75,4 Rp; ControlRight:control 13.75,4,1.25,1 Rp
`
	},
	iso_laptop: {
		name: 'ISO (laptop)',
		family: 'row_staggered',
		keys: `
Backquote 0,0 Lp; Digit1 1,0 Lp; Digit2 2,0 Lr; Digit3 3,0 Lm; Digit4 4,0 Li
Digit5 5,0 Li; Digit6 6,0 Ri; Digit7 7,0 Ri; Digit8 8,0 Rm; Digit9 9,0 Rr
Digit0 10,0 Rp; Minus 11,0 Rp; Equal 12,0 Rp; Backspace:backspace 13,0,1.8,1 Rp
Tab:tab 0,1,1.4,1 Lp; KeyQ 1.4,1 Lp; KeyW 2.4,1 Lr; KeyE 3.4,1 Lm; KeyR 4.4,1 Li
KeyT 5.4,1 Li; KeyY 6.4,1 Ri; KeyU 7.4,1 Ri; KeyI 8.4,1 Rm; KeyO 9.4,1 Rr
KeyP 10.4,1 Rp; BracketLeft 11.4,1 Rp; BracketRight 12.4,1 Rp; Enter:enter 13.4,1,1.4,2 Rp _13.6,1.2
CapsLock:caps_lock 0,2,1.6,1 Lp; KeyA 1.6,2 Lp; KeyS 2.6,2 Lr; KeyD 3.6,2 Lm; KeyF 4.6,2 Li
KeyG 5.6,2 Li; KeyH 6.6,2 Ri; KeyJ 7.6,2 Ri; KeyK 8.6,2 Rm; KeyL 9.6,2 Rr
Semicolon 10.6,2 Rp; Quote 11.6,2 Rp; Backslash 12.6,2 Rp
ShiftLeft:shift 0,3,1.2,1 Lp; IntlBackslash 1.2,3 Lp; KeyZ 2.2,3 Lp; KeyX 3.2,3 Lr; KeyC 4.2,3 Lm
KeyV 5.2,3 Li; KeyB 6.2,3 Li; KeyN 7.2,3 Ri; KeyM 8.2,3 Ri; Comma 9.2,3 Rm
Period 10.2,3 Rr; Slash 11.2,3 Rp; ShiftRight:shift 12.2,3,2.6,1 Rp
ControlLeft:control 0,4,1.2,1 Lp; Fn:fn 1.2,4 Lp; MetaLeft:meta 2.2,4 Lp; AltLeft:alt 3.2,4 Lt; Space:space 4.2,4,5,1 Lt
AltRight:alt_graph 9.2,4 Rt; ControlRight:control 10.2,4 Rp; ArrowLeft:arrow_left 11.2,4,1.2,1 -; ArrowUp:arrow_up 12.4,4,1.2,0.5 -; ArrowDown:arrow_down 12.4,4.5,1.2,0.5 -
ArrowRight:arrow_right 13.6,4,1.2,1 -
`
	},
	ansi_laptop: {
		name: 'ANSI (laptop)',
		family: 'row_staggered',
		keys: `
Backquote 0,0 Lp; Digit1 1,0 Lp; Digit2 2,0 Lr; Digit3 3,0 Lm; Digit4 4,0 Li
Digit5 5,0 Li; Digit6 6,0 Ri; Digit7 7,0 Ri; Digit8 8,0 Rm; Digit9 9,0 Rr
Digit0 10,0 Rp; Minus 11,0 Rp; Equal 12,0 Rp; Backspace:backspace 13,0,1.8,1 Rp
Tab:tab 0,1,1.4,1 Lp; KeyQ 1.4,1 Lp; KeyW 2.4,1 Lr; KeyE 3.4,1 Lm; KeyR 4.4,1 Li
KeyT 5.4,1 Li; KeyY 6.4,1 Ri; KeyU 7.4,1 Ri; KeyI 8.4,1 Rm; KeyO 9.4,1 Rr
KeyP 10.4,1 Rp; BracketLeft 11.4,1 Rp; BracketRight 12.4,1 Rp; Backslash 13.4,1,1.4,1 Rp
CapsLock:caps_lock 0,2,1.6,1 Lp; KeyA 1.6,2 Lp; KeyS 2.6,2 Lr; KeyD 3.6,2 Lm; KeyF 4.6,2 Li
KeyG 5.6,2 Li; KeyH 6.6,2 Ri; KeyJ 7.6,2 Ri; KeyK 8.6,2 Rm; KeyL 9.6,2 Rr
Semicolon 10.6,2 Rp; Quote 11.6,2 Rp; Enter:enter 12.6,2,2.2,1 Rp
ShiftLeft:shift 0,3,2.2,1 Lp; KeyZ 2.2,3 Lp; KeyX 3.2,3 Lr; KeyC 4.2,3 Lm; KeyV 5.2,3 Li
KeyB 6.2,3 Li; KeyN 7.2,3 Ri; KeyM 8.2,3 Ri; Comma 9.2,3 Rm; Period 10.2,3 Rr
Slash 11.2,3 Rp; ShiftRight:shift 12.2,3,2.6,1 Rp
ControlLeft:control 0,4,1.2,1 Lp; Fn:fn 1.2,4 Lp; MetaLeft:meta 2.2,4 Lp; AltLeft:alt 3.2,4 Lt; Space:space 4.2,4,5,1 Lt
AltRight:alt_graph 9.2,4 Rt; ControlRight:control 10.2,4 Rp; ArrowLeft:arrow_left 11.2,4,1.2,1 -; ArrowUp:arrow_up 12.4,4,1.2,0.5 -; ArrowDown:arrow_down 12.4,4.5,1.2,0.5 -
ArrowRight:arrow_right 13.6,4,1.2,1 -
`
	},
	iso_75: {
		name: 'ISO 75 %',
		family: 'row_staggered',
		keys: `
Backquote 0,0 Lp; Digit1 1,0 Lp; Digit2 2,0 Lr; Digit3 3,0 Lm; Digit4 4,0 Li
Digit5 5,0 Li; Digit6 6,0 Ri; Digit7 7,0 Ri; Digit8 8,0 Rm; Digit9 9,0 Rr
Digit0 10,0 Rp; Minus 11,0 Rp; Equal 12,0 Rp; Backspace:backspace 13,0,2,1 Rp
Tab:tab 0,1,1.5,1 Lp; KeyQ 1.5,1 Lp; KeyW 2.5,1 Lr; KeyE 3.5,1 Lm; KeyR 4.5,1 Li
KeyT 5.5,1 Li; KeyY 6.5,1 Ri; KeyU 7.5,1 Ri; KeyI 8.5,1 Rm; KeyO 9.5,1 Rr
KeyP 10.5,1 Rp; BracketLeft 11.5,1 Rp; BracketRight 12.5,1 Rp; Enter:enter 13.5,1,1.5,2 Rp _13.75,1.25
CapsLock:caps_lock 0,2,1.75,1 Lp; KeyA 1.75,2 Lp; KeyS 2.75,2 Lr; KeyD 3.75,2 Lm; KeyF 4.75,2 Li
KeyG 5.75,2 Li; KeyH 6.75,2 Ri; KeyJ 7.75,2 Ri; KeyK 8.75,2 Rm; KeyL 9.75,2 Rr
Semicolon 10.75,2 Rp; Quote 11.75,2 Rp; Backslash 12.75,2 Rp
ShiftLeft:shift 0,3,1.25,1 Lp; IntlBackslash 1.25,3 Lp; KeyZ 2.25,3 Lp; KeyX 3.25,3 Lr; KeyC 4.25,3 Lm
KeyV 5.25,3 Li; KeyB 6.25,3 Li; KeyN 7.25,3 Ri; KeyM 8.25,3 Ri; Comma 9.25,3 Rm
Period 10.25,3 Rr; Slash 11.25,3 Rp; ShiftRight:shift 12.25,3,1.75,1 Rp; ArrowUp:arrow_up 14,3 -
ControlLeft:control 0,4,1.25,1 Lp; MetaLeft:meta 1.25,4,1.25,1 Lp; AltLeft:alt 2.5,4,1.25,1 Lt; Space:space 3.75,4,6.25,1 Lt; AltRight:alt_graph 10,4 Rt
Fn:fn 11,4 ?; ControlRight:control 12,4 Rp; ArrowLeft:arrow_left 13,4 -; ArrowDown:arrow_down 14,4 -; ArrowRight:arrow_right 15,4 -
Home:home 15,0 -
PageUp:page_up 15,1 -
PageDown:page_down 15,2 -
End:end 15,3 -
`
	},
	ansi_75: {
		name: 'ANSI 75 %',
		family: 'row_staggered',
		keys: `
Backquote 0,0 Lp; Digit1 1,0 Lp; Digit2 2,0 Lr; Digit3 3,0 Lm; Digit4 4,0 Li
Digit5 5,0 Li; Digit6 6,0 Ri; Digit7 7,0 Ri; Digit8 8,0 Rm; Digit9 9,0 Rr
Digit0 10,0 Rp; Minus 11,0 Rp; Equal 12,0 Rp; Backspace:backspace 13,0,2,1 Rp
Tab:tab 0,1,1.5,1 Lp; KeyQ 1.5,1 Lp; KeyW 2.5,1 Lr; KeyE 3.5,1 Lm; KeyR 4.5,1 Li
KeyT 5.5,1 Li; KeyY 6.5,1 Ri; KeyU 7.5,1 Ri; KeyI 8.5,1 Rm; KeyO 9.5,1 Rr
KeyP 10.5,1 Rp; BracketLeft 11.5,1 Rp; BracketRight 12.5,1 Rp; Backslash 13.5,1,1.5,1 Rp
CapsLock:caps_lock 0,2,1.75,1 Lp; KeyA 1.75,2 Lp; KeyS 2.75,2 Lr; KeyD 3.75,2 Lm; KeyF 4.75,2 Li
KeyG 5.75,2 Li; KeyH 6.75,2 Ri; KeyJ 7.75,2 Ri; KeyK 8.75,2 Rm; KeyL 9.75,2 Rr
Semicolon 10.75,2 Rp; Quote 11.75,2 Rp; Enter:enter 12.75,2,2.25,1 Rp
ShiftLeft:shift 0,3,2.25,1 Lp; KeyZ 2.25,3 Lp; KeyX 3.25,3 Lr; KeyC 4.25,3 Lm; KeyV 5.25,3 Li
KeyB 6.25,3 Li; KeyN 7.25,3 Ri; KeyM 8.25,3 Ri; Comma 9.25,3 Rm; Period 10.25,3 Rr
Slash 11.25,3 Rp; ShiftRight:shift 12.25,3,1.75,1 Rp; ArrowUp:arrow_up 14,3 -
ControlLeft:control 0,4,1.25,1 Lp; MetaLeft:meta 1.25,4,1.25,1 Lp; AltLeft:alt 2.5,4,1.25,1 Lt; Space:space 3.75,4,6.25,1 Lt; AltRight:alt_graph 10,4 Rt
Fn:fn 11,4 ?; ControlRight:control 12,4 Rp; ArrowLeft:arrow_left 13,4 -; ArrowDown:arrow_down 14,4 -; ArrowRight:arrow_right 15,4 -
Home:home 15,0 -
PageUp:page_up 15,1 -
PageDown:page_down 15,2 -
End:end 15,3 -
`
	},
	apple_iso: {
		name: 'Apple ISO',
		family: 'row_staggered',
		keys: `
Backquote 0,0 Lp; Digit1 1,0 Lp; Digit2 2,0 Lr; Digit3 3,0 Lm; Digit4 4,0 Li
Digit5 5,0 Li; Digit6 6,0 Ri; Digit7 7,0 Ri; Digit8 8,0 Rm; Digit9 9,0 Rr
Digit0 10,0 Rp; Minus 11,0 Rp; Equal 12,0 Rp; Backspace:backspace 13,0,1.5,1 Rp
Tab:tab 0,1,1.5,1 Lp; KeyQ 1.5,1 Lp; KeyW 2.5,1 Lr; KeyE 3.5,1 Lm; KeyR 4.5,1 Li
KeyT 5.5,1 Li; KeyY 6.5,1 Ri; KeyU 7.5,1 Ri; KeyI 8.5,1 Rm; KeyO 9.5,1 Rr
KeyP 10.5,1 Rp; BracketLeft 11.5,1 Rp; BracketRight 12.5,1 Rp; Enter:enter 13.5,1,1,2 Rp _13.75,0.75
CapsLock:caps_lock 0,2,1.75,1 Lp; KeyA 1.75,2 Lp; KeyS 2.75,2 Lr; KeyD 3.75,2 Lm; KeyF 4.75,2 Li
KeyG 5.75,2 Li; KeyH 6.75,2 Ri; KeyJ 7.75,2 Ri; KeyK 8.75,2 Rm; KeyL 9.75,2 Rr
Semicolon 10.75,2 Rp; Quote 11.75,2 Rp; Backslash 12.75,2 Rp
ShiftLeft:shift 0,3,1.25,1 Lp; IntlBackslash 1.25,3 Lp; KeyZ 2.25,3 Lp; KeyX 3.25,3 Lr; KeyC 4.25,3 Lm
KeyV 5.25,3 Li; KeyB 6.25,3 Li; KeyN 7.25,3 Ri; KeyM 8.25,3 Ri; Comma 9.25,3 Rm
Period 10.25,3 Rr; Slash 11.25,3 Rp; ShiftRight:shift 12.25,3,2.25,1 Rp
Fn:fn 0,4 Lp; ControlLeft:control 1,4 Lp; AltLeft:option 2,4 Lp; MetaLeft:command 3,4,1.25,1 Lt; Space:space 4.25,4,5,1 Lt
MetaRight:command 9.25,4,1.25,1 Rt; AltRight:option 10.5,4 Rt; ArrowLeft:arrow_left 11.5,4 -; ArrowUp:arrow_up 12.5,4,1,0.5 -; ArrowDown:arrow_down 12.5,4.5,1,0.5 -
ArrowRight:arrow_right 13.5,4 -
`
	},
	apple_ansi: {
		name: 'Apple ANSI',
		family: 'row_staggered',
		keys: `
Backquote 0,0 Lp; Digit1 1,0 Lp; Digit2 2,0 Lr; Digit3 3,0 Lm; Digit4 4,0 Li
Digit5 5,0 Li; Digit6 6,0 Ri; Digit7 7,0 Ri; Digit8 8,0 Rm; Digit9 9,0 Rr
Digit0 10,0 Rp; Minus 11,0 Rp; Equal 12,0 Rp; Backspace:backspace 13,0,1.5,1 Rp
Tab:tab 0,1,1.5,1 Lp; KeyQ 1.5,1 Lp; KeyW 2.5,1 Lr; KeyE 3.5,1 Lm; KeyR 4.5,1 Li
KeyT 5.5,1 Li; KeyY 6.5,1 Ri; KeyU 7.5,1 Ri; KeyI 8.5,1 Rm; KeyO 9.5,1 Rr
KeyP 10.5,1 Rp; BracketLeft 11.5,1 Rp; BracketRight 12.5,1 Rp; Backslash 13.5,1 Rp
CapsLock:caps_lock 0,2,1.75,1 Lp; KeyA 1.75,2 Lp; KeyS 2.75,2 Lr; KeyD 3.75,2 Lm; KeyF 4.75,2 Li
KeyG 5.75,2 Li; KeyH 6.75,2 Ri; KeyJ 7.75,2 Ri; KeyK 8.75,2 Rm; KeyL 9.75,2 Rr
Semicolon 10.75,2 Rp; Quote 11.75,2 Rp; Enter:enter 12.75,2,1.75,1 Rp
ShiftLeft:shift 0,3,2.25,1 Lp; KeyZ 2.25,3 Lp; KeyX 3.25,3 Lr; KeyC 4.25,3 Lm; KeyV 5.25,3 Li
KeyB 6.25,3 Li; KeyN 7.25,3 Ri; KeyM 8.25,3 Ri; Comma 9.25,3 Rm; Period 10.25,3 Rr
Slash 11.25,3 Rp; ShiftRight:shift 12.25,3,2.25,1 Rp
Fn:fn 0,4 Lp; ControlLeft:control 1,4 Lp; AltLeft:option 2,4 Lp; MetaLeft:command 3,4,1.25,1 Lt; Space:space 4.25,4,5,1 Lt
MetaRight:command 9.25,4,1.25,1 Rt; AltRight:option 10.5,4 Rt; ArrowLeft:arrow_left 11.5,4 -; ArrowUp:arrow_up 12.5,4,1,0.5 -; ArrowDown:arrow_down 12.5,4.5,1,0.5 -
ArrowRight:arrow_right 13.5,4 -
`
	},
	apple_iso_keypad: {
		name: 'Apple ISO (with keypad)',
		family: 'row_staggered',
		keys: `
Backquote 0,0 Lp; Digit1 1,0 Lp; Digit2 2,0 Lr; Digit3 3,0 Lm; Digit4 4,0 Li
Digit5 5,0 Li; Digit6 6,0 Ri; Digit7 7,0 Ri; Digit8 8,0 Rm; Digit9 9,0 Rr
Digit0 10,0 Rp; Minus 11,0 Rp; Equal 12,0 Rp; Backspace:backspace 13,0,1.5,1 Rp
Tab:tab 0,1,1.5,1 Lp; KeyQ 1.5,1 Lp; KeyW 2.5,1 Lr; KeyE 3.5,1 Lm; KeyR 4.5,1 Li
KeyT 5.5,1 Li; KeyY 6.5,1 Ri; KeyU 7.5,1 Ri; KeyI 8.5,1 Rm; KeyO 9.5,1 Rr
KeyP 10.5,1 Rp; BracketLeft 11.5,1 Rp; BracketRight 12.5,1 Rp; Enter:enter 13.5,1,1,2 Rp _13.75,0.75
CapsLock:caps_lock 0,2,1.75,1 Lp; KeyA 1.75,2 Lp; KeyS 2.75,2 Lr; KeyD 3.75,2 Lm; KeyF 4.75,2 Li
KeyG 5.75,2 Li; KeyH 6.75,2 Ri; KeyJ 7.75,2 Ri; KeyK 8.75,2 Rm; KeyL 9.75,2 Rr
Semicolon 10.75,2 Rp; Quote 11.75,2 Rp; Backslash 12.75,2 Rp
ShiftLeft:shift 0,3,1.25,1 Lp; IntlBackslash 1.25,3 Lp; KeyZ 2.25,3 Lp; KeyX 3.25,3 Lr; KeyC 4.25,3 Lm
KeyV 5.25,3 Li; KeyB 6.25,3 Li; KeyN 7.25,3 Ri; KeyM 8.25,3 Ri; Comma 9.25,3 Rm
Period 10.25,3 Rr; Slash 11.25,3 Rp; ShiftRight:shift 12.25,3,2.25,1 Rp
ControlLeft:control 0,4,1.5,1 Lp; AltLeft:option 1.5,4,1.25,1 Lp; MetaLeft:command 2.75,4,1.5,1 Lt; Space:space 4.25,4,6,1 Lt; MetaRight:command 10.25,4,1.5,1 Rt
AltRight:option 11.75,4,1.25,1 Rt; ControlRight:control 13,4,1.5,1 Rp
`
	},
	apple_ansi_keypad: {
		name: 'Apple ANSI (with keypad)',
		family: 'row_staggered',
		keys: `
Backquote 0,0 Lp; Digit1 1,0 Lp; Digit2 2,0 Lr; Digit3 3,0 Lm; Digit4 4,0 Li
Digit5 5,0 Li; Digit6 6,0 Ri; Digit7 7,0 Ri; Digit8 8,0 Rm; Digit9 9,0 Rr
Digit0 10,0 Rp; Minus 11,0 Rp; Equal 12,0 Rp; Backspace:backspace 13,0,1.5,1 Rp
Tab:tab 0,1,1.5,1 Lp; KeyQ 1.5,1 Lp; KeyW 2.5,1 Lr; KeyE 3.5,1 Lm; KeyR 4.5,1 Li
KeyT 5.5,1 Li; KeyY 6.5,1 Ri; KeyU 7.5,1 Ri; KeyI 8.5,1 Rm; KeyO 9.5,1 Rr
KeyP 10.5,1 Rp; BracketLeft 11.5,1 Rp; BracketRight 12.5,1 Rp; Backslash 13.5,1 Rp
CapsLock:caps_lock 0,2,1.75,1 Lp; KeyA 1.75,2 Lp; KeyS 2.75,2 Lr; KeyD 3.75,2 Lm; KeyF 4.75,2 Li
KeyG 5.75,2 Li; KeyH 6.75,2 Ri; KeyJ 7.75,2 Ri; KeyK 8.75,2 Rm; KeyL 9.75,2 Rr
Semicolon 10.75,2 Rp; Quote 11.75,2 Rp; Enter:enter 12.75,2,1.75,1 Rp
ShiftLeft:shift 0,3,2.25,1 Lp; KeyZ 2.25,3 Lp; KeyX 3.25,3 Lr; KeyC 4.25,3 Lm; KeyV 5.25,3 Li
KeyB 6.25,3 Li; KeyN 7.25,3 Ri; KeyM 8.25,3 Ri; Comma 9.25,3 Rm; Period 10.25,3 Rr
Slash 11.25,3 Rp; ShiftRight:shift 12.25,3,2.25,1 Rp
ControlLeft:control 0,4,1.5,1 Lp; AltLeft:option 1.5,4,1.25,1 Lp; MetaLeft:command 2.75,4,1.5,1 Lt; Space:space 4.25,4,6,1 Lt; MetaRight:command 10.25,4,1.5,1 Rt
AltRight:option 11.75,4,1.25,1 Rt; ControlRight:control 13,4,1.5,1 Rp
`
	},
	ergodox: {
		name: 'ErgoDox',
		family: 'split_columnar',
		keys: `
Backquote 0,0.375,1.5,1 Lp
Tab:tab 0,1.375,1.5,1 Lp
CapsLock:caps_lock 0,2.375,1.5,1 Lp
ShiftLeft:shift 0,3.375,1.5,1 Lp
Digit1 1.5,0.375 Lp
KeyQ 1.5,1.375 Lp
KeyA 1.5,2.375 Lp
KeyZ 1.5,3.375 Lp
L_B1~ 1.5,4.375 Lp
Digit2 2.5,0.125 Lr
KeyW 2.5,1.125 Lr
KeyS 2.5,2.125 Lr
KeyX 2.5,3.125 Lr
L_B2~ 2.5,4.125 Lr
Digit3 3.5,0 Lm
KeyE 3.5,1 Lm
KeyD 3.5,2 Lm
KeyC 3.5,3 Lm
L_B3~ 3.5,4 Lm
Digit4 4.5,0.125 Li
KeyR 4.5,1.125 Li
KeyF 4.5,2.125 Li
KeyV 4.5,3.125 Li
L_B4~ 4.5,4.125 Li
Digit5 5.5,0.25 Li
KeyT 5.5,1.25 Li
KeyG 5.5,2.25 Li
KeyB 5.5,3.25 Li
L_B0~ 0.5,4.375 Lp
L_I0~ 6.5,0.25 Li
L_I1~ 6.5,1.25,1,1.5 Li
L_I2~ 6.5,2.75,1,1.5 Li
L_T0~ 7.5,4.5 Lt @25,6.5,4.5; L_T1~ 8.5,4.5 Lt @25,6.5,4.5
L_T2~ 8.5,5.5 Lt @25,6.5,4.5; L_T3~ 6.5,5.5,1,2 Lt @25,6.5,4.5; L_T4~ 7.5,5.5,1,2 Lt @25,6.5,4.5
L_T5~ 8.5,6.5 Lt @25,6.5,4.5
Digit6 12,0.25 Ri
KeyY 12,1.25 Ri
KeyH 12,2.25 Ri
KeyN 12,3.25 Ri
Digit7 13,0.125 Ri
KeyU 13,1.125 Ri
KeyJ 13,2.125 Ri
KeyM 13,3.125 Ri
R_B4~ 13,4.125 Ri
Digit8 14,0 Rm
KeyI 14,1 Rm
KeyK 14,2 Rm
Comma 14,3 Rm
R_B3~ 14,4 Rm
Digit9 15,0.125 Rr
KeyO 15,1.125 Rr
KeyL 15,2.125 Rr
Period 15,3.125 Rr
R_B2~ 15,4.125 Rr
Digit0 16,0.375 Rp
KeyP 16,1.375 Rp
Semicolon 16,2.375 Rp
Slash 16,3.375 Rp
R_B1~ 16,4.375 Rp
Minus 17,0.375,1.5,1 Rp
BracketLeft 17,1.375,1.5,1 Rp
Quote 17,2.375,1.5,1 Rp
ShiftRight:shift 17,3.375,1.5,1 Rp
R_B0~ 17,4.375 Rp
R_I0=Equal 11,0.25 Ri
R_I1=BracketRight 11,1.25,1,1.5 Ri
R_I2=Backslash 11,2.75,1,1.5 Ri
R_T0~ 10,4.5 Rt @-25,12,4.5; R_T1~ 9,4.5 Rt @-25,12,4.5
R_T2~ 9,5.5 Rt @-25,12,4.5; R_T3=Space:space 11,5.5,1,2 Rt @-25,12,4.5; R_T4=Enter:enter 10,5.5,1,2 Rt @-25,12,4.5
R_T5~ 9,6.5 Rt @-25,12,4.5
`
	},
	...MORE_BOARDS
};

// The Esc and F rows, by the board that stands for each.
export const FUNCTION_ROW_OF = {
	iso: `
Escape:escape 0,-1.25 Lp; F1:f1 2,-1.25 -; F2:f2 3,-1.25 -; F3:f3 4,-1.25 -; F4:f4 5,-1.25 -
F5:f5 6.5,-1.25 -; F6:f6 7.5,-1.25 -; F7:f7 8.5,-1.25 -; F8:f8 9.5,-1.25 -; F9:f9 11,-1.25 -
F10:f10 12,-1.25 -; F11:f11 13,-1.25 -; F12:f12 14,-1.25 -
`,
	iso_laptop: `
Escape:escape 0,-0.6,1.2,0.6 Lp; F1:f1 1.2,-0.6,1,0.6 -; F2:f2 2.2,-0.6,1,0.6 -; F3:f3 3.2,-0.6,1,0.6 -; F4:f4 4.2,-0.6,1,0.6 -
F5:f5 5.2,-0.6,1,0.6 -; F6:f6 6.2,-0.6,1,0.6 -; F7:f7 7.2,-0.6,1,0.6 -; F8:f8 8.2,-0.6,1,0.6 -; F9:f9 9.2,-0.6,1,0.6 -
F10:f10 10.2,-0.6,1,0.6 -; F11:f11 11.2,-0.6,1,0.6 -; F12:f12 12.2,-0.6,1,0.6 -; Delete:delete 13.2,-0.6,1.6,0.6 -
`,
	iso_75: `
Escape:escape 0,-1 Lp; F1:f1 1,-1 -; F2:f2 2,-1 -; F3:f3 3,-1 -; F4:f4 4,-1 -
F5:f5 5,-1 -; F6:f6 6,-1 -; F7:f7 7,-1 -; F8:f8 8,-1 -; F9:f9 9,-1 -
F10:f10 10,-1 -; F11:f11 11,-1 -; F12:f12 12,-1 -; PrintScreen:print_screen 13,-1 -; Insert:insert 14,-1 -
Delete:delete 15,-1 -
`,
	apple_iso: `
Escape:escape 0,-1,1.5,1 Lp; F1:f1 1.5,-1 -; F2:f2 2.5,-1 -; F3:f3 3.5,-1 -; F4:f4 4.5,-1 -
F5:f5 5.5,-1 -; F6:f6 6.5,-1 -; F7:f7 7.5,-1 -; F8:f8 8.5,-1 -; F9:f9 9.5,-1 -
F10:f10 10.5,-1 -; F11:f11 11.5,-1 -; F12:f12 12.5,-1 -; TouchId~:touch_id 13.5,-1 -
`
};

// The other boards that share one of those rows.
export const SAME_ROW = {
	iso: ['ansi', 'abnt', 'jis'],
	iso_laptop: ['ansi_laptop'],
	iso_75: ['ansi_75'],
	apple_iso: ['apple_ansi', 'apple_iso_keypad', 'apple_ansi_keypad']
};

export const round = (value) => String(Number(value.toFixed(4)));

export const entries = (text) =>
	text
		.split(/[;\n]/)
		.map((entry) => entry.trim())
		.filter(Boolean)
		.sort();

/** A key in the table's notation; `doubtful` when its finger is not pinned. */
function describe(key, doubtful) {
	let name = key.id;
	if (key.code === undefined) name += '~';
	else if (key.code !== key.id) name += `=${key.code}`;
	if (key.legend) name += `:${key.legend}`;
	let text = `${name} ${round(key.x)},${round(key.y)}`;
	const w = key.w ?? 1;
	const h = key.h ?? 1;
	if (w !== 1 || h !== 1) text += `,${round(w)},${round(h)}`;
	let owner = '-';
	if (key.hand) {
		const finger = key.finger === 'pinky' ? 'p' : key.finger[0];
		owner = `${key.hand[0].toUpperCase()}${finger}`;
	}
	text += ` ${doubtful ? '?' : owner}`;
	if (key.r !== undefined) text += ` @${key.r},${round(key.rx)},${round(key.ry)}`;
	if (key.bottom) text += ` _${round(key.bottom.x)},${round(key.bottom.w)}`;
	return text;
}

/** Keys in the table's notation, leaving unpinned what the table marks `?`. */
export function drawn(keys, expected) {
	const doubtful = new Set(
		expected.filter((entry) => entry.includes(' ?')).map((entry) => entry.split(/[ ~=:]/)[0])
	);
	return keys.map((key) => describe(key, doubtful.has(key.id))).sort();
}
