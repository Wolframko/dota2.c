use anyhow::{Context as _, Result};
use bzip2::read::BzDecoder;
use bytemuck::{Pod, Zeroable};
use clap::Parser as ClapParser;
use serde::{Deserialize, Serialize};
use source2_demo::prelude::*;
use source2_demo::proto::{
    CDotaUserMsgSpectatorPlayerUnitOrders, DotaCombatlogTypes,
};
use std::collections::HashMap;
use std::fs::{self, File};
use std::io::{BufWriter, Read, Write};
use std::path::{Path, PathBuf};
use std::time::Instant;

const TICK_RATE: f32 = 30.0;
const MAP_CENTER: f32 = 16384.0;
const CELL_SIZE: f32 = 128.0;
const NUM_HEROES: usize = 10;
const NUM_BUILDINGS: usize = 24;
const MAX_CREEPS_PER_TICK: usize = 96;

const D2RP_MAGIC: &[u8; 4] = b"D2RP";
const D2RP_VERSION: u32 = 1;

// Verified on 9145684445_742.dem.zst: SpectatorPlayerUnitOrders.position.x/y
// are already centered around 0 in [-8192, +8192] (same Dota world frame as
// hero x/y computed below), NOT shifted by +16384. No offset is applied.
const ORDER_POS_MODE: &str = "centered";
const ORDER_POS_SHIFT_X: f32 = 0.0;
const ORDER_POS_SHIFT_Y: f32 = 0.0;
const ORDER_POS_SHIFT_Z: f32 = 0.0;

const ZSTD_MAGIC: [u8; 4] = [0x28, 0xB5, 0x2F, 0xFD];
const BZ2_MAGIC: [u8; 3] = *b"BZh";

// ---------------------------------------------------------------------------
// Compact POD binary records (little-endian on all supported targets)
// ---------------------------------------------------------------------------

#[repr(C)]
#[derive(Copy, Clone, Debug, Default, Pod, Zeroable)]
pub struct HeroTick {
    pub x: f32,
    pub y: f32,
    pub z: f32,
    pub yaw_rad: f32,
    pub hp: f32,
    pub max_hp: f32,
    pub mp: f32,
    pub max_mp: f32,
    pub armor: f32,
    pub move_speed: f32,
    pub level: u32,
    pub xp: u32,
    pub gold: i32,      // reliable + unreliable gold
    pub net_worth: i32,
    pub cs: u32,
    pub denies: u32,
    pub kills: u32,
    pub deaths: u32,
    pub alive: u8,      // 1 = m_lifeState == 0, else 0
    pub _pad0: [u8; 3],
    pub respawn_sec: i32,
    pub unit_state64: u64,
    pub cd: [f32; 4],   // remaining cooldown seconds for ability slots 0..3
    pub ability_lvl: [u8; 4],
    pub _pad1: [u8; 4],
}

#[repr(C)]
#[derive(Copy, Clone, Debug, Default, Pod, Zeroable)]
pub struct BuildingState {
    pub hp: f32,
    pub max_hp: f32,
    pub alive: u8,
    pub _pad: [u8; 3],
}

#[repr(C)]
#[derive(Copy, Clone, Debug, Default, Pod, Zeroable)]
pub struct RoshanState {
    pub alive: u8,
    pub _pad: [u8; 3],
    pub x: f32,
    pub y: f32,
    pub hp: f32,
    pub max_hp: f32,
}

#[repr(C)]
#[derive(Copy, Clone, Debug, Default, Pod, Zeroable)]
pub struct TickRecord {
    pub tick: u32,
    pub game_time_sec: f32,
    pub game_state: u8,
    pub _pad0: [u8; 3],
    pub creep_offset: u32, // starting index into the creeps section
    pub creep_count: u16,
    pub _pad1: u16,
    pub roshan: RoshanState,
    pub heroes: [HeroTick; NUM_HEROES],
    pub buildings: [BuildingState; NUM_BUILDINGS],
}

#[repr(C)]
#[derive(Copy, Clone, Debug, Default, Pod, Zeroable)]
pub struct CreepRecord {
    pub ent_index: u32,
    pub team: u8,
    pub is_neutral: u8,
    pub is_ranged: u8,
    pub _pad: u8,
    pub x: f32,
    pub y: f32,
    pub hp: f32,
    pub max_hp: f32,
}

#[repr(C)]
#[derive(Copy, Clone, Debug, Default, Pod, Zeroable)]
pub struct OrderRecord {
    pub tick: u32,
    pub order_type: i32,
    pub target_x: f32,
    pub target_y: f32,
    pub target_z: f32,
    pub target_ent: i32,
    pub ability_ent: i32,
    pub ability_name_id: u16,
    pub slot: i8,
    pub target_slot: i8,
    pub ability_slot: i8,
    pub queue: u8,
    pub _pad: u16,
}

#[repr(C)]
#[derive(Copy, Clone, Debug, Default, Pod, Zeroable)]
pub struct CombatLogRecord {
    pub tick: u32,
    pub value: i32,
    pub health_after: i32,
    pub attacker_name_id: u16,
    pub target_name_id: u16,
    pub inflictor_name_id: u16,
    pub cl_type: u8,
    pub attacker_slot: i8,
    pub target_slot: i8,
    pub damage_type: u8,
    pub _pad: u16,
}

#[derive(Clone, Debug)]
struct ActiveSpeedMod {
    name: String,
    add_time: f32,
    level: u8,
}

const _: () = assert!(std::mem::size_of::<HeroTick>() == 112);
const _: () = assert!(std::mem::size_of::<BuildingState>() == 12);
const _: () = assert!(std::mem::size_of::<RoshanState>() == 20);
const _: () = assert!(std::mem::size_of::<TickRecord>() == 1448);
const _: () = assert!(std::mem::size_of::<CreepRecord>() == 24);
const _: () = assert!(std::mem::size_of::<OrderRecord>() == 36);
const _: () = assert!(std::mem::size_of::<CombatLogRecord>() == 24);

// ---------------------------------------------------------------------------
// Header / summary JSON structures
// ---------------------------------------------------------------------------

#[derive(Clone, Debug, Serialize, Deserialize)]
struct HeroInfo {
    slot: u8,
    team: u8,
    hero_id: u32,
    npc_name: String,
    ent_index: u32,
}

#[derive(Clone, Debug, Serialize)]
struct StructSizes {
    tick_record: u32,
    hero_tick: u32,
    building_state: u32,
    roshan_state: u32,
    creep_record: u32,
    order_record: u32,
    combat_log_record: u32,
}

#[derive(Clone, Debug, Serialize)]
struct Header {
    match_id: i64,
    tick_rate: f32,
    start_tick: u32,
    end_tick: u32,
    start_sec: f32,
    end_sec: f32,
    first_game_time_sec: f32,
    last_game_time_sec: f32,
    num_ticks: u32,
    num_creeps: u32,
    num_orders: u32,
    num_combat_events: u32,
    raw_snapshot_ticks: u32,
    interpolated_ticks: u32,
    ticks_offset: u64,
    creeps_offset: u64,
    orders_offset: u64,
    combat_log_offset: u64,
    file_size_bytes: u64,
    struct_sizes: StructSizes,
    heroes: Vec<HeroInfo>,
    order_pos_mode: String,
    order_pos_shift: [f32; 3],
    strings: Vec<String>,
}

#[derive(Clone, Debug, Serialize)]
struct RawOrderSample {
    tick: u32,
    slot: i8,
    order_type: i32,
    entindex: Option<i32>,
    units: Vec<i32>,
    target_ent: i32,
    ability_ent: i32,
    raw_x: f32,
    raw_y: f32,
    raw_z: f32,
    target_x: f32,
    target_y: f32,
    target_z: f32,
    has_position: bool,
    ability_slot: i8,
    ability_name: String,
}

#[derive(Clone, Debug, Serialize)]
struct RunSummary {
    input: String,
    output: String,
    match_id: i64,
    tick_rate: f32,
    requested_start_sec: f32,
    requested_end_sec: f32,
    start_tick: u32,
    end_tick: u32,
    first_game_time_sec: f32,
    last_game_time_sec: f32,
    num_ticks: u32,
    num_creeps: u32,
    num_orders: u32,
    num_combat_events: u32,
    raw_snapshot_ticks: u32,
    interpolated_ticks: u32,
    creeps_truncated: u32,
    max_creeps_per_tick: u32,
    order_pos_mode: String,
    order_pos_shift: [f32; 3],
    order_raw_pos_min: [f32; 3],
    order_raw_pos_max: [f32; 3],
    order_norm_pos_min: [f32; 3],
    order_norm_pos_max: [f32; 3],
    order_pos_count: u32,
    orders_by_type: HashMap<String, u32>,
    combat_log_by_type: [u32; 10],
    combat_log_entries_with_attacker_slot: u32,
    combat_log_entries_with_target_slot: u32,
    heroes: Vec<HeroInfo>,
    strings_count: u32,
    ticks_offset: u64,
    creeps_offset: u64,
    orders_offset: u64,
    combat_log_offset: u64,
    file_size_bytes: u64,
    parse_ms: u64,
    write_ms: u64,
    sample_raw_orders: Vec<RawOrderSample>,
}

// ---------------------------------------------------------------------------
// String pool (id 0 = "")
// ---------------------------------------------------------------------------

struct StringPool {
    strings: Vec<String>,
    map: HashMap<String, u16>,
}

