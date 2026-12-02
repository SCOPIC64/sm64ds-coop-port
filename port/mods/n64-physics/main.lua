-- name: N64 Physics
-- description: Mario moves with Super Mario 64 (N64) walking, slopes, jumps, flips, long jump, dive and air steering. Luigi, Wario and Yoshi stay DS.
-- author: SM64DS Co-op contributors; physics translated from n64decomp/sm64
-- incompatible: sm64-movement
-- incompatible: sm64-movement-decomp
-- Inspired by "N64 Physics" by Tango (tangos.dev). No code from that mod is used:
-- everything here is a fresh translation of the public n64decomp/sm64 source
-- (commit 9921382a68bb0c865e5e45eb594d9c64db59b1af) onto this port's Lua API.

assert(sm64ds.api_version >= 3, 'N64 Physics needs the pre-physics Lua API (preview12 or newer)')
