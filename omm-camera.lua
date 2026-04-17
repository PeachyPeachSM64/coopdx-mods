-- name: OMM Camera
-- description: The enhanced, multi-directional camera from OMM Rebirth.\n\nBy PeachyPeach.

if _G.OmmEnabled then
    return
end

---------------
-- constants --
---------------

local ACT_OMM_CAMERA_FIRST_PERSON = allocate_mario_action(ACT_GROUP_STATIONARY | ACT_FLAG_STATIONARY | ACT_FLAG_ALLOW_FIRST_PERSON | ACT_FLAG_PAUSE_EXIT)
local ACT_OMM_CAMERA_WATER_FIRST_PERSON = allocate_mario_action(ACT_GROUP_SUBMERGED | ACT_FLAG_STATIONARY | ACT_FLAG_SWIMMING | ACT_FLAG_PAUSE_EXIT)
local ACT_OMM_CAMERA_METAL_WATER_FIRST_PERSON = allocate_mario_action(ACT_GROUP_SUBMERGED | ACT_FLAG_METAL_WATER | ACT_FLAG_STATIONARY | ACT_FLAG_PAUSE_EXIT)

local OMM_CAMERA_MODE_8_DIR        = 1
local OMM_CAMERA_MODE_16_DIR       = 2
local OMM_CAMERA_MODE_INFINITE     = 3
local OMM_CAMERA_MODE_COUNT        = 3
local OMM_CAMERA_DIST_MODE_LOWEST  = 1
local OMM_CAMERA_DIST_MODE_LOW     = 2
local OMM_CAMERA_DIST_MODE_MEDIUM  = 3
local OMM_CAMERA_DIST_MODE_HIGH    = 4
local OMM_CAMERA_DIST_MODE_HIGHER  = 5
local OMM_CAMERA_DIST_MODE_HIGHEST = 6
local OMM_CAMERA_MODE_MAX_FRAMES   = 15
local OMM_CAMERA_FP_MIN_FRAMES     = 6

local sOverrideCameraModes = {
    [CAMERA_MODE_BEHIND_MARIO]      = true,
    [CAMERA_MODE_WATER_SURFACE]     = true,
    [CAMERA_MODE_RADIAL]            = true,
    [CAMERA_MODE_OUTWARD_RADIAL]    = true,
    [CAMERA_MODE_CLOSE]             = true,
    [CAMERA_MODE_SLIDE_HOOT]        = true,
    [CAMERA_MODE_PARALLEL_TRACKING] = true,
    [CAMERA_MODE_FIXED]             = true,
    [CAMERA_MODE_FREE_ROAM]         = true,
    [CAMERA_MODE_SPIRAL_STAIRS]     = true,
    [CAMERA_MODE_ROM_HACK]          = true,
    [CAMERA_MODE_8_DIRECTIONS]      = true,
    [CAMERA_MODE_BOSS_FIGHT]        = true,
}

local sOmmCameraDistances = {
    [OMM_CAMERA_DIST_MODE_LOWEST]   = 400,
    [OMM_CAMERA_DIST_MODE_LOW]      = 800,
    [OMM_CAMERA_DIST_MODE_MEDIUM]   = 1200,
    [OMM_CAMERA_DIST_MODE_HIGH]     = 1600,
    [OMM_CAMERA_DIST_MODE_HIGHER]   = 2000,
    [OMM_CAMERA_DIST_MODE_HIGHEST]  = 3000,
}

local sOmmCameraFpAllowedActions = {

    -- Underwater actions --
    [ACT_WATER_IDLE] = true,
    [ACT_WATER_ACTION_END] = true,
    [ACT_BREASTSTROKE] = true,
    [ACT_SWIMMING_END] = true,
    [ACT_FLUTTER_KICK] = true,
    [ACT_OMM_CAMERA_WATER_FIRST_PERSON] = true,

    -- Metal water actions --
    [ACT_METAL_WATER_STANDING] = true,
    [ACT_METAL_WATER_WALKING] = true,
    [ACT_METAL_WATER_FALL_LAND] = true,
    [ACT_METAL_WATER_JUMP_LAND] = true,
    [ACT_OMM_CAMERA_METAL_WATER_FIRST_PERSON] = true,
}

local sOmmCameraMarioIsSliding = {
    [ACT_DIVE_SLIDE] = true,
    [ACT_CROUCH_SLIDE] = true,
    [ACT_SLIDE_KICK_SLIDE] = true,
    [ACT_BUTT_SLIDE] = true,
    [ACT_STOMACH_SLIDE] = true,
    [ACT_HOLD_BUTT_SLIDE] = true,
    [ACT_HOLD_STOMACH_SLIDE] = true,
}

local sOmmCameraMarioIsRidingShell = {
    [ACT_RIDING_SHELL_GROUND] = true,
    [ACT_RIDING_SHELL_JUMP] = true,
    [ACT_RIDING_SHELL_FALL] = true,
}

local sOmmCameraMarioIsHanging = {
    [ACT_START_HANGING] = true,
    [ACT_HANGING] = true,
    [ACT_HANG_MOVING] = true,
}

local s16 = math.s16
local min = math.min
local max = math.max
local floor = math.floor
local abs = math.abs
local sqrt = math.sqrt
local clamp = math.clamp
local remap = math.remap
local coss = coss
local sins = sins
local atan2s = atan2s
local approach_s32 = approach_s32
local vec3f_copy = vec3f_copy
local vec3f_normalize = vec3f_normalize
local vec3f_rotate_zxy = vec3f_rotate_zxy
local vec3f_dist = vec3f_dist
local vec3f_set_dist_and_angle = vec3f_set_dist_and_angle
local vec2f_dot = vec2f_dot or function (a, b) return a.x * b.x + a.y * b.y end
local vec2f_mul = vec2f_mul or function (v, a) v.x = v.x * a; v.y = v.y * a; return v end
local vec2f_normalize = vec2f_normalize or function (v) return vec2f_mul(v, 1.0 / max(0.000001, sqrt(v.x * v.x + v.y * v.y))) end
local collision_find_surface_on_ray = collision_find_surface_on_ray
local camera_config_is_free_cam_enabled = camera_config_is_free_cam_enabled
local camera_set_checking_surfaces = camera_set_checking_surfaces or function (...) end
local set_mario_action = set_mario_action
local play_sound = play_sound

local b2n = { [true] = 1, [false] = 0 }

local m0 = gMarioStates[0]
local np0 = gNetworkPlayers[0]
local ls = gLakituState

--------------
-- settings --
--------------

local function omm_camera_setting_load(loadFunc, setting, defaultValue)
    if mod_storage_exists(setting) then
        return loadFunc(setting)
    end
    return defaultValue
end

local function omm_camera_setting_save(saveFunc, setting, value)
    saveFunc(setting, value)
    return value
end

