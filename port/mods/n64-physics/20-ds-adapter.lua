-- DS adapter: converts the DS player snapshot to the core's plain state, runs
-- the N64 equations from 10-core.lua, and writes the result back.
-- DS and N64 both use x = sin(yaw), z = cos(yaw), so camera-relative input is
-- never rotated or mirrored.
--
-- Switches (edit here; all default to the tested behaviour):
local N64_DIVE = true          -- dive launch (+15 speed, cap 48) and N64 air steering

local core = N64Physics

local FLOOR_CLASS = { [0] = 'normal', [1] = 'nonslip', [2] = 'nonslip', [3] = 'slippery', [4] = 'very', [5] = 'very' }
local SLOPE_LIMIT = { normal = 0.9659258, nonslip = 0.9396926, slippery = 0.9848077, very = 0.9961947 }

-- DS state function addresses (config/arm9/overlays/ov002/symbols.txt, Player::St_*).
local LAUNCH_INIT = {
    [0x020e22c0] = 'jump',      -- St_Jump_Init
    [0x020e127c] = 'long_jump', -- St_LongJump_Init
    [0x020e18a8] = 'backflip',  -- St_BackFlip_Init
    [0x020e1a10] = 'sideflip',  -- St_SideFlip_Init
    [0x020e17f8] = 'wall_kick', -- St_WallJump_Init
    [0x020dd17c] = 'dive',      -- St_Dive_Init
}
local MAIN_MODE = {
    [0x020e2118] = 'jump',      -- St_Jump_Main
    [0x020e1238] = 'long_jump', -- St_LongJump_Main
    [0x020e1714] = 'wall_kick', -- St_WallJump_Main
    [0x020e1af8] = 'fall',      -- St_Fall_Main
}
local ST_FLIP_MAIN = 0x020e13c0 -- St_SideFlip_Main, shared by backflip and sideflip
local ST_WALK_MAIN = 0x020d38c0 -- St_Walk_Main

local function active(m)
    return m.character == 0 and not m.cutscene and not m.no_control and not m.mega and not m.wings
end

local function snapshot(m)
    local class = FLOOR_CLASS[m.floor_class] or 'normal'
    local n = { x = m.floor_normal_x, y = m.floor_normal, z = m.floor_normal_z }
    return {
        forwardVel = m.forwardVel, faceAngle = core.s16(m.previous_yaw),
        intendedYaw = core.s16(m.intendedYaw), intendedMag = 32 * clamp(m.stick, 0, 1),
        quicksandDepth = m.sink_depth, floor = { normal = n, slow = false }, floorClass = class,
        floorAngle = core.s16(math.atan(n.x, n.z) * 32768 / math.pi),
        isSlope = n.y <= SLOPE_LIMIT[class] or (m.floor_class == 5 and n.y < 0.9998477),
        vel = { x = m.vel.x, y = m.vel.y, z = m.vel.z }, jumpHeld = m.jump_held,
    }
end

local function apply(m, s)
    m.forwardVel = s.forwardVel
    m.faceAngle.y = core.s16(s.faceAngle); m.previous_yaw = m.faceAngle.y
    vec3f_copy(m.vel, s.vel)
end

local ground, flight, mode, engine_state
local logged_walk, logged_air = false, false

local function reset() ground = nil; flight = nil; mode = nil end

hook_event(HOOK_DS_WALK, function(m)
    if not active(m) then return end
    ground = snapshot(m); core.update_walking_speed(ground); apply(m, ground)
    if not logged_walk then sm64ds.log("N64 Physics: walking active"); logged_walk = true end
    flight = nil; mode = nil
    return true
end)

hook_event(HOOK_DS_STATE, function(m)
    if not active(m) then reset(); return end
    if m.state_changed then return end -- A nested new-state callback already owns the result.
    local a = m.callback_action
    local unchanged_state = engine_state == m.action
    engine_state = m.action
    local launch = LAUNCH_INIT[a]
    if launch == 'dive' and not N64_DIVE then launch = nil end
    if launch and m.airborne then
        mode = launch
        flight = snapshot(m); flight.forwardVel = m.launch_speed
        local kind = launch
        if launch == 'jump' then kind = (m.jump_stage == 2 and 'triple_jump') or (m.jump_stage == 1 and 'double_jump') or 'jump' end
        core.set_airborne_launch(flight, kind)
        flight.action = launch
        flight.controlJumpHeight = launch == 'jump' or launch == 'wall_kick'
        apply(m, flight)
        m.gravity = (launch == 'long_jump') and -2 or -4; m.terminal_velocity = -75
        ground = nil
    elseif MAIN_MODE[a] then mode = MAIN_MODE[a]
    elseif a == ST_FLIP_MAIN and (mode == 'backflip' or mode == 'sideflip') then -- shared flip main
    elseif a == ST_WALK_MAIN and not m.airborne then flight = nil; mode = nil -- keep this walk's pending result
    elseif not unchanged_state then reset() end
    if flight and mode and m.airborne then
        m.forwardVel = flight.forwardVel
        if not LAUNCH_INIT[a] and a ~= 0x020e22c0 and a ~= 0x020e127c then
            vec3f_copy(m.vel, flight.vel) -- End-of-tick velocity for the next physical step.
        end
    end
end)

hook_event(HOOK_BEFORE_PHYS_STEP, function(m)
    if not active(m) then reset(); return end
    if not m.airborne then
        flight = nil
        if ground then apply(m, ground); ground = nil; return true end
        return
    end
    ground = nil
    if not mode then return end -- Leave unrelated DS actions to their native rules.
    if not flight then flight = snapshot(m) end
    flight.action = mode
    flight.intendedYaw = core.s16(m.intendedYaw); flight.intendedMag = 32 * clamp(m.stick, 0, 1)
    flight.jumpHeld = m.jump_held; flight.controlJumpHeight = mode == 'jump' or mode == 'wall_kick'
    core.update_air_without_turn(flight)
    if not logged_air then sm64ds.log("N64 Physics: air and gravity active"); logged_air = true end
    -- N64 steps with this velocity, then applies gravity for the NEXT tick.
    apply(m, flight)
    core.apply_gravity(flight)
    return true
end)