impl StringPool {
    fn new() -> Self {
        Self {
            strings: vec![String::new()],
            map: HashMap::new(),
        }
    }

    fn intern(&mut self, s: &str) -> u16 {
        if s.is_empty() {
            return 0;
        }
        if let Some(&id) = self.map.get(s) {
            return id;
        }
        if self.strings.len() > u16::MAX as usize {
            return 0;
        }
        let id = self.strings.len() as u16;
        self.strings.push(s.to_string());
        self.map.insert(s.to_string(), id);
        id
    }
}

// ---------------------------------------------------------------------------
// Entity property helpers
// ---------------------------------------------------------------------------

fn eq_i32(e: &Entity, path: &str) -> Option<i32> {
    match e.get_property(path).ok()? {
        FieldValue::Signed32(x) => Some(*x),
        FieldValue::Signed16(x) => Some(*x as i32),
        FieldValue::Signed8(x) => Some(*x as i32),
        FieldValue::Signed64(x) => i32::try_from(*x).ok(),
        FieldValue::Unsigned32(x) => i32::try_from(*x).ok(),
        FieldValue::Unsigned16(x) => Some(*x as i32),
        FieldValue::Unsigned8(x) => Some(*x as i32),
        FieldValue::Unsigned64(x) => i32::try_from(*x).ok(),
        FieldValue::Float(x) => Some(*x as i32),
        FieldValue::Boolean(x) => Some(*x as i32),
        _ => None,
    }
}

fn eq_u32(e: &Entity, path: &str) -> Option<u32> {
    match e.get_property(path).ok()? {
        FieldValue::Unsigned32(x) => Some(*x),
        FieldValue::Unsigned16(x) => Some(*x as u32),
        FieldValue::Unsigned8(x) => Some(*x as u32),
        FieldValue::Unsigned64(x) => u32::try_from(*x).ok(),
        FieldValue::Signed32(x) => u32::try_from(*x).ok(),
        FieldValue::Signed16(x) => u32::try_from(*x).ok(),
        FieldValue::Signed8(x) => u32::try_from(*x).ok(),
        FieldValue::Signed64(x) => u32::try_from(*x).ok(),
        FieldValue::Float(x) => {
            if x.is_finite() && *x >= 0.0 && *x <= u32::MAX as f32 {
                Some(*x as u32)
            } else {
                None
            }
        }
        _ => None,
    }
}

fn eq_u8(e: &Entity, path: &str) -> Option<u8> {
    let v = eq_i32(e, path)?;
    Some(v.clamp(0, 255) as u8)
}

fn eq_u64(e: &Entity, path: &str) -> Option<u64> {
    match e.get_property(path).ok()? {
        FieldValue::Unsigned64(x) => Some(*x),
        FieldValue::Signed64(x) => Some(*x as u64),
        FieldValue::Unsigned32(x) => Some(*x as u64),
        FieldValue::Signed32(x) => Some(*x as u64),
        FieldValue::Unsigned16(x) => Some(*x as u64),
        FieldValue::Signed16(x) => Some(*x as u64),
        FieldValue::Unsigned8(x) => Some(*x as u64),
        FieldValue::Signed8(x) => Some(*x as u64),
        _ => None,
    }
}

fn eq_f32(e: &Entity, path: &str) -> Option<f32> {
    match e.get_property(path).ok()? {
        FieldValue::Float(x) => Some(*x),
        FieldValue::Signed32(x) => Some(*x as f32),
        FieldValue::Unsigned32(x) => Some(*x as f32),
        FieldValue::Signed16(x) => Some(*x as f32),
        FieldValue::Unsigned16(x) => Some(*x as f32),
        FieldValue::Signed8(x) => Some(*x as f32),
        FieldValue::Unsigned8(x) => Some(*x as f32),
        FieldValue::Signed64(x) => Some(*x as f32),
        FieldValue::Unsigned64(x) => Some(*x as f32),
        FieldValue::Boolean(x) => Some(*x as i32 as f32),
        _ => None,
    }
}

fn eq_bool(e: &Entity, path: &str) -> Option<bool> {
    match e.get_property(path).ok()? {
        FieldValue::Boolean(x) => Some(*x),
        FieldValue::Signed32(x) => Some(*x != 0),
        FieldValue::Unsigned32(x) => Some(*x != 0),
        FieldValue::Signed8(x) => Some(*x != 0),
        FieldValue::Unsigned8(x) => Some(*x != 0),
        _ => None,
    }
}

fn eq_vec3(e: &Entity, path: &str) -> Option<[f32; 3]> {
    match e.get_property(path).ok()? {
        FieldValue::Vector3D(v) => Some(*v),
        FieldValue::Vector4D(v) => Some([v[0], v[1], v[2]]),
        FieldValue::Vector2D(v) => Some([v[0], v[1], 0.0]),
        _ => None,
    }
}

fn cell_coord(e: &Entity, path: &str) -> Option<f32> {
    if let Some(v) = eq_u32(e, path) {
        return Some(v as f32);
    }
    eq_i32(e, path).map(|v| v as f32)
}

/// Centered Dota world coordinates in roughly [-8500, +8500]:
///   x = cellX*128 + vecX - 16384
///   y = cellY*128 + vecY - 16384
///   z = cellZ*128 + vecZ
fn get_world_pos(e: &Entity) -> Option<(f32, f32, f32)> {
    let cx = cell_coord(e, "CBodyComponent.m_cellX")?;
    let cy = cell_coord(e, "CBodyComponent.m_cellY")?;
    let vx = eq_f32(e, "CBodyComponent.m_vecX").unwrap_or(0.0);
    let vy = eq_f32(e, "CBodyComponent.m_vecY").unwrap_or(0.0);
    let cz = cell_coord(e, "CBodyComponent.m_cellZ").unwrap_or(0.0);
    let vz = eq_f32(e, "CBodyComponent.m_vecZ").unwrap_or(0.0);
    let x = cx * CELL_SIZE + vx - MAP_CENTER;
    let y = cy * CELL_SIZE + vy - MAP_CENTER;
    let z = cz * CELL_SIZE + vz;
    Some((x, y, z))
}

/// Wandering Waters (7.38+) map streams: the current adds up to +150 flat
/// movement speed while moving downstream in a flooded rim segment. The two
/// rim stream segments reachable in laning are along x+y ~ +3800 (flowing
/// (-1,+1)) and x+y ~ -3900 (flowing (+1,-1)); going upstream gives no bonus.
fn stream_flow_dir(x: f32, y: f32) -> Option<(f32, f32)> {
    let s = x + y;
    if (3050.0..=4600.0).contains(&s)
        && (-2300.0..=750.0).contains(&x)
        && (2800.0..=6200.0).contains(&y)
    {
        return Some((-1.0, 1.0));
    }
    if (-5750.0..=-3200.0).contains(&s)
        && (-1100.0..=4200.0).contains(&x)
        && (-7700.0..=-2900.0).contains(&y)
    {
        return Some((1.0, -1.0));
    }
    None
}

fn get_yaw_rad(e: &Entity) -> f32 {
    let Some(ang) = eq_vec3(e, "CBodyComponent.m_angRotation") else {
        return 0.0;
    };
    let mut r = ang[1].to_radians().rem_euclid(std::f32::consts::TAU);
    if r > std::f32::consts::PI {
        r -= std::f32::consts::TAU;
    }
    r
}

fn resolve_entity_name(ctx: &Context, e: &Entity) -> String {
    let idx_opt = eq_i32(e, "m_pEntity.m_nameStringTableIndex")
        .or_else(|| eq_i32(e, "m_pEntity.m_nameStringableIndex"))
        .or_else(|| eq_i32(e, "m_pEntity.m_nameStringIndex"));
    if let Some(idx) = idx_opt {
        if idx >= 0 {
            if let Ok(st) = ctx.string_tables().get_by_name("EntityNames") {
                if let Ok(row) = st.get_row(idx as usize) {
                    let k = row.key();
                    if !k.is_empty() {
                        return k.to_string();
                    }
                }
            }
        }
    }
    e.class().name().to_string()
}

/// Maps a building entity name + team to dota2.c tower indices 0..23:
///   Radiant base 0, Dire base 12.
///   +0..2 top T1/T2/T3, +3..5 mid T1/T2/T3, +6..8 bot T1/T2/T3,
///   +9/+10 T4a/T4b, +11 Ancient (Fort).
fn building_local_slot(lower_name: &str) -> Option<usize> {
    let nl = lower_name;
    if nl.contains("fort") || nl.contains("ancient") {
        return Some(11);
    }
    if nl.contains("tower1_top") {
        Some(0)
    } else if nl.contains("tower2_top") {
        Some(1)
    } else if nl.contains("tower3_top") {
        Some(2)
    } else if nl.contains("tower1_mid") {
        Some(3)
    } else if nl.contains("tower2_mid") {
        Some(4)
    } else if nl.contains("tower3_mid") {
        Some(5)
    } else if nl.contains("tower1_bot") {
        Some(6)
    } else if nl.contains("tower2_bot") {
        Some(7)
    } else if nl.contains("tower3_bot") {
        Some(8)
    } else if nl.contains("tower4") {
        if nl.ends_with("2") || nl.contains("tower4_2") || nl.contains("tower4b") || nl.contains("tower4_b") {
            Some(10)
        } else {
            Some(9)
        }
    } else {
        None
    }
}

