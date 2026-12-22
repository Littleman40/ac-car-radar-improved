local mod = {}

local colors = {
    WHITE         = rgbm(1, 1, 1, 1),
    SETTINGS_TEXT = rgbm(180 / 255, 180 / 255, 180 / 255, 1),
}

local fonts = {
    opti_edgar = ui.DWriteFont("OPTIEdgarBold:/fonts"),
}

local common = {
    colors = colors,
    fonts = fonts,
}

local app_folder = "apps/lua/CarRadarImproved/"
local found_windows = {}

function common.remap(value, old_min, old_max, new_min, new_max)
    return new_min + (value - old_min) * (new_max - new_min) / (old_max - old_min)
end

function common.is_inside(to_check, area_center, area_half_size)
    if to_check.x < area_center.x - area_half_size.x then return false end
    if to_check.x > area_center.x + area_half_size.x then return false end
    if to_check.y < area_center.y - area_half_size.y then return false end
    if to_check.y > area_center.y + area_half_size.y then return false end
    return true
end

function common.get_asset(name)
    return string.format("%sassets/%s.png", app_folder, name)
end

function common.get_window_and_name(name)
    local data = found_windows[name]
    if data == nil then
        local all_windows = ac.getAppWindows()
        for window_index = 1, #all_windows do
            local app_window = all_windows[window_index]
            if app_window ~= nil and app_window.title == name and app_window.name ~= nil then
                data = { win = ac.accessAppWindow(app_window.name), app_name = app_window.name }
                found_windows[name] = data
                break
            end
        end
    end
    if data == nil then return nil, nil end
    return data.win, data.app_name
end

function common.auto_scale_window(size, name)
    local win = common.get_window_and_name(name)
    if win == nil then return end
    win:resize((size + vec2(0, 22)) * ac.getUI().uiScale)
end

local lock_states = {}
function common.lock_app(center, size, name, app_scale)
    local win, app_name = common.get_window_and_name(name)
    if win == nil or app_name == nil then return end

    local lock_storage = ac.storage("lock app " .. app_name, false)
    if common.is_inside(ui.mouseLocalPos(), center, size / 2) and ui.mouseClicked(ui.MouseButton.Right) then
        local pin_state = win:pinned()
        win:setPinned(not pin_state)
        lock_states[app_name] = { pinned = not pin_state, start = Time }
        lock_storage:set(not pin_state)
    end

    local lock_info = lock_states[app_name]
    if lock_info == nil then
        win:setPinned(lock_storage:get())
        lock_states[app_name] = { pinned = lock_storage:get(), start = -10 }
        return
    end

    local elapsed = Time - lock_info.start
    if elapsed > 1 then return end

    local anim_length = 0.2
    local asset_size = vec2(50, 40) * 0.85
    local height_offset = 10
    local width = 8
    local radius = asset_size.x / 2 - width / 2
    local center_offset = 25
    local full_size = asset_size + vec2(0, height_offset + radius)
    if lock_info.pinned == false then
        elapsed = anim_length - elapsed
    end
    local min_x = math.min(full_size.x, size.x)
    local min_y = math.min(full_size.y, size.y)
    local ratio = math.clamp(math.min(min_x / full_size.x, min_y / full_size.y), 0, 1)
    asset_size = asset_size * ratio * app_scale
    height_offset = height_offset * ratio * app_scale
    radius = radius * ratio * app_scale
    center_offset = center_offset * ratio * app_scale
    width = width * ratio * app_scale

    local anim_lerp = common.remap(math.clamp(elapsed, 0, anim_length), 0, anim_length, 0, 1)
    center = center + vec2(0, common.remap(math.clamp(anim_lerp, 0, 0.5), 0, 0.5, 0, 10) - common.remap(math.clamp(anim_lerp, 0.5, 1), 0.5, 1, 0, 10))

    local clip_offset = vec2(common.remap(math.clamp(Time - lock_info.start, 0.3, 0.8), 0.3, 0.8, 0, size.x * 2), 0)
    ui.pushClipRect(center - size + clip_offset, center + size + clip_offset)

    ui.drawRectFilled(
        center + vec2(0, height_offset) - asset_size / 2,
        center + vec2(0, height_offset) + asset_size / 2,
        colors.WHITE,
        10 * ratio * app_scale, ui.CornerFlags.Bottom
    )

    local center_top = center + vec2(0, height_offset - center_offset)
    ui.pathClear()
    local points_count = 16
    local anim_angle = common.remap(anim_lerp, 0, 1, math.pi, 0)
    local rotator = quat():setAngleAxis(anim_angle, 0, 1, 0)
    local offset = vec3(radius, 0, 0):rotate(rotator)

    local rotated_pos_3d = vec3(-radius, 0, 0):rotate(rotator)
    local end_pos = center + vec2(rotated_pos_3d.x - offset.x + radius, 0)
    ui.pathLineTo(end_pos)
    for point_index = 0, points_count - 1 do
        local angle = common.remap(point_index, 0, points_count - 1, -math.pi, 0)
        local rotated = (vec3(math.cos(angle), math.sin(angle), 0) * radius):rotate(rotator)
        ui.pathLineTo(vec2(rotated.x, rotated.y) + center_top + vec2(-offset.x + radius, 0))
    end
    ui.pathLineTo(center + vec2(asset_size.x / 2, -asset_size.y / 2) + vec2(-width / 2, height_offset + 10))
    ui.pathStroke(colors.WHITE, false, width)
    ui.drawCircleFilled(end_pos, width / 2, colors.WHITE)
    ui.popClipRect()