local sOmmCameraSettingEnabled = omm_camera_setting_load(mod_storage_load_bool, "enabled", true)
local sOmmCameraSettingInvertX = omm_camera_setting_load(mod_storage_load_bool, "invert_x", false)
local sOmmCameraSettingInvertY = omm_camera_setting_load(mod_storage_load_bool, "invert_y", false)
local sOmmCameraSettingInvertFpX = omm_camera_setting_load(mod_storage_load_bool, "invert_fp_x", false)
local sOmmCameraSettingInvertFpY = omm_camera_setting_load(mod_storage_load_bool, "invert_fp_y", false)
local sOmmCameraSettingShowHud = omm_camera_setting_load(mod_storage_load_bool, "show_hud", true)
local sOmmCameraSettingMode = omm_camera_setting_load(mod_storage_load_integer, "mode", OMM_CAMERA_MODE_8_DIR)

local function omm_camera_on_chat_command(msg)
    if msg == "enable" then
        sOmmCameraSettingEnabled = omm_camera_setting_save(mod_storage_save_bool, "enabled", true)
        return true
    end
    if msg == "disable" then
        sOmmCameraSettingEnabled = omm_camera_setting_save(mod_storage_save_bool, "enabled", false)
        return true
    end
    if msg == "invx" then
        sOmmCameraSettingInvertX = omm_camera_setting_save(mod_storage_save_bool, "invert_x", not sOmmCameraSettingInvertX)
        return true
    end
    if msg == "invy" then
        sOmmCameraSettingInvertY = omm_camera_setting_save(mod_storage_save_bool, "invert_y", not sOmmCameraSettingInvertY)
        return true
    end
    if msg == "invfpx" then
        sOmmCameraSettingInvertFpX = omm_camera_setting_save(mod_storage_save_bool, "invert_fp_x", not sOmmCameraSettingInvertFpX)
        return true
    end
    if msg == "invfpy" then
        sOmmCameraSettingInvertFpY = omm_camera_setting_save(mod_storage_save_bool, "invert_fp_y", not sOmmCameraSettingInvertFpY)
        return true
    end
    if msg == "hud" then
        sOmmCameraSettingShowHud = omm_camera_setting_save(mod_storage_save_bool, "show_hud", not sOmmCameraSettingShowHud)
        return true
    end
    return false
end

hook_chat_command("omm-camera", "[enable|disable|invx|invy|invfpx|invfpy|hud]", omm_camera_on_chat_command)

hook_mod_menu_checkbox("Enable", sOmmCameraSettingEnabled, function (_, value) sOmmCameraSettingEnabled = omm_camera_setting_save(mod_storage_save_bool, "enabled", value) end)
hook_mod_menu_checkbox("Invert X axis", sOmmCameraSettingInvertX, function (_, value) sOmmCameraSettingInvertX = omm_camera_setting_save(mod_storage_save_bool, "invert_x", value) end)
hook_mod_menu_checkbox("Invert Y axis", sOmmCameraSettingInvertY, function (_, value) sOmmCameraSettingInvertY = omm_camera_setting_save(mod_storage_save_bool, "invert_y", value) end)
hook_mod_menu_checkbox("Invert first person X axis", sOmmCameraSettingInvertFpX, function (_, value) sOmmCameraSettingInvertFpX = omm_camera_setting_save(mod_storage_save_bool, "invert_fp_x", value) end)
hook_mod_menu_checkbox("Invert first person Y axis", sOmmCameraSettingInvertFpY, function (_, value) sOmmCameraSettingInvertFpY = omm_camera_setting_save(mod_storage_save_bool, "invert_fp_y", value) end)
hook_mod_menu_checkbox("Show HUD icon", sOmmCameraSettingShowHud, function (_, value) sOmmCameraSettingShowHud = omm_camera_setting_save(mod_storage_save_bool, "show_hud", value) end)

-----------
-- state --
-----------

local sOmmCameraFpMode      = 0
local sOmmCameraFpEnabled   = true
local sOmmCameraFpTimer     = 0
local sOmmCameraPitch       = 0x0C00
local sOmmCameraPitchFp     = 0x0000
local sOmmCameraPitchTarget = 0x0C00
local sOmmCameraYaw         = 0x0000
local sOmmCameraYawTarget   = 0x0000
local sOmmCameraDistMode    = OMM_CAMERA_DIST_MODE_MEDIUM
local sOmmCameraDistance    = 0
local sOmmCameraPos         = { x = 0, y = 0, z = 0 }
local sOmmCameraFocus       = { x = 0, y = 0, z = 0 }

-----------
-- utils --
-----------

local function omm_camera_is_available()
    return sOmmCameraSettingEnabled and not camera_config_is_free_cam_enabled() and ls.mode == CAMERA_MODE_NONE and m0.area.camera
end

local function omm_camera_get_delta_angle()
    if sOmmCameraSettingMode == OMM_CAMERA_MODE_INFINITE then return 0x400 end
    return 0x2000 / sOmmCameraSettingMode
end

local function omm_camera_approach(value, target, inc)
    return target - approach_s32(s16(target - value), 0, inc, inc)
end

local function omm_camera_get_nearest_dir_angle(value)
    local va = value + 0x10000
    local da = omm_camera_get_delta_angle()
    local a0 = floor((va / da) + 0) * da
    local a1 = floor((va / da) + 1) * da
    local d0 = abs(va - a0)
    local d1 = abs(va - a1)
    if d0 == min(d0, d1) then return s16(a0) end
    return s16(a1)
end

-------------
-- presets --
-------------

local sOmmCameraInitPresets = {
    [LEVEL_BITDW] = {
        [1] = { pitch = 0x1000, yaw = 0x0000, dist = OMM_CAMERA_DIST_MODE_HIGH },
    },
    [LEVEL_BITFS] = {
        [1] = { pitch = 0x1000, yaw = 0x0000, dist = OMM_CAMERA_DIST_MODE_HIGH },
    },
    [LEVEL_BITS] = {
        [1] = { pitch = 0x1000, yaw = 0x0000, dist = OMM_CAMERA_DIST_MODE_HIGH },
    },
    [LEVEL_WF] = {
        [1] = { pitch = 0x0C00, yaw = 0x0000, dist = OMM_CAMERA_DIST_MODE_MEDIUM },
    },
    [LEVEL_CCM] = {
        [1] = { pitch = 0x0C00, yaw = 0x8000, dist = OMM_CAMERA_DIST_MODE_MEDIUM },
    },
    [LEVEL_BBH] = {
        [1] = { pitch = 0x0C00, yaw = 0x0000, dist = OMM_CAMERA_DIST_MODE_HIGH },
    },
    [LEVEL_SSL] = {
        [2] = { pitch = 0x0C00, yaw = 0x0000, dist = OMM_CAMERA_DIST_MODE_MEDIUM },
    },
    [LEVEL_WDW] = {
        [1] = { pitch = 0x0C00, yaw = 0x2000, dist = OMM_CAMERA_DIST_MODE_MEDIUM },
    },
    [LEVEL_TTM] = {
        [1] = { pitch = 0x0C00, yaw = 0x0000, dist = OMM_CAMERA_DIST_MODE_HIGH },
    },
    [LEVEL_RR] = {
        [1] = { pitch = 0x0C00, yaw = 0xE000, dist = OMM_CAMERA_DIST_MODE_HIGH },
    },
    [LEVEL_VCUTM] = {
        [1] = { pitch = 0x0C00, yaw = 0x0000, dist = OMM_CAMERA_DIST_MODE_HIGH },
    },
    [LEVEL_CASTLE_COURTYARD] = {
        [1] = { pitch = 0x0C00, yaw = 0x8000, dist = OMM_CAMERA_DIST_MODE_MEDIUM },
    },
    [LEVEL_CASTLE_GROUNDS] = {
        [1] = { pitch = 0x0C00, yaw = 0x0000, dist = OMM_CAMERA_DIST_MODE_MEDIUM },
    },
}

