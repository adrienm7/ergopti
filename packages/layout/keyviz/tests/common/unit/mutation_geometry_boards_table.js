// packages/layout/keyviz/tests/common/unit/mutation_geometry_boards_table.js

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

export const MORE_BOARDS = {
	moonlander: {
		name: 'Moonlander',
		family: 'split_columnar',
		keys: `
Backquote 0,0.25 Lp
Tab:tab 0,1.25 Lp
CapsLock:caps_lock 0,2.25 Lp
ShiftLeft:shift 0,3.25 Lp
L_B0~ 0,4.25 Lp
Digit1 1,0.25 Lp
KeyQ 1,1.25 Lp
KeyA 1,2.25 Lp
KeyZ 1,3.25 Lp
L_B1~ 1,4.25 Lp
Digit2 2,0.125 Lr
KeyW 2,1.125 Lr
KeyS 2,2.125 Lr
KeyX 2,3.125 Lr
L_B2~ 2,4.125 Lr
Digit3 3,0 Lm
KeyE 3,1 Lm
KeyD 3,2 Lm
KeyC 3,3 Lm
L_B3~ 3,4 Lm
Digit4 4,0.125 Li
KeyR 4,1.125 Li
KeyF 4,2.125 Li
KeyV 4,3.125 Li
L_B4~ 4,4.125 Li
Digit5 5,0.25 Li
KeyT 5,1.25 Li
KeyG 5,2.25 Li
KeyB 5,3.25 Li
L_I0~ 6,0.25 Li
L_I1~ 6,1.25 Li
L_I2~ 6,2.25 Li
L_R~ 6,4.25 Lt
L_T0=Space:space 4.5,5.5 Lt @20,4.5,5.5; L_T1~ 5.5,5.5 Lt @20,4.5,5.5; L_T2~ 6.5,5.5 Lt @20,4.5,5.5
Equal 10,0.25 Ri
BracketRight 10,1.25 Ri
Backslash 10,2.25 Ri
Digit6 11,0.25 Ri
KeyY 11,1.25 Ri
KeyH 11,2.25 Ri
KeyN 11,3.25 Ri
Digit7 12,0.125 Ri
KeyU 12,1.125 Ri
KeyJ 12,2.125 Ri
KeyM 12,3.125 Ri
R_B4~ 12,4.125 Ri
Digit8 13,0 Rm
KeyI 13,1 Rm
KeyK 13,2 Rm
Comma 13,3 Rm
R_B3~ 13,4 Rm
Digit9 14,0.125 Rr
KeyO 14,1.125 Rr
KeyL 14,2.125 Rr
Period 14,3.125 Rr
R_B2~ 14,4.125 Rr
Digit0 15,0.25 Rp
KeyP 15,1.25 Rp
Semicolon 15,2.25 Rp
Slash 15,3.25 Rp
R_B1~ 15,4.25 Rp
Minus 16,0.25 Rp
BracketLeft 16,1.25 Rp
Quote 16,2.25 Rp
ShiftRight:shift 16,3.25 Rp
R_B0~ 16,4.25 Rp; R_R~ 10,4.25 Rt
R_T2~ 9.5,5.5 Rt @-20,12.5,5.5; R_T1~ 10.5,5.5 Rt @-20,12.5,5.5; R_T0=Enter:enter 11.5,5.5 Rt @-20,12.5,5.5
`
	},
	typematrix_2030: {
		name: 'TypeMatrix 2030',
		family: 'ortholinear',
		keys: `
Backquote 0,0 Lp; Digit1 1,0 Lp; Digit2 2,0 Lr; Digit3 3,0 Lm; Digit4 4,0 Li
Digit5 5,0 Li; Delete:delete 6,0 Ri; Digit6 7,0 Ri; Digit7 8,0 Ri; Digit8 9,0 Rm
Digit9 10,0 Rr; Digit0 11,0 Rp; Minus 12,0 Rp; Equal 13,0 Rp
Tab:tab 0,1 Lp; KeyQ 1,1 Lp; KeyW 2,1 Lr; KeyE 3,1 Lm; KeyR 4,1 Li
KeyT 5,1 Li; Backspace:backspace 6,1,1,2 Ri; KeyY 7,1 Ri; KeyU 8,1 Ri; KeyI 9,1 Rm
KeyO 10,1 Rr; KeyP 11,1 Rp; BracketLeft 12,1 Rp; BracketRight 13,1 Rp
ShiftLeft:shift 0,2,1,2 Lp; KeyA 1,2 Lp; KeyS 2,2 Lr; KeyD 3,2 Lm; KeyF 4,2 Li
KeyG 5,2 Li; KeyH 7,2 Ri; KeyJ 8,2 Ri; KeyK 9,2 Rm; KeyL 10,2 Rr
Semicolon 11,2 Rp; Quote 12,2 Rp; Backslash 13,2 Rp
KeyZ 1,3 Lp; KeyX 2,3 Lr; KeyC 3,3 Lm; KeyV 4,3 Li; KeyB 5,3 Li
Enter:enter 6,3 Ri; KeyN 7,3 Ri; KeyM 8,3 Ri; Comma 9,3 Rm; Period 10,3 Rr
Slash 11,3 Rp; ShiftRight:shift 12,3,2,1 Rp
ControlLeft:control 0,4,1.5,1 Lp; MetaLeft:meta 1.5,4 Lp; AltLeft:alt 2.5,4 Lt; Space:space 3.5,4,6,1 Lt; AltRight:alt_graph 9.5,4 Rt
ContextMenu:menu 10.5,4 Rp; ControlRight:control 11.5,4,1.5,1 Rp
`
	},
	ortho_4x12: {
		name: 'Ortholinear 4×12 (Planck)',
		family: 'ortholinear',
		keys: `
Tab:tab 0,0 Lp; KeyQ 1,0 Lp; KeyW 2,0 Lr; KeyE 3,0 Lm; KeyR 4,0 Li
KeyT 5,0 Li; KeyY 6,0 Ri; KeyU 7,0 Ri; KeyI 8,0 Rm; KeyO 9,0 Rr
KeyP 10,0 Rp; Backspace:backspace 11,0 Rp
Escape:escape 0,1 Lp; KeyA 1,1 Lp; KeyS 2,1 Lr; KeyD 3,1 Lm; KeyF 4,1 Li
KeyG 5,1 Li; KeyH 6,1 Ri; KeyJ 7,1 Ri; KeyK 8,1 Rm; KeyL 9,1 Rr
Semicolon 10,1 Rp; Quote 11,1 Rp
ShiftLeft:shift 0,2 Lp; KeyZ 1,2 Lp; KeyX 2,2 Lr; KeyC 3,2 Lm; KeyV 4,2 Li
KeyB 5,2 Li; KeyN 6,2 Ri; KeyM 7,2 Ri; Comma 8,2 Rm; Period 9,2 Rr
Slash 10,2 Rp; Enter:enter 11,2 Rp
ControlLeft:control 0,3 Lp; Fn:fn 1,3 Lp; MetaLeft:meta 2,3 Lp; AltLeft:alt 3,3 Lt; Lower~:layer_lower 4,3 Lt
Space:space 5,3,2,1 Lt; Raise~:layer_raise 7,3 Rt; ArrowLeft:arrow_left 8,3 -; ArrowDown:arrow_down 9,3 -; ArrowUp:arrow_up 10,3 -
ArrowRight:arrow_right 11,3 -
`
	},
	ortho_5x12: {
		name: 'Ortholinear 5×12 (Preonic)',
		family: 'ortholinear',
		keys: `
Backquote 0,0 Lp; Digit1 1,0 Lp; Digit2 2,0 Lr; Digit3 3,0 Lm; Digit4 4,0 Li
Digit5 5,0 Li; Digit6 6,0 Ri; Digit7 7,0 Ri; Digit8 8,0 Rm; Digit9 9,0 Rr
Digit0 10,0 Rp; Backspace:backspace 11,0 Rp
Tab:tab 0,1 Lp; KeyQ 1,1 Lp; KeyW 2,1 Lr; KeyE 3,1 Lm; KeyR 4,1 Li
KeyT 5,1 Li; KeyY 6,1 Ri; KeyU 7,1 Ri; KeyI 8,1 Rm; KeyO 9,1 Rr
KeyP 10,1 Rp; Delete:delete 11,1 -
Escape:escape 0,2 Lp; KeyA 1,2 Lp; KeyS 2,2 Lr; KeyD 3,2 Lm; KeyF 4,2 Li
KeyG 5,2 Li; KeyH 6,2 Ri; KeyJ 7,2 Ri; KeyK 8,2 Rm; KeyL 9,2 Rr
Semicolon 10,2 Rp; Quote 11,2 Rp
ShiftLeft:shift 0,3 Lp; KeyZ 1,3 Lp; KeyX 2,3 Lr; KeyC 3,3 Lm; KeyV 4,3 Li
KeyB 5,3 Li; KeyN 6,3 Ri; KeyM 7,3 Ri; Comma 8,3 Rm; Period 9,3 Rr
Slash 10,3 Rp; Enter:enter 11,3 Rp
ControlLeft:control 0,4 Lp; Fn:fn 1,4 Lp; MetaLeft:meta 2,4 Lp; AltLeft:alt 3,4 Lt; Lower~:layer_lower 4,4 Lt
Space:space 5,4,2,1 Lt; Raise~:layer_raise 7,4 Rt; ArrowLeft:arrow_left 8,4 -; ArrowDown:arrow_down 9,4 -; ArrowUp:arrow_up 10,4 -
ArrowRight:arrow_right 11,4 -
`
	},
	split_3x6_3: {
		name: 'Split 3×6+3 (Corne)',
		family: 'split_columnar',
		keys: `
Tab:tab 0,0.375 Lp
ControlLeft:control 0,1.375 Lp
ShiftLeft:shift 0,2.375 Lp
KeyQ 1,0.375 Lp
KeyA 1,1.375 Lp
KeyZ 1,2.375 Lp
KeyW 2,0.25 Lr
KeyS 2,1.25 Lr
KeyX 2,2.25 Lr
KeyE 3,0.125 Lm
KeyD 3,1.125 Lm
KeyC 3,2.125 Lm
KeyR 4,0.25 Li
KeyF 4,1.25 Li
KeyV 4,2.25 Li
KeyT 5,0.375 Li
KeyG 5,1.375 Li
KeyB 5,2.375 Li
MetaLeft:meta 3.5,3.625 Lt; L_Lower~:layer_lower 4.5,3.625 Lt; Space:space 5.6,3.625 Lt @15,5.6,3.625
KeyY 8.5,0.375 Ri
KeyH 8.5,1.375 Ri
KeyN 8.5,2.375 Ri
KeyU 9.5,0.25 Ri
KeyJ 9.5,1.25 Ri
KeyM 9.5,2.25 Ri
KeyI 10.5,0.125 Rm
KeyK 10.5,1.125 Rm
Comma 10.5,2.125 Rm
KeyO 11.5,0.25 Rr
KeyL 11.5,1.25 Rr
Period 11.5,2.25 Rr
KeyP 12.5,0.375 Rp
Semicolon 12.5,1.375 Rp
Slash 12.5,2.375 Rp
Backspace:backspace 13.5,0.375 Rp
Quote 13.5,1.375 Rp
Escape:escape 13.5,2.375 Rp
Enter:enter 7.9,3.625 Rt @-15,8.9,3.625; R_Raise~:layer_raise 9,3.625 Rt; AltRight:alt_graph 10,3.625 Rt
`
	},
	split_4x6_5: {
		name: 'Split 4×6+5 (Lily58, Sofle)',
		family: 'split_columnar',
		keys: `
Backquote 0,0.375 Lp
Tab:tab 0,1.375 Lp
ControlLeft:control 0,2.375 Lp
ShiftLeft:shift 0,3.375 Lp
Digit1 1,0.375 Lp
KeyQ 1,1.375 Lp
KeyA 1,2.375 Lp
KeyZ 1,3.375 Lp
Digit2 2,0.25 Lr
KeyW 2,1.25 Lr
KeyS 2,2.25 Lr
KeyX 2,3.25 Lr
Digit3 3,0.125 Lm
KeyE 3,1.125 Lm
KeyD 3,2.125 Lm
KeyC 3,3.125 Lm
Digit4 4,0.25 Li
KeyR 4,1.25 Li
KeyF 4,2.25 Li
KeyV 4,3.25 Li
Digit5 5,0.375 Li
KeyT 5,1.375 Li
KeyG 5,2.375 Li
KeyB 5,3.375 Li; BracketLeft 6,3.5 Li
AltLeft:alt 2.5,4.625 Lt; MetaLeft:meta 3.5,4.625 Lt; L_Lower~:layer_lower 4.5,4.625 Lt; Space:space 5.6,4.625 Lt @15,5.6,4.625
BracketRight 8,3.5 Ri
Digit6 9,0.375 Ri
KeyY 9,1.375 Ri
KeyH 9,2.375 Ri
KeyN 9,3.375 Ri
Digit7 10,0.25 Ri
KeyU 10,1.25 Ri
KeyJ 10,2.25 Ri
KeyM 10,3.25 Ri
Digit8 11,0.125 Rm
KeyI 11,1.125 Rm
KeyK 11,2.125 Rm
Comma 11,3.125 Rm
Digit9 12,0.25 Rr
KeyO 12,1.25 Rr
KeyL 12,2.25 Rr
Period 12,3.25 Rr
Digit0 13,0.375 Rp
KeyP 13,1.375 Rp
Semicolon 13,2.375 Rp
Slash 13,3.375 Rp
Minus 14,0.375 Rp
Backslash 14,1.375 Rp
Quote 14,2.375 Rp
ShiftRight:shift 14,3.375 Rp
Enter:enter 8.4,4.625 Rt @-15,9.4,4.625; R_Raise~:layer_raise 9.5,4.625 Rt; Backspace:backspace 10.5,4.625 Rt; MetaRight:meta 11.5,4.625 Rt
`
	},
	kinesis_advantage: {
		name: 'Kinesis Advantage',
		family: 'split_columnar',
		keys: `
Equal 0,0.5,1.25,1 Lp
Tab:tab 0,1.5,1.25,1 Lp
CapsLock:caps_lock 0,2.5,1.25,1 Lp
ShiftLeft:shift 0,3.5,1.25,1 Lp
Digit1 1.25,0.5 Lp
KeyQ 1.25,1.5 Lp
KeyA 1.25,2.5 Lp
KeyZ 1.25,3.5 Lp
Backquote 1.25,4.5 Lp
Digit2 2.25,0.25 Lr
KeyW 2.25,1.25 Lr
KeyS 2.25,2.25 Lr
KeyX 2.25,3.25 Lr
IntlBackslash 2.25,4.25 Lr
Digit3 3.25,0 Lm
KeyE 3.25,1 Lm
KeyD 3.25,2 Lm
KeyC 3.25,3 Lm
ArrowLeft:arrow_left 3.25,4 Lm
Digit4 4.25,0.25 Li
KeyR 4.25,1.25 Li
KeyF 4.25,2.25 Li
KeyV 4.25,3.25 Li
ArrowRight:arrow_right 4.25,4.25 Li
Digit5 5.25,0.375 Li
KeyT 5.25,1.375 Li
KeyG 5.25,2.375 Li
KeyB 5.25,3.375 Li
ControlLeft:control 7.25,5 Lt; AltLeft:alt 8.25,5 Lt
Backspace:backspace 6.25,6,1,2 Lt; Delete:delete 7.25,6,1,2 Lt; Home:home 8.25,6 Lt
End:end 8.25,7 Lt
MetaRight:meta 11.75,5 Rt; ControlRight:control 12.75,5 Rt
PageUp:page_up 11.75,6 Rt
PageDown:page_down 11.75,7 Rt
Enter:enter 12.75,6,1,2 Rt; Space:space 13.75,6,1,2 Rt
Digit6 14.75,0.375 Ri
KeyY 14.75,1.375 Ri
KeyH 14.75,2.375 Ri
KeyN 14.75,3.375 Ri
Digit7 15.75,0.25 Ri
KeyU 15.75,1.25 Ri
KeyJ 15.75,2.25 Ri
KeyM 15.75,3.25 Ri
ArrowUp:arrow_up 15.75,4.25 Ri
Digit8 16.75,0 Rm
KeyI 16.75,1 Rm
KeyK 16.75,2 Rm
Comma 16.75,3 Rm
ArrowDown:arrow_down 16.75,4 Rm
Digit9 17.75,0.25 Rr
KeyO 17.75,1.25 Rr
KeyL 17.75,2.25 Rr
Period 17.75,3.25 Rr
BracketLeft 17.75,4.25 Rr
Digit0 18.75,0.5 Rp
KeyP 18.75,1.5 Rp
Semicolon 18.75,2.5 Rp
Slash 18.75,3.5 Rp
BracketRight 18.75,4.5 Rp
Minus 19.75,0.5,1.25,1 Rp
Backslash 19.75,1.5,1.25,1 Rp
Quote 19.75,2.5,1.25,1 Rp
ShiftRight:shift 19.75,3.5,1.25,1 Rp
`
	},
	ergo: {
		name: 'Ergo (ortholinear, Ergo-L)',
		family: 'ortholinear',
		keys: `
Backquote 0,0 Lp; Digit1 1,0 Lp; Digit2 2,0 Lr; Digit3 3,0 Lm; Digit4 4,0 Li
Digit5 5,0 Li; Digit6 7,0 Ri; Digit7 8,0 Ri; Digit8 9,0 Rm; Digit9 10,0 Rr
Digit0 11,0 Rp; Minus 12,0 Rp
Tab:tab 0,1 Lp; KeyQ 1,1 Lp; KeyW 2,1 Lr; KeyE 3,1 Lm; KeyR 4,1 Li
KeyT 5,1 Li; KeyY 7,1 Ri; KeyU 8,1 Ri; KeyI 9,1 Rm; KeyO 10,1 Rr
KeyP 11,1 Rp; BracketLeft 12,1 Rp
KeyA 1,2 Lp; KeyS 2,2 Lr; KeyD 3,2 Lm; KeyF 4,2 Li; KeyG 5,2 Li
KeyH 7,2 Ri; KeyJ 8,2 Ri; KeyK 9,2 Rm; KeyL 10,2 Rr; Semicolon 11,2 Rp
Quote 12,2 Rp
IntlBackslash 0,3 Lp; KeyZ 1,3 Lp; KeyX 2,3 Lr; KeyC 3,3 Lm; KeyV 4,3 Li
KeyB 5,3 Li; KeyN 7,3 Ri; KeyM 8,3 Ri; Comma 9,3 Rm; Period 10,3 Rr
Slash 11,3 Rp; BracketRight 12,3 Rp
MetaLeft:meta 2.5,4 ?; AltLeft:alt 3.5,4 Lt; Space:space 4.5,4,1.5,1 Lt; AltRight:alt_graph 7,4,1.5,1 Rt; ShiftRight:shift 8.5,4 ?
`
	}
};
