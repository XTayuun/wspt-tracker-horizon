--[[
* WSTracker v2.0.0
* Ashita v4 addon for HorizonXI to track Weapon Skill points on WSNM Trial (300),
* KSNM Latent (500), and ToAU / Nyzul Vigil (250-16,000 by Nyzul floor) weapons,
* plus melee killing blows for Chaosbringer (Blade of Darkness: 100 / Blade of Death: 200).
*
* Repository: https://github.com/XTayuun/wspt-tracker-horizon
--]]

addon.name    = 'WSTracker';
addon.author  = 'Xua';
addon.version = '2.0.0';
addon.desc    = 'Tracks Weapon Skill points for Trial/Latent/Vigil weapons and melee kills for Chaosbringer on HorizonXI.';
addon.link    = 'https://github.com/XTayuun/wspt-tracker-horizon';

require('common');

local bit      = require('bit');
local chat     = require('chat');
local imgui    = require('imgui');
local settings = require('settings');

-------------------------------------------------------------------------------
-- Constants & Game Data
-------------------------------------------------------------------------------

local SLOT_MAIN            = 0;
local SLOT_RANGED          = 2;
local CHAOSBRINGER_ID      = 16607;
local RANGED_WS_MIN        = 192;
local RANGED_WS_MAX        = 221;
local RESOLUTION_MISS      = 1;
local RESOLUTION_PARRY     = 3;
local MSG_DEFEATS_TARGET   = 6;
local ENTITY_STATUS_EVENT  = 4;
local CHECK_TOO_WEAK       = 0x40;
local MELEE_KILL_WINDOW_S  = 3.0;
local ZONE_NYZUL_ISLE      = 77;
local EVENT_NYZUL_TRANSFER = 94;
local KI_RUNIC_DISC        = 879;
local KI_RUNIC_KEY         = 880;
local NYZUL_KI_POLL_S      = 1.0;

-- Skillchain Additional Effect message IDs (0x28 AddEffect.Message)
local SC_BONUS_MAP = {
    -- Standard Skillchain damage messages (288-301)
    [288] = { bonus = 4, level = 3, name = 'Light' },
    [289] = { bonus = 4, level = 3, name = 'Darkness' },
    [290] = { bonus = 2, level = 2, name = 'Gravitation' },
    [291] = { bonus = 2, level = 2, name = 'Fragmentation' },
    [292] = { bonus = 2, level = 2, name = 'Distortion' },
    [293] = { bonus = 2, level = 2, name = 'Fusion' },
    [294] = { bonus = 1, level = 1, name = 'Compression' },
    [295] = { bonus = 1, level = 1, name = 'Liquefaction' },
    [296] = { bonus = 1, level = 1, name = 'Induration' },
    [297] = { bonus = 1, level = 1, name = 'Reverberation' },
    [298] = { bonus = 1, level = 1, name = 'Transfixion' },
    [299] = { bonus = 1, level = 1, name = 'Scission' },
    [300] = { bonus = 1, level = 1, name = 'Detonation' },
    [301] = { bonus = 1, level = 1, name = 'Impaction' },

    -- Absorbed Skillchain messages (385-398; enemy heals, still grants WS points)
    [385] = { bonus = 4, level = 3, name = 'Light' },
    [386] = { bonus = 4, level = 3, name = 'Darkness' },
    [387] = { bonus = 2, level = 2, name = 'Gravitation' },
    [388] = { bonus = 2, level = 2, name = 'Fragmentation' },
    [389] = { bonus = 2, level = 2, name = 'Distortion' },
    [390] = { bonus = 2, level = 2, name = 'Fusion' },
    [391] = { bonus = 1, level = 1, name = 'Compression' },
    [392] = { bonus = 1, level = 1, name = 'Liquefaction' },
    [393] = { bonus = 1, level = 1, name = 'Induration' },
    [394] = { bonus = 1, level = 1, name = 'Reverberation' },
    [395] = { bonus = 1, level = 1, name = 'Transfixion' },
    [396] = { bonus = 1, level = 1, name = 'Scission' },
    [397] = { bonus = 1, level = 1, name = 'Detonation' },
    [398] = { bonus = 1, level = 1, name = 'Impaction' },

    -- Radiance & Umbra (damage 767-768, absorbed 769-770)
    [767] = { bonus = 4, level = 3, name = 'Radiance' },
    [768] = { bonus = 4, level = 3, name = 'Umbra' },
    [769] = { bonus = 4, level = 3, name = 'Radiance' },
    [770] = { bonus = 4, level = 3, name = 'Umbra' },
};

-- Valid Weapon Skill hit message IDs (filters out Steal 125/153, Mug 129/244, JA, and misses disguised as category 3)
local VALID_WS_MESSAGES = {
    [103] = true, -- Skill recovers HP
    [185] = true, -- Standard WS damage
    [186] = true, -- Skill gains effect (self)
    [187] = true, -- HP drained from target
    [189] = true, -- Skill no effect (still landed)
    [194] = true, -- Target gains status effect
    [224] = true, -- Skill recovers MP (Starlight / Moonlight)
    [225] = true, -- MP drained from target (Energy Steal / Energy Drain)
    [238] = true, -- Skill recovers HP AoE / absorbed
    [242] = true, -- Target is <status>
    [243] = true, -- Target receives <status>
};

-- Regular and critical melee hit messages (0x28 category 1)
local MELEE_HIT_MESSAGES = {
    [1]  = true, -- Standard melee hit
    [67] = true, -- Critical melee hit
};

-- /check message IDs (0x29)
local CHECK_MESSAGES = {
    [0xAA] = true,
    [0xAB] = true,
    [0xAC] = true,
    [0xAD] = true,
    [0xAE] = true,
    [0xAF] = true,
    [0xB0] = true,
    [0xB1] = true,
    [0xB2] = true,
};

-- Dynamis zone IDs where WS points do not accumulate
local DYNAMIS_ZONES = {
    [39]  = true, -- Dynamis - Valkurm
    [40]  = true, -- Dynamis - Buburimu
    [41]  = true, -- Dynamis - Qufim
    [42]  = true, -- Dynamis - Tavnazia
    [134] = true, -- Dynamis - Beaucedine
    [135] = true, -- Dynamis - Xarcabard
    [185] = true, -- Dynamis - San d'Oria
    [186] = true, -- Dynamis - Bastok
    [187] = true, -- Dynamis - Windurst
    [188] = true, -- Dynamis - Jeuno
    [294] = true, -- Dynamis - San d'Oria [D]
    [295] = true, -- Dynamis - Bastok [D]
    [296] = true, -- Dynamis - Windurst [D]
    [297] = true, -- Dynamis - Jeuno [D]
};

-- Non-melee action categories tracked against targets for Chaosbringer warnings
local NON_MELEE_CATEGORIES = {
    [2]  = true, -- Ranged finish
    [3]  = true, -- Weapon skill finish
    [4]  = true, -- Magic finish
    [5]  = true, -- Item finish
    [6]  = true, -- Job ability finish
    [14] = true, -- Dancer ability
    [15] = true, -- Rune Fencer ability
};

