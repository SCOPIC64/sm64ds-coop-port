# N64 Physics

Mario moves with Super Mario 64 (N64) equations. Luigi, Wario and Yoshi, Mega
Mario, wing flight and cutscenes stay on the DS rules. Turn the mod off and the
DS motion path is back, unchanged.

Enable it in Host > Mods (or the Mods menu in solo). It conflicts with
`sm64-movement` and `sm64-movement-decomp`; enable only one of the three.

## What it changes

Translated from `n64decomp/sm64` (commit `9921382a68bb0c865e5e45eb594d9c64db59b1af`):

| Area | Source routine |
| --- | --- |
| Walking speed, turn limit, quicksand slowdown | `update_walking_speed` |
| Slope acceleration and deceleration | `apply_slope_accel`, `apply_slope_decel`, `update_decelerating_speed` |
| Air steering (jumps, flips, dive, wall kick) | `update_air_without_turn` |
| Air steering with turning | `update_air_with_turn` |
| Gravity, terminal speed, jump-release cut, wing glide, long jump gravity | `apply_gravity` |
| Jump, double, triple, long jump (BLJ keeps negative speed), backflip, side flip, wall kick, dive launches | `set_mario_action_airborne` |

DS geometry, collision, animations, sounds and action transitions remain native.
This is a movement-math port, not a full N64 engine: swimming, flight, poles,
ground pound, lava boosts, shells and N64 wall collision are not replaced yet.

## Dive

`N64_DIVE` at the top of `20-ds-adapter.lua` switches the dive launch (+15 speed,
capped at 48). The dive's DS state address comes from the symbol table
(`Player::St_Dive_Init`); only the launch is hooked, because the symbol table
lists no separate dive main function. Set it to `false` if it misbehaves.

## Online

The host transfers this mod to room players like any Lua mod, but the Lua API
only runs gameplay callbacks for the local owner, and remote players are not
exposed to Lua. A peer simulating your Mario with native DS motion will disagree
with your N64 motion. Treat this mod as **solo** until the engine can run the
same Lua for every player and keep its state in the rollback snapshot (see
`PLAN-online.md`).

## Testing

`port/tests/n64_physics_test.lua` checks the core equations against hand-computed
values from the decomp, using any Lua 5.4 interpreter:

    lua port/tests/n64_physics_test.lua port/mods

It has been run (22 checks, all passing). The DS adapter in `20-ds-adapter.lua`
parses, but has **not** been played in the game: there was no cartridge data
available when it was written. Verify jumps, long jump, backflip and the dive in
solo before publishing.

## Credits

- n64decomp/sm64 contributors: the movement code translated here.
- Tango (tangos.dev): the original "N64 Physics" mod for the tangOS port, whose
  feature list inspired this one. None of its code is used.
- SM64DS Co-op contributors: the Lua adapter and API.
