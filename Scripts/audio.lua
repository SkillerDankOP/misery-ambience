local Catalog = require("catalog")

local Audio = {}
local valid, try = Hub.ui.valid, Hub.ui.try

local GS = "/Script/Engine.Default__GameplayStatics"
local NAV = "/Script/NavigationSystem.Default__NavigationSystemV1"
local KISMET = "/Script/Engine.Default__KismetSystemLibrary"
local ZERO, ZERO_ROT = { X = 0.0, Y = 0.0, Z = 0.0 }, { Pitch = 0.0, Yaw = 0.0, Roll = 0.0 }
local NO_COLOR = { R = 0, G = 0, B = 0, A = 0 }
local REACH_TRIES, REVERB_PRIORITY, ROOF_REACH, ROOF_SPREAD = 8, 0.5, 2500, 250

local statics, assets = {}, {}

local function static(path)
    if valid(statics[path]) then return statics[path] end
    local object = try(function() return StaticFindObject(path) end)
    statics[path] = valid(object) and object or nil
    return statics[path]
end

-- WHY: the game unloads sounds nobody plays and reuses their memory, and IsValid is then true for whatever moved in.
-- Such an object passed as a sound crashed the game after a new world, so a kept asset must still have its own name.
function Audio.asset(path)
    local full, kept = path .. "." .. path:match("[^/]+$"), assets[path]
    if valid(kept) and Audio.fullName(kept):sub(-#full) == full then return kept end
    local ok, object = pcall(LoadAsset, full)
    if not ok or not valid(object) then object = try(function() return StaticFindObject(full) end) end
    assets[path] = valid(object) and object or nil
    return assets[path]
end

function Audio.shortName(object)
    return valid(object) and try(function() return object:GetFName():ToString() end) or ""
end

function Audio.fullName(object)
    return valid(object) and try(function() return object:GetFullName() end) or ""
end

function Audio.isInstance(object)
    return valid(object) and not Audio.fullName(object):find("Default__", 1, true)
end

function Audio.grouped(sound)
    return valid(sound) and valid(try(function() return sound.SoundClassObject end))
end

function Audio.flat(a, b)
    return math.sqrt((a.X - b.X) ^ 2 + (a.Y - b.Y) ^ 2)
end

function Audio.sheltered(pawn, here)
    local kismet = static(KISMET)
    if not kismet or not valid(pawn) then return false end
    for _, offset in ipairs({ { 0, 0 }, { ROOF_SPREAD, 0 }, { -ROOF_SPREAD, ROOF_SPREAD } }) do
        local from = { X = here.X + offset[1], Y = here.Y + offset[2], Z = here.Z }
        local hit = {}
        local ok = pcall(function()
            kismet:LineTraceSingle(pawn, from, { X = from.X, Y = from.Y, Z = from.Z + ROOF_REACH }, 0, false, { pawn }, 0, hit, true, NO_COLOR, NO_COLOR, 0)
        end)
        if not ok or not hit.bBlockingHit then return false end
    end
    return true
end

function Audio.probe(world)
    local gs, wave = static(GS), Audio.asset(Catalog.PROBE)
    if not gs or not wave or not valid(world) then return false end
    local ok, comp = pcall(function() return gs:CreateSound2D(world, wave, 0.0, 1.0, 0.0, nil, false, true) end)
    if not ok or not valid(comp) then return false end
    try(function() comp:Stop() end)
    Audio.destroy(comp)
    return true
end

function Audio.destroy(comp)
    if valid(comp) and Audio.fullName(comp):find("^AudioComponent ") then try(function() comp:K2_DestroyComponent(comp) end) end
end

function Audio.setLowPass(comp, frequency)
    if not valid(comp) then return end
    try(function()
        local on = frequency ~= nil and frequency > 0
        comp.bEnableLowPassFilter = on
        if on then comp.LowPassFilterFrequency = frequency end
    end)
end

-- WHY: a component made from Lua is collected unless something owns it; attached to the pawn it sits in its
-- OwnedComponents. SpawnSound2D froze the game from a settings button, so stings use this path as well.
function Audio.attach(root, sound, volume, pitch, lowpass, fade)
    local gs = static(GS)
    if not gs or not valid(root) or not sound then return nil end
    local ok, comp = pcall(function()
        return gs:SpawnSoundAttached(sound, root, FName("None"), ZERO, ZERO_ROT, 0, true, volume, pitch, 0.0, nil, nil, fade == nil)
    end)
    if not ok or not valid(comp) then return nil end
    if lowpass > 0 then Audio.setLowPass(comp, lowpass) end
    if fade then try(function() comp:FadeIn(fade, 1.0, 0.0, 0) end) end
    return comp
end

function Audio.fadeOut(comp, fade)
    if not valid(comp) then return end
    if not fade or fade <= 0 or not pcall(function() comp:FadeOut(fade, 0.0, 0) end) then
        Audio.destroy(comp)
        return
    end
    ExecuteInGameThreadWithDelay(math.floor(fade * 1000) + 250, function() Audio.destroy(comp) end)
end

function Audio.musicVolume(world, volume, fade)
    local gs = static(GS)
    local mix, class = Audio.asset(Catalog.MIX), Audio.asset(Catalog.MUSIC_CLASS)
    if not valid(world) then world = FindFirstOf("BP_SGKGameInstance_C") end
    if not gs or not mix or not class or not valid(world) then return false end
    if volume == 0 then pcall(function() gs:PushSoundMixModifier(world, mix) end) end
    return pcall(function() gs:SetSoundMixClassOverride(world, mix, class, volume, 1.0, fade, true) end)
end

function Audio.reverb(world, on, tag, volume, fade)
    local gs = static(GS)
    if not gs or not valid(world) then return false end
    if not on then
        pcall(function() gs:DeactivateReverbEffect(world, FName(tag)) end)
        return false
    end
    local effect = Audio.asset(Catalog.REVERB)
    return effect ~= nil and pcall(function() gs:ActivateReverbEffect(world, effect, FName(tag), REVERB_PRIORITY, volume, fade) end)
end

function Audio.spawnSpeaker(world, spot)
    local gs, cdo = static(GS), static(Catalog.AMBIENT_ACTOR)
    local class = cdo and try(function() return cdo:GetClass() end)
    if not gs or not valid(class) or not valid(world) then return nil end
    local transform = {
        Translation = { X = spot.X, Y = spot.Y, Z = spot.Z }, Rotation = { X = 0.0, Y = 0.0, Z = 0.0, W = 1.0 }, Scale3D = { X = 1.0, Y = 1.0, Z = 1.0 },
    }
    local ok, actor = pcall(function() return gs:BeginDeferredActorSpawnFromClass(world, class, transform, 0, nil, 0) end)
    if not ok or not valid(actor) then return nil end
    local finished = pcall(function() return gs:FinishSpawningActor(actor, transform, 0) end)
    local comp = finished and try(function() return actor.AudioComponent end)
    if not valid(comp) then
        pcall(function() actor:K2_DestroyActor() end)
        return nil
    end
    try(function() comp.bAutoActivate = false end)
    return { actor = actor, comp = comp, spot = { X = spot.X, Y = spot.Y, Z = spot.Z } }
end

function Audio.playSpeaker(speaker, wave, attenuation, volume, pitch, lowpass)
    local comp = speaker.comp
    if not valid(comp) or not wave then return false end
    return pcall(function()
        comp:SetSound(wave)
        if attenuation then
            comp:SetAttenuationSettings(attenuation)
            comp:SetOverrideAttenuation(true)
        end
        comp:SetVolumeMultiplier(volume)
        comp:SetPitchMultiplier(pitch)
        Audio.setLowPass(comp, lowpass)
        comp:Play(0.0)
    end)
end

function Audio.destroySpeaker(speaker)
    if not speaker then return end
    if valid(speaker.comp) then try(function() speaker.comp:Stop() end) end
    if valid(speaker.actor) then pcall(function() speaker.actor:K2_DestroyActor() end) end
end

local BEHIND_FROM, BEHIND_TO, BEHIND_DOT = math.rad(80), math.rad(280), math.cos(math.rad(70))

function Audio.facing(pawn)
    local controller = valid(pawn) and try(function() return pawn:GetController() end)
    local yaw = valid(controller) and tonumber(try(function() return controller.ControlRotation.Yaw end))
    return math.rad(yaw or tonumber(try(function() return pawn:K2_GetActorRotation().Yaw end)) or 0)
end

function Audio.behind(pawn, origin, minRadius, maxRadius, yaw)
    local nav = static(NAV)
    local fx, fy = math.cos(yaw), math.sin(yaw)
    for _ = 1, REACH_TRIES do
        local angle = yaw + BEHIND_FROM + math.random() * (BEHIND_TO - BEHIND_FROM)
        local radius = minRadius + math.random() * math.max(0, maxRadius - minRadius)
        local point = { X = origin.X + math.cos(angle) * radius, Y = origin.Y + math.sin(angle) * radius, Z = origin.Z }
        local projected = {}
        local ok, found = false, false
        if nav and valid(pawn) then
            ok, found = pcall(function()
                return nav:K2_ProjectPointToNavigation(pawn, point, projected, nil, nil, { X = 400, Y = 400, Z = 1000 })
            end)
        end
        if ok and found and type(projected.X) == "number" then point = { X = projected.X, Y = projected.Y, Z = projected.Z } end
        local away = Audio.flat(point, origin)
        if away >= minRadius and ((point.X - origin.X) * fx + (point.Y - origin.Y) * fy) / away <= BEHIND_DOT then return point end
    end
    local angle = yaw + math.pi + (math.random() - 0.5) * math.rad(60)
    return { X = origin.X + math.cos(angle) * maxRadius, Y = origin.Y + math.sin(angle) * maxRadius, Z = origin.Z }
end

return Audio