-- Supported Weapon Database (all 49 verified HorizonXI / FFXI item IDs)
local WEAPON_DB = {
    -- Dark Knight Unlock / Blade of Death
    [16607] = { name = 'Chaosbringer',       target = 100, mode = 'chaosbringer', slot = SLOT_MAIN },

    -- WSNM Trial Weapons (300 pts)
    [16735] = { name = 'Axe of Trials',      target = 300, mode = 'trial',        slot = SLOT_MAIN },
    [16793] = { name = 'Scythe of Trials',   target = 300, mode = 'trial',        slot = SLOT_MAIN },
    [16892] = { name = 'Spear of Trials',    target = 300, mode = 'trial',        slot = SLOT_MAIN },
    [16952] = { name = 'Sword of Trials',    target = 300, mode = 'trial',        slot = SLOT_MAIN },
    [17456] = { name = 'Club of Trials',     target = 300, mode = 'trial',        slot = SLOT_MAIN },
    [17507] = { name = 'Knuckles of Trials', target = 300, mode = 'trial',        slot = SLOT_MAIN },
    [17527] = { name = 'Pole of Trials',     target = 300, mode = 'trial',        slot = SLOT_MAIN },
    [17616] = { name = 'Dagger of Trials',   target = 300, mode = 'trial',        slot = SLOT_MAIN },
    [17654] = { name = 'Sapara of Trials',   target = 300, mode = 'trial',        slot = SLOT_MAIN },
    [17773] = { name = 'Kodachi of Trials',  target = 300, mode = 'trial',        slot = SLOT_MAIN },
    [17815] = { name = 'Tachi of Trials',    target = 300, mode = 'trial',        slot = SLOT_MAIN },
    [17933] = { name = 'Pick of Trials',     target = 300, mode = 'trial',        slot = SLOT_MAIN },
    [18144] = { name = 'Bow of Trials',      target = 300, mode = 'trial',        slot = SLOT_RANGED },
    [18146] = { name = 'Gun of Trials',      target = 300, mode = 'trial',        slot = SLOT_RANGED },

    -- KSNM Latent Weapons (500 pts)
    [17451] = { name = 'Morgenstern',        target = 500, mode = 'latent',       slot = SLOT_MAIN },
    [17509] = { name = 'Destroyers',         target = 500, mode = 'latent',       slot = SLOT_MAIN },
    [17589] = { name = 'Thyrsusstab',        target = 500, mode = 'latent',       slot = SLOT_MAIN },
    [17699] = { name = 'Dissector',          target = 500, mode = 'latent',       slot = SLOT_MAIN },
    [17793] = { name = 'Senjuinrikio',       target = 500, mode = 'latent',       slot = SLOT_MAIN },
    [17827] = { name = 'Michishiba',         target = 500, mode = 'latent',       slot = SLOT_MAIN },
    [17944] = { name = 'Retributor',         target = 500, mode = 'latent',       slot = SLOT_MAIN },
    [18005] = { name = 'Heart Snatcher',     target = 500, mode = 'latent',       slot = SLOT_MAIN },
    [18053] = { name = 'Gravedigger',        target = 500, mode = 'latent',       slot = SLOT_MAIN },
    [18097] = { name = 'Gondo-Shizunori',    target = 500, mode = 'latent',       slot = SLOT_MAIN },
    [18217] = { name = 'Rampager',           target = 500, mode = 'latent',       slot = SLOT_MAIN },
    [18378] = { name = 'Subduer',            target = 500, mode = 'latent',       slot = SLOT_MAIN },
    [17207] = { name = 'Expunger',           target = 500, mode = 'latent',       slot = SLOT_RANGED },
    [17275] = { name = 'Coffinmaker',        target = 500, mode = 'latent',       slot = SLOT_RANGED },

    -- ToAU / Nyzul Vigil Weapons (250-16,000 pts based on Nyzul floor progress)
    [17742] = { name = 'Vorpal Sword',       target = 250, mode = 'vigil',        slot = SLOT_MAIN },
    [17743] = { name = 'Wightslayer',        target = 250, mode = 'vigil',        slot = SLOT_MAIN },
    [17744] = { name = 'Brave Blade',        target = 250, mode = 'vigil',        slot = SLOT_MAIN },
    [17956] = { name = 'Double Axe',         target = 250, mode = 'vigil',        slot = SLOT_MAIN },
    [18003] = { name = 'Swordbreaker',       target = 250, mode = 'vigil',        slot = SLOT_MAIN },
    [18034] = { name = 'Dancing Dagger',     target = 250, mode = 'vigil',        slot = SLOT_MAIN },
    [18120] = { name = 'Radiant Lance',      target = 250, mode = 'vigil',        slot = SLOT_MAIN },
    [18426] = { name = 'Sasuke Katana',      target = 250, mode = 'vigil',        slot = SLOT_MAIN },
    [18443] = { name = 'Windslicer',         target = 250, mode = 'vigil',        slot = SLOT_MAIN },
    [18492] = { name = 'Sturdy Axe',         target = 250, mode = 'vigil',        slot = SLOT_MAIN },
    [18589] = { name = "Mage's Staff",       target = 250, mode = 'vigil',        slot = SLOT_MAIN },
    [18590] = { name = 'Scepter Staff',      target = 250, mode = 'vigil',        slot = SLOT_MAIN },
    [18592] = { name = 'Elder Staff',        target = 250, mode = 'vigil',        slot = SLOT_MAIN },
    [18719] = { name = 'Killer Bow',         target = 250, mode = 'vigil',        slot = SLOT_RANGED },
    [18720] = { name = 'Quicksilver',        target = 250, mode = 'vigil',        slot = SLOT_RANGED },
    [18753] = { name = 'Burning Fists',      target = 250, mode = 'vigil',        slot = SLOT_MAIN },
    [18754] = { name = 'Inferno Claws',      target = 250, mode = 'vigil',        slot = SLOT_MAIN },
    [18851] = { name = 'Werebuster',         target = 250, mode = 'vigil',        slot = SLOT_MAIN },
    [18944] = { name = 'Death Sickle',       target = 250, mode = 'vigil',        slot = SLOT_MAIN },
    [19102] = { name = 'Main Gauche',        target = 250, mode = 'vigil',        slot = SLOT_MAIN },
};

local MODE_STYLES = {
    chaosbringer = { label = 'Chaosbringer (DRK)', color = { 1.0, 0.35, 0.35, 1.0 } },
    trial        = { label = 'WS Unlock Trial',    color = { 0.45, 1.0, 0.55, 1.0 } },
    latent       = { label = 'KSNM Latent',        color = { 0.45, 0.80, 1.0, 1.0 } },
    vigil        = { label = 'Mythic Vigil',       color = { 0.80, 0.55, 1.0, 1.0 } },
    custom       = { label = 'Custom',             color = { 1.0, 0.82, 0.35, 1.0 } },
};

local COLOR_COMPLETE = { 0.25, 0.78, 0.38, 1.0 };
local COLOR_PAUSED   = { 1.0, 0.82, 0.25, 1.0 };
local COLOR_DIM      = { 0.7, 0.7, 0.7, 1.0 };

-------------------------------------------------------------------------------
-- Settings & Runtime State
-------------------------------------------------------------------------------

local default_settings = T{
    display = T{
        visible       = true,
        auto_hide     = false,
        x             = 100,
        y             = 100,
        has_saved_pos = false,
    },
    weapons             = T{},
    chaosbringer_target = 100,
    nyzul = T{
        floor  = 0,
        source = 'unset', -- 'unset' | 'nodisc' | 'key' | 'packet' | 'manual'
    },
    custom = T{
        enabled  = false,
        points   = 0,
        target   = 300,
        notified = false,
    },
    pause_in_dynamis = true,
    skip_too_weak    = true,
    verbose          = true,
    migrated_v2      = false,
};