fn building_slot(name: &str, team: u8) -> Option<usize> {
    let base = if team == 2 {
        0usize
    } else if team == 3 {
        12usize
    } else {
        return None;
    };
    building_local_slot(&name.to_lowercase()).map(|local| base + local)
}

fn normalize_order_pos(x: f32, y: f32, z: f32) -> (f32, f32, f32) {
    (
        x + ORDER_POS_SHIFT_X,
        y + ORDER_POS_SHIFT_Y,
        z + ORDER_POS_SHIFT_Z,
    )
}

fn decompress_replay_bytes(raw: &[u8]) -> Result<Vec<u8>> {
    if raw.starts_with(&ZSTD_MAGIC) {
        let mut out = Vec::with_capacity(raw.len() * 4);
        let mut dec = zstd::stream::read::Decoder::new(raw)?;
        dec.read_to_end(&mut out)?;
        Ok(out)
    } else if raw.starts_with(&BZ2_MAGIC) {
        let mut out = Vec::with_capacity(raw.len() * 4);
        let mut dec = BzDecoder::new(raw);
        dec.read_to_end(&mut out)?;
        Ok(out)
    } else {
        Ok(raw.to_vec())
    }
}

fn parse_match_id_from_path(path: &Path) -> i64 {
    let Some(name) = path.file_name().and_then(|s| s.to_str()) else {
        return 0;
    };
    let digits: String = name.chars().take_while(|c| c.is_ascii_digit()).collect();
    if digits.is_empty() {
        0
    } else {
        digits.parse::<i64>().unwrap_or(0)
    }
}

fn align_up_8(v: u64) -> u64 {
    (v + 7) & !7
}

// ---------------------------------------------------------------------------
// Observer
// ---------------------------------------------------------------------------

struct ReplayExtract {
    match_id: i64,
    start_sec: f32,
    end_sec: f32,

    // Hero metadata (resolved from CDOTA_PlayerResource for all 10 slots)
    hero_ids: [u32; NUM_HEROES],
    hero_names: [String; NUM_HEROES],
    hero_ent_idx: [Option<u32>; NUM_HEROES],
    hero_ent_to_slot: HashMap<i32, usize>,
    hero_name_to_slot: HashMap<String, usize>,

    // Time tracking
    game_start_time: f32,
    cur_game_time: f32,
    current_tick_in_window: bool,

    // Captured raw replay snapshots (+ expanded-window lookahead snapshots used
    // to interpolate 30 Hz ticks between 15 Hz demo snapshots).
    snapshots: Vec<TickRecord>,
    ticks: Vec<TickRecord>,
    creeps: Vec<CreepRecord>,
    orders: Vec<OrderRecord>,
    combat_log: Vec<CombatLogRecord>,
    strings: StringPool,

    // Stats
    raw_snapshot_count: u32,
    interpolated_ticks: u32,
    creeps_truncated: u32,
    max_creeps_per_tick: u32,
    order_pos_count: u32,
    order_raw_pos_min: [f32; 3],
    order_raw_pos_max: [f32; 3],
    order_norm_pos_min: [f32; 3],
    order_norm_pos_max: [f32; 3],
    orders_by_type: HashMap<i32, u32>,
    combat_log_by_type: [u32; 10],
    combat_log_attacker_slot: u32,
    combat_log_target_slot: u32,
    sample_raw_orders: Vec<RawOrderSample>,
    building_cache: HashMap<usize, Option<(u8, usize)>>,
    active_speed_mods: [Vec<ActiveSpeedMod>; NUM_HEROES],
}

impl Default for ReplayExtract {
    fn default() -> Self {
        Self {
            match_id: 0,
            start_sec: -30.0,
            end_sec: 240.0,
            hero_ids: [0; NUM_HEROES],
            hero_names: Default::default(),
            hero_ent_idx: [None; NUM_HEROES],
            hero_ent_to_slot: HashMap::new(),
            hero_name_to_slot: HashMap::new(),
            game_start_time: 0.0,
            cur_game_time: 0.0,
            current_tick_in_window: false,
            snapshots: Vec::with_capacity(9000),
            ticks: Vec::new(),
            creeps: Vec::with_capacity(400_000),
            orders: Vec::with_capacity(4096),
            combat_log: Vec::with_capacity(4096),
            strings: StringPool::new(),
            raw_snapshot_count: 0,
            interpolated_ticks: 0,
            creeps_truncated: 0,
            max_creeps_per_tick: 0,
            order_pos_count: 0,
            order_raw_pos_min: [f32::INFINITY; 3],
            order_raw_pos_max: [f32::NEG_INFINITY; 3],
            order_norm_pos_min: [f32::INFINITY; 3],
            order_norm_pos_max: [f32::NEG_INFINITY; 3],
            orders_by_type: HashMap::new(),
            combat_log_by_type: [0; 10],
            combat_log_attacker_slot: 0,
            combat_log_target_slot: 0,
            sample_raw_orders: Vec::new(),
            building_cache: HashMap::with_capacity(32),
            active_speed_mods: Default::default(),
        }
    }
}

impl ReplayExtract {
    fn configure(&mut self, match_id: i64, start_sec: f32, end_sec: f32) {
        self.match_id = match_id;
        self.start_sec = start_sec;
        self.end_sec = end_sec;
    }

    fn slot_from_ent(&self, ent: i32) -> Option<usize> {
        if ent < 0 {
            return None;
        }
        self.hero_ent_to_slot
            .get(&ent)
            .copied()
            .or_else(|| self.hero_ent_to_slot.get(&(ent & 0x3FFF)).copied())
    }

    fn refresh_hero_meta(&mut self, ctx: &Context) {
        let Ok(pr) = ctx.entities().get_by_class_name("CDOTA_PlayerResource") else {
            return;
        };
        for slot in 0..NUM_HEROES {
            let id_path = format!("m_vecPlayerTeamData.{:04}.m_nSelectedHeroID", slot);
            if let Some(v) = eq_u32(&pr, &id_path) {
                if v > 0 && v <= 2000 {
                    self.hero_ids[slot] = v;
                }
            }
            let h_path = format!("m_vecPlayerTeamData.{:04}.m_hSelectedHero", slot);
            if let Some(h) = eq_u32(&pr, &h_path) {
                if h != u32::MAX && h != 16_777_215 && (h & 0x3FFF) != 0 {
                    let idx = (h & 0x3FFF) as u32;
                    if self.hero_ent_idx[slot] != Some(idx) {
                        self.hero_ent_idx[slot] = Some(idx);
                        self.hero_ent_to_slot.insert(idx as i32, slot);
                    }
                    let need_name = self.hero_names[slot].is_empty()
                        || self.hero_names[slot].starts_with("CDOTA_");
                    if need_name {
                        if let Ok(hero) = ctx.entities().get_by_index(idx as usize) {
                            let name = resolve_entity_name(ctx, &hero);
                            if !name.is_empty() && (self.hero_names[slot].is_empty() || !name.starts_with("CDOTA_")) {
                                self.hero_names[slot] = name.clone();
                                self.hero_name_to_slot.insert(name, slot);
                            }
                        }
                    }
                }
            }
        }
    }

    fn is_tracked_speed_mod(name: &str) -> bool {
        matches!(
            name,
            "modifier_smoke_of_deceit"
                | "modifier_path_movespeed"
                | "modifier_bounty_hunter_wind_walk"
                | "modifier_windrunner_windrun"
                | "modifier_windrunner_tailwind_counter"
                | "modifier_queenofpain_shadow_strike"
                | "modifier_sand_king_scorpion_strike_slow"
                | "modifier_techies_sticky_bomb_slow"
                | "modifier_techies_sticky_bomb_slow_secondary"
                | "modifier_techies_sticky_bomb_secondary"
                | "modifier_item_blood_grenade_debuff"
                | "modifier_eimermole_miners_slam_slow"
                | "modifier_windrunner_powershot_slow"
                | "modifier_item_phase_boots_active"
                | "modifier_bristleback_bristleback_active"
        )
    }

    fn hero_ability_level_by_suffix(
        &self,
        ctx: &Context,
        slot: usize,
        suffix: &str,
    ) -> u8 {
        let Some(he) = self.hero_ent_idx[slot] else {
            return 1;
        };
        let Ok(hero) = ctx.entities().get_by_index(he as usize) else {
            return 1;
        };
        let suffix_norm: String = suffix
            .chars()
            .filter(|c| c.is_ascii_alphanumeric())
            .collect::<String>()
            .to_ascii_lowercase();
        let mut best_level = 0u8;
        let mut class_fallback = 0u8;
        for ab_i in 0..16usize {
            let ah = eq_u32(&hero, &format!("m_vecAbilities.{:04}", ab_i))
                .or_else(|| eq_u32(&hero, &format!("m_hAbilities.{:04}", ab_i)));
            let Some(ah) = ah else { continue };
            if ah == u32::MAX || ah == 16_777_215 || (ah & 0x3FFF) == 0 {
                continue;
            }
            let Ok(ab_e) = ctx.entities().get_by_index((ah & 0x3FFF) as usize) else {
                continue;
            };
            let lvl = eq_i32(&ab_e, "m_iLevel").unwrap_or(0).clamp(0, 4) as u8;
            if lvl == 0 {
                continue;
            }
            let nm = resolve_entity_name(ctx, &ab_e).to_ascii_lowercase();
            if nm == suffix || nm.ends_with(suffix) {
                best_level = best_level.max(lvl);
                continue;
            }
            if class_fallback == 0 {
                let cls_norm: String = ab_e
                    .class()
                    .name()
                    .chars()
                    .filter(|c| c.is_ascii_alphanumeric())
                    .collect::<String>()
                    .to_ascii_lowercase();
                if !suffix_norm.is_empty() && cls_norm.contains(&suffix_norm) {
                    class_fallback = lvl;
                }
            }
        }
        if best_level > 0 {
            best_level
        } else if class_fallback > 0 {
            class_fallback
        } else {
            1
        }
    }

