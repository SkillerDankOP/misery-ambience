local Catalog = require("catalog")
local Audio = require("audio")
local T = require("text")

local TAG = "[MiseryAmbience] "
local function log(message) print(TAG .. message .. "\n") end

local valid, try = Hub.ui.valid, Hub.ui.try

local TICK_MS, SLOW_MS, AUDIO_RETRY, MUSIC_SCAN_SECONDS, ROOF_SECONDS, CM = 500, 4, 20, 1.5, 2, 100
local REVERB_TAG, REVERB_VOLUME, REVERB_FADE = "MiseryAmbience", 0.35, 1.5
local BLEND, RESTART_DELAY, BED_START_DELAY, BED_STEP, SILENT = 4.0, 2.0, 2.0, 0.08, 0.005
local TAPE = { bedPitch = 0.9, bedPass = 2400.0, aroundPitch = 0.95, aroundPass = 3500.0 }
local CLEAN = { bedPitch = 1.0, bedPass = 0, aroundPitch = 1.0, aroundPass = 0 }
local SPEAKER_INNER, SPEAKER_DRIFT, SPEAKER_Z_DRIFT, MEDIUM_REACH = 0.7, 1.6, 3000, 35
local TEST_NEAR, TEST_FAR, RECENT_SOUNDS = 1200, 2500, 6
local PANIC_SHARE, PANIC_QUIET, STING_QUIET, ENTER_CHANCE = 0.25, 90, 40, 0.4
local CALM_SHARE, NIGHT_PACE, TENSE_PACE, TENSE_SECONDS, STORM_SHARE = 0.55, 0.75, 0.5, 120, 0.6
local FREQUENCY = { rare = { 40, 90 }, normal = { 20, 50 }, often = { 10, 25 } }
local STING_KINDS = { "whisper", "scream", "knock", "siren", "guitar", "distant", "panic" }

local settings = Hub.settings({
    title = "Ambience",
    description = "Horror ambience and sounds around you that follow the place, the time of day, the weather and the next emission. Every player hears their own.",
    translate = T,
    { key = "enabled", label = "Play the ambience", type = "toggle", default = true, group = "Ambience" },
    {
        key = "volume", label = "Ambience volume", type = "number", display = "percent", min = 0, max = 1, step = 0.05, default = 0.5, group = "Ambience",
        description = "Follows the game's Master slider, not its Music slider.",
    },
    { key = "calmBase", label = "Quieter in safe places", type = "toggle", default = true, group = "Ambience", description = "Turns the ambience down in your base and in the safe hub." },
    { key = "replaceMusic", label = "Replace the game's music", type = "toggle", default = true, group = "Ambience" },
    { key = "lofi", label = "Slowed and muffled", type = "toggle", default = true, group = "Ambience", description = "Like an old tape." },
    {
        key = "reverb", label = "Bunker echo", type = "choice", default = "inside", group = "Ambience",
        choices = { { value = "off", label = "Off" }, { value = "inside", label = "Indoors" }, { value = "always", label = "Always" } },
        description = "Adds the game's bunker echo to everything you hear.",
    },
    {
        key = "speakers", label = "Sounds around you", type = "number", min = 0, max = 6, step = 1, default = 3, group = "Around you",
        description = "How many sounds drift around you at once. They stay behind you or to your sides, and never play in your base or the safe hub.",
    },
    { key = "speakerVolume", label = "Sounds volume", type = "number", display = "percent", min = 0, max = 1, step = 0.05, default = 0.6, group = "Around you" },
    { key = "distance", label = "Distance (m)", type = "number", min = 20, max = 150, step = 5, default = 75, group = "Around you" },
    {
        key = "frequency", label = "How often", type = "choice", default = "normal", group = "Around you",
        choices = { { value = "off", label = "Off" }, { value = "rare", label = "Rare" }, { value = "normal", label = "Normal" }, { value = "often", label = "Often" } },
        description = "They come more often at night and shortly before an emission.",
    },
    {
        key = "testSound", label = "Sound to try", type = "choice", default = "around", group = "Try a sound",
        choices = {
            { value = "around", label = "Around you" }, { value = "whisper", label = "Whisper" }, { value = "scream", label = "Scream" }, { value = "knock", label = "Knock" },
            { value = "siren", label = "Siren" }, { value = "guitar", label = "Guitar" }, { value = "distant", label = "Distant rumble" }, { value = "panic", label = "Panic" }, { value = "any", label = "Any" },
        },
    },
    { key = "testNow", label = "Play it now", type = "button", text = "Play", group = "Try a sound" },
})