end

function common.get_focused_car()
    local focused = ac.getSim().focusedCar
    if focused == -1 or ac.getCar(focused) == nil then return 0 end
    return focused
end

function common.play_intro_anim_setup(center, size, anim_start, is_showing)
    local clip_anim_t = 1 - math.clamp(common.remap(Time - anim_start, 0.6, 0.8, 0, 1), 0, 1)
    if is_showing == false then clip_anim_t = 1 end
    local real_size = size * 1.5
    local clip_top_left = center - real_size / 2 - vec2(clip_anim_t * real_size.x, 0)
    ui.pushClipRect(clip_top_left, clip_top_left + real_size)
end

local intro_logo_size = vec2(1024, 217) * 0.11
function common.play_intro_anim(center, size, anim_start, app_scale)
    ui.popClipRect()
    if anim_start + 2 <= Time then return end
    local anim_t = math.clamp(common.remap(Time - anim_start, 0.8, 1.0, 0, 1), 0, 1)
    local logo_clip_pos = center - size / 2 + vec2(size.x * anim_t, 0)
    ui.pushClipRect(logo_clip_pos, logo_clip_pos + size)
    ui.drawImage(
        common.get_asset("cmrt_complete_logo"),
        center - intro_logo_size * app_scale,
        center + intro_logo_size * app_scale
    )
    ui.popClipRect()
end

local settings = common
local colors = settings.colors
local fonts = settings.fonts
local players = settings

local function hex_to_rgbm(hex)
    hex = tostring(hex or ""):gsub("#", "")
    if #hex ~= 6 then return rgbm(1, 1, 1, 1) end
    local r = tonumber(hex:sub(1, 2), 16) or 255
    local g = tonumber(hex:sub(3, 4), 16) or 255
    local b = tonumber(hex:sub(5, 6), 16) or 255
    return rgbm(r / 255, g / 255, b / 255, 1)
end

local cached_warning_hex = {}
local cached_warning_colors = {}

local function get_warning_color(key, value)
    local hex = tostring(value or "")
    if cached_warning_hex[key] ~= hex then
        cached_warning_hex[key] = hex
        cached_warning_colors[key] = hex_to_rgbm(hex)
    end
    return cached_warning_colors[key]
end

local COLOR_CAR_YELLOW = rgbm(255 / 255, 234 / 255, 0 / 255, 1)
local COLOR_CAR_BLUE   = rgbm(20 / 255, 88 / 255, 227 / 255, 1)
local YELLOW_FLAG_SPEED_THRESHOLD = 30

local function get_alpha(car_dist, dot)
    local min_dist = 9
    local max_dist = 12
    if Radar_ShowExtended then
        min_dist = min_dist * 1.4
        max_dist = max_dist * 1.4
    end
    local alpha_val = settings.remap(car_dist, max_dist, min_dist, 0, 1.1)
    local alpha_scaler = settings.remap(math.clamp(dot, 0, 1), 0, 1, 0, 1.2)
    return math.clamp(alpha_val - alpha_scaler, 0, 1)