    fn apply_speed_mod_event(
        &mut self,
        ctx: &Context,
        cl_type: u8,
        slot: usize,
        attacker_slot: i8,
        inflictor_name: &str,
    ) {
        if cl_type == 5 {
            self.active_speed_mods[slot].clear();
            return;
        }
        if !Self::is_tracked_speed_mod(inflictor_name) {
            // Death / respawn can also clear unknown modifiers; tracked set is enough here.
            return;
        }
        if cl_type == 3 {
            let caster_slot = if attacker_slot >= 0 {
                attacker_slot as usize
            } else {
                slot
            };
            let level = match inflictor_name {
                "modifier_bounty_hunter_wind_walk" => {
                    self.hero_ability_level_by_suffix(
                        ctx,
                        caster_slot,
                        "bounty_hunter_wind_walk",
                    )
                }
                "modifier_queenofpain_shadow_strike" => {
                    self.hero_ability_level_by_suffix(
                        ctx,
                        caster_slot,
                        "queenofpain_shadow_strike",
                    )
                }
                "modifier_sand_king_scorpion_strike_slow" => {
                    self.hero_ability_level_by_suffix(
                        ctx,
                        caster_slot,
                        "sandking_scorpion_strike",
                    )
                }
                "modifier_techies_sticky_bomb_slow"
                | "modifier_techies_sticky_bomb_slow_secondary"
                | "modifier_techies_sticky_bomb_secondary" => {
                    self.hero_ability_level_by_suffix(ctx, caster_slot, "techies_sticky_bomb")
                }
                "modifier_windrunner_powershot_slow" => {
                    self.hero_ability_level_by_suffix(
                        ctx,
                        caster_slot,
                        "windrunner_powershot",
                    )
                }
                _ => 1,
            };
            let add_time = self.cur_game_time;
            if inflictor_name == "modifier_windrunner_tailwind_counter" {
                self.active_speed_mods[slot].push(ActiveSpeedMod {
                    name: inflictor_name.to_string(),
                    add_time,
                    level,
                });
            } else if let Some(m) = self.active_speed_mods[slot]
                .iter_mut()
                .find(|m| m.name == inflictor_name)
            {
                m.add_time = add_time;
                m.level = level;
            } else {
                self.active_speed_mods[slot].push(ActiveSpeedMod {
                    name: inflictor_name.to_string(),
                    add_time,
                    level,
                });
            }
        } else if cl_type == 4 {
            if let Some(pos) = self.active_speed_mods[slot]
                .iter()
                .position(|m| m.name == inflictor_name)
            {
                self.active_speed_mods[slot].remove(pos);
            }
        }
    }

    fn hero_item_speed_bonuses(
        &self,
        ctx: &Context,
        hero: &Entity,
        melee: bool,
    ) -> (f32, f32) {
        let mut boots_flat = 0.0f32;
        let mut other_flat = 0.0f32;
        let mut pct_item = 0.0f32;
        for inv_i in 0..6usize {
            let Some(ih) = eq_u32(hero, &format!("m_hItems.{:04}", inv_i)) else {
                continue;
            };
            if ih == u32::MAX || ih == 16_777_215 || (ih & 0x3FFF) == 0 {
                continue;
            }
            let Ok(item_e) = ctx.entities().get_by_index((ih & 0x3FFF) as usize) else {
                continue;
            };
            let key = resolve_entity_name(ctx, &item_e).to_ascii_lowercase();
            let boots_bonus = match key.as_str() {
                "item_boots" => Some(45.0),
                "item_power_treads" | "item_phase_boots" | "item_berserkers_sabatons" => {
                    Some(if melee { 55.0 } else { 45.0 })
                }
                "item_arcane_boots" => Some(50.0),
                "item_tranquil_boots" => Some(65.0),
                "item_guardian_greaves" => Some(55.0),
                "item_travel_boots" => Some(90.0),
                "item_travel_boots_2" => Some(110.0),
                "item_boots_of_bearing" => Some(65.0),
                _ => None,
            };
            if let Some(v) = boots_bonus {
                if v > boots_flat {
                    boots_flat = v;
                }
            }
            let flat_bonus = match key.as_str() {
                "item_wind_lace" => 15.0,
                "item_cyclone" => 20.0,
                "item_wind_waker" => 25.0,
                "item_swift_blink" => 40.0,
                "item_solar_crest" => 25.0,
                "item_ancient_janggo" => 15.0,
                _ => 0.0,
            };
            if flat_bonus > other_flat {
                other_flat = flat_bonus;
            }
            let pct_bonus = match key.as_str() {
                "item_yasha" | "item_manta" => 0.06,
                "item_sange_and_yasha" | "item_yasha_and_kaya" | "item_trident" => 0.10,
                _ => 0.0,
            };
            if pct_bonus > pct_item {
                pct_item = pct_bonus;
            }
        }
        (boots_flat + other_flat, pct_item)
    }

    fn speed_modifier_pct(
        &self,
        slot: usize,
        now: f32,
        melee: bool,
    ) -> (f32, bool, bool) {
        let mut pct = 0.0f32;
        let mut has_path = false;
        let mut has_windrun = false;
        for m in &self.active_speed_mods[slot] {
            match m.name.as_str() {
                "modifier_smoke_of_deceit" => pct += 0.25,
                "modifier_path_movespeed" => has_path = true,
                "modifier_bounty_hunter_wind_walk" => {
                    let bonus = match m.level {
                        1 => 0.09,
                        2 => 0.12,
                        3 => 0.15,
                        _ => 0.18,
                    };
                    pct += bonus;
                }
                "modifier_windrunner_windrun" => {
                    pct += 0.50;
                    has_windrun = true;
                }
                "modifier_windrunner_tailwind_counter" => {
                    let remaining = (m.add_time + 2.5) - now;
                    let k = (remaining / 1.25).clamp(0.0, 1.0);
                    pct += 0.35 * k;
                }
                "modifier_queenofpain_shadow_strike" => {
                    let slow = match m.level {
                        1 => 0.25,
                        2 => 0.35,
                        3 => 0.45,
                        _ => 0.55,
                    };
                    let elapsed = (now - m.add_time).max(0.0);
                    let x = (elapsed + 1e-4).floor();
                    let f = x / 13.0;
                    pct -= slow * (-1.28 * f * (f + 2.0)).exp();
                }
                "modifier_sand_king_scorpion_strike_slow" => {
                    let slow = match m.level {
                        1 => 0.10,
                        2 => 0.12,
                        3 => 0.14,
                        _ => 0.16,
                    };
                    pct -= slow;
                }
                "modifier_techies_sticky_bomb_slow" => {
                    let slow = match m.level {
                        1 => 0.25,
                        2 => 0.35,
                        3 => 0.45,
                        _ => 0.55,
                    };
                    pct -= slow;
                }
                "modifier_techies_sticky_bomb_slow_secondary"
                | "modifier_techies_sticky_bomb_secondary" => {
                    let slow = match m.level {
                        1 => 0.15,
                        2 => 0.25,
                        3 => 0.35,
                        _ => 0.45,
                    };
                    pct -= slow;
                }
                "modifier_item_blood_grenade_debuff" => pct -= 0.15,
                "modifier_eimermole_miners_slam_slow" => pct -= 1.0,
                "modifier_windrunner_powershot_slow" => {
                    let slow = match m.level {
                        1 => 0.20,
                        2 => 0.26,
                        3 => 0.32,
                        _ => 0.38,
                    };
                    pct -= slow;
                }
                "modifier_item_phase_boots_active" => {
                    pct += if melee { 0.20 } else { 0.10 };
                }
                "modifier_bristleback_bristleback_active" => pct -= 0.40,
                _ => {}
            }
        }
        (pct, has_path, has_windrun)
    }

    fn update_raw_order_sample(
        &mut self,
        tick: u32,
        slot: i8,
        msg: &CDotaUserMsgSpectatorPlayerUnitOrders,
        raw_pos: Option<(f32, f32, f32)>,
        norm_pos: (f32, f32, f32),
        ability_ent: i32,
        ability_slot: i8,
        ability_name: &str,
    ) {
        if let Some((rx, ry, rz)) = raw_pos {
            let raw = [rx, ry, rz];
            let norm = [norm_pos.0, norm_pos.1, norm_pos.2];
            for i in 0..3 {
                if raw[i] < self.order_raw_pos_min[i] {
                    self.order_raw_pos_min[i] = raw[i];
                }
                if raw[i] > self.order_raw_pos_max[i] {
                    self.order_raw_pos_max[i] = raw[i];
                }
                if norm[i] < self.order_norm_pos_min[i] {
                    self.order_norm_pos_min[i] = norm[i];
                }
                if norm[i] > self.order_norm_pos_max[i] {
                    self.order_norm_pos_max[i] = norm[i];
                }
            }
            self.order_pos_count += 1;
        }
        if raw_pos.is_some() && self.sample_raw_orders.len() < 12 {
            let (rx, ry, rz) = raw_pos.unwrap();
            self.sample_raw_orders.push(RawOrderSample {
                tick,
                slot,
                order_type: msg.order_type.unwrap_or(0),
                entindex: msg.entindex,
                units: msg.units.clone(),
                target_ent: msg.target_index.unwrap_or(0),
                ability_ent,
                raw_x: rx,
                raw_y: ry,
                raw_z: rz,
                target_x: norm_pos.0,
                target_y: norm_pos.1,
                target_z: norm_pos.2,
                has_position: true,
                ability_slot,
                ability_name: ability_name.to_string(),
            });
        }
    }

