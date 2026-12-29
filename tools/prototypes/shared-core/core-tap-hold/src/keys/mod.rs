// tools/prototypes/shared-core/core-tap-hold/src/keys/mod.rs

//! ==============================================================================
//! MODULE: Key decisions
//! DESCRIPTION:
//! The machines that decide what a key does from the time it is held and the
//! keys around it: tap dance, home row modifiers, tap-hold, one-shots, rolls
//! and pair keys. They replay the shared corpora of the tap-hold package and
//! of the drivers' shared tree.
//! ==============================================================================

pub mod abi;
pub mod home_row;
pub mod key;
pub mod key_pairs;
pub mod multi_tap;
pub mod tap_dance;
pub mod tap_hold;
pub mod tap_hold_data;