local state = {
    active = false, world = nil, zone = nil, inside = false, roofAt = -100, scene = nil, audioReady = nil, audioCheckedAt = -100,
    bed = { comp = nil, path = nil, nextAt = 0, count = 0, bag = {} },
    music = { ducked = false, world = nil, silenced = {}, scanAt = -100 },
    reverb = { on = false, world = nil }, speakers = {}, recent = {}, stings = { count = 0, busyUntil = 0, quietUntil = 0, live = {}, queued = nil },
    panicAt = 0, played = 0, pendingPlay = nil, testSpeaker = nil, slowest = 0, parts = {}, reported = {},
}

local function reportOnce(key, message)
    if state.reported[key] then return end
    state.reported[key] = true
    log(message)
end

local function timed(name, fn, ...)
    local started = os.clock()
    local results = table.pack(fn(...))
    state.parts[name] = math.max(state.parts[name] or 0, (os.clock() - started) * 1000)
    return table.unpack(results, 1, results.n)
end

local function sound() return settings.lofi and TAPE or CLEAN end

local function audioFields()
    if not valid(state.saveData) then state.saveData, state.saveFields = FindFirstOf("BP_SGKSettingsSaveData_C"), nil end
    if not valid(state.saveData) then return nil end
    if not state.saveFields then
        local property
        pcall(function()
            state.saveData:GetClass():ForEachProperty(function(candidate)
                if Audio.shortName(candidate) == "AudioSettings" then property = candidate end
            end)
        end)
        local struct = valid(property) and try(function() return property:GetStruct() end)
        if not valid(struct) then return nil end
        local fields = {}
        pcall(function()
            struct:ForEachProperty(function(field)
                local name = Audio.shortName(field)
                fields[name:match("^(%a+)_") or name] = name
            end)
        end)
        state.saveFields = fields
    end
    return try(function() return state.saveData.AudioSettings end), state.saveFields
end

local function slider(name)
    local audio, fields = audioFields()
    local value = audio and fields[name] and tonumber(try(function() return audio[fields[name]] end))
    return value and math.max(0, math.min(1, value)) or 1
end

local function bedVolume()
    local calm = settings.calmBase and state.zone and state.zone.safe and CALM_SHARE or 1
    return slider("Master") * settings.volume * calm
end

local function soundVolume(wave)
    return settings.speakerVolume * (Audio.grouped(wave) and 1 or slider("Master"))
end