    fn capture_tick(
        &mut self,
        ctx: &Context,
        tick: u32,
        game_time_sec: f32,
        raw_time: f32,
        game_state: u8,
    ) -> TickRecord {
        let mut rec = TickRecord {
            tick,
            game_time_sec,
            game_state,
            ..Default::default()
        };
        let prev_xy: Option<[[f32; 2]; NUM_HEROES]> =
            self.snapshots.last().map(|prev| {
                let mut out = [[0.0f32; 2]; NUM_HEROES];
                for (s, h) in prev.heroes.iter().enumerate() {
                    out[s] = [h.x, h.y];
                }
                out
            });

        let pr = ctx.entities().get_by_class_name("CDOTA_PlayerResource").ok();
        let data_rad = ctx.entities().get_by_class_name("CDOTA_DataRadiant").ok();
        let data_dire = ctx.entities().get_by_class_name("CDOTA_DataDire").ok();

        for slot in 0..NUM_HEROES {
            let mut ht = HeroTick::default();

            if let Some(ref pr_e) = pr {
                ht.kills = eq_i32(pr_e, &format!("m_vecPlayerTeamData.{:04}.m_iKills", slot))
                    .unwrap_or(0)
                    .max(0) as u32;
                ht.deaths = eq_i32(pr_e, &format!("m_vecPlayerTeamData.{:04}.m_iDeaths", slot))
                    .unwrap_or(0)
                    .max(0) as u32;
                ht.respawn_sec =
                    eq_i32(pr_e, &format!("m_vecPlayerTeamData.{:04}.m_iRespawnSeconds", slot))
                        .unwrap_or(0);
            }

            let td = if slot < 5 { data_rad } else { data_dire };
            let local_i = if slot < 5 { slot } else { slot - 5 };
            if let Some(ref td_e) = td {
                let nw = eq_i32(td_e, &format!("m_vecDataTeam.{:04}.m_iNetWorth", local_i))
                    .unwrap_or(0);
                let rg = eq_i32(td_e, &format!("m_vecDataTeam.{:04}.m_iReliableGold", local_i))
                    .unwrap_or(0);
                let ug = eq_i32(td_e, &format!("m_vecDataTeam.{:04}.m_iUnreliableGold", local_i))
                    .unwrap_or(0);
                let lh = eq_i32(td_e, &format!("m_vecDataTeam.{:04}.m_iLastHitCount", local_i))
                    .unwrap_or(0);
                let dn = eq_i32(td_e, &format!("m_vecDataTeam.{:04}.m_iDenyCount", local_i))
                    .unwrap_or(0);
                ht.net_worth = nw;
                ht.gold = rg.saturating_add(ug);
                ht.cs = lh.max(0) as u32;
                ht.denies = dn.max(0) as u32;
            }

            if let Some(eidx) = self.hero_ent_idx[slot] {
                if let Ok(hero) = ctx.entities().get_by_index(eidx as usize) {
                    if let Some((x, y, z)) = get_world_pos(&hero) {
                        ht.x = x;
                        ht.y = y;
                        ht.z = z;
                    }
                    ht.yaw_rad = get_yaw_rad(&hero);
                    ht.hp = eq_i32(&hero, "m_iHealth").unwrap_or(0).max(0) as f32;
                    ht.max_hp = eq_i32(&hero, "m_iMaxHealth").unwrap_or(1).max(1) as f32;
                    ht.mp = eq_f32(&hero, "m_flMana").unwrap_or(0.0);
                    ht.max_mp = eq_f32(&hero, "m_flMaxMana").unwrap_or(1.0).max(1.0);
                    ht.armor = eq_f32(&hero, "m_flPhysicalArmorValue").unwrap_or(0.0);
                    let base_ms =
                        eq_i32(&hero, "m_iMoveSpeed").unwrap_or(300).max(1) as f32;
                    let atk_caps = eq_u32(&hero, "m_iAttackCapabilities").unwrap_or(1);
                    let melee = (atk_caps & 2) == 0;
                    let (flat_items, pct_items) =
                        self.hero_item_speed_bonuses(ctx, &hero, melee);
                    let (pct_mods, has_path, has_windrun) =
                        self.speed_modifier_pct(slot, game_time_sec, melee);
                    let mut eff_ms =
                        (base_ms + flat_items) * (1.0 + pct_items + pct_mods);
                    let mut stream_flat = 0.0f32;
                    if has_path {
                        if let Some(prev) = prev_xy {
                            let (fx, fy) = (ht.x - prev[slot][0], ht.y - prev[slot][1]);
                            if fx * fx + fy * fy > 1.0 {
                                if let Some((sx, sy)) = stream_flow_dir(ht.x, ht.y) {
                                    if fx * sx + fy * sy > 0.0 {
                                        stream_flat = 150.0;
                                    }
                                }
                            }
                        }
                    }
                    eff_ms += stream_flat;
                    let cap = if stream_flat > 0.0 || has_windrun {
                        600.0
                    } else {
                        550.0
                    };
                    ht.move_speed = eff_ms.clamp(100.0, cap);
                    ht.level = eq_i32(&hero, "m_iCurrentLevel").unwrap_or(1).max(0) as u32;
                    ht.xp = eq_i32(&hero, "m_iCurrentXP").unwrap_or(0).max(0) as u32;
                    let life = eq_u8(&hero, "m_lifeState").unwrap_or(0);
                    ht.alive = if life == 0 { 1 } else { 0 };
                    ht.unit_state64 = eq_u64(&hero, "m_nUnitState64").unwrap_or(0);

                    for ab_i in 0..4usize {
                        let ah = eq_u32(&hero, &format!("m_vecAbilities.{:04}", ab_i))
                            .or_else(|| eq_u32(&hero, &format!("m_hAbilities.{:04}", ab_i)));
                        if let Some(ah) = ah {
                            if ah != u32::MAX && ah != 16_777_215 {
                                let ae_idx = (ah & 0x3FFF) as usize;
                                if let Ok(ab_e) = ctx.entities().get_by_index(ae_idx) {
                                    let cd_val = eq_f32(&ab_e, "m_fCooldown").unwrap_or(0.0);
                                    let cd_rem = if cd_val > 360.0 && cd_val > raw_time {
                                        (cd_val - raw_time).max(0.0)
                                    } else {
                                        cd_val.max(0.0)
                                    };
                                    ht.cd[ab_i] = cd_rem;
                                    let lvl = eq_i32(&ab_e, "m_iLevel").unwrap_or(0).clamp(0, 20);
                                    ht.ability_lvl[ab_i] = lvl as u8;
                                }
                            }
                        }
                    }
                }
            }
            rec.heroes[slot] = ht;
        }

        let mut lane_creeps: Vec<CreepRecord> = Vec::with_capacity(48);
        let mut neutral_creeps: Vec<CreepRecord> = Vec::with_capacity(96);
        let mut roshan: Option<RoshanState> = None;

        for e in ctx.entities().iter() {
            let cname = e.class().name();
            if cname == "CDOTA_BaseNPC_Tower" || cname == "CDOTA_BaseNPC_Fort" {
                let eidx = e.index() as usize;
                let mapped = if let Some(&cached) = self.building_cache.get(&eidx) {
                    cached
                } else {
                    let team = eq_u8(e, "m_iTeamNum").unwrap_or(0);
                    let bname = resolve_entity_name(ctx, e);
                    let slot = building_slot(&bname, team);
                    let v = slot.map(|s| (team, s));
                    self.building_cache.insert(eidx, v);
                    v
                };
                if let Some((_team, slot)) = mapped {
                    let life = eq_u8(e, "m_lifeState").unwrap_or(0);
                    let hp = eq_i32(e, "m_iHealth").unwrap_or(0).max(0) as f32;
                    let max_hp = eq_i32(e, "m_iMaxHealth").unwrap_or(1).max(1) as f32;
                    rec.buildings[slot] = BuildingState {
                        hp,
                        max_hp,
                        alive: if life == 0 { 1 } else { 0 },
                        _pad: [0; 3],
                    };
                }
            } else if cname == "CDOTA_BaseNPC_Creep_Lane"
                || cname == "CDOTA_BaseNPC_Creep_Siege"
                || cname == "CDOTA_BaseNPC_Creep_Neutral"
            {
                let life = eq_u8(e, "m_lifeState").unwrap_or(2);
                if life != 0 {
                    continue;
                }
                let team = eq_u8(e, "m_iTeamNum").unwrap_or(0);
                let is_neutral = if cname == "CDOTA_BaseNPC_Creep_Neutral" {
                    1u8
                } else {
                    if team != 2 && team != 3 {
                        continue;
                    }
                    0u8
                };
                // DOTA_UNIT_CAP_MELEE_ATTACK = 1, DOTA_UNIT_CAP_RANGED_ATTACK = 2.
                let atk_caps = eq_u32(e, "m_iAttackCapabilities").unwrap_or(0);
                let is_ranged = if cname == "CDOTA_BaseNPC_Creep_Siege"
                    || (atk_caps & 2) != 0
                    || eq_bool(e, "m_bIsRanged").unwrap_or(false)
                {
                    1u8
                } else {
                    0u8
                };
                if let Some((x, y, _z)) = get_world_pos(e) {
                    let hp = eq_i32(e, "m_iHealth").unwrap_or(0).max(0) as f32;
                    let max_hp = eq_i32(e, "m_iMaxHealth").unwrap_or(1).max(1) as f32;
                    let rec_creep = CreepRecord {
                        ent_index: e.index() as u32,
                        team,
                        is_neutral,
                        is_ranged,
                        _pad: 0,
                        x,
                        y,
                        hp,
                        max_hp,
                    };
                    if is_neutral != 0 {
                        neutral_creeps.push(rec_creep);
                    } else {
                        lane_creeps.push(rec_creep);
                    }
                }
            } else if cname == "CDOTA_Unit_Roshan" {
                let life = eq_u8(e, "m_lifeState").unwrap_or(0);
                let (x, y) = get_world_pos(e)
                    .map(|(x, y, _)| (x, y))
                    .unwrap_or((0.0, 0.0));
                let hp = eq_i32(e, "m_iHealth").unwrap_or(0).max(0) as f32;
                let max_hp = eq_i32(e, "m_iMaxHealth").unwrap_or(1).max(1) as f32;
                roshan = Some(RoshanState {
                    alive: if life == 0 { 1 } else { 0 },
                    _pad: [0; 3],
                    x,
                    y,
                    hp,
                    max_hp,
                });
            }
        }

        if let Some(r) = roshan {
            rec.roshan = r;
        }

        lane_creeps.sort_by_key(|c| c.ent_index);
        neutral_creeps.sort_by_key(|c| c.ent_index);
        let total = lane_creeps.len() + neutral_creeps.len();
        // Prioritize lane creeps (always relevant to laning parity), then fill
        // remaining capacity up to 96 with neutral creeps; within each group keep
        // deterministic ascending ent_index order.
        let mut selected: Vec<CreepRecord> =
            Vec::with_capacity(total.min(MAX_CREEPS_PER_TICK));
        let take_lane = lane_creeps.len().min(MAX_CREEPS_PER_TICK);
        selected.extend_from_slice(&lane_creeps[..take_lane]);
        let remaining = MAX_CREEPS_PER_TICK - selected.len();
        let take_neutral = neutral_creeps.len().min(remaining);
        selected.extend_from_slice(&neutral_creeps[..take_neutral]);
        if total > MAX_CREEPS_PER_TICK {
            self.creeps_truncated += (total - MAX_CREEPS_PER_TICK) as u32;
        }
        self.max_creeps_per_tick = self.max_creeps_per_tick.max(total as u32);
        rec.creep_offset = self.creeps.len() as u32;
        rec.creep_count = selected.len() as u16;
        self.creeps.extend_from_slice(&selected);
        rec
    }