local state = {
    is_open          = T{ true },
    main_id          = 0,
    ranged_id        = 0,
    active_slot      = nil,
    last_actions     = T{},
    too_weak_mobs    = T{},
    dynamis_warned   = false,
    pos_dirty        = false,
    pos_last_change  = 0,
    nyzul_last_check = 0,
    nyzul_tip_shown  = false,
};

local s = nil;
local check_completion;
local refresh_nyzul_from_key_items;

-------------------------------------------------------------------------------
-- Chat Helpers
-------------------------------------------------------------------------------

local function print_msg(text)
    print(chat.header(addon.name):append(chat.message(text)));
end

local function print_success(text)
    print(chat.header(addon.name):append(chat.success(text)));
end

local function print_warn(text)
    print(chat.header(addon.name):append(chat.warning(text)));
end

local function print_error(text)
    print(chat.header(addon.name):append(chat.error(text)));
end

-------------------------------------------------------------------------------
-- Nyzul Isle Floor Progress Helpers (Pre-July 2014 / 75-Era Formula)
-------------------------------------------------------------------------------

local NYZUL_VALID_SOURCES = {
    unset  = true,
    nodisc = true,
    key    = true,
    packet = true,
    manual = true,
};

local function calculate_nyzul_points(floor)
    local f = math.max(0, math.min(100, math.floor(floor or 0)));
    if (f >= 100) then
        return 250;
    elseif (f >= 80) then
        return 500 + 20 * (99 - f);
    elseif (f >= 60) then
        return 1000 + 40 * (79 - f);
    elseif (f >= 40) then
        return 2000 + 80 * (59 - f);
    elseif (f >= 20) then
        return 4000 + 160 * (39 - f);
    elseif (f > 0) then
        return 8000 + 320 * (19 - f);
    else
        return 16000;
    end
end

-- Inverts Rune_of_Transfer_Start's 0x034 num[7] bitmask:
--   0xFFFFFFFC - bit.bxor(bit.lshift(2, floorGroup + 1) - 1, 3)
local function decode_nyzul_transfer_mask(mask)
    local signed_mask = bit.tobit(mask);
    for group = 0, 20 do
        if (signed_mask == bit.lshift(-1, group + 2)) then
            return group * 5;
        end
    end
    return nil;
end

local function get_vigil_target()
    return calculate_nyzul_points(s.nyzul.floor);
end

local function get_nyzul_source_label()
    local src = s.nyzul.source;
    if (src == 'key') then
        return 'Runic Key';
    elseif (src == 'packet') then
        return 'Auto';
    elseif (src == 'manual') then
        return 'Manual';
    elseif (src == 'nodisc') then
        return 'No Disc';
    else
        return 'Unset';
    end
end

-------------------------------------------------------------------------------
-- Settings Management & Legacy Migration
-------------------------------------------------------------------------------

local function ensure_weapon_entry(item_id)
    local info = WEAPON_DB[item_id];
    if (not info) then
        return nil;
    end

    if (s.weapons[item_id] == nil) then
        local default_target;
        if (item_id == CHAOSBRINGER_ID) then
            default_target = s.chaosbringer_target or 100;
        elseif (info.mode == 'vigil') then
            default_target = get_vigil_target();
        else
            default_target = info.target;
        end
        s.weapons[item_id] = T{
            points   = 0,
            target   = default_target,
            notified = false,
        };
    elseif (info.mode == 'vigil' and not s.weapons[item_id].custom_target) then
        local vigil_target = get_vigil_target();
        if (s.weapons[item_id].target ~= vigil_target) then
            s.weapons[item_id].target   = vigil_target;
            s.weapons[item_id].notified = (s.weapons[item_id].points >= vigil_target);
        end
    end

    return s.weapons[item_id];
end

local function reset_runtime_state()
    state.main_id          = 0;
    state.ranged_id        = 0;
    state.active_slot      = nil;
    state.last_actions     = T{};
    state.too_weak_mobs    = T{};
    state.dynamis_warned   = false;
    state.pos_dirty        = false;
    state.pos_last_change  = 0;
    state.nyzul_last_check = 0;
    state.nyzul_tip_shown  = false;
end

local function migrate_legacy_settings()
    if (s.migrated_v2) then
        return;
    end

    local has_legacy = (s.points ~= nil) or (s.target ~= nil) or (s.drk_mode ~= nil);
    local changed = false;

    if (type(s.points) == 'number' and s.points > 0) then
        local legacy_points = math.max(0, math.floor(s.points));
        local legacy_target = (type(s.target) == 'number' and s.target > 0) and math.floor(s.target) or 300;

        if (s.drk_mode == true) then
            local cb_target = (legacy_target == 200) and 200 or 100;
            s.chaosbringer_target = cb_target;
            s.weapons[CHAOSBRINGER_ID] = T{
                points   = legacy_points,
                target   = cb_target,
                notified = (legacy_points >= cb_target),
            };
            print_msg(string.format('Migrated legacy DRK progress (%d / %d) to Chaosbringer.', legacy_points, cb_target));
        else
            s.custom.points   = legacy_points;
            s.custom.target   = legacy_target;
            s.custom.notified = (legacy_points >= legacy_target);
            print_msg(string.format('Preserved legacy v1.0 progress (%d / %d) in custom slot. Use /wspt custom on or /wspt set %d to apply it.', legacy_points, legacy_target, legacy_points));
        end
        changed = true;
    end

    if (has_legacy) then
        s.points   = nil;
        s.target   = nil;
        s.drk_mode = nil;
        changed    = true;
    end

    s.migrated_v2 = true;
    if (changed) then
        settings.save();
    end
end

local function sync_settings(new_settings)
    if (new_settings ~= nil) then
        s = new_settings;
    end

    migrate_legacy_settings();

    -- Normalize nyzul config defensively for older settings files
    if (type(s.nyzul) ~= 'table') then
        s.nyzul = T{ floor = 0, source = 'unset' };
    end
    local nf = tonumber(s.nyzul.floor);
    s.nyzul.floor = (nf ~= nil) and math.max(0, math.min(100, math.floor(nf))) or 0;
    if (not NYZUL_VALID_SOURCES[s.nyzul.source]) then
        s.nyzul.source = 'unset';
    end

    -- Keep persisted visibility as a boolean for v1.0 compatibility
    if (type(s.display.visible) ~= 'boolean') then
        s.display.visible = true;
    end
    state.is_open[1] = s.display.visible;

    reset_runtime_state();
end

s = settings.load(default_settings);
sync_settings(s);

settings.register('settings', 'wstracker_settings_update', function (new_settings)
    sync_settings(new_settings);
end);

-------------------------------------------------------------------------------
-- Safe Memory Helpers & Equipment Detection
-------------------------------------------------------------------------------

local function get_party()
    if (not AshitaCore) then
        return nil;
    end
    local mm = AshitaCore:GetMemoryManager();
    return mm and mm:GetParty() or nil;
end

local function get_player()
    if (not AshitaCore) then
        return nil;
    end
    local mm = AshitaCore:GetMemoryManager();
    return mm and mm:GetPlayer() or nil;
end

local function has_key_item(ki_id)
    local player = get_player();
    if (player == nil or player.HasKeyItem == nil) then
        return nil;
    end
    return player:HasKeyItem(ki_id) == true;
end

local function get_player_server_id()
    local party = get_party();
    if (not party or party:GetMemberIsActive(0) == 0) then
        return 0;
    end
    return party:GetMemberServerId(0) or 0;
end

local function get_zone_id()
    local party = get_party();
    if (not party or party:GetMemberIsActive(0) == 0) then
        return 0;
    end
    return party:GetMemberZone(0) or 0;
end

