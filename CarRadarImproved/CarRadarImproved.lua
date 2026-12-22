Time = 0

APPNAMES = {
    radar = "Car Radar Improved",
}

local radar = require("radar")

local RadarCars = {}

local carModelsPath = ac.getFolder(ac.FolderID.ACApps) .. "/lua/CarRadarImproved/car_models.ini"
local trafficCarNodeName = "traffic car sphere"
local carModelAttributeName = "carRadarImprovedModel"
local carNumberAttributeName = "carRadarImprovedNumber"
local trafficScanIntervalSeconds = 0.5
local trafficScanRangeMeters = 150
local trafficRadarRangeMeters = 60
local defaultFootprint = { center = vec3(), width = 1.9, length = 4.7 }

local exactModelByKey = {}
local footprintByModel = {}
local trackedTrafficCars = {}
local secondsUntilTrafficScan = 0
local lastTrafficCarNumber = 0

RadarCars.list = {}
RadarCars.trafficCarCount = 0
RadarCars.lastError = nil

function RadarCars.MeshKeyContains(meshKey, versionKey)
    return ("-" .. meshKey .. "-"):find("-" .. versionKey .. "-", 1, true) ~= nil
end

assert(RadarCars.MeshKeyContains("FL_000-GLASS-TRAFFIC_BODY", "GLASS-TRAFFIC_BODY"), "mesh key self-check failed")
assert(not RadarCars.MeshKeyContains("FL_000-GLASSES-BODY", "GLASS"), "mesh key partial name self-check failed")

local function LoadCarModels()
    local modelsConfig = ac.INIConfig.load(carModelsPath)
    local ownerCountByKey, ownerByKey = {}, {}
    for modelName in pairs(modelsConfig.sections) do
        for _, versionName in ipairs({ "MAIN", "LOD", "WRECK" }) do
            local versionKey = modelsConfig:get(modelName, versionName .. "_KEY", "")
            if versionKey ~= "" and ownerByKey[versionKey] ~= modelName then
                ownerByKey[versionKey] = modelName
                ownerCountByKey[versionKey] = (ownerCountByKey[versionKey] or 0) + 1
            end
        end
        local minimumX, minimumZ = modelsConfig:get(modelName, "FOOTPRINT_MIN_X", 0), modelsConfig:get(modelName, "FOOTPRINT_MIN_Z", 0)
        local maximumX, maximumZ = modelsConfig:get(modelName, "FOOTPRINT_MAX_X", 0), modelsConfig:get(modelName, "FOOTPRINT_MAX_Z", 0)
        if maximumX > minimumX and maximumZ > minimumZ then
            footprintByModel[modelName] = {
                center = vec3((minimumX + maximumX) / 2, 0, (minimumZ + maximumZ) / 2),
                width = maximumX - minimumX,
                length = maximumZ - minimumZ,
            }
        end
    end
    for versionKey, ownerCount in pairs(ownerCountByKey) do
        if ownerCount == 1 then exactModelByKey[versionKey] = ownerByKey[versionKey] end
    end
end

local function MeshKeyFor(carSphere)
    local meshes = carSphere:findMeshes("?")
    local meshNames = {}
    for meshIndex = 1, meshes:size() do
        meshNames[meshIndex] = (meshes:name(meshIndex):gsub("[^%w_%-]", "_"))
    end
    return table.concat(meshNames, "-")
end

local function FootprintFor(carSphere)
    local knownModelName = carSphere:getAttribute(carModelAttributeName, nil)
    if knownModelName then return footprintByModel[knownModelName] or defaultFootprint end
    local meshKey = MeshKeyFor(carSphere)
    if meshKey ~= "" then
        for exactKey, modelName in pairs(exactModelByKey) do
            if RadarCars.MeshKeyContains(meshKey, exactKey) then
                carSphere:setAttribute(carModelAttributeName, modelName)
                return footprintByModel[modelName] or defaultFootprint
            end
        end
    end
    return defaultFootprint
end