    /// Resample raw demo snapshots (15 Hz in Source 2 Dota 2 replays: command
    /// ticks advance by 2) into a strictly 30 Hz timeline covering every raw
    /// tick inside [start_sec, end_sec]. Intermediate odd ticks linearly
    /// interpolate hero x/y/z + yaw (shortest arc), Roshan/creep x/y when the
    /// same entity is alive in both bracketing snapshots; discrete state
    /// (hp/mp/gold/cd/ability_lvl/...) holds the preceding snapshot's values.
    fn finalize_timeline(&mut self) {
        let raw_ticks = std::mem::take(&mut self.snapshots);
        let raw_creeps = std::mem::take(&mut self.creeps);
        let mut ticks: Vec<TickRecord> = Vec::with_capacity(
            raw_ticks
                .last()
                .zip(raw_ticks.first())
                .map(|(a, b)| a.tick.saturating_sub(b.tick) as usize + 1)
                .unwrap_or(0),
        );
        let mut creeps: Vec<CreepRecord> = Vec::with_capacity(raw_creeps.len() * 2);
        self.interpolated_ticks = 0;
        let start_sec = self.start_sec;
        let end_sec = self.end_sec;
        let in_window = move |t: f32| -> bool {
            t >= start_sec - 1e-4 && t <= end_sec + 1e-4
        };

        for i in 0..raw_ticks.len() {
            let prev = &raw_ticks[i];
            let next_opt = raw_ticks.get(i + 1);
            let dt = next_opt
                .map(|n| n.tick.saturating_sub(prev.tick))
                .unwrap_or(1);
            let steps = if next_opt.is_some() { dt.max(1) } else { 1 };
            let p_cstart = prev.creep_offset as usize;
            let p_ccount = prev.creep_count as usize;
            let prev_creeps = &raw_creeps[p_cstart..p_cstart + p_ccount];
            let next_creeps: &[CreepRecord] = if let Some(next) = next_opt {
                let n_cstart = next.creep_offset as usize;
                let n_ccount = next.creep_count as usize;
                &raw_creeps[n_cstart..n_cstart + n_ccount]
            } else {
                &[]
            };
            let mut next_creep_map: HashMap<u32, CreepRecord> = HashMap::new();
            if next_opt.is_some() {
                for &c in next_creeps {
                    next_creep_map.insert(c.ent_index, c);
                }
            }

            for k in 0..steps {
                if k == 0 {
                    if !in_window(prev.game_time_sec) {
                        continue;
                    }
                    let mut rec = *prev;
                    let c_start = creeps.len() as u32;
                    creeps.extend_from_slice(prev_creeps);
                    rec.creep_offset = c_start;
                    rec.creep_count = prev_creeps.len() as u16;
                    ticks.push(rec);
                    continue;
                }
                let Some(next) = next_opt else {
                    break;
                };
                let alpha = k as f32 / dt as f32;
                let tick = prev.tick + k;
                let game_time =
                    prev.game_time_sec + (next.game_time_sec - prev.game_time_sec) * alpha;
                if !in_window(game_time) {
                    continue;
                }
                let mut rec = *prev;
                rec.tick = tick;
                rec.game_time_sec = game_time;
                rec.game_state = prev.game_state;

                // Roshan position (only when alive in both snapshots).
                if prev.roshan.alive != 0 && next.roshan.alive != 0 {
                    rec.roshan.x = lerp(prev.roshan.x, next.roshan.x, alpha);
                    rec.roshan.y = lerp(prev.roshan.y, next.roshan.y, alpha);
                }

                // Hero kinematics (x/y/z linear, yaw shortest arc).
                for s in 0..NUM_HEROES {
                    let a = &prev.heroes[s];
                    let b = &next.heroes[s];
                    let h = &mut rec.heroes[s];
                    h.x = lerp(a.x, b.x, alpha);
                    h.y = lerp(a.y, b.y, alpha);
                    h.z = lerp(a.z, b.z, alpha);
                    h.yaw_rad = lerp_angle(a.yaw_rad, b.yaw_rad, alpha);
                }

                // Creeps: match by ent_index, interpolate x/y, keep hp/team etc.
                let c_start = creeps.len() as u32;
                for pc in prev_creeps {
                    let mut c = *pc;
                    if let Some(nc) = next_creep_map.get(&pc.ent_index) {
                        c.x = lerp(pc.x, nc.x, alpha);
                        c.y = lerp(pc.y, nc.y, alpha);
                    }
                    creeps.push(c);
                }
                rec.creep_offset = c_start;
                rec.creep_count = prev_creeps.len() as u16;
                self.interpolated_ticks += 1;
                ticks.push(rec);
            }
        }

        self.raw_snapshot_count = ticks.len() as u32 - self.interpolated_ticks;
        self.ticks = ticks;
        self.creeps = creeps;
    }
}

#[inline]
fn lerp(a: f32, b: f32, t: f32) -> f32 {
    a + (b - a) * t
}

#[inline]
fn lerp_angle(a: f32, b: f32, t: f32) -> f32 {
    use std::f32::consts::{PI, TAU};
    let mut d = (b - a).rem_euclid(TAU);
    if d > PI {
        d -= TAU;
    }
    let mut r = (a + d * t).rem_euclid(TAU);
    if r > PI {
        r -= TAU;
    }
    r
}

