-- Offline check of port/mods/n64-physics/10-core.lua against hand-computed
-- values from n64decomp/sm64 (commit 9921382a). Run: lua n64_physics_test.lua <mods-dir>
local dir = arg and arg[1] or "../mods"
dofile(dir .. "/n64-physics/10-core.lua")
local P = N64Physics
local fails = 0
local function near(a, b, eps) return math.abs(a - b) <= (eps or 1e-4) end
local function check(name, ok) if not ok then fails = fails + 1; print("FAIL " .. name) else print("ok   " .. name) end end

local function mk(o)
    o = o or {}
    return { forwardVel = o.fv or 0, faceAngle = o.face or 0, intendedYaw = o.iyaw or 0, intendedMag = o.imag or 0,
        quicksandDepth = 0, floor = { normal = { x = 0, y = 1, z = 0 }, slow = false }, floorClass = 'normal',
        floorAngle = 0, isSlope = false, vel = { x = 0, y = 0, z = 0 }, jumpHeld = o.jump or false,
        action = o.action or 'walk', controlJumpHeight = o.cjh or false, wingCap = o.wing or false }
end

-- Walking: 0 -> 1.1, then +1.1 - v/43 each tick until the 32 target, capped at 48.
local m = mk({ imag = 32 })
P.update_walking_speed(m)
check("walk tick1 = 1.1", near(m.forwardVel, 1.1))
P.update_walking_speed(m)
check("walk tick2 = 1.1 + 1.1 - 1.1/43", near(m.forwardVel, 1.1 + 1.1 - 1.1 / 43))
local v = 0
for _ = 1, 200 do local t = mk({ fv = v, imag = 32 }); P.update_walking_speed(t); v = t.forwardVel end
check("walk converges to 32 then decays by 1 to target", near(v, 32, 1.1))

-- Turn limiter: yaw difference of 0x4000 turns by at most 0x800 per tick.
local t = mk({ fv = 10, face = 0, iyaw = 0x4000, imag = 32 })
P.update_walking_speed(t)
check("turn limited to 0x800", t.faceAngle == 0x4000 - (0x4000 - 0x800) )

-- Long jump launch: 30 up, 1.5x speed, cap 48; BLJ keeps negative speed unbounded.
local lj = mk({ fv = 20 }); P.set_airborne_launch(lj, 'long_jump')
check("long jump vel.y 30, fwd capped 48", lj.vel.y == 30 and lj.forwardVel == 30)
local lj2 = mk({ fv = 40 }); P.set_airborne_launch(lj2, 'long_jump')
check("long jump cap 48", lj2.forwardVel == 48)
local blj = mk({ fv = -40 }); P.set_airborne_launch(blj, 'long_jump')
check("BLJ -40 -> -60 (uncapped backwards)", near(blj.forwardVel, -60))

-- Triple jump and flips.
local tj = mk({ fv = 30 }); P.set_airborne_launch(tj, 'triple_jump')
check("triple jump vel.y 69, fwd 24", tj.vel.y == 69 and near(tj.forwardVel, 24))
local bf = mk({ fv = 30 }); P.set_airborne_launch(bf, 'backflip')
check("backflip 62 / -16", bf.vel.y == 62 and bf.forwardVel == -16)
local sf = mk({ iyaw = 0x1234 }); P.set_airborne_launch(sf, 'sideflip')
check("side flip faces intended yaw", sf.faceAngle == 0x1234 and sf.forwardVel == 8)
local wk = mk({ fv = 5 }); P.set_airborne_launch(wk, 'wall_kick')
check("wall kick min speed 24", wk.forwardVel == 24 and wk.vel.y == 62)
local dv = mk({ fv = 40 }); P.set_airborne_launch(dv, 'dive')
check("dive +15 capped 48", dv.forwardVel == 48)

-- Gravity branches.
local g = mk({ action = 'jump' }); g.vel.y = 0; P.apply_gravity(g)
check("gravity -4", g.vel.y == -4)
g = mk({ action = 'jump' }); g.vel.y = -74; P.apply_gravity(g)
check("terminal -75", g.vel.y == -75)
g = mk({ action = 'long_jump' }); g.vel.y = 0; P.apply_gravity(g)
check("long jump gravity -2", g.vel.y == -2)
g = mk({ action = 'jump', cjh = true, jump = false }); g.vel.y = 40; P.apply_gravity(g)
check("released jump cuts ascent /4", g.vel.y == 10)
g = mk({ action = 'jump', wing = true, jump = true }); g.vel.y = -10; P.apply_gravity(g)
check("wing cap glide -2", g.vel.y == -12)

-- Air control: forward input adds 1.5, drag above 32.
local a = mk({ fv = 10, imag = 32, iyaw = 0, face = 0, action = 'jump' }); P.update_air_without_turn(a)
check("air accel toward facing", near(a.forwardVel, 10 - 0.35 + 1.5))
a = mk({ fv = 40, action = 'jump' }); P.update_air_without_turn(a)
check("air drag above 32", near(a.forwardVel, 40 - 0.35 - 1))
a = mk({ fv = 10, imag = 32, iyaw = 0x4000, face = 0, action = 'jump' }); P.update_air_with_turn(a)
check("air with turn steers face by 512", a.faceAngle == 512)

-- Slope decel.
local sd = mk({ fv = 5 }); local stopped = P.apply_slope_decel(sd, 1)
check("decel on normal floor 2.0/tick", near(sd.forwardVel, 3) and not stopped)
sd = mk({ fv = 1 }); stopped = P.apply_slope_decel(sd, 1)
check("decel stops", stopped and sd.forwardVel == 0)

print(fails == 0 and "ALL PASSED" or (fails .. " FAILED"))
os.exit(fails == 0 and 0 or 1)
