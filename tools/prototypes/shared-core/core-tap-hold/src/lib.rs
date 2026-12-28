// tools/prototypes/shared-core/core-tap-hold/src/lib.rs

//! ==============================================================================
//! MODULE: Ergopti core
//! DESCRIPTION:
//! Every engine of Ergopti written once, for every system: pure machines that
//! take events with their time and return decisions. Each system keeps only its
//! adapter (hooks, timers, key injection, settings).
//!
//! FEATURES & RATIONALE:
//! 1. No clock, timer, allocation the host frees, or OS call inside: the host
//!    passes the time and asks each machine for its next deadline.
//! 2. No panic path across the boundary: every input is checked and an error is
//!    returned instead.
//!
//! ==============================================================================

pub mod keys;