local sOmmCameraSlideLevelNum = LEVEL_PSS

------------------------
-- no collision boxes --
------------------------

local sOmmCameraNoCollisionBoxes = {
    [LEVEL_SL] = {
        [1] = {
            { xmin = 3650, xmax = 5060, ymin =  1024, ymax = 2048, zmin =  3730, zmax =  5320 },
        },
    },
    [LEVEL_WDW] = {
        [1] = {
            { xmin =  450, xmax = 1400, ymin =   100, ymax = 3600, zmin = -2350, zmax = -1100 },
            { xmin = 3420, xmax = 4580, ymin =     0, ymax = 3200, zmin = -3810, zmax = -2650 },
        },
    },
    [LEVEL_BITFS] = {
        [1] = {
            { xmin = 2950, xmax = 4550, ymin = -1450, ymax = -600, zmin =  -350, zmax =   950 },
            { xmin = 2500, xmax = 3200, ymin = -1250, ymax =  450, zmin = -1200, zmax =  1200 },
            { xmin = 6000, xmax = 7500, ymin =  2500, ymax = 5500, zmin =  -650, zmax =   850 },
        },
    },
}

local function omm_camera_check_point_in_no_col_box(pos)
    local levelNoColBoxes = sOmmCameraNoCollisionBoxes[np0.currLevelNum]
    if levelNoColBoxes ~= nil then
        local noColBoxes = levelNoColBoxes[np0.currAreaIndex]
        if noColBoxes ~= nil then
            for i = 1, #noColBoxes do
                local noColBox = noColBoxes[i]
                if (noColBox.xmin < pos.x and pos.x < noColBox.xmax) and
                   (noColBox.ymin < pos.y and pos.y < noColBox.ymax) and
                   (noColBox.zmin < pos.z and pos.z < noColBox.zmax) then
                    return true
                end
            end
        end
    end
    return false
end

----------
-- init --
----------

local function omm_camera_init()
    sOmmCameraPitch = 0x0C00
    sOmmCameraYaw = m0.faceAngle.y + 0x8000
    sOmmCameraDistMode = OMM_CAMERA_DIST_MODE_MEDIUM
    local levelCameraInitPreset = sOmmCameraInitPresets[np0.currLevelNum]
    if levelCameraInitPreset ~= nil then
        local cameraInitPreset = levelCameraInitPreset[np0.currAreaIndex]
        if cameraInitPreset ~= nil then
            sOmmCameraPitch = cameraInitPreset.pitch
            sOmmCameraYaw = cameraInitPreset.yaw
            sOmmCameraDistMode = cameraInitPreset.dist
        end
    end
    sOmmCameraPitchTarget = sOmmCameraPitch
    sOmmCameraYawTarget = sOmmCameraYaw
    sOmmCameraDistance = sOmmCameraDistances[sOmmCameraDistMode]
    sOmmCameraFpMode = 0
    sOmmCameraPitchFp = 0
    sOmmCameraFpEnabled = true
    sOmmCameraFpTimer = 0
    camera_set_use_course_specific_settings(0)
end

hook_event(HOOK_ON_LEVEL_INIT, omm_camera_init)

---------------
-- collision --
---------------

local function omm_camera_find_collisions_on_ray(origx, origy, origz, dirx, diry, dirz)
    local hits = { count = 0, hits = {} }
    local dv0 = sqrt(dirx^2 + diry^2 + dirz^2)
    local dv = dv0
    local ox, oy, oz = origx, origy, origz
    local dx, dy, dz = dirx, diry, dirz
    local nx, ny, nz = dx / dv, dy / dv, dz / dv
    while dv > 0 do
        local rii = collision_find_surface_on_ray(ox, oy, oz, dx, dy, dz)
        local surf = rii.surface
        if surf then
            local hitPos = rii.hitPos
            local hx, hy, hz = hitPos.x, hitPos.y, hitPos.z
            local hv0 = sqrt((hx - origx)^2 + (hy - origy)^2 + (hz - origz)^2)
            local hv = sqrt((hx - ox)^2 + (hy - oy)^2 + (hz - oz)^2)
            if nx * surf.normal.x + ny * surf.normal.y + nz * surf.normal.z <= 0 then
                hits.count = hits.count + 1
                hits.hits[hits.count] = {
                    pos = { x = hx, y = hy, z = hz },
                    normal = { x = surf.normal.x, y = surf.normal.y, z = surf.normal.z },
                    dist = hv0,
                    ratio = hv0 / dv0,
                }
            end
            ox = hx + nx
            oy = hy + ny
            oz = hz + nz
            dv = dv - hv - 1
            dx = nx * dv
            dy = ny * dv
            dz = nz * dv
        else break end
    end
    return hits
end

local function omm_camera_check_hit(hit, hits)
    if hits.count ~= -1 then
        for i = 1, hits.count do
            if hits.hits[i].ratio - hit.ratio < 0.15 then
                return true
            end
        end
        return false
    end
    return true
end

local function omm_camera_check_perp_hit(orig, focus)
    return omm_camera_find_collisions_on_ray(focus.x, focus.y, focus.z, orig.x - focus.x, orig.y - focus.y, orig.z - focus.z).count ~= 0
end

local function omm_camera_process_collisions(isFlyingOrSwimming)
    local fx, fy, fz = sOmmCameraFocus.x, sOmmCameraFocus.y, sOmmCameraFocus.z
    local px, py, pz = sOmmCameraPos.x, sOmmCameraPos.y, sOmmCameraPos.z
    local dx, dy, dz = (px - fx), (py - fy), (pz - fz)

    -- Find all collisions in a straight line
    local hits = omm_camera_find_collisions_on_ray(fx, fy, fz, dx, dy, dz)
    if hits.count ~= 0 then

        -- Find collisions left and right to know if hits are against a thin wall
        local origLR = { { x = 0, y = 0, z = 0 }, { x = 0, y = 0, z = 0 } }
        local hitsLR = {}
        for i = 1, 2 do
            local sign = 3 - 2 * i
            local camDirXZRot = { x = -sign * dz, y = 0, z = sign * dx }
            vec3f_normalize(camDirXZRot)
            vec3f_set(origLR[i], fx + 111 * camDirXZRot.x, fy, fz + 111 * camDirXZRot.z)
            hitsLR[i] = omm_camera_find_collisions_on_ray(origLR[i].x, origLR[i].y, origLR[i].z, dx, dy, dz)
        end

        -- Find collisions above the focus to know if hits are against a fence or a small object
        local hitsAboveFocus = { count = -1 }
        if not isFlyingOrSwimming and py > fy then
            local y = min(find_ceil_height(fx, fy, fz) - 10, (py + fy) / 2)
            hitsAboveFocus = omm_camera_find_collisions_on_ray(fx, y, fz, dx, (py - y), dz)
        end

        -- Check for hits and apply collision
        -- Checks (in that order):
        -- - Not in a no collision box
        -- - Both left hit AND right hit, OR ONE of the perpendicular hit
        -- - Hit above focus
        for i = 1, hits.count do
            local hit = hits.hits[i]
            if (not omm_camera_check_point_in_no_col_box(hit.pos) and ((
                omm_camera_check_hit(hit, hitsLR[1]) and
                omm_camera_check_hit(hit, hitsLR[2])) or
                omm_camera_check_perp_hit(origLR[1], sOmmCameraFocus) or
                omm_camera_check_perp_hit(origLR[2], sOmmCameraFocus)) and
                omm_camera_check_hit(hit, hitsAboveFocus))
            then
                sOmmCameraPos.x = hit.pos.x + 8 * hit.normal.x
                sOmmCameraPos.y = hit.pos.y + 8 * hit.normal.y
                sOmmCameraPos.z = hit.pos.z + 8 * hit.normal.z
                return
            end
        end
    end