#[observer]
#[uses_entities]
#[uses_string_tables]
#[uses_combat_log]
impl ReplayExtract {
    #[on_tick_start]
    fn on_tick_start(&mut self, ctx: &Context) -> ObserverResult {
        let tick = ctx.tick();
        if tick == u32::MAX {
            return Ok(());
        }
        self.current_tick_in_window = false;

        // Resolve hero metadata from CDOTA_PlayerResource for all ticks (cheap);
        // this guarantees slots/names/hero_ids are known before the window starts.
        self.refresh_hero_meta(ctx);

        let Ok(gr) = ctx.entities().get_by_class_name("CDOTAGamerulesProxy") else {
            return Ok(());
        };
        let game_state_i = eq_i32(&gr, "m_pGameRules.m_nGameState").unwrap_or(0);

        let paused_ticks = eq_i32(&gr, "m_pGameRules.m_nTotalPausedTicks")
            .unwrap_or(0)
            .max(0) as u32;
        let raw_time = tick.saturating_sub(paused_ticks) as f32 / TICK_RATE;
        let start_t = eq_f32(&gr, "m_pGameRules.m_flGameStartTime").unwrap_or(0.0);
        let pregame_t = eq_f32(&gr, "m_pGameRules.m_flPreGameStartTime").unwrap_or(0.0);
        if start_t > 0.0 {
            self.game_start_time = start_t;
        }
        let game_time_sec = if self.game_start_time > 0.0 {
            raw_time - self.game_start_time
        } else if pregame_t > 0.0 {
            (raw_time - pregame_t) - 90.0
        } else {
            -90.0
        };
        self.cur_game_time = game_time_sec;
        if !(4..=5).contains(&game_state_i) {
            return Ok(());
        }

        let in_window = game_time_sec >= self.start_sec - 1e-4
            && game_time_sec <= self.end_sec + 1e-4;
        // Capture one-second lookahead/lookbehind raw snapshots so boundary
        // 30 Hz ticks inside [start_sec, end_sec] can be interpolated cleanly.
        let near_window = game_time_sec >= self.start_sec - 1.0
            && game_time_sec <= self.end_sec + 1.0;
        if !near_window {
            return Ok(());
        }

        let record = self.capture_tick(
            ctx,
            tick,
            game_time_sec,
            raw_time,
            game_state_i.clamp(0, 255) as u8,
        );
        self.snapshots.push(record);
        self.current_tick_in_window = in_window;
        Ok(())
    }