local function nextTrack()
    local bag = state.bed.bag
    if #bag == 0 then
        for index, path in ipairs(Catalog.BED) do bag[index] = path end
        for index = #bag, 2, -1 do
            local other = math.random(index)
            bag[index], bag[other] = bag[other], bag[index]
        end
        if bag[#bag] == state.bed.path then bag[#bag], bag[1] = bag[1], bag[#bag] end
    end
    return table.remove(bag)
end

local function noAudio(now)
    state.audioReady, state.audioCheckedAt = false, now
    reportOnce("no-audio", "no audio device; the ambience waits for one")
end

local function audioReady(world, now)
    if state.audioReady then return true end
    if state.audioReady == false and now - state.audioCheckedAt < AUDIO_RETRY then return false end
    state.audioReady = timed("probe", Audio.probe, world)
    if not state.audioReady then noAudio(now) end
    return state.audioReady
end

local function stopBed(fade)
    Audio.fadeOut(state.bed.comp, fade)
    state.bed.comp, state.bed.pausedAt = nil, nil
end

local function startBed(world, pawn, now)
    local bed = state.bed
    if not audioReady(world, now) then return end
    local path = nextTrack()
    local wave, root = Audio.asset(path), try(function() return pawn:K2_GetRootComponent() end)
    if not wave or not valid(root) then
        bed.nextAt = now + 2
        return
    end
    local tone, volume = sound(), bedVolume()
    local comp = Audio.attach(root, wave, volume, tone.bedPitch, tone.bedPass, BLEND)
    if not comp then
        noAudio(now)
        bed.nextAt = now + 5
        return
    end
    Audio.fadeOut(bed.comp, BLEND)
    local length = (tonumber(try(function() return wave.Duration end)) or 30.0) / tone.bedPitch
    bed.comp, bed.path, bed.volume, bed.tone, bed.count = comp, path, volume, tone, bed.count + 1
    bed.startedAt, bed.nextAt = now, now + math.max(BLEND * 2, length - BLEND)
    log("track " .. path:match("[^/]+$"))
end

local function stepBed(world, pawn, now)
    local bed, target = state.bed, bedVolume()
    if target < SILENT then
        if valid(bed.comp) then stopBed(BLEND) end
        bed.nextAt = now
        return
    end
    -- WHY: a track started while the game is paused never plays, so the restart below tried another one every few seconds.
    if Hub.layout.screen().paused then
        bed.pausedAt = valid(bed.comp) and (bed.pausedAt or now) or nil
        return
    end
    if bed.pausedAt then
        local held = now - bed.pausedAt
        bed.nextAt, bed.startedAt, bed.pausedAt = bed.nextAt + held, bed.startedAt + held, nil
    end
    if valid(bed.comp) and now - bed.startedAt > 1.5 and try(function() return bed.comp:IsPlaying() end) == false then
        stopBed(0)
        bed.nextAt = now + RESTART_DELAY
    end
    if now >= bed.nextAt then
        startBed(world, pawn, now)
        return
    end
    if not valid(bed.comp) then return end
    if bed.volume ~= target then
        bed.volume = bed.volume + math.max(-BED_STEP, math.min(BED_STEP, target - bed.volume))
        try(function() bed.comp:SetVolumeMultiplier(bed.volume) end)
    end
    local tone = sound()
    if bed.tone ~= tone then
        bed.tone = tone
        try(function() bed.comp:SetPitchMultiplier(tone.bedPitch) end)
        Audio.setLowPass(bed.comp, tone.bedPass)
    end
end

local function restoreMusic()
    for _, entry in pairs(state.music.silenced) do
        if valid(entry.comp) then
            try(function() entry.comp.bAutoActivate = entry.auto end)
            if entry.played then try(function() entry.comp:Play(0.0) end) end
        end
    end
    state.music.silenced = {}
end

local function unduck(world, fade)
    if state.music.ducked then Audio.musicVolume(world, slider("Music"), fade) end
    state.music.ducked = false
end

local function silenceMusic(now)
    local music = state.music
    music.scanAt = now
    for _, actor in ipairs(FindAllOf("AmbientSound") or {}) do
        local comp = Audio.isInstance(actor) and try(function() return actor.AudioComponent end)
        local playing = valid(comp) and try(function() return comp.Sound end)
        local class = valid(playing) and try(function() return playing.SoundClassObject end)
        if valid(class) and Audio.shortName(class) == "SC_Music" then
            local key = Audio.fullName(comp)
            local known = music.silenced[key] ~= nil
            local auto = try(function() return comp.bAutoActivate end) == true
            if not known or auto then
                music.silenced[key] = music.silenced[key] or { comp = comp, auto = auto, played = try(function() return comp:IsPlaying() end) == true }
                try(function() comp.bAutoActivate = false end)
                if known or not pcall(function() comp:FadeOut(2.0, 0.0, 0) end) then try(function() comp:Stop() end) end
            end
        end
    end
end

local function stepMusic(world, now)
    local music, address = state.music, world:GetAddress()
    if music.world ~= address then music.world, music.silenced, music.ducked, music.scanAt = address, {}, false, -100 end
    if settings.replaceMusic then
        if not music.ducked then music.ducked = timed("duck", Audio.musicVolume, world, 0, 2.0) end
        if now - music.scanAt >= MUSIC_SCAN_SECONDS then silenceMusic(now) end
        return
    end
    unduck(world, 1.0)
    if next(music.silenced) then restoreMusic() end
end

local function stepReverb(world)
    local reverb, address = state.reverb, world:GetAddress()
    if reverb.world ~= address then reverb.world, reverb.on = address, false end
    local want = settings.reverb == "always" or (settings.reverb == "inside" and state.inside)
    if want ~= reverb.on then reverb.on = Audio.reverb(world, want, REVERB_TAG, REVERB_VOLUME, REVERB_FADE) end
end

local function sceneNow(world)
    if state.inside then return "inside" end
    if world and (world.weather == "rainy" or world.weather == "thunder") then return "storm" end
    return world and world.night and "night" or "day"
end

local function interval()
    local span, world = FREQUENCY[settings.frequency] or FREQUENCY.normal, state.sky
    local pace = world and world.night and NIGHT_PACE or 1
    if world and world.emission and world.emission <= TENSE_SECONDS then pace = TENSE_PACE end
    return (span[1] + math.random() * (span[2] - span[1])) * pace
end

local function pickAround()
    local scene = state.scene or "day"
    if scene == "storm" and math.random() > STORM_SHARE and state.sky and state.sky.night then scene = "night" end
    local pool, path = Catalog.AROUND[scene], nil
    for _ = 1, RECENT_SOUNDS do
        path = pool[math.random(#pool)]
        local fresh = true
        for _, known in ipairs(state.recent) do fresh = fresh and known ~= path end
        if fresh then break end
    end
    table.insert(state.recent, 1, path)
    state.recent[RECENT_SOUNDS + 1] = nil
    return path
end

local function playAround(speaker, meters)
    local path = pickAround()
    local wave = Audio.asset(path)
    if not wave then return nil end
    local tone = sound()
    local reach = Audio.asset(Catalog.ATTENUATION[meters > MEDIUM_REACH and "far" or "medium"])
    if not Audio.playSpeaker(speaker, wave, reach, soundVolume(wave), tone.aroundPitch, tone.aroundPass) then return nil end
    state.lastAround, state.played = path:match("[^/]+$"), state.played + 1
    return tonumber(try(function() return wave.Duration end)) or 5.0
end

local function clearSpeakers()
    for _, speaker in ipairs(state.speakers) do Audio.destroySpeaker(speaker) end
    Audio.destroySpeaker(state.testSpeaker)
    state.speakers, state.testSpeaker = {}, nil
end

local function stepSpeakers(world, pawn, here, now)
    local safe = not state.zone or state.zone.safe
    local want = (safe or settings.frequency == "off") and 0 or math.floor(settings.speakers + 0.5)
    local meters, speakers = settings.distance, state.speakers
    for index = #speakers, 1, -1 do
        local spot = speakers[index].spot
        local lost = Audio.flat(here, spot) > meters * CM * SPEAKER_DRIFT or math.abs(here.Z - spot.Z) > SPEAKER_Z_DRIFT
        if index > want or lost or not valid(speakers[index].actor) then Audio.destroySpeaker(table.remove(speakers, index)) end
    end
    if #speakers < want then
        local distance = meters * CM
        local speaker = Audio.spawnSpeaker(world, Audio.behind(pawn, here, distance * SPEAKER_INNER, distance, Audio.facing(pawn)))
        if speaker then
            speaker.nextAt = now + math.random() * math.min(interval(), 20)
            speakers[#speakers + 1] = speaker
        end
    end
    for _, speaker in ipairs(speakers) do
        if now >= speaker.nextAt then
            local duration = playAround(speaker, meters)
            speaker.nextAt = now + (duration and duration + interval() or 5)
            return
        end
    end
end

local function sting(kind, now, force)
    if not force and (settings.frequency == "off" or not state.zone or state.zone.safe or now < state.stings.quietUntil) then return false end
    local entry, player = Catalog.STINGS[kind], Hub.player()
    if not entry or not player or not valid(state.world) or not audioReady(state.world, now) then return false end
    if entry.long and not force and now < state.stings.busyUntil then return false end
    local path = entry.paths[math.random(#entry.paths)]
    local wave, root = Audio.asset(path), try(function() return player.SGKCharacter:K2_GetRootComponent() end)
    if not wave or not valid(root) then return false end
    local tone, live = sound(), {}
    local comp = Audio.attach(root, wave, soundVolume(wave) * entry.gain, tone.aroundPitch, tone.bedPass)
    if not comp then
        noAudio(now)
        return false
    end
    for _, known in ipairs(state.stings.live) do
        if valid(known) then live[#live + 1] = known end
    end
    live[#live + 1] = comp
    state.stings.live = live
    if entry.long then state.stings.busyUntil = now + math.min(tonumber(try(function() return wave.Duration end)) or 30.0, 60.0) end
    state.stings.count, state.stings.last, state.stings.quietUntil = state.stings.count + 1, kind .. ":" .. path:match("[^/]+$"), now + STING_QUIET
    log("sting " .. state.stings.last)
    return true
end

local function stepPanic(now)
    if now < state.panicAt then return end
    local player = Hub.player()
    local health, most = player and tonumber(player.CurrentHealth), player and tonumber(player.MaxHealth)
    if not health or not most or most <= 0 or health <= 0 or health / most > PANIC_SHARE then return end
    if sting("panic", now) then state.panicAt = now + PANIC_QUIET end
end

local function activeWorld()
    local player = Hub.player()
    local pawn = player and try(function() return player.SGKCharacter end)
    local world = valid(pawn) and try(function() return pawn:GetWorld() end)
    if valid(world) then return pawn, world end
end

local function playTest(kind, pawn, world, here, now)
    if kind == "any" then kind = STING_KINDS[math.random(#STING_KINDS)] end
    if kind ~= "around" then return sting(kind, now, true) end
    Audio.destroySpeaker(state.testSpeaker)
    state.testSpeaker = Audio.spawnSpeaker(world, Audio.behind(pawn, here, TEST_NEAR, TEST_FAR, Audio.facing(pawn)))
    local duration = state.testSpeaker and playAround(state.testSpeaker, 0)
    if state.testSpeaker then state.testSpeaker.untilAt = now + (duration or 0) + 1 end
    return duration ~= nil
end

local function stopAll()
    stopBed(0)
    clearSpeakers()
    for _, comp in ipairs(state.stings.live) do Audio.destroy(comp) end
    unduck(state.world, 0.5)
    restoreMusic()
    if state.reverb.on then Audio.reverb(state.world, false, REVERB_TAG) end
    state.music.scanAt, state.reverb.on, state.active = -100, false, false
    state.stings.live, state.stings.queued, state.stings.busyUntil = {}, nil, 0
    state.bed.nextAt = os.clock()
end

local function resetWorld()
    local now = os.clock()
    stopBed(0)
    clearSpeakers()
    state.bed.bag, state.bed.nextAt = {}, now + BED_START_DELAY
    state.audioReady, state.saveData, state.saveFields, state.pendingPlay = nil, nil, nil, nil
    state.stings.busyUntil, state.stings.quietUntil, state.stings.queued, state.panicAt = 0, now + STING_QUIET, nil, now + 30
    state.zone, state.sky, state.scene, state.roofAt, state.reported = nil, nil, nil, -100, {}
end

local function step()
    local now = os.clock()
    local pawn, world = activeWorld()
    if not pawn or not settings.enabled then
        if state.active then stopAll() end
        if not pawn then state.world = nil end
        return
    end
    local here = try(function() return pawn:K2_GetActorLocation() end)
    if not here then return end
    state.world, state.active, state.zone, state.sky = world, true, Hub.zone(), Hub.world()
    if now - state.roofAt >= ROOF_SECONDS then state.roofAt, state.inside = now, timed("roof", Audio.sheltered, pawn, here) end
    state.scene = sceneNow(state.sky)
    if state.pendingPlay then
        local kind = state.pendingPlay
        state.pendingPlay = nil
        if not playTest(kind, pawn, world, here, now) then Hub.notify(T("Nothing played")) end
    end
    local queued = state.stings.queued
    if queued then
        state.stings.queued = nil
        if queued.urgent then state.stings.quietUntil = 0 end
        timed("sting", sting, queued.kind, now)
    end
    timed("music", stepMusic, world, now)
    timed("reverb", stepReverb, world)
    timed("bed", stepBed, world, pawn, now)
    timed("speakers", stepSpeakers, world, pawn, here, now)
    timed("panic", stepPanic, now)
    if state.testSpeaker and now >= state.testSpeaker.untilAt then
        Audio.destroySpeaker(state.testSpeaker)
        state.testSpeaker = nil
    end
    local ms = (os.clock() - now) * 1000
    state.slowest = math.max(state.slowest, ms)
    if ms >= SLOW_MS then log(string.format("slow frame %.1fms", ms)) end
end

-- WHY: presses and deaths arrive inside the game's own callbacks, and spawning sounds or loading assets there
-- froze the game, so they only queue the sound and the next tick plays it on the mod's own loop.
local function queue(kind, urgent)
    if settings.enabled and (urgent or not state.stings.queued) then state.stings.queued = { kind = kind, urgent = urgent } end
end

settings.onPress("testNow", function()
    if settings.enabled then state.pendingPlay = settings.testSound else Hub.notify(T("Ambience is off")) end
end)

Hub.events.on("load", resetWorld)
Hub.events.on("respawn", resetWorld)
Hub.events.on("death", function() queue("scream", true) end)
Hub.events.on("emission", function() queue("siren", true) end)
Hub.events.on("emissionNear", function() queue("distant") end)
Hub.events.on("day", function() queue("guitar") end)
Hub.events.on("zone", function(event)
    if event.zone.kind == "zone" and math.random() <= ENTER_CHANCE then queue(state.inside and "knock" or "whisper") end
end)

LoopInGameThreadWithDelay(TICK_MS, function()
    local ok, problem = pcall(step)
    if not ok and state.problem ~= tostring(problem) then
        state.problem = tostring(problem)
        log("tick failed: " .. state.problem)
    end
end)

local function speakerSpots()
    local pawn = activeWorld()
    local here = pawn and try(function() return pawn:K2_GetActorLocation() end)
    local info = { count = #state.speakers, played = state.played, last = state.lastAround }
    if not here then return info end
    local yaw = Audio.facing(pawn)
    for _, speaker in ipairs(state.speakers) do
        local away = Audio.flat(speaker.spot, here) / CM
        local angle = math.abs((math.deg(math.atan(speaker.spot.Y - here.Y, speaker.spot.X - here.X) - yaw) + 540) % 360 - 180)
        info.minAngle = math.min(info.minAngle or 180, angle)
        info.nearest, info.farthest = math.min(info.nearest or away, away), math.max(info.farthest or away, away)
    end
    return info
end

Hub.share({ debug = function()
    local silenced = 0
    for _ in pairs(state.music.silenced) do silenced = silenced + 1 end
    return {
        active = state.active, scene = state.scene, inside = state.inside, zone = state.zone, audioReady = state.audioReady == true,
        bed = { playing = valid(state.bed.comp), track = state.bed.path and state.bed.path:match("[^/]+$"), count = state.bed.count, volume = state.bed.volume },
        music = { ducked = state.music.ducked, silenced = silenced }, reverb = state.reverb.on == true, speakers = speakerSpots(),
        stings = { count = state.stings.count, last = state.stings.last }, slowest = state.slowest, parts = state.parts, problem = state.problem,
    }
end })

Hub.onUnload(stopAll)
log("START")