end

------------------
-- first person --
------------------

local function omm_camera_exit_first_person(c, resetCamera)
    if sOmmCameraFpMode == 1 then
        sOmmCameraFpMode = 0

        -- Move camera yaw to match first person cam as much as possible
        sOmmCameraYaw = m0.faceAngle.y + 0x8000
        if m0.action & ACT_FLAG_SWIMMING ~= 0 or sOmmCameraSettingMode == OMM_CAMERA_MODE_INFINITE then
            sOmmCameraYawTarget = sOmmCameraYaw
        else
            sOmmCameraYawTarget = omm_camera_get_nearest_dir_angle(sOmmCameraYaw)
        end

        update_mario_sound_and_camera(m0)
        seq_player_unlower_volume(SEQ_PLAYER_LEVEL, 60)
        if resetCamera then reset_camera(c) end

        if m0.action & ACT_FLAG_METAL_WATER ~= 0 then
            set_mario_action(m0, ACT_METAL_WATER_STANDING, 0)
        elseif m0.action & ACT_FLAG_SWIMMING ~= 0 then
            set_mario_action(m0, ACT_WATER_IDLE, 0)
        else
            set_mario_action(m0, ACT_IDLE, 0)
        end
    end
end

local function omm_camera_update_first_person_mode()

    -- Pitch (from -89 deg to +89 deg)
    local diry = sOmmCameraSettingInvertFpY and -1 or 1
    sOmmCameraPitchFp = sOmmCameraPitchFp - diry * s16(m0.controller.stickY * 10)
    sOmmCameraPitchFp = clamp(sOmmCameraPitchFp, -0x3C00, 0x3C00)

    -- Yaw
    local dirx = sOmmCameraSettingInvertFpX and -1 or 1
    m0.faceAngle.y = m0.faceAngle.y - dirx * s16(m0.controller.stickX * 10)

    -- Pos
    local status = m0.statusForCamera
    local height = 0.75 * max(m0.marioObj.hitboxHeight, 160)
    local marioPos = { x = status.pos.x, y = status.pos.y + height, z = status.pos.z }
    vec3f_set_dist_and_angle(marioPos, sOmmCameraPos, 50, sOmmCameraPitchFp, m0.faceAngle.y + 0x8000)

    -- Focus
    sOmmCameraFocus.x = marioPos.x
    sOmmCameraFocus.y = marioPos.y
    sOmmCameraFocus.z = marioPos.z

    -- Update action
    seq_player_lower_volume(SEQ_PLAYER_LEVEL, 60, 40)
    if m0.action & ACT_FLAG_METAL_WATER ~= 0 then
        m0.vel.y = 0
        set_mario_action(m0, ACT_OMM_CAMERA_METAL_WATER_FIRST_PERSON, 0)
    elseif m0.action & ACT_FLAG_SWIMMING ~= 0 then
        set_mario_action(m0, ACT_OMM_CAMERA_WATER_FIRST_PERSON, 0)
        m0.faceAngle.x = -sOmmCameraPitchFp
    elseif m0.action ~= ACT_OMM_CAMERA_FIRST_PERSON then
        set_mario_action(m0, ACT_OMM_CAMERA_FIRST_PERSON, 0)
    end

    -- TOTWC entrance
    if (m0.floor ~= nil and
        m0.floor.type == SURFACE_LOOK_UP_WARP and
        hud_get_value(HUD_DISPLAY_STARS) >= gLevelValues.wingCapLookUpReq and
        sOmmCameraPitchFp <= -0x1800 and (
        m0.faceAngle.y < -0x6FFF or
        m0.faceAngle.y >= 0x7000)
    ) then
        level_trigger_warp(m0, WARP_OP_LOOK_UP)
    end
end

------------
-- inputs --
------------

local function omm_camera_set_angles_from_mario_angles()
    local status = m0.statusForCamera
    local swimming = (m0.action & ACT_FLAG_SWIMMING) ~= 0

    -- Pitch
    if swimming then
        sOmmCameraPitch = (-m0.faceAngle.y * 0.75 * ((status.pos.y < m0.waterLevel - 100.0) and 1 or 0)) + 0xC00
    end

    -- Yaw
    if swimming or sOmmCameraSettingMode == OMM_CAMERA_MODE_INFINITE then
        sOmmCameraYaw = m0.faceAngle.y + 0x8000
        sOmmCameraYawTarget = sOmmCameraYaw
    end
end