local function ScanTrafficCars(focusedPosition)
    local carSpheres = ac.findNodes("carsRoot:yes"):findNodes(trafficCarNodeName)
    local previousCarsByNodeKey = {}
    for _, trafficCar in ipairs(trackedTrafficCars) do previousCarsByNodeKey[trafficCar.nodeKey] = trafficCar end
    local trafficCars, activeCount = {}, 0
    for sphereIndex = 1, carSpheres:size() do
        if carSpheres:isActive(sphereIndex) then
            activeCount = activeCount + 1
            local carSphere = carSpheres:at(sphereIndex)
            local transform = carSphere:getWorldTransformationRaw()
            if transform and transform.position:distance(focusedPosition) < trafficScanRangeMeters then
                local nodeKey = tostring(carSphere:getAttribute(carNumberAttributeName, 0))
                if nodeKey == "0" then
                    lastTrafficCarNumber = lastTrafficCarNumber + 1
                    carSphere:setAttribute(carNumberAttributeName, lastTrafficCarNumber)
                    nodeKey = tostring(lastTrafficCarNumber)
                end
                local trafficCar = previousCarsByNodeKey[nodeKey] or {
                    nodeKey = nodeKey,
                    node = carSphere,
                    radarEntry = {
                        index = -tonumber(nodeKey),
                        position = vec3(),
                        look = vec3(),
                        aabbSize = vec3(),
                        isActive = true,
                        isInPitlane = false,
                        isTraffic = true,
                        lapCount = 0,
                        speedKmh = math.huge,
                    },
                }
                trafficCar.node = carSphere
                trafficCar.footprint = FootprintFor(carSphere)
                trafficCar.radarEntry.aabbSize:set(trafficCar.footprint.width, 1.5, trafficCar.footprint.length)
                trafficCars[#trafficCars + 1] = trafficCar
            end
        end
    end
    trackedTrafficCars = trafficCars
    RadarCars.trafficCarCount = activeCount
end

local function AddTrafficCars(focusedCar)
    for _, trafficCar in ipairs(trackedTrafficCars) do
        local transform = trafficCar.node:isActive() and trafficCar.node:getWorldTransformationRaw()
        if transform then
            local radarEntry = trafficCar.radarEntry
            radarEntry.position:set(transform:transformPoint(trafficCar.footprint.center))
            if radarEntry.position:distance(focusedCar.position) < trafficRadarRangeMeters then
                radarEntry.look:set(transform.look):normalize()
                radarEntry.lapCount = focusedCar.lapCount
                RadarCars.list[#RadarCars.list + 1] = radarEntry
            end
        end
    end
end

function RadarCars.Update(deltaSeconds, focusedIndex)
    table.clear(RadarCars.list)
    local focusedCar = ac.getCar(focusedIndex)
    if focusedCar == nil then return end
    for _, car in ac.iterateCars() do
        if car.index ~= focusedIndex and car.isActive and not car.isInPitlane then
            RadarCars.list[#RadarCars.list + 1] = car
        end
    end
    secondsUntilTrafficScan = secondsUntilTrafficScan - deltaSeconds
    if secondsUntilTrafficScan <= 0 then
        secondsUntilTrafficScan = trafficScanIntervalSeconds
        local scanOk, scanError = pcall(ScanTrafficCars, focusedCar.position)
        if not scanOk then RadarCars.lastError = "scanning traffic failed: " .. tostring(scanError) end
    end
    local addOk, addError = pcall(AddTrafficCars, focusedCar)
    if not addOk then RadarCars.lastError = "reading traffic failed: " .. tostring(addError) end
end

LoadCarModels()

local settingsTextColor = rgbm(180 / 255, 180 / 255, 180 / 255, 1)

local stored_settings = ac.storage({
    radarScale = 1,
    alwaysVisible = true,
    showBackgroundDots = true,
    colouredWarningBars = true,
})

Radar_ShowDoubleLines = true
Radar_ShowPlayers = true
Radar_RotateCars = false
Radar_MultiWarningLines = false
Radar_ShowExtended = false
Radar_LateralAsUiElement = true
Radar_LateralShowBoth = false
Radar_ColorRed = "ff0033"
Radar_ColorOrange = "ff5500"
Radar_ColorYellow = "ffea00"
Radar_GapRed = 1.25
Radar_GapOrange = 2.5
Radar_GapYellow = 5.0
Radar_ColorCodeDistances = true
SemaphoresEnabled = false

local function ApplyStoredSettings()
    RadarScale = stored_settings.radarScale
    Radar_AlwaysVisible = stored_settings.alwaysVisible
    Radar_ShowDots = stored_settings.showBackgroundDots
    Radar_ShowLateralDistances = stored_settings.colouredWarningBars
end

ApplyStoredSettings()

local function scale_settings(old_value)
    ui.newLine(-5)
    ui.text(string.format("Change scale: %.0f%%", old_value * 100))

    ui.newLine(-5)
    if ui.button("-", vec2(40)) then
        old_value = old_value - 0.1
    end
    ui.sameLine()
    if ui.button(" + ", vec2(40)) then
        old_value = old_value + 0.1
    end

    ui.newLine(-5)
    if ui.button("Reset") then
        old_value = 1
    end
    ui.newLine(-5)
    ui.newLine(-5)

    return math.clamp(old_value, 0.5, 2)
end

local function DrawSettingsWindow()
    ui.text("Radar design and drawing by CMRT Group. This version also sees No Hesi Traffic 2.0.")
    ui.pushStyleColor(ui.StyleColor.Text, settingsTextColor)
    ui.text(string.format("Traffic cars found: %d", RadarCars.trafficCarCount))
    if RadarCars.lastError then ui.textWrapped("Last error: " .. RadarCars.lastError) end
    ui.popStyleColor()
    ui.separator()

    local new_scale = scale_settings(stored_settings.radarScale)
    if new_scale ~= stored_settings.radarScale then stored_settings.radarScale = new_scale end
    if ui.checkbox("Always Visible", stored_settings.alwaysVisible) then
        stored_settings.alwaysVisible = not stored_settings.alwaysVisible
    end
    if ui.checkbox("Show background dots", stored_settings.showBackgroundDots) then
        stored_settings.showBackgroundDots = not stored_settings.showBackgroundDots
    end
    if ui.checkbox("Coloured warning bars", stored_settings.colouredWarningBars) then
        stored_settings.colouredWarningBars = not stored_settings.colouredWarningBars
    end
    ApplyStoredSettings()
end

local function CallProtected(action)
    local actionOk, actionError = pcall(action)
    if not actionOk then RadarCars.lastError = tostring(actionError) end
end

function script.update(deltaSeconds)
    Time = Time + deltaSeconds
    CallProtected(function() RadarCars.Update(deltaSeconds, radar.get_focused_car()) end)
end

function settingsMain() CallProtected(DrawSettingsWindow) end

function radarMain() CallProtected(function() radar.main(RadarCars.list) end) end
function radarShow() CallProtected(radar.on_open) end
function radarHide() CallProtected(radar.on_close) end
