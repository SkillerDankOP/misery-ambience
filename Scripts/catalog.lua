local Catalog = {}

local EFFECTS, BUNKER = "/Game/Sounds/DarkAmbients/Effects/", "/Game/Sounds/DarkAmbients/Effects/Bunker/"
local SCREAMS, DUNGEON = "/Game/Sounds/Screams/Wav/", "/Game/Sounds/SmallSoundKit/SSKWav/AmbienceWav/"
local ZOMBIES = "/Game/Sounds/Monsters/backrooms/Zombie/AmbientSounds/"
local WIND = "/Game/Sounds/Enviroment/Wind/howling-wind"
local BAM = "/Game/Sounds/MegaBundleSoundPack/HorrorSoundPack/Audio/Wav/bam_wav"
local DEATHNOISE = "/Game/Sounds/MegaBundleSoundPack/HorrorSoundPack2/Audio/Wav/deathnoise_wav"

local function pool(...)
    local list = {}
    for _, group in ipairs({ ... }) do
        for _, name in ipairs(group) do list[#list + 1] = (group.from or "") .. name end
    end
    return list
end

local SHOTS = { from = EFFECTS, "DistantShoots01", "DistantShoots02", "DistantShoots03", "FarShootSoundMain" }

-- WHY: the game's playlist cues belong to SC_Music, which the mod silences to replace the music,
-- so the bed plays the same dark ambient waves directly, unclassed, and loops them itself.
Catalog.BED = pool({
    from = "/Game/Sounds/DarkAmbients/BG_Music/",
    "WACHS_FX_120_Fmin_Ghostly_Atmo", "WACHS_FX_140_Dmin_Hollow", "WACHS_FX_75_Amin_Nepal_Tops", "WACHS_FX_80_Cmin_Bassic_Space",
    "WACHS_FX_85_Emin_Closet_Monster", "WACHS_FX_90_Emin_Stranded", "Claustrophobia5_wav", "Diffuse_wav", "Diffuse2_wav", "Diffuse8_wav",
    "ambient2_wav", "ambient3_wav", "ambient4_wav", "cloud1_wav", "planet8_wav", "sea2_wav", "sea5_wav", "themood_wav",
}, { "/Game/Sounds/Music/ApocalypticMusic1/5_Dystopia_ShortLoop2_Wav" })

Catalog.AROUND = {
    day = pool(
        { from = EFFECTS, "crow1", "crow2", "crow3", "crow5", "crow7", "bird_wav", "bird2_wav", "DeerRoarFar_Sound1", "DeerRoarFar_Sound2", "DeerRoarFar_Sound3", "DeerRoarFar_Sound4" },
        SHOTS, { WIND }
    ),
    night = pool(
        { from = EFFECTS, "owl3", "owl4", "owl6", "owl7", "wolf2", "wolf3", "wolf4", "wolf5", "S_DistanceRoar_01", "animalalien_wav", "shvoise_wav", "DistantShoots02" },
        { from = SCREAMS, "scream_11", "scream_12", "scream_16", "scream_20", "scream_25", "scream_26", "scream_32", "scream_84" }, { WIND }
    ),
    storm = pool({ from = EFFECTS, "metal_wav", "S_DistanceRoar_01" }, SHOTS, { WIND, WIND, BAM }, { from = DUNGEON, "Amb_Drop_Debris_01" }),
    inside = pool(
        { from = BUNKER, "S_MetalDoorKnoking", "S_BunkerAmbient_01", "S_BunkerAmbient_02", "S_BunkerAmbient_03", "S_BunkerAmbient_04", "S_BunkerAmbient_05" },
        { from = DUNGEON, "Amb_Dungeon_Catacombs_Cracking_01", "Amb_Dungeon_Cave_Drip_01", "Amb_Drop_Debris_01" },
        { from = ZOMBIES, "S_Zombie_Ambient_A", "S_Zombie_Ambient_B", "S_Zombie_Ambient_C", "S_Zombie_Ambient_D" },
        { from = EFFECTS, "metal_wav", "gam1_wav", "shvoise_wav", "screamzombie_wav" }, { BAM, DEATHNOISE }
    ),
}

Catalog.STINGS = {
    whisper = { gain = 1.0, paths = { EFFECTS .. "shvoise_wav", EFFECTS .. "animalalien_wav" } },
    scream = { gain = 1.0, paths = { SCREAMS .. "scream_11", SCREAMS .. "scream_26", SCREAMS .. "scream_32", SCREAMS .. "scream_84" } },
    knock = { gain = 1.0, paths = { BUNKER .. "S_MetalDoorKnoking" } },
    siren = { gain = 0.7, long = true, paths = { "/Game/Sounds/S_2minSiren_Cue" } },
    guitar = { gain = 0.8, long = true, paths = pool({
        from = "/Game/Sounds/Music/Guitar/",
        "S_Guitar01_Cue", "S_Guitar02_Cue", "S_Guitar03_Cue", "S_Guitar05_Cue", "S_Guitar06_Cue", "S_Guitar07_Cue", "S_Guitar9_Cue",
    }) },
    distant = { gain = 0.9, long = true, paths = { EFFECTS .. "BaseAudioEffectDistant_Cue", EFFECTS .. "BaseAudioEffectDistantBunker_Cue" } },
    panic = { gain = 1.0, long = true, paths = {
        "/Game/Sounds/SFXrecorded/Player/S_Player_PanicAttack_Cue", "/Game/Sounds/SFXrecorded/Player/Inhale/S_InhaleGhoul01_Cue",
    } },
}

Catalog.ATTENUATION = {
    medium = "/Game/SurvivalGameKitV2/Sounds/Attenuation/SA_MediumSound",
    far = "/Game/SurvivalGameKitV2/Sounds/Attenuation/SA_LoudSound",
}
Catalog.REVERB = "/Game/Sounds/Effects/BunkerReverb1"
Catalog.MIX = "/Game/SurvivalGameKitV2/Sounds/SM_MasterMix"
Catalog.MUSIC_CLASS = "/Game/SurvivalGameKitV2/Sounds/SC_Music"
Catalog.AMBIENT_ACTOR = "/Script/Engine.Default__AmbientSound"
Catalog.PROBE = EFFECTS .. "owl3"

return Catalog