local function omm_camera_process_inputs(c)
    local isGamePaused = is_game_paused()
    local controller = m0.controller
    local buttonDown = controller.buttonDown
    local m0PosForSound = m0.marioObj.header.gfx.cameraToObject

    if sOmmCameraFpMode == 0 and not isGamePaused then
        local buttonPressed = controller.buttonPressed
        local da = omm_camera_get_delta_angle()
        local dirx = (camera_config_is_x_inverted() ~= sOmmCameraSettingInvertX) and -1 or 1

        if sOmmCameraSettingInvertY and (buttonPressed & (U_CBUTTONS | D_CBUTTONS)) ~= 0 then
            buttonPressed = buttonPressed ~ (U_CBUTTONS | D_CBUTTONS)
        end

        -- Camera rotation - C-left/right
        if sOmmCameraSettingMode == OMM_CAMERA_MODE_INFINITE then
            local extStickXAbs = abs(controller.extStickX)
            local extStickYAbs = abs(controller.extStickY)
            sOmmCameraYawTarget = sOmmCameraYawTarget + (da * dirx * clamp(
                (b2n[extStickYAbs < 50] * b2n[extStickXAbs > extStickYAbs] * (controller.extStickX / 127)) +
                (b2n[controller.extStickX == 0] * (
                    b2n[(buttonDown & R_CBUTTONS) ~= 0] -
                    b2n[(buttonDown & L_CBUTTONS) ~= 0]
                )),
                -1, 1
            ))
        elseif (buttonPressed & R_CBUTTONS) ~= 0 then
            play_sound(SOUND_MENU_CAMERA_TURN, m0PosForSound)
            sOmmCameraYawTarget = sOmmCameraYawTarget + da * dirx
        elseif (buttonPressed & L_CBUTTONS) ~= 0 then
            play_sound(SOUND_MENU_CAMERA_TURN, m0PosForSound)
            sOmmCameraYawTarget = sOmmCameraYawTarget - da * dirx
        end

        -- Zooms-in - C-up
        if (buttonPressed & U_CBUTTONS) ~= 0 then
            if sOmmCameraDistMode > OMM_CAMERA_DIST_MODE_LOWEST then
                play_sound(SOUND_MENU_CAMERA_ZOOM_IN, m0PosForSound)
                sOmmCameraDistMode = sOmmCameraDistMode - 1
            else
                play_sound(SOUND_MENU_CAMERA_BUZZ, m0PosForSound)
            end
        end

        -- Zooms-out - C-down
        if (buttonPressed & D_CBUTTONS) ~= 0 then
            if sOmmCameraDistMode < OMM_CAMERA_DIST_MODE_HIGHEST then
                play_sound(SOUND_MENU_CAMERA_ZOOM_OUT, m0PosForSound)
                sOmmCameraDistMode = sOmmCameraDistMode + 1
            else
                play_sound(SOUND_MENU_CAMERA_BUZZ, m0PosForSound)
            end
        end
    end

    -- Modes - R button
    local allowFp = (not isGamePaused and ((m0.action & ACT_FLAG_ALLOW_FIRST_PERSON) ~= 0 or sOmmCameraFpAllowedActions[m0.action])) and 1 or 0
    if (buttonDown & R_TRIG) ~= 0 then
        sOmmCameraFpTimer = sOmmCameraFpTimer + 1
    else
        if not sOmmCameraFpEnabled and sOmmCameraFpTimer > 0 and sOmmCameraFpTimer <= OMM_CAMERA_MODE_MAX_FRAMES and not isGamePaused then
            play_sound(SOUND_MENU_CLICK_CHANGE_VIEW, m0PosForSound)
            sOmmCameraSettingMode = omm_camera_setting_save(mod_storage_save_integer, "mode", OMM_CAMERA_MODE_8_DIR + (sOmmCameraSettingMode % OMM_CAMERA_MODE_COUNT))
        end
        omm_camera_exit_first_person(c, false)
        sOmmCameraFpEnabled = false
        sOmmCameraFpTimer = 0
    end

    -- First person mode (hold R for 6 frames)
    if sOmmCameraFpMode == 1 then
        if allowFp == 0 then
            omm_camera_set_angles_from_mario_angles()
            seq_player_unlower_volume(SEQ_PLAYER_LEVEL, 60)
        end
        sOmmCameraFpMode = sOmmCameraFpMode & allowFp
        sOmmCameraPitchFp = sOmmCameraPitchFp * allowFp
    elseif allowFp == 1 and sOmmCameraFpTimer >= OMM_CAMERA_FP_MIN_FRAMES then
        seq_player_lower_volume(SEQ_PLAYER_LEVEL, 60, 40)
        sOmmCameraFpMode = 1
        sOmmCameraFpEnabled = true
        sOmmCameraPitchFp = 0
    else
        sOmmCameraPitchFp = 0
    end
end

------------
-- update --
------------

local function omm_camera_calc_y_offsets()
    local floorHeight = m0.floorHeight
    if (m0.action & ACT_FLAG_METAL_WATER) == 0 then
        floorHeight = max(floorHeight, m0.waterLevel)
    end
    local status = m0.statusForCamera
    local offsetY = floorHeight - status.pos.y
    local posOffsetY = clamp(offsetY * 1.0, -200, 200)
    local focOffsetY = clamp(offsetY * 0.9, -200, 200)
    return posOffsetY, focOffsetY
end

local function omm_camera_is_slide()

    -- Flat floor is no slide
    if m0.floor == nil or m0.floor.normal.y > 0.999 then
        return false
    end

    -- Slide level
    if np0.currLevelNum == sOmmCameraSlideLevelNum then
        return true
    end

    -- Slide terrain
    if m0.area ~= nil and (m0.area.terrainType & TERRAIN_MASK) == TERRAIN_SLIDE then
        return true
    end

    -- Racing penguin
    if obj_get_first_with_behavior_id_and_field_s32(id_bhvRacingPenguin, 0x31, RACING_PENGUIN_ACT_RACE) ~= nil then
        return true
    end

    -- Not a slide
    return false
end

local function omm_camera_get_slide_pitch(yaw)
    if m0.floor then
        local floorXZ = { x = m0.floor.normal.x, y = m0.floor.normal.z }
        local camXZ = { x = sins(yaw), y = coss(yaw) }
        local dotFloorCam = vec2f_dot(vec2f_normalize(floorXZ), vec2f_normalize(camXZ))
        return abs(math.acos(m0.floor.normal.y) / math.pi) * 0x5000 * dotFloorCam
    end
    return 0
end

local sWasFlyingSwimmingSliding = 0
local function omm_camera_update_angles_from_state(pitchTarget)
    local mAction = m0.action
    local status = m0.statusForCamera

    -- Flying
    if (mAction & ACT_FLAG_FLYING) == ACT_FLAG_FLYING or mAction == ACT_SHOT_FROM_CANNON then
        sOmmCameraPitch = omm_camera_approach(sOmmCameraPitch, (-m0.faceAngle.x * 0.75) + 0xC00, max(m0.forwardVel, 4) * 0x40)
        sOmmCameraYaw = omm_camera_approach(sOmmCameraYaw, m0.faceAngle.y + 0x8000, max(m0.forwardVel, 4) * 0x80)
        sOmmCameraYawTarget = sOmmCameraYaw
        sWasFlyingSwimmingSliding = 1
        return true
    end

    -- Swimming
    if (mAction & ACT_FLAG_SWIMMING) ~= 0 then
        sOmmCameraPitch = omm_camera_approach(sOmmCameraPitch, (-m0.faceAngle.x * 0.75 * (status.pos.y < m0.waterLevel - 100 and 1 or 0)) + 0xC00, 0x300)
        sOmmCameraYaw = omm_camera_approach(sOmmCameraYaw, m0.faceAngle.y + 0x8000, 0x400)
        sOmmCameraYawTarget = sOmmCameraYaw
        sWasFlyingSwimmingSliding = 2
        return true
    end

    -- Sliding
    if ((omm_camera_is_slide() or sWasFlyingSwimmingSliding == 3) and ((mAction & ACT_FLAG_BUTT_OR_STOMACH_SLIDE) ~= 0 or sOmmCameraMarioIsSliding[mAction])) then
        sOmmCameraYaw = omm_camera_approach(sOmmCameraYaw, m0.faceAngle.y + 0x8000, max(m0.forwardVel, 4) * 0x80)
        sOmmCameraPitch = omm_camera_approach(sOmmCameraPitch, pitchTarget + omm_camera_get_slide_pitch(sOmmCameraYaw + 0x8000), 0x400)
        sOmmCameraYawTarget = sOmmCameraYaw
        sWasFlyingSwimmingSliding = 3
        return false
    end

    -- Airborne after swimming or flying
    if sWasFlyingSwimmingSliding ~= 0 and (mAction & ACT_FLAG_AIR) ~= 0 then
        sOmmCameraPitch = omm_camera_approach(sOmmCameraPitch, pitchTarget, 0x400)
        sOmmCameraYaw = omm_camera_approach(sOmmCameraYaw, sOmmCameraYawTarget, 0x800)
        return false
    end

    -- Default
    if sOmmCameraSettingMode ~= OMM_CAMERA_MODE_INFINITE then
        sOmmCameraYawTarget = omm_camera_get_nearest_dir_angle(sOmmCameraYawTarget)
    end
    sOmmCameraYaw = omm_camera_approach(sOmmCameraYaw, sOmmCameraYawTarget, 0x800)
    if sOmmCameraMarioIsRidingShell[mAction] then
        pitchTarget = pitchTarget + omm_camera_get_slide_pitch(sOmmCameraYaw + 0x8000)
    end
    sOmmCameraPitch = omm_camera_approach(sOmmCameraPitch, pitchTarget, 0x400)
    sWasFlyingSwimmingSliding = 0
    return false
