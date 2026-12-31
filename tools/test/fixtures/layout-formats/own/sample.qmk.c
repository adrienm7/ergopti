#include QMK_KEYBOARD_H
/* A sample: [0] = LAYOUT(KC_NO) in a comment. */
const uint16_t PROGMEM keymaps[][MATRIX_ROWS][MATRIX_COLS] = {
	[_BASE] = LAYOUT_planck_grid( // twelve by four
		KC_TAB,  KC_B, KC_W, KC_F, KC_P, KC_G, KC_J, KC_L, KC_U, KC_Y, KC_SCLN, KC_BSPC,
		KC_LCTL, KC_A, LSFT_T(KC_R), KC_S, KC_T, KC_D, KC_H, KC_N, KC_E, KC_I, KC_O, KC_QUOT,
		KC_LSFT, KC_Z, KC_X, KC_C, KC_V, KC_B, KC_K, KC_M, KC_COMM, KC_DOT, KC_SLSH, KC_ENT,
		_______, _______, _______, _______, MO(_LOWER), KC_SPC, KC_SPC, _______, _______, _______, _______, _______
	),
	[_LOWER] = LAYOUT_planck_grid(KC_1)
};