end

local function format_distance(distance)
    if distance == nil then return nil end
    if distance <= 2 then return string.format("%.2f", distance) end
    if distance < 10 then return string.format("%.1f", distance) end
    return string.format("%.0f", distance)
end

local function get_distance_color(distance, color_code_enabled)
    if distance == nil or not color_code_enabled then return rgbm(1, 1, 1, 1) end
    if distance <= Radar_GapRed then return get_warning_color("red", Radar_ColorRed) end
    if distance <= Radar_GapOrange then return get_warning_color("orange", Radar_ColorOrange) end
    if distance <= Radar_GapYellow then return get_warning_color("yellow", Radar_ColorYellow) end
    return rgbm(1, 1, 1, 1)
end

local function draw_distance_label(distance, center, scale)
    if distance == nil or distance > Radar_GapYellow then return end
    local text = format_distance(distance)
    local font_size = 14 * scale
    ui.pushDWriteFont(fonts.opti_edgar)
    local text_size = ui.measureDWriteText(text, font_size)
    local pos = center - text_size / 2
    ui.dwriteDrawText(text, font_size, pos, get_distance_color(distance, Radar_ColorCodeDistances))
    ui.popDWriteFont()
end

local function keep_closest_distance(current, candidate)
    if current == nil or candidate < current then return candidate end
    return current
end

local function keep_closest_distance_in_range(current, candidate)
    if candidate == nil or candidate < 0 or candidate > Radar_GapYellow then return current end
    return keep_closest_distance(current, candidate)
end

local on_show_animation_start = 0
local is_showing = true
local is_paused = false
function mod.on_open()
    if is_paused == false then
        on_show_animation_start = Time
        is_showing = true
    end
    is_paused = false
end

function mod.on_close()
    is_paused = ac.getSim().isPaused
    if is_paused == false then
        is_showing = false
    end
end

local radar_lines_left  = table.new(2, 0)
local radar_lines_right = table.new(2, 0)
local transformed_opponents = {}

local function set_transformed_opponent(index, car, screen_position, screen_size, alpha)
    local entry = transformed_opponents[index]
    if entry == nil then
        entry = {
            screen_position = vec2(),
            screen_size = vec2(),
        }
        transformed_opponents[index] = entry
    end
    entry.car = car
    entry.screen_position:set(screen_position)
    entry.screen_size:set(screen_size)
    entry.alpha = alpha
end

local function add_to_array(array, index, total_alpha, other_screenheight, warn_color, bar_height, threat_screendist)
    local to_add = table.new(0, 5)
    to_add.alpha = total_alpha
    to_add.threat_y = other_screenheight
    to_add.color = warn_color
    to_add.bar_height = bar_height
    to_add.screen_dist = threat_screendist
    array[index] = to_add
end