end

local function omm_camera_update_transform()
    local focHeight = 120
    local posOffsetY = 0
    local focOffsetY = 0
    local distTarget = sOmmCameraDistances[sOmmCameraDistMode]
    local pitchTarget = sOmmCameraPitchTarget

    -- Compute Y offsets on ground and airborne
    if (m0.action & ACT_FLAG_SWIMMING) == 0 then
        posOffsetY, focOffsetY = omm_camera_calc_y_offsets()
    end

    -- Bowser fight camera
    -- The distance is increased and the pitch is set to be high enough to show the whole arena
    local bowser = obj_get_first_with_behavior_id(id_bhvBowser)
    if bowser ~= nil and obj_has_model_extended(bowser, E_MODEL_NONE) == 0 then
        pitchTarget = 0x1800
        distTarget = distTarget * 2.5
    end

    -- Ceil-hanging
    -- Move the camera from above Mario to below Mario
    if sOmmCameraMarioIsHanging[m0.action] then
        pitchTarget = -pitchTarget / 2
        posOffsetY = 0
        focOffsetY = 0
        focHeight = focHeight - 50
    end

    -- Angles
    local isFlyingOrSwimming = omm_camera_update_angles_from_state(pitchTarget)

    -- Focus
    local status = m0.statusForCamera
    sOmmCameraFocus.x = status.pos.x
    sOmmCameraFocus.y = status.pos.y + focHeight
    sOmmCameraFocus.z = status.pos.z

    -- Position
    sOmmCameraDistance = omm_camera_approach(sOmmCameraDistance, distTarget, 0x80)
    local v = { x = 0, y = 0, z = sOmmCameraDistance }
    v = vec3f_rotate_zxy(v, { x = -(sOmmCameraPitch + ls.shakeMagnitude.x), y =  (sOmmCameraYaw + ls.shakeMagnitude.y), z = 0 })
    sOmmCameraPos.x = sOmmCameraFocus.x + v.x
    sOmmCameraPos.y = sOmmCameraFocus.y + v.y + posOffsetY
    sOmmCameraPos.z = sOmmCameraFocus.z + v.z

    -- Collisions
    camera_set_checking_surfaces(true)
    omm_camera_process_collisions(isFlyingOrSwimming)
    camera_set_checking_surfaces(false)

    -- Offset
    sOmmCameraFocus.y = sOmmCameraFocus.y + focOffsetY
end

local function omm_camera_apply(c)

    -- Position
    vec3f_copy(c.pos, sOmmCameraPos)
    vec3f_copy(ls.pos, sOmmCameraPos)
    vec3f_copy(ls.goalPos, sOmmCameraPos)

    -- Focus
    vec3f_copy(c.focus, sOmmCameraFocus)
    vec3f_copy(ls.focus, sOmmCameraFocus)
    vec3f_copy(ls.goalFocus, sOmmCameraFocus)

    -- Angle
    c.yaw = sOmmCameraYaw
    ls.yaw = sOmmCameraYaw
end

local function omm_camera_update(m)
    if m.playerIndex ~= 0 then return end

    -- Get camera
    local c = m0.area.camera
    if c == nil then return end

    -- If turned off, restore camera mode
    local mode = c.mode
    if not sOmmCameraSettingEnabled or camera_config_is_free_cam_enabled() then
        omm_camera_exit_first_person(c, true)
        if mode == CAMERA_MODE_NONE then
            set_camera_mode(c, CAMERA_MODE_OUTWARD_RADIAL, 0)
        end
        return
    end

    -- Disable Lakitu
    if sOverrideCameraModes[mode] ~= nil or m0.action == ACT_SHOT_FROM_CANNON then
        ls.mode = CAMERA_MODE_NONE
        mode = CAMERA_MODE_NONE
    end

    -- Update OMM cam outside of cutscenes
    if c.cutscene == 0 and mode == CAMERA_MODE_NONE then
        omm_camera_process_inputs(c)
        if sOmmCameraFpMode ~= 0 then omm_camera_update_first_person_mode()
        else omm_camera_update_transform() end
        omm_camera_apply(c)

        -- Keep angles in s16 range
        sOmmCameraPitch = s16(sOmmCameraPitch)
        sOmmCameraPitchFp = s16(sOmmCameraPitchFp)
        sOmmCameraPitchTarget = s16(sOmmCameraPitchTarget)
        sOmmCameraYaw = s16(sOmmCameraYaw)
        sOmmCameraYawTarget = s16(sOmmCameraYawTarget)

        -- Mario transparency
        -- If Mario gets too close to the camera, make him progressively transparent
        local dist = vec3f_dist(ls.focus, ls.pos)
        if dist < 200 then
            local marioBodyState = m0.marioBodyState
            local alpha = floor(clamp(remap(100, 200, 0x00, 0xFF, dist), 0x00, 0xFF))
            marioBodyState.modelState = marioBodyState.modelState & ~0xFF
            marioBodyState.modelState = marioBodyState.modelState | (0x100 | alpha)
        end

        -- Disable door camera events
        local status = m0.statusForCamera
        if status.cameraEvent == CAM_EVENT_DOOR then
            status.cameraEvent = 0
        end

        -- Fix Lakitu's camera position
        if c.cutscene == 0 and c.mode ~= CAMERA_MODE_C_UP and c.mode ~= CAMERA_MODE_NEWCAM then
            vec3f_copy(gLakituState.pos, gLakituState.curPos)
        end
    end
end

local function omm_camera_fix_mario_intended_yaw(m)
    if m.playerIndex == 0 and omm_camera_is_available() and m0.area.camera.cutscene == 0 then
        m0.area.camera.yaw = sOmmCameraYaw
        m.intendedYaw = m0.intendedMag > 0 and (atan2s(-m0.controller.stickY, m0.controller.stickX) + sOmmCameraYaw) or m0.faceAngle.y
    end
end

