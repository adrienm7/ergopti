// A hand-made QMK keymap.
#include QMK_KEYBOARD_H
enum combos { JK_ESC };
const uint16_t PROGMEM jk_combo[] = {KC_J, KC_K, COMBO_END};
combo_t key_combos[] = { COMBO(jk_combo, KC_ESC) };
const uint16_t PROGMEM keymaps[][MATRIX_ROWS][MATRIX_COLS] = {
    [0] = LAYOUT(
        CTL_T(KC_ESC), LSFT_T(KC_A), KC_S, LT(1, KC_SPC), MT(MOD_RCTL, KC_ENT), MO(2)
    ),
    [1] = LAYOUT(KC_TRNS, KC_TRNS, KC_TRNS, KC_TRNS, KC_TRNS, KC_TRNS)
};