local function is_in_dynamis()
    return DYNAMIS_ZONES[get_zone_id()] == true;
end

local function get_equipped_item_id(slot)
    if (not AshitaCore) then
        return 0;
    end
    local mm = AshitaCore:GetMemoryManager();
    local inv = mm and mm:GetInventory() or nil;
    if (not inv) then
        return 0;
    end

    local equipment = inv:GetEquippedItem(slot);
    if (equipment == nil or equipment.Index == 0) then
        return 0;
    end

    local container = bit.band(bit.rshift(equipment.Index, 8), 0xFF);
    local index     = bit.band(equipment.Index, 0xFF);
    local item      = inv:GetContainerItem(container, index);
    if (item == nil or item.Id == 0 or item.Count == 0) then
        return 0;
    end

    return item.Id or 0;
end

local function announce_equipped(item_id)
    local info = WEAPON_DB[item_id];
    if (not info) then
        return;
    end
    if (info.mode == 'vigil') then
        refresh_nyzul_from_key_items(false);
    end
    local entry = ensure_weapon_entry(item_id);
    local mode_label = MODE_STYLES[info.mode].label;
    if (info.mode == 'vigil') then
        print_success(string.format('Equipped %s [%s]: %d / %d (Nyzul Floor %d - %s)', info.name, mode_label, entry.points, entry.target, s.nyzul.floor, get_nyzul_source_label()));
        if (s.nyzul.source == 'unset' and not state.nyzul_tip_shown) then
            print_msg('Runic Disc floor not yet detected. Use /wspt nyzul <0-100> or visit the Nyzul Rune of Transfer to auto-detect.');
            state.nyzul_tip_shown = true;
        end
    else
        print_success(string.format('Equipped %s [%s]: %d / %d', info.name, mode_label, entry.points, entry.target));
    end
end

local function refresh_equipped_weapons(announce)
    local new_main   = get_equipped_item_id(SLOT_MAIN);
    local new_ranged = get_equipped_item_id(SLOT_RANGED);

    local main_changed   = (new_main ~= state.main_id);
    local ranged_changed = (new_ranged ~= state.ranged_id);

    if (not main_changed and not ranged_changed) then
        return;
    end

    state.main_id   = new_main;
    state.ranged_id = new_ranged;

    local main_tracked   = (WEAPON_DB[new_main] ~= nil and WEAPON_DB[new_main].slot == SLOT_MAIN);
    local ranged_tracked = (WEAPON_DB[new_ranged] ~= nil and WEAPON_DB[new_ranged].slot == SLOT_RANGED);

    if ((main_changed and main_tracked and WEAPON_DB[new_main].mode == 'vigil') or
        (ranged_changed and ranged_tracked and WEAPON_DB[new_ranged].mode == 'vigil')) then
        refresh_nyzul_from_key_items(false);
    end

    if (main_changed and main_tracked) then
        state.active_slot = SLOT_MAIN;
        if (announce) then
            announce_equipped(new_main);
        end
    elseif (ranged_changed and ranged_tracked) then
        state.active_slot = SLOT_RANGED;
        if (announce) then
            announce_equipped(new_ranged);
        end
    else
        if (state.active_slot == SLOT_MAIN and not main_tracked) then
            state.active_slot = ranged_tracked and SLOT_RANGED or nil;
        elseif (state.active_slot == SLOT_RANGED and not ranged_tracked) then
            state.active_slot = main_tracked and SLOT_MAIN or nil;
        elseif (state.active_slot == nil) then
            if (main_tracked) then
                state.active_slot = SLOT_MAIN;
            elseif (ranged_tracked) then
                state.active_slot = SLOT_RANGED;
            end
        end
    end
end

local function get_active_target()
    if (state.active_slot == SLOT_MAIN) then
        local info = WEAPON_DB[state.main_id];
        if (info and info.slot == SLOT_MAIN) then
            return ensure_weapon_entry(state.main_id), info, state.main_id;
        end
    elseif (state.active_slot == SLOT_RANGED) then
        local info = WEAPON_DB[state.ranged_id];
        if (info and info.slot == SLOT_RANGED) then
            return ensure_weapon_entry(state.ranged_id), info, state.ranged_id;
        end
    end

    -- Fallback check if active_slot is stale
    local main_info = WEAPON_DB[state.main_id];
    if (main_info and main_info.slot == SLOT_MAIN) then
        state.active_slot = SLOT_MAIN;
        return ensure_weapon_entry(state.main_id), main_info, state.main_id;
    end
    local ranged_info = WEAPON_DB[state.ranged_id];
    if (ranged_info and ranged_info.slot == SLOT_RANGED) then
        state.active_slot = SLOT_RANGED;
        return ensure_weapon_entry(state.ranged_id), ranged_info, state.ranged_id;
    end

    if (s.custom.enabled) then
        return s.custom, { name = 'Custom Trial', target = s.custom.target, mode = 'custom' }, nil;
    end

    return nil, nil, nil;
end

-------------------------------------------------------------------------------
-- Action Packet Parser (0x028 — exact bit layout from XiPackets / 0x028_battle2)
-------------------------------------------------------------------------------

local function parse_action_packet(e)
    local bit_data   = e.data_raw;
    local bit_offset = 40;
    local max_bits   = e.size * 8;

    local function read_bits(length)
        if (bit_offset + length > max_bits) then
            return 0;
        end
        local value = ashita.bits.unpack_be(bit_data, 0, bit_offset, length);
        bit_offset  = bit_offset + length;
        return value;
    end

    local packet = {
        actor_id     = read_bits(32),
        target_count = read_bits(6),
        targets      = {},
    };
    bit_offset = bit_offset + 4; -- res_sum (always 0)
    packet.category  = read_bits(4);
    packet.action_id = read_bits(32);
    packet.recast    = read_bits(32);

    for i = 1, packet.target_count do
        if (bit_offset + 36 > max_bits) then
            break;
        end
        local target = {
            id           = read_bits(32),
            action_count = read_bits(4),
            actions      = {},
        };

        for j = 1, target.action_count do
            if (bit_offset + 87 > max_bits) then
                break;
            end
            local action = {
                resolution     = read_bits(3),
                kind           = read_bits(2),
                animation      = read_bits(12),
                info           = read_bits(5),
                hit_distortion = read_bits(2),
                knockback      = read_bits(3),
                param          = read_bits(17),
                message        = read_bits(10),
                modifier       = read_bits(31),
                add_effect     = nil,
                spikes         = nil,
            };

            if (read_bits(1) == 1) then
                if (bit_offset + 37 > max_bits) then
                    break;
                end
                action.add_effect = {
                    effect  = read_bits(6),
                    info    = read_bits(4),
                    param   = read_bits(17),
                    message = read_bits(10),
                };
            end

            if (read_bits(1) == 1) then
                if (bit_offset + 34 > max_bits) then
                    break;
                end
                action.spikes = {
                    effect  = read_bits(6),
                    info    = read_bits(4),
                    param   = read_bits(14),
                    message = read_bits(10),
                };
            end

            target.actions[j] = action;
        end

        packet.targets[i] = target;
    end

    return packet;
end

-------------------------------------------------------------------------------
-- Progress Updates & Notifications
-------------------------------------------------------------------------------

check_completion = function(entry, info, item_id)
    if (entry.points < entry.target or entry.notified) then
        return;
    end

    entry.notified = true;
    if (item_id == CHAOSBRINGER_ID) then
        if (entry.target <= 100) then
            print_success('Chaosbringer complete (100 / 100)! Zone into Beadeaux to unlock DRK. For Blade of Death (200), use: /wspt drk 200');
        else
            print_success(string.format('Chaosbringer complete (%d / %d)! Trade Chaosbringer at Gusgen Mines (???).', entry.points, entry.target));
        end
    else
        print_success(string.format('%s COMPLETE! (%d / %d)', info.name, entry.points, entry.target));
    end
