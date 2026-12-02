-- N64 Physics core: pure movement equations translated from n64decomp/sm64.
-- Source: https://github.com/n64decomp/sm64 commit 9921382a68bb0c865e5e45eb594d9c64db59b1af
--   src/game/mario.c, mario_step.c, mario_actions_moving.c, mario_actions_airborne.c
-- Nothing here touches the engine: every function takes and returns a plain
-- table ("n64 state"), so the same code runs in the game and in the offline
-- test in port/tests/n64_physics_test.lua.

N64Physics = {}
local P = N64Physics

-- SM64 indexes a 4096-entry sine table with the unsigned angle shifted by 4.
local function sins(a) return math.sin(math.floor((a % 65536) / 16) * math.pi / 2048) end
local function coss(a) return sins(a + 0x4000) end
local function s16(a) a = a % 65536; if a >= 32768 then a = a - 65536 end; return a end
local function approach_f32(cur, target, inc, dec)
    if cur < target then
        cur = cur + inc
        if cur > target then cur = target end
    else
        cur = cur - dec
        if cur < target then cur = target end
    end
    return cur
end
local function approach_s32(cur, target, inc, dec)
    if cur < target then
        cur = cur + inc
        if cur > target then cur = target end
    else
        cur = cur - dec
        if cur < target then cur = target end
    end
    return cur
end
P.sins, P.coss, P.s16, P.approach_f32, P.approach_s32 = sins, coss, s16, approach_f32, approach_s32

-- apply_slope_accel (mario_actions_moving.c). accel per floor class.
local SLOPE_ACCEL = { very = 5.3, slippery = 2.7, normal = 1.7, nonslip = 0.0 }
local SLOPE_DECEL = { very = 0.2, slippery = 0.7, normal = 2.0, nonslip = 3.0 } -- x decelCoef

function P.apply_slope_accel(m)
    local n = m.floor.normal
    local steepness = math.sqrt(n.x * n.x + n.z * n.z)
    local floorDYaw = s16(m.floorAngle - m.faceAngle)
    if m.isSlope then
        local accel = SLOPE_ACCEL[m.floorClass] or 1.7
        if floorDYaw > -0x4000 and floorDYaw < 0x4000 then
            m.forwardVel = m.forwardVel + accel * steepness
        else
            m.forwardVel = m.forwardVel - accel * steepness
        end
    end
    m.slideYaw = m.faceAngle
    m.slideVelX = m.forwardVel * sins(m.faceAngle)
    m.slideVelZ = m.forwardVel * coss(m.faceAngle)
    m.vel.x, m.vel.y, m.vel.z = m.slideVelX, 0, m.slideVelZ
end

-- apply_slope_decel: returns true once Mario has stopped.
function P.apply_slope_decel(m, decelCoef)
    local decel = decelCoef * (SLOPE_DECEL[m.floorClass] or 2.0)
    m.forwardVel = approach_f32(m.forwardVel, 0, decel, decel)
    local stopped = m.forwardVel == 0
    P.apply_slope_accel(m)
    return stopped
end

-- update_decelerating_speed: slows by exactly 1 per tick.
function P.update_decelerating_speed(m)
    m.forwardVel = approach_f32(m.forwardVel, 0, 1, 1)
    local stopped = m.forwardVel == 0
    m.slideVelX = m.forwardVel * sins(m.faceAngle)
    m.slideVelZ = m.forwardVel * coss(m.faceAngle)
    m.vel.x, m.vel.y, m.vel.z = m.slideVelX, 0, m.slideVelZ
    return stopped
end

-- update_walking_speed
function P.update_walking_speed(m)
    local maxTargetSpeed = m.floor.slow and 24 or 32
    local targetSpeed = math.min(m.intendedMag, maxTargetSpeed)
    if m.quicksandDepth > 10 then targetSpeed = targetSpeed * 6.25 / m.quicksandDepth end
    if m.forwardVel <= 0 then
        m.forwardVel = m.forwardVel + 1.1
    elseif m.forwardVel <= targetSpeed then
        m.forwardVel = m.forwardVel + 1.1 - m.forwardVel / 43
    elseif m.floor.normal.y >= 0.95 then
        m.forwardVel = m.forwardVel - 1
    end
    if m.forwardVel > 48 then m.forwardVel = 48 end
    m.faceAngle = s16(m.intendedYaw - approach_s32(s16(m.intendedYaw - m.faceAngle), 0, 0x800, 0x800))
    P.apply_slope_accel(m)
end