    #[on_message]
    fn on_orders(
        &mut self,
        ctx: &Context,
        msg: CDotaUserMsgSpectatorPlayerUnitOrders,
    ) -> ObserverResult {
        if !self.current_tick_in_window {
            return Ok(());
        }
        let tick = ctx.tick();
        let slot = self
            .slot_from_ent(msg.entindex.unwrap_or(-1))
            .or_else(|| msg.units.iter().find_map(|&u| self.slot_from_ent(u)));
        let slot_i8 = slot.map(|s| s as i8).unwrap_or(-1);
        let target_slot = self
            .slot_from_ent(msg.target_index.unwrap_or(-1))
            .map(|s| s as i8)
            .unwrap_or(-1);
        let ability_ent = msg.ability_id.unwrap_or(-1);

        let mut ability_slot: i8 = -1;
        let mut ability_entity_idx: Option<usize> = if ability_ent >= 0 {
            Some(ability_ent as usize)
        } else {
            None
        };
        if let Some(s) = slot {
            if ability_ent >= 0 {
                if let Some(he) = self.hero_ent_idx[s] {
                    if let Ok(hero) = ctx.entities().get_by_index(he as usize) {
                        for ab_i in 0..6usize {
                            let ah = eq_u32(&hero, &format!("m_vecAbilities.{:04}", ab_i))
                                .or_else(|| {
                                    eq_u32(&hero, &format!("m_hAbilities.{:04}", ab_i))
                                });
                            if let Some(ah) = ah {
                                if ah != u32::MAX && ah != 16_777_215 {
                                    let idx = (ah & 0x3FFF) as usize;
                                    if idx as i32 == ability_ent {
                                        ability_slot = ab_i as i8;
                                        ability_entity_idx = Some(idx);
                                        break;
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
        let ability_name = ability_entity_idx
            .and_then(|idx| ctx.entities().get_by_index(idx).ok())
            .map(|e| resolve_entity_name(ctx, &e))
            .unwrap_or_default();
        let ability_name_id = self.strings.intern(&ability_name);

        let raw_pos = msg
            .position
            .as_ref()
            .map(|p| (p.x.unwrap_or(0.0), p.y.unwrap_or(0.0), p.z.unwrap_or(0.0)));
        let raw_xyz = raw_pos.unwrap_or((0.0, 0.0, 0.0));
        let (tx, ty, tz) = if raw_pos.is_some() {
            normalize_order_pos(raw_xyz.0, raw_xyz.1, raw_xyz.2)
        } else {
            (0.0, 0.0, 0.0)
        };

        self.update_raw_order_sample(
            tick,
            slot_i8,
            &msg,
            raw_pos,
            (tx, ty, tz),
            ability_ent,
            ability_slot,
            &ability_name,
        );

        let order_type = msg.order_type.unwrap_or(0);
        *self.orders_by_type.entry(order_type).or_insert(0) += 1;

        self.orders.push(OrderRecord {
            tick,
            order_type,
            target_x: tx,
            target_y: ty,
            target_z: tz,
            target_ent: msg.target_index.unwrap_or(0),
            ability_ent,
            ability_name_id,
            slot: slot_i8,
            target_slot,
            ability_slot,
            queue: msg.queue.unwrap_or(false) as u8,
            _pad: 0,
        });
        Ok(())
    }

    #[on_combat_log]
    fn on_combat_log(&mut self, ctx: &Context, entry: &CombatLogEntry) -> ObserverResult {
        let tick = ctx.tick();
        let log = entry.log();
        let cl_type = match entry.r#type() {
            DotaCombatlogTypes::DotaCombatlogDamage => 1u8,
            DotaCombatlogTypes::DotaCombatlogHeal => 2,
            DotaCombatlogTypes::DotaCombatlogModifierAdd => 3,
            DotaCombatlogTypes::DotaCombatlogModifierRemove => 4,
            DotaCombatlogTypes::DotaCombatlogDeath => 5,
            DotaCombatlogTypes::DotaCombatlogAbility
            | DotaCombatlogTypes::DotaCombatlogAbilityTrigger => 6,
            DotaCombatlogTypes::DotaCombatlogItem => 7,
            DotaCombatlogTypes::DotaCombatlogGold => 8,
            DotaCombatlogTypes::DotaCombatlogXp => 9,
            _ => 0,
        };
        let attacker_name = entry.attacker_name().unwrap_or("");
        let target_name = entry.target_name().unwrap_or("");
        let inflictor_name = entry.inflictor_name().unwrap_or("");

        let attacker_slot = self
            .hero_name_to_slot
            .get(attacker_name)
            .map(|&s| s as i8)
            .unwrap_or(-1);
        let target_slot = self
            .hero_name_to_slot
            .get(target_name)
            .map(|&s| s as i8)
            .unwrap_or(-1);
        if matches!(cl_type, 3 | 4 | 5) && target_slot >= 0 {
            self.apply_speed_mod_event(
                ctx,
                cl_type,
                target_slot as usize,
                attacker_slot,
                inflictor_name,
            );
        }
        if !self.current_tick_in_window {
            return Ok(());
        }
        if attacker_slot >= 0 {
            self.combat_log_attacker_slot += 1;
        }
        if target_slot >= 0 {
            self.combat_log_target_slot += 1;
        }
        self.combat_log_by_type[cl_type as usize] += 1;

        let attacker_name_id = self.strings.intern(attacker_name);
        let target_name_id = self.strings.intern(target_name);
        let inflictor_name_id = self.strings.intern(inflictor_name);

        let value = log.value.unwrap_or(0) as i32;
        let damage_type = log.damage_type.unwrap_or(0).min(255) as u8;
        let health_after = log.health.unwrap_or(0);

        self.combat_log.push(CombatLogRecord {
            tick,
            value,
            health_after,
            attacker_name_id,
            target_name_id,
            inflictor_name_id,
            cl_type,
            attacker_slot,
            target_slot,
            damage_type,
            _pad: 0,
        });
        Ok(())
    }
}

// ---------------------------------------------------------------------------
// Writer
// ---------------------------------------------------------------------------

struct WrittenLayout {
    header: Header,
    header_json_len: u32,
    file_size_bytes: u64,
}

fn build_header(
    ext: &ReplayExtract,
    struct_sizes: &StructSizes,
    offsets: [u64; 4],
    file_size_bytes: u64,
) -> Header {
    let start_tick = ext.ticks.first().map(|t| t.tick).unwrap_or(0);
    let end_tick = ext.ticks.last().map(|t| t.tick).unwrap_or(0);
    let first_time = ext.ticks.first().map(|t| t.game_time_sec).unwrap_or(0.0);
    let last_time = ext.ticks.last().map(|t| t.game_time_sec).unwrap_or(0.0);
    let heroes: Vec<HeroInfo> = (0..NUM_HEROES)
        .map(|slot| HeroInfo {
            slot: slot as u8,
            team: if slot < 5 { 2 } else { 3 },
            hero_id: ext.hero_ids[slot],
            npc_name: ext.hero_names[slot].clone(),
            ent_index: ext.hero_ent_idx[slot].unwrap_or(u32::MAX),
        })
        .collect();
    Header {
        match_id: ext.match_id,
        tick_rate: TICK_RATE,
        start_tick,
        end_tick,
        start_sec: ext.start_sec,
        end_sec: ext.end_sec,
        first_game_time_sec: first_time,
        last_game_time_sec: last_time,
        num_ticks: ext.ticks.len() as u32,
        num_creeps: ext.creeps.len() as u32,
        num_orders: ext.orders.len() as u32,
        num_combat_events: ext.combat_log.len() as u32,
        raw_snapshot_ticks: ext.raw_snapshot_count,
        interpolated_ticks: ext.interpolated_ticks,
        ticks_offset: offsets[0],
        creeps_offset: offsets[1],
        orders_offset: offsets[2],
        combat_log_offset: offsets[3],
        file_size_bytes,
        struct_sizes: struct_sizes.clone(),
        heroes,
        order_pos_mode: ORDER_POS_MODE.to_string(),
        order_pos_shift: [ORDER_POS_SHIFT_X, ORDER_POS_SHIFT_Y, ORDER_POS_SHIFT_Z],
        strings: ext.strings.strings.clone(),
    }
}

fn write_d2rep(ext: &ReplayExtract, out_path: &Path) -> Result<WrittenLayout> {
    let struct_sizes = StructSizes {
        tick_record: std::mem::size_of::<TickRecord>() as u32,
        hero_tick: std::mem::size_of::<HeroTick>() as u32,
        building_state: std::mem::size_of::<BuildingState>() as u32,
        roshan_state: std::mem::size_of::<RoshanState>() as u32,
        creep_record: std::mem::size_of::<CreepRecord>() as u32,
        order_record: std::mem::size_of::<OrderRecord>() as u32,
        combat_log_record: std::mem::size_of::<CombatLogRecord>() as u32,
    };
    let ticks_bytes = ext.ticks.len() as u64 * struct_sizes.tick_record as u64;
    let creeps_bytes = ext.creeps.len() as u64 * struct_sizes.creep_record as u64;
    let orders_bytes = ext.orders.len() as u64 * struct_sizes.order_record as u64;
    let combat_bytes = ext.combat_log.len() as u64 * struct_sizes.combat_log_record as u64;

    let mut data_offset: u64 = 12;
    let mut header_json: Vec<u8> = Vec::new();
    let mut final_header: Option<Header> = None;
    for _ in 0..16 {
        let offsets = [
            data_offset,
            data_offset + ticks_bytes,
            data_offset + ticks_bytes + creeps_bytes,
            data_offset + ticks_bytes + creeps_bytes + orders_bytes,
        ];
        let file_size = offsets[3] + combat_bytes;
        let header = build_header(ext, &struct_sizes, offsets, file_size);
        let json = serde_json::to_vec(&header)?;
        let new_data_offset = align_up_8(12 + json.len() as u64);
        if new_data_offset == data_offset {
            header_json = json;
            final_header = Some(header);
            break;
        }
        data_offset = new_data_offset;
    }
    let header = final_header.ok_or_else(|| anyhow::anyhow!("header offset fixed-point failed"))?;
    let pad_len = data_offset as usize - 12 - header_json.len();
    header_json.extend(std::iter::repeat(b' ').take(pad_len));
    let header_json_len = (data_offset - 12) as u32;
    let file_size_bytes = data_offset + ticks_bytes + creeps_bytes + orders_bytes + combat_bytes;

    if let Some(parent) = out_path.parent() {
        if !parent.as_os_str().is_empty() {
            fs::create_dir_all(parent)?;
        }
    }
    let mut writer = BufWriter::new(File::create(out_path)?);
    writer.write_all(D2RP_MAGIC)?;
    writer.write_all(&D2RP_VERSION.to_le_bytes())?;
    writer.write_all(&header_json_len.to_le_bytes())?;
    writer.write_all(&header_json)?;
    writer.write_all(bytemuck::cast_slice(&ext.ticks))?;
    writer.write_all(bytemuck::cast_slice(&ext.creeps))?;
    writer.write_all(bytemuck::cast_slice(&ext.orders))?;
    writer.write_all(bytemuck::cast_slice(&ext.combat_log))?;
    writer.flush()?;

    Ok(WrittenLayout {
        header,
        header_json_len,
        file_size_bytes,
    })
}

// ---------------------------------------------------------------------------
// CLI
// ---------------------------------------------------------------------------

#[derive(ClapParser)]
#[command(
    name = "replay_extract",
    about = "Extract a 30 Hz tick-by-tick Dota 2 .dem trace into a compact .d2rep binary"
)]
struct Cli {
    /// Input replay (.dem, .dem.zst, or .dem.bz2)
    #[arg(long)]
    input: PathBuf,
    /// Output .d2rep path
    #[arg(long)]
    out: PathBuf,
    /// Start game time in seconds (inclusive)
    #[arg(long, default_value_t = -30.0, allow_hyphen_values = true)]
    start_sec: f32,
    /// End game time in seconds (inclusive)
    #[arg(long, default_value_t = 240.0, allow_hyphen_values = true)]
    end_sec: f32,
    /// Optional path for a human-readable JSON run summary
    #[arg(long)]
    summary_json: Option<PathBuf>,
    /// Optional override for match_id (default: leading digits of input filename)
    #[arg(long)]
    match_id: Option<i64>,
}

fn main() -> Result<()> {
    let cli = Cli::parse();
    let t_parse = Instant::now();
    let raw = fs::read(&cli.input)
        .with_context(|| format!("read input {}", cli.input.display()))?;
    let dem_bytes = decompress_replay_bytes(&raw).context("decompress replay")?;
    let match_id = cli
        .match_id
        .unwrap_or_else(|| parse_match_id_from_path(&cli.input));

    let mut parser = Parser::from_slice(&dem_bytes).context("init source2-demo parser")?;
    let obs = parser.register_observer::<ReplayExtract>();
    obs.borrow_mut()
        .configure(match_id, cli.start_sec, cli.end_sec);
    parser.run_to_end().context("run parser to end")?;
    {
        let mut ext = obs.borrow_mut();
        ext.finalize_timeline();
    }
    let parse_ms = t_parse.elapsed().as_millis() as u64;

    let t_write = Instant::now();
    let ext = obs.borrow();
    let layout = write_d2rep(&ext, &cli.out)?;
    let write_ms = t_write.elapsed().as_millis() as u64;

    let header = &layout.header;
    println!(
        "wrote {}: {} ticks [{}..{}] ({:.2}s..{:.2}s; raw_snapshots={}, interpolated={}), {} creeps, {} orders, {} combat events, {} bytes",
        cli.out.display(),
        header.num_ticks,
        header.start_tick,
        header.end_tick,
        header.first_game_time_sec,
        header.last_game_time_sec,
        header.raw_snapshot_ticks,
        header.interpolated_ticks,
        header.num_creeps,
        header.num_orders,
        header.num_combat_events,
        layout.file_size_bytes
    );
    println!(
        "sections: header_json_len={} ticks@{} creeps@{} orders@{} combat_log@{} | parse_ms={} write_ms={}",
        layout.header_json_len,
        header.ticks_offset,
        header.creeps_offset,
        header.orders_offset,
        header.combat_log_offset,
        parse_ms,
        write_ms
    );
    println!(
        "orders raw position bounds: min={:?} max={:?} (n={}) mode={} shift={:?}",
        ext.order_raw_pos_min,
        ext.order_raw_pos_max,
        ext.order_pos_count,
        ORDER_POS_MODE,
        header.order_pos_shift
    );

    if let Some(summary_path) = &cli.summary_json {
        let summary = RunSummary {
            input: cli.input.display().to_string(),
            output: cli.out.display().to_string(),
            match_id,
            tick_rate: TICK_RATE,
            requested_start_sec: cli.start_sec,
            requested_end_sec: cli.end_sec,
            start_tick: header.start_tick,
            end_tick: header.end_tick,
            first_game_time_sec: header.first_game_time_sec,
            last_game_time_sec: header.last_game_time_sec,
            num_ticks: header.num_ticks,
            num_creeps: header.num_creeps,
            num_orders: header.num_orders,
            num_combat_events: header.num_combat_events,
            raw_snapshot_ticks: header.raw_snapshot_ticks,
            interpolated_ticks: header.interpolated_ticks,
            creeps_truncated: ext.creeps_truncated,
            max_creeps_per_tick: ext.max_creeps_per_tick,
            order_pos_mode: ORDER_POS_MODE.to_string(),
            order_pos_shift: [ORDER_POS_SHIFT_X, ORDER_POS_SHIFT_Y, ORDER_POS_SHIFT_Z],
            order_raw_pos_min: if ext.order_pos_count > 0 {
                ext.order_raw_pos_min
            } else {
                [0.0; 3]
            },
            order_raw_pos_max: if ext.order_pos_count > 0 {
                ext.order_raw_pos_max
            } else {
                [0.0; 3]
            },
            order_norm_pos_min: if ext.order_pos_count > 0 {
                ext.order_norm_pos_min
            } else {
                [0.0; 3]
            },
            order_norm_pos_max: if ext.order_pos_count > 0 {
                ext.order_norm_pos_max
            } else {
                [0.0; 3]
            },
            order_pos_count: ext.order_pos_count,
            orders_by_type: ext
                .orders_by_type
                .iter()
                .map(|(k, v)| (k.to_string(), *v))
                .collect(),
            combat_log_by_type: ext.combat_log_by_type,
            combat_log_entries_with_attacker_slot: ext.combat_log_attacker_slot,
            combat_log_entries_with_target_slot: ext.combat_log_target_slot,
            heroes: header.heroes.clone(),
            strings_count: header.strings.len() as u32,
            ticks_offset: header.ticks_offset,
            creeps_offset: header.creeps_offset,
            orders_offset: header.orders_offset,
            combat_log_offset: header.combat_log_offset,
            file_size_bytes: layout.file_size_bytes,
            parse_ms,
            write_ms,
            sample_raw_orders: ext.sample_raw_orders.clone(),
        };
        if let Some(parent) = summary_path.parent() {
            if !parent.as_os_str().is_empty() {
                fs::create_dir_all(parent)?;
            }
        }
        let txt = serde_json::to_string_pretty(&summary)?;
        fs::write(summary_path, txt)
            .with_context(|| format!("write summary {}", summary_path.display()))?;
    }
    Ok(())
}
