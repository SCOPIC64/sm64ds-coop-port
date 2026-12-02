# Making N64 Physics work online (engine work, not done)

Why it desyncs today: `docs/MOD-API.md` says gameplay callbacks run for the
local owner only, remote players are absent from `gMarioStates`, and the
rollback snapshot (`hal/rollback.cpp`) does not capture Lua state. A peer that
simulates your Mario natively will not reproduce N64 motion.

Needed, in order:

1. Run the same enabled Lua hooks for every seated player on every peer, with a
   per-player Lua state table (`ground`, `flight`, `mode`, `engine_state` in
   `20-ds-adapter.lua`).
2. Serialise those per-player tables into the rollback snapshot and restore them
   on rewind. The adapter state is only a few numbers and strings, so a flat
   key/value blob per player is enough.
3. Require the room's mod list and script hashes to match on all peers before
   the session starts (the host already transfers scripts).
4. Gate on the two-player loopback test (600 frames per peer, zero
   unrecoverable rewinds) from `COOP_PREVIEW.md`, with the mod enabled.

Entry points: `hal/coop_mods.cpp` (hook dispatch, `gMarioStates` views) and
`hal/rollback.cpp` (snapshot). Step 4 needs a built port and cartridge data, so
none of this was attempted without being able to run it.