local function omm_camera_update_mario_cam(m)
    if m.playerIndex == 0 and not omm_camera_is_available() then
        local action = m0.action

        -- Not flying
        if (action & ACT_FLAG_FLYING) ~= ACT_FLAG_FLYING and action ~= ACT_SHOT_FROM_CANNON then
            local area = m0.area

            -- Area check
            if area ~= nil then
                local c = area.camera

                -- Camera check
                if c ~= nil and c.mode ~= CAMERA_MODE_NEWCAM then
                    local mode = c.mode
                    local group = (action & ACT_GROUP_MASK)

                    -- Return to default camera when leaving water
                    if (mode == CAMERA_MODE_WATER_SURFACE or mode == CAMERA_MODE_BEHIND_MARIO) and group ~= ACT_GROUP_SUBMERGED then
                        set_camera_mode(c, c.defMode, 0)
                    end

                    -- Set close camera if underwater with Metal Mario
                    if (mode == CAMERA_MODE_WATER_SURFACE or mode == CAMERA_MODE_BEHIND_MARIO) and (m0.flags & MARIO_METAL_CAP) ~= 0 then
                        set_camera_mode(c, CAMERA_MODE_CLOSE, 0)
                    end

                    -- Return to default camera when leaving water with Metal Mario
                    if mode == CAMERA_MODE_CLOSE and (m0.flags & MARIO_METAL_CAP) ~= 0 then
                        set_camera_mode(c, c.defMode, 0)
                    end
                end
            end
        end
    end
end

local function omm_camera_on_set_camera_mode(_, mode, _)
    if mode == CAMERA_MODE_NONE or camera_config_is_free_cam_enabled() or not sOmmCameraSettingEnabled then
        return true
    end
    if sOverrideCameraModes[mode] ~= nil or m0.action == ACT_SHOT_FROM_CANNON then
        ls.mode = CAMERA_MODE_NONE
        return false
    end
end

local function omm_camera_on_change_camera_angle(angle)
    if angle == CAM_ANGLE_MARIO and not camera_config_is_free_cam_enabled() and sOmmCameraSettingEnabled then
        return false
    end
end

hook_event(HOOK_MARIO_UPDATE, omm_camera_update)
hook_event(HOOK_BEFORE_MARIO_UPDATE, omm_camera_fix_mario_intended_yaw)
hook_event(HOOK_MARIO_UPDATE, omm_camera_update_mario_cam)
hook_event(HOOK_ON_SET_CAMERA_MODE, omm_camera_on_set_camera_mode)
hook_event(HOOK_ON_CHANGE_CAMERA_ANGLE, omm_camera_on_change_camera_angle)

-------------
-- actions --
-------------

local function omm_act_first_person(m)
    if not omm_camera_is_available() or (m.input & INPUT_OFF_FLOOR) ~= 0 then
        set_mario_action(m, ACT_FREEFALL, 0)
        return 1
    end

    -- Submerged
    if m.floorHeight < m.waterLevel - 80 then
        play_sound(SOUND_ACTION_UNKNOWN430, m.marioObj.header.gfx.cameraToObject)
        m.particleFlags = m.particleFlags | PARTICLE_WATER_SPLASH
        set_mario_action(m, ACT_OMM_CAMERA_WATER_FIRST_PERSON, 0)
        return 1
    end

    stationary_ground_step(m)
    set_character_animation(m, CHAR_ANIM_FIRST_PERSON)
    return 0
end

local sWasAtSurface = {}
local function omm_act_water_first_person(m)
    if not omm_camera_is_available() then
        set_mario_action(m, ACT_WATER_IDLE, 0)
        return 1
    end

    -- Metal
    if (m.flags & MARIO_METAL_CAP) ~= 0 then
        set_mario_action(m, ACT_METAL_WATER_FALLING, 0)
        return 1
    end

    m.forwardVel = clamp(m.forwardVel - ((m.action & ACT_FLAG_STATIONARY) ~= 0 and 4 or 0), 0.0, 30)
    m.vel.x = m.forwardVel * coss(m.faceAngle.x) * sins(m.faceAngle.y)
    m.vel.y = m.forwardVel * sins(m.faceAngle.x)
    m.vel.z = m.forwardVel * coss(m.faceAngle.x) * coss(m.faceAngle.y)
    m.faceAngle.z = 0
    vec3s_set(m.angleVel, 0, 0, 0)
    perform_water_step(m)

    set_character_animation(m, CHAR_ANIM_WATER_IDLE)

    -- Particles at surface
    local isAtSurface = (m.pos.y >= m.waterLevel - 130)
    if isAtSurface then
        m.particleFlags = m.particleFlags | PARTICLE_IDLE_WATER_WAVE
        if isAtSurface ~= (sWasAtSurface[m.playerIndex] or false) then
            play_sound(SOUND_ACTION_UNKNOWN431, m.marioObj.header.gfx.cameraToObject)
        end
    end
    sWasAtSurface[m.playerIndex] = isAtSurface
    return 0
end

local function omm_act_metal_water_first_person(m)
    if not omm_camera_is_available() then
        set_mario_action(m, ACT_METAL_WATER_STANDING, 0)
        return 1
    end

    -- Return to Submerged action if not Metal
    if (m.flags & MARIO_METAL_CAP) == 0 then
        set_mario_action(m, ACT_WATER_IDLE, 0)
        return 1
    end

    -- Water surface
    if m.pos.y > m.waterLevel - 80 then
        if m.floorHeight >= m.waterLevel - 80 then
            transition_submerged_to_walking(m)
            play_sound(SOUND_ACTION_UNKNOWN430, m.marioObj.header.gfx.cameraToObject)
            m.particleFlags = m.particleFlags | PARTICLE_WATER_SPLASH
            set_mario_action(m, ACT_OMM_CAMERA_FIRST_PERSON, 0)
            return 1
        end
        m.pos.y = m.waterLevel - 80
    end

    m.quicksandDepth = 0
    m.marioBodyState.headAngle.y = 0
    m.marioBodyState.headAngle.z = 0
    m.particleFlags = m.particleFlags | PARTICLE_BUBBLE
    m.flags = m.flags & ~(MARIO_PUNCHING | MARIO_KICKING | MARIO_TRIPPING)

    stationary_ground_step(m)
    set_character_animation(m, CHAR_ANIM_FIRST_PERSON)
    return 0
end

hook_mario_action(ACT_OMM_CAMERA_FIRST_PERSON, omm_act_first_person, 0)
hook_mario_action(ACT_OMM_CAMERA_WATER_FIRST_PERSON, omm_act_water_first_person, 0)
hook_mario_action(ACT_OMM_CAMERA_METAL_WATER_FIRST_PERSON, omm_act_metal_water_first_person, 0)

---------
-- hud --
---------

local OMM_CAMERA_TEXTURE_8 = get_texture_info("texture_hud_char_8")
local OMM_CAMERA_TEXTURE_1 = get_texture_info("texture_hud_char_1")
local OMM_CAMERA_TEXTURE_6 = get_texture_info("texture_hud_char_6")
local OMM_CAMERA_TEXTURE_CAMERA = get_texture_info("texture_hud_char_camera")
local OMM_CAMERA_TEXTURE_ARROW_UP = get_texture_info("texture_hud_char_arrow_up")
local OMM_CAMERA_TEXTURE_ARROW_DOWN = get_texture_info("texture_hud_char_arrow_down")