end

local function apply_nyzul_target_to_vigil_weapons(clear_custom)
    local new_target = get_vigil_target();
    for id, entry in pairs(s.weapons) do
        local info = WEAPON_DB[id];
        if (info and info.mode == 'vigil') then
            if (clear_custom) then
                entry.custom_target = nil;
            end
            if (not entry.custom_target) then
                entry.target = new_target;
                if (entry.points >= entry.target) then
                    if ((id == state.main_id or id == state.ranged_id) and not entry.notified) then
                        check_completion(entry, info, id);
                    else
                        entry.notified = true;
                    end
                else
                    entry.notified = false;
                end
            end
        end
    end
end

refresh_nyzul_from_key_items = function(announce)
    if (s.nyzul.source == 'manual' or get_player_server_id() == 0) then
        return;
    end

    local has_key  = has_key_item(KI_RUNIC_KEY);
    local has_disc = has_key_item(KI_RUNIC_DISC);
    if (has_key == nil or has_disc == nil) then
        return;
    end

    if (has_key) then
        if (s.nyzul.floor ~= 100 or s.nyzul.source ~= 'key') then
            s.nyzul.floor  = 100;
            s.nyzul.source = 'key';
            apply_nyzul_target_to_vigil_weapons(false);
            settings.save();
            if (announce) then
                print_success('Detected Runic Key (Floor 100): Vigil weapon requirement set to 250 WS points.');
            end
        end
    elseif (has_disc) then
        if (s.nyzul.source == 'nodisc') then
            s.nyzul.source = 'unset';
            settings.save();
        end
    else
        -- Never downgrade 'key' or 'packet' during brief zone-in before 0x055 finishes loading
        if (s.nyzul.source == 'unset') then
            s.nyzul.floor  = 0;
            s.nyzul.source = 'nodisc';
            apply_nyzul_target_to_vigil_weapons(false);
            settings.save();
        end
    end
end

local function set_nyzul_floor_manual(floor, announce)
    local f = math.max(0, math.min(100, math.floor(floor or 0)));
    s.nyzul.floor  = f;
    s.nyzul.source = 'manual';
    apply_nyzul_target_to_vigil_weapons(true);
    settings.save();
    if (announce) then
        print_msg(string.format('Nyzul Isle floor set to %d -> Vigil weapon requirement: %d WS points.', f, calculate_nyzul_points(f)));
    end
end

local function award_ws_points(entry, info, item_id, target_id, first_action)
    if (s.pause_in_dynamis and is_in_dynamis()) then
        if (not state.dynamis_warned) then
            print_warn('Dynamis detected: WS point tracking is paused (Dynamis does not grant WS points). Toggle with /wspt dynamis.');
            state.dynamis_warned = true;
        end
        return;
    end

    if (s.skip_too_weak and state.too_weak_mobs[target_id]) then
        if (s.verbose) then
            print_warn('Skipped: target was checked as Too Weak (no WS points awarded). Toggle with /wspt tooweak.');
        end
        return;
    end

    local sc_info = first_action.add_effect and SC_BONUS_MAP[first_action.add_effect.message] or nil;
    local bonus   = sc_info and sc_info.bonus or 0;
    local earned  = 1 + bonus;

    entry.points = entry.points + earned;

    if (s.verbose) then
        if (sc_info) then
            print_success(string.format('%s: %s (Lv.%d) +%d (+%d SC bonus) -> %d / %d', info.name, sc_info.name, sc_info.level, earned, bonus, entry.points, entry.target));
        else
            print_msg(string.format('%s: WS Hit +1 -> %d / %d', info.name, entry.points, entry.target));
        end
    end

    check_completion(entry, info, item_id);
    settings.save();
end

local function record_chaosbringer_action(action)
    local now = os.clock();
    if (action.category == 1) then
        for _, target in ipairs(action.targets) do
            local landed = false;
            for _, act in ipairs(target.actions) do
                if (act.resolution ~= RESOLUTION_MISS and act.resolution ~= RESOLUTION_PARRY and MELEE_HIT_MESSAGES[act.message]) then
                    landed = true;
                    break;
                end
            end
            state.last_actions[target.id] = {
                category = 1,
                landed   = landed,
                time     = now,
            };
        end
    elseif (NON_MELEE_CATEGORIES[action.category]) then
        for _, target in ipairs(action.targets) do
            state.last_actions[target.id] = {
                category = action.category,
                landed   = true,
                time     = now,
            };
        end
    end
end

local function handle_weaponskill(action)
    local first_target = action.targets[1];
    local first_action = first_target and first_target.actions[1] or nil;
    if (not first_action) then
        return;
    end

    local ws_id = bit.band(action.action_id, 0xFFFF);
    if (ws_id < 1 or ws_id > 255) then
        return;
    end

    -- Filter misses (resolution == 1) and parries (resolution == 3)
    if (first_action.resolution == RESOLUTION_MISS or first_action.resolution == RESOLUTION_PARRY) then
        return;
    end

    -- Filter non-WS actions (e.g., Steal/Mug/JA) disguised as category 3
    if (not VALID_WS_MESSAGES[first_action.message]) then
        return;
    end

    local is_ranged_ws = (ws_id >= RANGED_WS_MIN and ws_id <= RANGED_WS_MAX);
    local ws_slot      = is_ranged_ws and SLOT_RANGED or SLOT_MAIN;
    local equipped_id  = is_ranged_ws and state.ranged_id or state.main_id;
    local info         = WEAPON_DB[equipped_id];

    if (info and info.slot == ws_slot) then
        if (info.mode == 'chaosbringer') then
            return; -- Weapon skill hits/kills do not count toward Chaosbringer
        end
        state.active_slot = ws_slot;
        local entry = ensure_weapon_entry(equipped_id);
        award_ws_points(entry, info, equipped_id, first_target.id, first_action);
    elseif (s.custom.enabled) then
        local custom_info = { name = 'Custom Trial', target = s.custom.target, mode = 'custom' };
        award_ws_points(s.custom, custom_info, nil, first_target.id, first_action);
    end
end

-------------------------------------------------------------------------------
-- Events
-------------------------------------------------------------------------------

ashita.events.register('load', 'wstracker_load_cb', function ()
    refresh_nyzul_from_key_items(false);
    refresh_equipped_weapons(false);
end);

ashita.events.register('unload', 'wstracker_unload_cb', function ()
    settings.save();
end);