-- update_air_without_turn (jumps, flips, dive, wall kick)
function P.update_air_without_turn(m)
    local sidewaysSpeed = 0
    local dragThreshold = m.action == 'long_jump' and 48 or 32
    m.forwardVel = approach_f32(m.forwardVel, 0, 0.35, 0.35)
    if m.intendedMag > 0 then
        local intendedDYaw = s16(m.intendedYaw - m.faceAngle)
        local intendedMag = m.intendedMag / 32
        m.forwardVel = m.forwardVel + intendedMag * coss(intendedDYaw) * 1.5
        sidewaysSpeed = intendedMag * sins(intendedDYaw) * 10
    end
    -- The original intentionally permits uncapped positive air speed.
    if m.forwardVel > dragThreshold then m.forwardVel = m.forwardVel - 1 end
    if m.forwardVel < -16 then m.forwardVel = m.forwardVel + 2 end
    m.slideVelX = m.forwardVel * sins(m.faceAngle) + sidewaysSpeed * sins(m.faceAngle + 0x4000)
    m.slideVelZ = m.forwardVel * coss(m.faceAngle) + sidewaysSpeed * coss(m.faceAngle + 0x4000)
    m.vel.x, m.vel.z = m.slideVelX, m.slideVelZ
end

-- update_air_with_turn (falling, wing-cap-less twirl, etc.): steers the facing.
function P.update_air_with_turn(m)
    local dragThreshold = m.action == 'long_jump' and 48 or 32
    m.forwardVel = approach_f32(m.forwardVel, 0, 0.35, 0.35)
    if m.intendedMag > 0 then
        local intendedDYaw = s16(m.intendedYaw - m.faceAngle)
        local intendedMag = m.intendedMag / 32
        m.forwardVel = m.forwardVel + 1.5 * coss(intendedDYaw) * intendedMag
        m.faceAngle = s16(m.faceAngle + math.floor(512 * sins(intendedDYaw) * intendedMag))
    end
    if m.forwardVel > dragThreshold then m.forwardVel = m.forwardVel - 1 end
    if m.forwardVel < -16 then m.forwardVel = m.forwardVel + 2 end
    m.slideVelX = m.forwardVel * sins(m.faceAngle)
    m.slideVelZ = m.forwardVel * coss(m.faceAngle)
    m.vel.x, m.vel.z = m.slideVelX, m.slideVelZ
end

-- apply_gravity (mario_step.c), the branches that exist for DS Mario.
function P.apply_gravity(m)
    local a = m.action
    if a == 'cannon' then
        m.vel.y = math.max(m.vel.y - 1, -75)
    elseif a == 'long_jump' or a == 'slide_kick' then
        m.vel.y = math.max(m.vel.y - 2, -75)
    elseif a == 'lava_boost' then
        m.vel.y = math.max(m.vel.y - 3.2, -65)
    elseif m.controlJumpHeight and not m.jumpHeld and m.vel.y > 20 then
        m.vel.y = m.vel.y / 4
    elseif m.wingCap and m.vel.y < 0 and m.jumpHeld then
        m.vel.y = m.vel.y - 2
        if m.vel.y < -37.5 then
            m.vel.y = m.vel.y + 4
            if m.vel.y > -37.5 then m.vel.y = -37.5 end
        end
    else
        m.vel.y = math.max(m.vel.y - 4, -75)
    end
end

-- set_mario_action launch values (mario.c set_mario_action_airborne).
-- kind: jump, double_jump, triple_jump, backflip, sideflip, wall_kick, long_jump, dive
function P.set_airborne_launch(m, kind)
    if kind == 'long_jump' then
        m.vel.y = 30
        m.forwardVel = m.forwardVel * 1.5
        if m.forwardVel > 48 then m.forwardVel = 48 end
    elseif kind == 'backflip' then
        m.vel.y = 62; m.forwardVel = -16
    elseif kind == 'sideflip' then
        m.vel.y = 62; m.forwardVel = 8; m.faceAngle = m.intendedYaw
    elseif kind == 'wall_kick' then
        m.vel.y = 62
        if m.forwardVel < 24 then m.forwardVel = 24 end
    elseif kind == 'dive' then
        m.forwardVel = math.min(m.forwardVel + 15, 48)
    elseif kind == 'triple_jump' then
        m.vel.y = 69; m.forwardVel = m.forwardVel * 0.8
    elseif kind == 'double_jump' then
        m.vel.y = 52 + m.forwardVel * 0.25; m.forwardVel = m.forwardVel * 0.8
    else -- jump
        m.vel.y = 42 + m.forwardVel * 0.25; m.forwardVel = m.forwardVel * 0.8
    end
end