function mod.main(radar_car_list)
    local draw_top_left = vec2(0, 22)
    local draw_size = ui.windowSize() - vec2(0, 22)
    local draw_center = draw_top_left + draw_size / 2

    local dist_scale = 32.25
    local bar_min_height = 40 * RadarScale
    if Radar_ShowExtended then
        dist_scale = dist_scale * 1.4
        bar_min_height = bar_min_height / 1.4
    end
    local focused = players.get_focused_car()
    local my_car_info = ac.getCar(focused)
    if my_car_info == nil then return end
    local player_pos = my_car_info.position
    local player_forw = my_car_info.look
    local player_side = my_car_info.side
    local player_half_w = my_car_info.aabbSize.x / 2
    local player_half_len = my_car_info.aabbSize.z / 2
    local player_angle = math.atan2(player_forw.z, player_forw.x)
    local rotator = quat():setAngleAxis(player_angle + math.pi / 2, 0, 1, 0)
    local alpha_val = 0
    local my_carsize = vec2(my_car_info.aabbSize.x, my_car_info.aabbSize.z)
    local radar_size = 300 * RadarScale
    local player_size = vec2(settings.remap(my_carsize.x, 0, dist_scale, 0, radar_size), settings.remap(my_carsize.y, 0, dist_scale, 0, radar_size))
    if settings.is_inside(ui.mouseLocalPos(), ui.windowSize() / 2, ui.windowSize() / 2) then
        alpha_val = 1
    end
    if Radar_AlwaysVisible then alpha_val = 1 end

    local sim_info = ac.getSim()
    local is_yellow_flag = sim_info.raceFlagType == ac.FlagType.Caution
    local player_lap_count = my_car_info.lapCount

    table.clear(radar_lines_left)
    table.clear(radar_lines_right)
    local transformed_opponent_count = 0
    local closest_left_distance = nil
    local closest_right_distance = nil
    for car_list_index = 1, #radar_car_list do
        local car_info = radar_car_list[car_list_index]
        local carpos = car_info.position

        if car_info.index ~= focused and car_info.isInPitlane == false and car_info.isActive then
            local this_carsize = vec2(car_info.aabbSize.x, car_info.aabbSize.z)
            local this_car_screensize = vec2(
                settings.remap(this_carsize.x, 0, dist_scale, 0, radar_size),
                settings.remap(this_carsize.y, 0, dist_scale, 0, radar_size)
            )
            local car_offset = (carpos - player_pos)
            local car_dist = car_offset:length()

            local scaler = settings.remap(car_dist, 0, dist_scale, 0, 1)
            car_offset = car_offset:normalize():rotate(rotator)
            local screen_offset = vec2(car_offset.x, car_offset.z) * scaler

            local dot = math.dot(screen_offset:clone():normalize(), vec2(0, -1))
            local total_alpha = get_alpha(car_dist, dot)
            if total_alpha > alpha_val then alpha_val = total_alpha end

            local other_screenpos = draw_center + screen_offset * radar_size

            if Radar_ShowPlayers and car_dist < dist_scale then
                set_transformed_opponent(
                    transformed_opponent_count,
                    car_info,
                    other_screenpos,
                    this_car_screensize,
                    total_alpha
                )
                transformed_opponent_count = transformed_opponent_count + 1
            end

            local delta = carpos - player_pos
            local lateral_dist = math.abs(delta:dot(player_side))
            local opponent_half_w = car_info.aabbSize.x / 2
            local lateral_gap = lateral_dist - player_half_w - opponent_half_w
            if lateral_gap < 0 then lateral_gap = 0 end

            local longit_dist = delta:dot(player_forw)
            local opponent_half_len = car_info.aabbSize.z / 2
            local has_overlap = math.abs(longit_dist) < (player_half_len + opponent_half_len)

            local dot_value = 1
            local screen_dist = screen_offset:length()
            local appearing_distance = 8
            if Radar_ShowExtended then appearing_distance = appearing_distance * 1.4 end

            if Radar_ShowLateralDistances and has_overlap and car_dist <= appearing_distance then
                if screen_offset.x > 0 then
                    closest_right_distance = keep_closest_distance(closest_right_distance, lateral_gap)
                else
                    closest_left_distance = keep_closest_distance(closest_left_distance, lateral_gap)
                end
            end

            if has_overlap and dot < dot_value and dot > -dot_value and car_dist <= appearing_distance then

                local warn_color
                if lateral_gap < Radar_GapRed then
                    warn_color = get_warning_color("red", Radar_ColorRed)
                elseif lateral_gap < Radar_GapOrange then
                    warn_color = get_warning_color("orange", Radar_ColorOrange)
                else
                    warn_color = get_warning_color("yellow", Radar_ColorYellow)
                end
                local bar_height = math.max(bar_min_height, this_car_screensize.y)

                if screen_offset.x > 0 then
                    if Radar_MultiWarningLines == false then

                        if radar_lines_right[0] == nil or screen_dist < radar_lines_right[0].screen_dist then
                            add_to_array(radar_lines_right, 0, total_alpha, other_screenpos.y, warn_color, bar_height, screen_dist)
                        end
                    else

                        if radar_lines_right[0] == nil or screen_dist < radar_lines_right[0].screen_dist then
                            if radar_lines_right[0] ~= nil then radar_lines_right[1] = table.clone(radar_lines_right[0], false) end
                            add_to_array(radar_lines_right, 0, total_alpha, other_screenpos.y, warn_color, bar_height, screen_dist)
                        elseif radar_lines_right[1] == nil or screen_dist < radar_lines_right[1].screen_dist then

                            add_to_array(radar_lines_right, 1, total_alpha, other_screenpos.y, warn_color, bar_height, screen_dist)
                        end
                    end
                else
                    if Radar_MultiWarningLines == false then

                        if radar_lines_left[0] == nil or screen_dist < radar_lines_left[0].screen_dist then
                            add_to_array(radar_lines_left, 0, total_alpha, other_screenpos.y, warn_color, bar_height, screen_dist)
                        end
                    else

                        if radar_lines_left[0] == nil or screen_dist < radar_lines_left[0].screen_dist then
                            if radar_lines_left[0] ~= nil then radar_lines_left[1] = table.clone(radar_lines_left[0], false) end
                            add_to_array(radar_lines_left, 0, total_alpha, other_screenpos.y, warn_color, bar_height, screen_dist)
                        elseif radar_lines_left[1] == nil or screen_dist < radar_lines_left[1].screen_dist then

                            add_to_array(radar_lines_left, 1, total_alpha, other_screenpos.y, warn_color, bar_height, screen_dist)
                        end
                    end
                end
            end
        end
    end

    if SemaphoresEnabled and sim_info.timeToSessionStart > -100 then alpha_val = 0 end

    players.play_intro_anim_setup(draw_center, vec2(radar_size, radar_size), on_show_animation_start, is_showing)
    local texture_scale = 0.7
    if Radar_ShowLateralDistances and (Radar_LateralAsUiElement or Radar_LateralShowBoth) then
        for i=0, table.nkeys(radar_lines_left)-1 do
            local data = radar_lines_left[i]
            local threat_y = data.threat_y
            local bar_height = data.bar_height
            local alpha = data.alpha
            if SemaphoresEnabled and sim_info.timeToSessionStart > -100 then alpha = 0 end
            local color = data.color
            ui.drawRectFilledMultiColor(
                vec2(draw_center.x, threat_y - bar_height / 2),
                vec2(draw_center.x - texture_scale * draw_size.x / 2, threat_y + bar_height / 2),
                rgbm(color.r, color.g, color.b, alpha),
                rgbm(color.r, color.g, color.b, 0),
                rgbm(color.r, color.g, color.b, 0),
                rgbm(color.r, color.g, color.b, alpha)
            )
        end
        for i=0, table.nkeys(radar_lines_right)-1 do
            local data = radar_lines_right[i]
            local threat_y = data.threat_y
            local bar_height = data.bar_height
            local alpha = data.alpha
            if SemaphoresEnabled and sim_info.timeToSessionStart > -100 then alpha = 0 end
            local color = data.color
            ui.drawRectFilledMultiColor(
                vec2(draw_center.x, threat_y - bar_height / 2),
                vec2(draw_center.x + texture_scale * draw_size.x / 2, threat_y + bar_height / 2),
                rgbm(color.r, color.g, color.b, alpha),
                rgbm(color.r, color.g, color.b, 0),
                rgbm(color.r, color.g, color.b, 0),
                rgbm(color.r, color.g, color.b, alpha)
            )
        end
    end

    local white_alpha = rgbm(1, 1, 1, alpha_val)
    if Radar_ShowDots then
        ui.drawImage(
            settings.get_asset("radar_bg"),
            draw_center - 300 / 2 * RadarScale,
            draw_center + 300 / 2 * RadarScale,
            rgbm(1, 1, 1, alpha_val)
        )
    end

    local bg_lines_scale = 0.733
    local bg_lines_lateral = 0.533
    ui.drawRectFilledMultiColor(
        draw_center + vec2(1, -radar_size * bg_lines_scale / 2),
        draw_center + vec2(-1, -player_size.y/2),
        rgbm(1,1,1,0),
        rgbm(1,1,1,0),
        white_alpha,
        white_alpha
    )
    ui.drawRectFilledMultiColor(
        draw_center + vec2(-1, player_size.y/2),
        draw_center + vec2(1, bg_lines_scale * radar_size / 2),
        white_alpha,
        white_alpha,
        rgbm(1,1,1,0),
        rgbm(1,1,1,0)
    )

    if Radar_ShowDoubleLines then

        ui.drawRectFilledMultiColor(
            draw_center - vec2(-1 + bg_lines_lateral * radar_size / 2, 1 - player_size.y / 2),
            draw_center + vec2(0, 1 + player_size.y / 2),
            rgbm(1,1,1,0),
            white_alpha,
            white_alpha,
            rgbm(1,1,1,0)
        )
        ui.drawRectFilledMultiColor(
            draw_center + vec2(0, 1 + player_size.y / 2),
            draw_center + vec2(-1 + bg_lines_lateral * radar_size / 2, -1 + player_size.y / 2),
            white_alpha,
            rgbm(1,1,1,0),
            rgbm(1,1,1,0),
            white_alpha
        )
        ui.drawRectFilledMultiColor(
            draw_center - vec2(-1 + bg_lines_lateral * radar_size / 2, 1 + player_size.y / 2),
            draw_center + vec2(0, 1 - player_size.y / 2),
            rgbm(1,1,1,0),
            white_alpha,
            white_alpha,
            rgbm(1,1,1,0)
        )
        ui.drawRectFilledMultiColor(
            draw_center + vec2(0, 1 - player_size.y / 2),
            draw_center + vec2(-1 + bg_lines_lateral * radar_size / 2, -1 - player_size.y / 2),
            white_alpha,
            rgbm(1,1,1,0),
            rgbm(1,1,1,0),
            white_alpha
        )
    else

        ui.drawRectFilledMultiColor(
            draw_center - vec2(-1 + bg_lines_lateral * radar_size / 2, 1),
            draw_center + vec2(-player_size.x/2, 1),
            rgbm(1,1,1,0),
            white_alpha,
            white_alpha,
            rgbm(1,1,1,0)
        )
        ui.drawRectFilledMultiColor(
            draw_center + vec2(player_size.x/2, 1),
            draw_center + vec2(-1 + bg_lines_lateral * radar_size / 2, -1),
            white_alpha,
            rgbm(1,1,1,0),
            rgbm(1,1,1,0),
            white_alpha
        )
    end

    local player_radius = 4 * RadarScale
    ui.drawRectFilled(
        draw_center - player_size / 2,
        draw_center + player_size / 2,
        white_alpha,
        player_radius
    )

    if Radar_ShowPlayers then
        for i = 0, transformed_opponent_count - 1 do
            local opponent = transformed_opponents[i]
            local car_info = opponent.car
            local total_alpha = opponent.alpha
            if SemaphoresEnabled and sim_info.timeToSessionStart > -100 then total_alpha = 0 end

            if Radar_RotateCars then ui.beginRotation() end

            local car_color
            if car_info.lapCount > player_lap_count then
                car_color = rgbm(COLOR_CAR_BLUE.r, COLOR_CAR_BLUE.g, COLOR_CAR_BLUE.b, total_alpha)
            elseif is_yellow_flag and car_info.speedKmh < YELLOW_FLAG_SPEED_THRESHOLD then
                car_color = rgbm(COLOR_CAR_YELLOW.r, COLOR_CAR_YELLOW.g, COLOR_CAR_YELLOW.b, total_alpha)
            else
                car_color = rgbm(1, 1, 1, total_alpha)
            end

            ui.drawRectFilled(
                opponent.screen_position - opponent.screen_size / 2,
                opponent.screen_position + opponent.screen_size / 2,
                car_color,
                player_radius
            )
            if Radar_RotateCars then
                local driver_forw = car_info.look
                local driver_angle = math.atan2(driver_forw.z, driver_forw.x)
                ui.endRotation(math.deg(player_angle - driver_angle) + 90)
            end
        end
    end

    players.play_intro_anim(draw_center, vec2(radar_size, radar_size), on_show_animation_start, RadarScale)
    local lateral_label_offset = radar_size * 0.41
    if Radar_ShowLateralDistances and (not Radar_LateralAsUiElement or Radar_LateralShowBoth) then
        draw_distance_label(closest_left_distance, draw_center - vec2(lateral_label_offset, 0), RadarScale)
        draw_distance_label(closest_right_distance, draw_center + vec2(lateral_label_offset, 0), RadarScale)
    end
    settings.lock_app(draw_center, vec2(radar_size, radar_size), APPNAMES.radar, RadarScale)
    settings.auto_scale_window(vec2(radar_size, radar_size) * 1.01, APPNAMES.radar)

end

mod.get_focused_car = common.get_focused_car

return mod