sPreviousCameraFlag = nil
local function omm_camera_render_hud()
    if not omm_camera_is_available() or not sOmmCameraSettingShowHud then
        if sPreviousCameraFlag then
            hud_set_value(HUD_DISPLAY_FLAGS, hud_get_value(HUD_DISPLAY_FLAGS) | sPreviousCameraFlag)
            sPreviousCameraFlag = nil
        end
        return
    end

    -- Hide Lakitu cam
    if not sPreviousCameraFlag then
        sPreviousCameraFlag = hud_get_value(HUD_DISPLAY_FLAGS) & HUD_DISPLAY_FLAG_CAMERA
    end
    hud_set_value(HUD_DISPLAY_FLAGS, hud_get_value(HUD_DISPLAY_FLAGS) & ~HUD_DISPLAY_FLAG_CAMERA)

    djui_hud_set_resolution(RESOLUTION_N64)
    djui_hud_set_color(255, 255, 255, 255)
    djui_hud_set_font(FONT_RECOLOR_HUD)

    local sw = djui_hud_get_screen_width()
    local sh = djui_hud_get_screen_height()
    local x0 = sw - 53
    local y0 = sh - 35

    -- Camera
    djui_hud_render_texture(OMM_CAMERA_TEXTURE_CAMERA, x0, y0, 16.0 / OMM_CAMERA_TEXTURE_CAMERA.width, 16.0 / OMM_CAMERA_TEXTURE_CAMERA.height)

    -- Mode
    if sOmmCameraSettingMode == OMM_CAMERA_MODE_8_DIR then
        djui_hud_render_texture(OMM_CAMERA_TEXTURE_8, x0 + 16, y0, 16.0 / OMM_CAMERA_TEXTURE_CAMERA.width, 16.0 / OMM_CAMERA_TEXTURE_CAMERA.height)
    elseif sOmmCameraSettingMode == OMM_CAMERA_MODE_16_DIR then
        djui_hud_render_texture(OMM_CAMERA_TEXTURE_1, x0 + 14, y0, 12.0 / OMM_CAMERA_TEXTURE_CAMERA.width, 16.0 / OMM_CAMERA_TEXTURE_CAMERA.height)
        djui_hud_render_texture(OMM_CAMERA_TEXTURE_6, x0 + 21, y0, 12.0 / OMM_CAMERA_TEXTURE_CAMERA.width, 16.0 / OMM_CAMERA_TEXTURE_CAMERA.height)
    elseif sOmmCameraSettingMode == OMM_CAMERA_MODE_INFINITE then
        djui_hud_print_text("o", x0 + 17, y0 - 2, 1.0)
    end

    -- Dist
    local relDist = sOmmCameraDistMode - OMM_CAMERA_DIST_MODE_MEDIUM
    local absDist = abs(relDist)
    if relDist < 0 then
        for i = 1, absDist do
            djui_hud_render_texture(OMM_CAMERA_TEXTURE_ARROW_UP, x0 + 4, y0 - 8 - (absDist - i) * 4, 8.0 / OMM_CAMERA_TEXTURE_ARROW_UP.width, 8.0 / OMM_CAMERA_TEXTURE_ARROW_UP.height)
        end
    elseif relDist > 0 then
        for i = 1, absDist do
            djui_hud_render_texture(OMM_CAMERA_TEXTURE_ARROW_DOWN, x0 + 4, y0 + 16 + (absDist - i) * 4, 8.0 / OMM_CAMERA_TEXTURE_ARROW_DOWN.width, 8.0 / OMM_CAMERA_TEXTURE_ARROW_DOWN.height)
        end
    end
end

hook_event(HOOK_ON_HUD_RENDER_BEHIND, omm_camera_render_hud)

---------
-- api --
---------

_G.OmmCamera = {

ACT_OMM_CAMERA_FIRST_PERSON = ACT_OMM_CAMERA_FIRST_PERSON,
ACT_OMM_CAMERA_WATER_FIRST_PERSON = ACT_OMM_CAMERA_WATER_FIRST_PERSON,
ACT_OMM_CAMERA_METAL_WATER_FIRST_PERSON = ACT_OMM_CAMERA_METAL_WATER_FIRST_PERSON,

OMM_CAMERA_MODE_8_DIR = OMM_CAMERA_MODE_8_DIR,
OMM_CAMERA_MODE_16_DIR = OMM_CAMERA_MODE_16_DIR,
OMM_CAMERA_MODE_INFINITE = OMM_CAMERA_MODE_INFINITE,

OMM_CAMERA_DIST_MODE_LOWEST = OMM_CAMERA_DIST_MODE_LOWEST,
OMM_CAMERA_DIST_MODE_LOW = OMM_CAMERA_DIST_MODE_LOW,
OMM_CAMERA_DIST_MODE_MEDIUM = OMM_CAMERA_DIST_MODE_MEDIUM,
OMM_CAMERA_DIST_MODE_HIGH = OMM_CAMERA_DIST_MODE_HIGH,
OMM_CAMERA_DIST_MODE_HIGHER = OMM_CAMERA_DIST_MODE_HIGHER,
OMM_CAMERA_DIST_MODE_HIGHEST = OMM_CAMERA_DIST_MODE_HIGHEST,

is_enabled = function ()
    return sOmmCameraSettingEnabled
end,

is_x_inverted = function ()
    return sOmmCameraSettingInvertX
end,

is_y_inverted = function ()
    return sOmmCameraSettingInvertY
end,

is_first_person_x_inverted = function ()
    return sOmmCameraSettingInvertFpX
end,

is_first_person_y_inverted = function ()
    return sOmmCameraSettingInvertFpY
end,

is_hud_enabled = function ()
    return sOmmCameraSettingShowHud
end,

enable = function (enable)
    sOmmCameraSettingEnabled = enable or false
end,

invert_x = function (invert)
    sOmmCameraSettingInvertX = invert or false
end,

invert_y = function (invert)
    sOmmCameraSettingInvertY = invert or false
end,

invert_first_person_x = function (invert)
    sOmmCameraSettingInvertFpX = invert or false
end,

invert_first_person_y = function (invert)
    sOmmCameraSettingInvertFpY = invert or false
end,

show_hud = function (show)
    sOmmCameraSettingShowHud = show or false
end,

get_mode = function ()
    return sOmmCameraSettingMode
end,

set_mode = function (mode)
    if mode >= OMM_CAMERA_MODE_8_DIR and mode < OMM_CAMERA_MODE_8_DIR + OMM_CAMERA_MODE_COUNT then
        sOmmCameraSettingMode = mode
    end
end,

get_dist_mode = function ()
    return sOmmCameraDistMode
end,

set_dist_mode = function (distMode)
    if distMode >= OMM_CAMERA_DIST_MODE_LOWEST and distMode <= OMM_CAMERA_DIST_MODE_HIGHEST then
        sOmmCameraDistMode = distMode
        sOmmCameraDistance = sOmmCameraDistances[sOmmCameraDistMode]
    end
end,

set_init_presets = function (presets)
    sOmmCameraInitPresets = presets or {}
end,

set_no_collision_boxes = function (noColBoxes)
    sOmmCameraNoCollisionBoxes = noColBoxes or {}
end,

set_slide_level_num = function (levelNum)
    sOmmCameraSlideLevelNum = levelNum or LEVEL_PSS
end

}