ashita.events.register('packet_in', 'wstracker_packet_cb', function (e)
    if (e.id == 0x00A or e.id == 0x00B) then
        state.last_actions   = T{};
        state.too_weak_mobs  = T{};
        state.dynamis_warned = false;
        return;
    end

    if (e.id == 0x055) then
        state.nyzul_last_check = 0;
        return;
    end

    if (e.id == 0x034) then
        if (e.size < 0x2E or e.data == nil or #e.data < 0x2E) then
            return;
        end

        -- Verified against GP_SERV_COMMAND_EVENTNUM (0x034_eventnum.cpp):
        --   0x2A EventNum = Zone ID, 0x2C EventPara = Event ID
        local event_zone = struct.unpack('H', e.data, 0x2A + 1);
        local event_id   = struct.unpack('H', e.data, 0x2C + 1);
        local param0     = struct.unpack('L', e.data, 0x08 + 1);
        local floor_mask = struct.unpack('L', e.data, 0x24 + 1);

        if (event_zone == ZONE_NYZUL_ISLE and event_id == EVENT_NYZUL_TRANSFER and param0 == KI_RUNIC_DISC) then
            local detected_floor = decode_nyzul_transfer_mask(floor_mask);
            if (detected_floor ~= nil and s.nyzul.source ~= 'manual' and has_key_item(KI_RUNIC_KEY) ~= true) then
                if (s.nyzul.floor ~= detected_floor or s.nyzul.source ~= 'packet') then
                    s.nyzul.floor  = detected_floor;
                    s.nyzul.source = 'packet';
                    apply_nyzul_target_to_vigil_weapons(false);
                    settings.save();
                    print_success(string.format('Detected Nyzul Isle Floor %d from Rune of Transfer (Vigil WS requirement: %d pts).', detected_floor, calculate_nyzul_points(detected_floor)));
                end
            end
        end
        return;
    end

    if (e.id == 0x02A) then
        if (e.size < 0x1C or e.data == nil or #e.data < 0x1C or get_zone_id() ~= ZONE_NYZUL_ISLE) then
            return;
        end

        -- Verified against GP_SERV_COMMAND_TALKNUMWORK (0x02a_talknumwork.cpp) & Rune_of_Transfer FLOOR_RECORD
        local unique_no = struct.unpack('L', e.data, 0x04 + 1);
        local param0    = struct.unpack('L', e.data, 0x08 + 1);
        local param1    = struct.unpack('L', e.data, 0x0C + 1);
        local param2    = struct.unpack('L', e.data, 0x10 + 1);
        local param3    = struct.unpack('L', e.data, 0x14 + 1);
        local my_id     = get_player_server_id();

        if (my_id ~= 0 and unique_no == my_id and param0 == KI_RUNIC_DISC and param1 >= 1 and param1 <= 100 and param2 == 0 and param3 == 0) then
            if (has_key_item(KI_RUNIC_KEY) ~= true and (s.nyzul.source ~= 'manual' or param1 > s.nyzul.floor)) then
                if (s.nyzul.floor ~= param1 or s.nyzul.source ~= 'packet') then
                    s.nyzul.floor  = param1;
                    s.nyzul.source = 'packet';
                    apply_nyzul_target_to_vigil_weapons(false);
                    settings.save();
                    print_success(string.format('Recorded Nyzul Isle Floor %d (Vigil WS requirement: %d pts).', param1, calculate_nyzul_points(param1)));
                end
            end
        end
        return;
    end

    if (e.id == 0x028) then
        if (e.size < 19) then
            return;
        end

        local my_id = get_player_server_id();
        if (my_id == 0) then
            return;
        end

        -- Fast-path filter before parsing the entire action packet
        local actor_id = ashita.bits.unpack_be(e.data_raw, 0, 40, 32);
        if (actor_id ~= my_id) then
            return;
        end

        local category = ashita.bits.unpack_be(e.data_raw, 0, 82, 4);
        refresh_equipped_weapons(false);

        local has_chaosbringer = (state.main_id == CHAOSBRINGER_ID);
        if (category ~= 3 and not (has_chaosbringer and (category == 1 or NON_MELEE_CATEGORIES[category]))) then
            return;
        end

        local action = parse_action_packet(e);
        if (has_chaosbringer) then
            record_chaosbringer_action(action);
        end
        if (category == 3) then
            handle_weaponskill(action);
        end
        return;
    end

    if (e.id == 0x029) then
        if (e.size < 0x1A or e.data == nil or #e.data < 0x1A) then
            return;
        end

        local actor_id  = struct.unpack('L', e.data, 0x04 + 1);
        local target_id = struct.unpack('L', e.data, 0x08 + 1);
        local p2        = struct.unpack('L', e.data, 0x10 + 1);
        local message   = struct.unpack('H', e.data, 0x18 + 1);

        if (CHECK_MESSAGES[message] and target_id ~= 0) then
            state.too_weak_mobs[target_id] = (p2 == CHECK_TOO_WEAK) or nil;
            return;
        end

        if (message == MSG_DEFEATS_TARGET) then
            state.too_weak_mobs[target_id] = nil;
            local last = state.last_actions[target_id];
            state.last_actions[target_id] = nil;

            local my_id = get_player_server_id();
            if (my_id ~= 0 and actor_id == my_id) then
                refresh_equipped_weapons(false);
                if (state.main_id == CHAOSBRINGER_ID) then
                    if (last and last.category == 1 and last.landed and (os.clock() - last.time) <= MELEE_KILL_WINDOW_S) then
                        local entry = ensure_weapon_entry(CHAOSBRINGER_ID);
                        local info  = WEAPON_DB[CHAOSBRINGER_ID];
                        entry.points = entry.points + 1;
                        if (s.verbose) then
                            print_msg(string.format('Chaosbringer: Melee Kill +1 -> %d / %d', entry.points, entry.target));
                        end
                        check_completion(entry, info, CHAOSBRINGER_ID);
                        settings.save();
                    elseif (last and last.category ~= 1) then
                        print_warn('Chaosbringer: Non-melee killing blow (WS/JA/Magic) does NOT count.');
                    end
                end
            end
        end
    end
end);

-------------------------------------------------------------------------------
-- ImGui Overlay
-------------------------------------------------------------------------------

local function render_tracker_block(key, entry, info, item_id)
    local style     = MODE_STYLES[info.mode] or MODE_STYLES.custom;
    local target    = math.max(0, entry.target or 0);
    local points    = math.max(0, entry.points or 0);
    local fraction  = (target > 0) and math.min(1.0, math.max(0.0, points / target)) or 0.0;
    local complete  = (target > 0 and points >= target);
    local remaining = math.max(0, target - points);

    imgui.Text(info.name);
    imgui.SameLine();
    imgui.TextColored(style.color, string.format('[%s]', style.label));

    local overlay = string.format('%d / %d (%.1f%%)', points, target, fraction * 100);
    if (complete) then
        imgui.PushStyleColor(ImGuiCol_PlotHistogram, COLOR_COMPLETE);
        imgui.ProgressBar(fraction, { 230, 16 }, overlay);
        imgui.PopStyleColor(1);
        imgui.TextColored(COLOR_COMPLETE, 'COMPLETE!');
    else
        imgui.ProgressBar(fraction, { 230, 16 }, overlay);
        imgui.TextColored(COLOR_DIM, string.format('%d remaining', remaining));
    end

    if (imgui.SmallButton(string.format('-1##dec_%s', key))) then
        entry.points   = math.max(0, entry.points - 1);
        entry.notified = (entry.target > 0 and entry.points >= entry.target);
        settings.save();
    end
    imgui.SameLine();
    if (imgui.SmallButton(string.format('+1##inc_%s', key))) then
        entry.points = entry.points + 1;
        check_completion(entry, info, item_id);
        settings.save();
    end
    imgui.SameLine();
    if (imgui.SmallButton(string.format('Reset##rst_%s', key))) then
        entry.points   = 0;
        entry.notified = false;
        settings.save();
        print_msg(string.format('Reset %s progress to 0 / %d.', info.name, entry.target));
    end

    if (item_id == CHAOSBRINGER_ID) then
        local next_target = (entry.target <= 100) and 200 or 100;
        imgui.SameLine();
        if (imgui.SmallButton(string.format('%d##drk_%s', next_target, key))) then
            entry.target          = next_target;
            s.chaosbringer_target = next_target;
            entry.notified        = (entry.points >= entry.target);
            settings.save();
            print_msg(string.format('Chaosbringer target set to %d kills.', next_target));
        end
        if (imgui.IsItemHovered()) then
            imgui.SetTooltip(next_target == 200 and 'Switch to Blade of Death (200 kills)' or 'Switch to Blade of Darkness (100 kills)');
        end
    end

    if (info.mode == 'vigil') then
        local floor_color = COLOR_DIM;
        if (s.nyzul.source == 'unset') then
            floor_color = COLOR_PAUSED;
        elseif (s.nyzul.floor >= 100) then
            floor_color = COLOR_COMPLETE;
        end
        imgui.TextColored(floor_color, string.format('Nyzul Floor: %d (%s)%s', s.nyzul.floor, get_nyzul_source_label(), entry.custom_target and ' [Custom]' or ''));

        if (imgui.SmallButton(string.format('-5##nyz_dec_%s', key))) then
            local next_floor = math.max(0, math.floor((s.nyzul.floor - 1) / 5) * 5);
            set_nyzul_floor_manual(next_floor, true);
        end
        if (imgui.IsItemHovered()) then
            imgui.SetTooltip('Decrease Nyzul Isle floor progress (-5)');
        end
        imgui.SameLine();
        if (imgui.SmallButton(string.format('+5##nyz_inc_%s', key))) then
            local next_floor = math.min(100, (math.floor(s.nyzul.floor / 5) + 1) * 5);
            set_nyzul_floor_manual(next_floor, true);
        end
        if (imgui.IsItemHovered()) then
            imgui.SetTooltip('Increase Nyzul Isle floor progress (+5)');
        end
        if (s.nyzul.source == 'manual' or entry.custom_target) then
            imgui.SameLine();
            if (imgui.SmallButton(string.format('Auto##nyz_auto_%s', key))) then
                s.nyzul.source = 'unset';
                s.nyzul.floor  = 0;
                refresh_nyzul_from_key_items(false);
                apply_nyzul_target_to_vigil_weapons(true);
                settings.save();
                print_msg(string.format('Nyzul Isle auto-detection enabled: Floor %d (%s) -> %d WS points.', s.nyzul.floor, get_nyzul_source_label(), get_vigil_target()));
            end
            if (imgui.IsItemHovered()) then
                imgui.SetTooltip('Re-enable automatic Nyzul detection (Runic Key & Rune of Transfer)');
            end
        end
    end
end

ashita.events.register('d3d_present', 'wstracker_present_cb', function ()
    if (not state.is_open[1]) then
        return;
    end

    local party = get_party();
    if (not party or party:GetMemberIsActive(0) == 0 or (party:GetMemberServerId(0) or 0) == 0) then
        return;
    end

    local player = GetPlayerEntity();
    if (player == nil or player.Status == ENTITY_STATUS_EVENT) then
        return;
    end

    local now = os.clock();
    if ((now - state.nyzul_last_check) >= NYZUL_KI_POLL_S) then
        state.nyzul_last_check = now;
        refresh_nyzul_from_key_items(true);
    end

    refresh_equipped_weapons(true);

    local items = {};
    local main_info = WEAPON_DB[state.main_id];
    if (main_info and main_info.slot == SLOT_MAIN) then
        items[#items + 1] = { key = 'main', entry = ensure_weapon_entry(state.main_id), info = main_info, item_id = state.main_id };
    end
    local ranged_info = WEAPON_DB[state.ranged_id];
    if (ranged_info and ranged_info.slot == SLOT_RANGED) then
        items[#items + 1] = { key = 'ranged', entry = ensure_weapon_entry(state.ranged_id), info = ranged_info, item_id = state.ranged_id };
    end
    if (#items == 0 and s.custom.enabled) then
        items[#items + 1] = { key = 'custom', entry = s.custom, info = { name = 'Custom Trial', target = s.custom.target, mode = 'custom' }, item_id = nil };
    end

    if (#items == 0 and s.display.auto_hide) then
        return;
    end

    if (s.display.has_saved_pos) then
        imgui.SetNextWindowPos({ s.display.x, s.display.y }, ImGuiCond_FirstUseEver);
    end
    imgui.SetNextWindowSize({ 250, 0 }, ImGuiCond_FirstUseEver);

    local expanded = imgui.Begin('WSTracker###wstracker_main', state.is_open, ImGuiWindowFlags_AlwaysAutoResize);
    if (expanded) then
        local wx, wy = imgui.GetWindowPos();
        if (wx ~= nil and wy ~= nil and (wx ~= s.display.x or wy ~= s.display.y)) then
            s.display.x             = wx;
            s.display.y             = wy;
            s.display.has_saved_pos = true;
            state.pos_dirty         = true;
            state.pos_last_change   = os.clock();
        elseif (state.pos_dirty and (os.clock() - state.pos_last_change) > 0.5) then
            state.pos_dirty = false;
            settings.save();
        end

        local tracking_ws = false;
        for _, item in ipairs(items) do
            if (item.info.mode ~= 'chaosbringer') then
                tracking_ws = true;
                break;
            end
        end

        if (tracking_ws and s.pause_in_dynamis and is_in_dynamis()) then
            imgui.TextColored(COLOR_PAUSED, '[PAUSED: Dynamis]');
        end

        if (#items == 0) then
            imgui.TextColored(COLOR_DIM, 'No trial/latent weapon equipped.');
            if (imgui.SmallButton('Enable Custom')) then
                s.custom.enabled = true;
                settings.save();
                print_msg(string.format('Custom tracking enabled (%d / %d).', s.custom.points, s.custom.target));
            end
        else
            for i, item in ipairs(items) do
                if (i > 1) then
                    imgui.Separator();
                end
                render_tracker_block(item.key, item.entry, item.info, item.item_id);
            end
        end
    end
    -- Always call End() unconditionally after Begin()
    imgui.End();

    if (not state.is_open[1] and s.display.visible) then
        s.display.visible = false;
        settings.save();
        print_msg('Window hidden. Type /wspt show to reopen.');
    end
end);

-------------------------------------------------------------------------------
-- Commands (/wspt, /wstracker)
-------------------------------------------------------------------------------

local function print_help()
    print_msg('Commands (/wspt or /wstracker):');
    print_msg('  show | hide | toggle     - Show/hide the overlay window.');
    print_msg('  autohide                 - Toggle auto-hiding when no tracked weapon is equipped.');
    print_msg('  reset                    - Reset active weapon (or custom) progress to 0.');
    print_msg('  set <n>                  - Set active progress to <n>.');
    print_msg('  add <n>                  - Add/subtract signed integer <n> to active progress.');
    print_msg('  target <n>               - Set active target goal to <n>.');
    print_msg('  custom [on|off|<target>] - Toggle/configure custom tracking mode.');
    print_msg('  drk [100|200]            - Set/toggle Chaosbringer goal (100 = DRK, 200 = Blade of Death).');
    print_msg('  nyzul [0-100|auto]       - View/set Nyzul floor for Vigil weapons (alias: floor).');
    print_msg('  dynamis                  - Toggle pausing WS points in Dynamis.');
    print_msg('  tooweak                  - Toggle skipping mobs checked as Too Weak.');
    print_msg('  verbose                  - Toggle per-hit chat messages.');
    print_msg('  list                     - List saved progress for all tracked weapons.');
end

local function parse_int(str)
    local n = tonumber(str);
    if (n == nil) then
        return nil;
    end
    return math.floor(n);
end

ashita.events.register('command', 'wstracker_command_cb', function (e)
    local args = e.command:args();
    if (#args == 0) then
        return;
    end

    local root = args[1]:lower();
    if (root ~= '/wspt' and root ~= '/wstracker') then
        return;
    end

    e.blocked = true;
    local cmd = args[2] and args[2]:lower() or 'help';

    if (cmd == 'help') then
        print_help();
        return;
    end

    if (cmd == 'show') then
        s.display.visible = true;
        state.is_open[1]  = true;
        settings.save();
        print_msg('Overlay shown.');
        return;
    elseif (cmd == 'hide') then
        s.display.visible = false;
        state.is_open[1]  = false;
        settings.save();
        print_msg('Overlay hidden.');
        return;
    elseif (cmd == 'toggle') then
        s.display.visible = not s.display.visible;
        state.is_open[1]  = s.display.visible;
        settings.save();
        print_msg(string.format('Overlay %s.', s.display.visible and 'shown' or 'hidden'));
        return;
    elseif (cmd == 'autohide') then
        s.display.auto_hide = not s.display.auto_hide;
        settings.save();
        print_msg(string.format('Auto-hide %s.', s.display.auto_hide and 'enabled' or 'disabled'));
        return;
    elseif (cmd == 'dynamis') then
        s.pause_in_dynamis = not s.pause_in_dynamis;
        settings.save();
        print_msg(string.format('Pause in Dynamis: %s.', s.pause_in_dynamis and 'ON' or 'OFF'));
        return;
    elseif (cmd == 'tooweak') then
        s.skip_too_weak = not s.skip_too_weak;
        settings.save();
        print_msg(string.format('Skip Too Weak mobs: %s.', s.skip_too_weak and 'ON' or 'OFF'));
        return;
    elseif (cmd == 'verbose') then
        s.verbose = not s.verbose;
        settings.save();
        print_msg(string.format('Verbose hit logging: %s.', s.verbose and 'ON' or 'OFF'));
        return;
    elseif (cmd == 'list') then
        local rows = {};
        for id, entry in pairs(s.weapons) do
            if (entry.points > 0) then
                local info = WEAPON_DB[id];
                local name = info and info.name or string.format('Item %d', id);
                rows[#rows + 1] = { name = name, points = entry.points, target = entry.target };
            end
        end
        table.sort(rows, function (a, b) return a.name < b.name; end);
        if (#rows == 0 and s.custom.points == 0) then
            print_msg('No saved weapon progress yet.');
            return;
        end
        print_msg('Saved weapon progress:');
        for _, r in ipairs(rows) do
            print_msg(string.format('  %s: %d / %d', r.name, r.points, r.target));
        end
        if (s.custom.points > 0 or s.custom.enabled) then
            print_msg(string.format('  Custom (%s): %d / %d', s.custom.enabled and 'active' or 'inactive', s.custom.points, s.custom.target));
        end
        return;
    elseif (cmd == 'custom') then
        local arg = args[3] and args[3]:lower() or nil;
        if (arg == 'on') then
            s.custom.enabled = true;
        elseif (arg == 'off') then
            s.custom.enabled = false;
        elseif (arg ~= nil) then
            local t = parse_int(arg);
            if (t == nil or t < 1) then
                print_error('Usage: /wspt custom [on|off|<target >= 1>]');
                return;
            end
            s.custom.enabled  = true;
            s.custom.target   = t;
            s.custom.notified = (s.custom.points >= t);
        else
            s.custom.enabled = not s.custom.enabled;
        end
        settings.save();
        print_msg(string.format('Custom mode %s (%d / %d).', s.custom.enabled and 'enabled' or 'disabled', s.custom.points, s.custom.target));
        return;
    elseif (cmd == 'drk') then
        local cb_entry = ensure_weapon_entry(CHAOSBRINGER_ID);
        local new_target;
        if (args[3] ~= nil) then
            local parsed = parse_int(args[3]);
            if (parsed ~= 100 and parsed ~= 200) then
                print_error('Usage: /wspt drk [100|200]');
                return;
            end
            new_target = parsed;
        else
            new_target = (cb_entry.target <= 100) and 200 or 100;
        end
        s.chaosbringer_target = new_target;
        cb_entry.target       = new_target;
        cb_entry.notified     = (cb_entry.points >= new_target);
        settings.save();
        print_msg(string.format('Chaosbringer goal set to %d kills (%s).', new_target, new_target == 100 and 'Blade of Darkness' or 'Blade of Death'));
        return;
    elseif (cmd == 'nyzul' or cmd == 'floor') then
        local arg = args[3] and args[3]:lower() or nil;
        if (arg == nil) then
            refresh_nyzul_from_key_items(false);
            print_msg(string.format('Nyzul Isle Floor: %d (%s) -> Vigil weapon requirement: %d WS points. Use /wspt nyzul <0-100|auto> to change.', s.nyzul.floor, get_nyzul_source_label(), get_vigil_target()));
        elseif (arg == 'auto') then
            s.nyzul.source = 'unset';
            s.nyzul.floor  = 0;
            refresh_nyzul_from_key_items(false);
            apply_nyzul_target_to_vigil_weapons(true);
            settings.save();
            print_msg(string.format('Nyzul Isle auto-detection enabled: Floor %d (%s) -> %d WS points.', s.nyzul.floor, get_nyzul_source_label(), get_vigil_target()));
        else
            local f = parse_int(arg);
            if (f == nil or f < 0 or f > 100) then
                print_error('Usage: /wspt nyzul [0-100|auto]');
                return;
            end
            set_nyzul_floor_manual(f, true);
        end
        return;
    end

    -- Commands operating on the currently active tracked weapon (or custom mode)
    refresh_equipped_weapons(false);
    local entry, info, item_id = get_active_target();
    if (not entry) then
        print_warn('No tracked weapon equipped. Equip a trial/latent weapon or run /wspt custom on.');
        return;
    end

    if (cmd == 'reset') then
        entry.points   = 0;
        entry.notified = false;
        settings.save();
        print_msg(string.format('Reset %s to 0 / %d.', info.name, entry.target));
    elseif (cmd == 'set') then
        local val = parse_int(args[3]);
        if (val == nil or val < 0) then
            print_error('Usage: /wspt set <number >= 0>');
            return;
        end
        entry.points   = val;
        entry.notified = (entry.points >= entry.target);
        settings.save();
        print_msg(string.format('%s set to %d / %d.', info.name, entry.points, entry.target));
    elseif (cmd == 'add') then
        local delta = parse_int(args[3]);
        if (delta == nil) then
            print_error('Usage: /wspt add <signed integer>');
            return;
        end
        entry.points = math.max(0, entry.points + delta);
        if (delta > 0) then
            check_completion(entry, info, item_id);
        elseif (entry.points < entry.target) then
            entry.notified = false;
        end
        settings.save();
        print_msg(string.format('%s adjusted (%+d) -> %d / %d.', info.name, delta, entry.points, entry.target));
    elseif (cmd == 'target') then
        local val = parse_int(args[3]);
        if (val == nil or val < 1) then
            print_error('Usage: /wspt target <number >= 1>');
            return;
        end
        entry.target = val;
        if (item_id == CHAOSBRINGER_ID) then
            s.chaosbringer_target = val;
        elseif (info.mode == 'vigil') then
            entry.custom_target = true;
        end
        entry.notified = (entry.points >= entry.target);
        settings.save();
        print_msg(string.format('%s target set to %d (%d / %d).', info.name, entry.target, entry.points, entry.target));
    else
        print_error(string.format('Unknown command: %s. Type /wspt help for usage.', cmd));
    end
end);