# script_native (Linux)

STATUS: not implemented here, and deliberately so.

## Purpose

The compiled helpers that a driver's scripts load or start. This folder exists on
every driver because an absence must be a decision rather than an oversight.

## What Linux uses instead

The daemon's Lua code calls the system libraries through LuaJIT's FFI, so no such
helper has to be compiled.
