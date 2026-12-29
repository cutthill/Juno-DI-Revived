#![cfg_attr(not(debug_assertions), windows_subsystem = "windows")]

mod midi;
mod patch;
mod sysex;

use std::sync::Arc;
use std::thread;
use std::time::{Duration, SystemTime, UNIX_EPOCH};

use serde::{Deserialize, Serialize};
use tauri::State;

use crate::midi::{FullAppState, JunoMidiEngine};
use crate::patch::{
    JunoBankBackupDocument, JunoPatch, PatchSubBlock, SavedLibraryPatch, UserPatchSlot,
};
use crate::sysex::{decode_nibble4, RolandAddress, DEFAULT_DEVICE_ID};

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct BankBackupPayload {
    pub json_text: String,
    pub syx_bytes: Vec<u8>,
    pub patch_count: usize,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ImportPayloadResult {
    pub state: FullAppState,
    pub message: String,
}

#[tauri::command]
async fn get_initial_state(engine: State<'_, Arc<JunoMidiEngine>>) -> Result<FullAppState, String> {
    let eng = Arc::clone(&engine);
    tauri::async_runtime::spawn_blocking(move || {
        let already = eng
            .core
            .status
            .lock()
            .map(|s| s.is_connected)
            .unwrap_or(false);
        if !already {
            if let Ok(true) = eng.connect_ports(None, None) {
                let _ = eng.sync_from_hardware();
            }
        }
        Ok(eng.snapshot_state())
    })
    .await
    .map_err(|e| e.to_string())?
}

#[tauri::command]
async fn refresh_and_connect(
    in_index: Option<usize>,
    out_index: Option<usize>,
    engine: State<'_, Arc<JunoMidiEngine>>,
) -> Result<FullAppState, String> {
    let eng = Arc::clone(&engine);
    tauri::async_runtime::spawn_blocking(move || {
        if eng.connect_ports(in_index, out_index)? {
            let _ = eng.sync_from_hardware();
        }
        Ok(eng.snapshot_state())
    })
    .await
    .map_err(|e| e.to_string())?
}

#[tauri::command]
async fn sync_active_patch(engine: State<'_, Arc<JunoMidiEngine>>) -> Result<FullAppState, String> {
    let eng = Arc::clone(&engine);
    tauri::async_runtime::spawn_blocking(move || {
        eng.sync_from_hardware()?;
        Ok(eng.snapshot_state())
    })
    .await
    .map_err(|e| e.to_string())?
}

#[tauri::command]
fn write_patch_slice(
    sub_block: PatchSubBlock,
    offset: usize,
    bytes: Vec<u8>,
    engine: State<'_, Arc<JunoMidiEngine>>,
) -> Result<(), String> {
    let sanitized: Vec<u8> = bytes.iter().map(|b| b & 0x7F).collect();
    if let Ok(mut patch) = engine.core.active_patch.lock() {
        let buf = patch.block_mut(sub_block);
        for (i, &b) in sanitized.iter().enumerate() {
            if offset + i < buf.len() {
                buf[offset + i] = b;
            }
        }
    }
    let is_conn = engine
        .core
        .status
        .lock()
        .map(|s| s.is_connected)
        .unwrap_or(false);
    if is_conn {
        let base = engine.core.active_temp_patch_base();
        let addr = sub_block.address_from_base(base).adding_byte_offset(offset);
        let _ = engine.write_dt1_slice(addr, &sanitized);
    }
    Ok(())
}

#[tauri::command]
async fn push_patch_to_temp(
    patch: JunoPatch,
    engine: State<'_, Arc<JunoMidiEngine>>,
) -> Result<FullAppState, String> {
    let eng = Arc::clone(&engine);
    tauri::async_runtime::spawn_blocking(move || {
        if let Ok(mut ap) = eng.core.active_patch.lock() {
            *ap = patch.clone();
        }
        let (is_conn, dev) = eng
            .core
            .status
            .lock()
            .map(|s| (s.is_connected, s.device_id))
            .unwrap_or((false, DEFAULT_DEVICE_ID));
        if is_conn {
            let base = eng.core.active_temp_patch_base();
            let packets = patch.make_all_dt1_packets(dev, base);
            eng.send_bulk_packets(&packets, 22)?;
        }
        Ok(eng.snapshot_state())
    })
    .await
    .map_err(|e| e.to_string())?
}

#[tauri::command]
async fn initialize_patch(engine: State<'_, Arc<JunoMidiEngine>>) -> Result<FullAppState, String> {
    push_patch_to_temp(JunoPatch::new_init_patch(), engine).await
}

#[tauri::command]
async fn set_sound_mode(
    mode: u8,
    engine: State<'_, Arc<JunoMidiEngine>>,
) -> Result<FullAppState, String> {
    let eng = Arc::clone(&engine);
    tauri::async_runtime::spawn_blocking(move || {
        let clamped = mode.min(4);
        if let Ok(mut st) = eng.core.status.lock() {
            st.sound_mode = clamped;
        }
        let is_conn = eng
            .core
            .status
            .lock()
            .map(|s| s.is_connected)
            .unwrap_or(false);
        if is_conn {
            eng.write_dt1_slice(RolandAddress::SETUP, &[clamped])?;
            thread::sleep(Duration::from_millis(180));
            let _ = eng.sync_from_hardware();
        }
        Ok(eng.snapshot_state())
    })
    .await
    .map_err(|e| e.to_string())?
}

#[tauri::command]
fn set_keyboard_velocity(
    velocity_mode: u8,
    engine: State<'_, Arc<JunoMidiEngine>>,
) -> Result<u8, String> {
    let clamped = velocity_mode.min(127);
    if let Ok(mut st) = engine.core.status.lock() {
        st.keyboard_velocity = clamped;
    }
    let is_conn = engine
        .core
        .status
        .lock()
        .map(|s| s.is_connected)
        .unwrap_or(false);
    if is_conn {
        let addr = RolandAddress::SYSTEM_CONTROLLER.adding_byte_offset(2);
        engine.write_dt1_slice(addr, &[clamped])?;
    }
    Ok(clamped)
}

#[tauri::command]
async fn select_bank_and_program(
    bank_id: String,
    msb: u8,
    lsb: u8,
    program: u8,
    engine: State<'_, Arc<JunoMidiEngine>>,
) -> Result<FullAppState, String> {
    let eng = Arc::clone(&engine);
    tauri::async_runtime::spawn_blocking(move || {
        let pc = program & 0x7F;
        let (is_conn, mode) = eng
            .core
            .status
            .lock()
            .map(|s| (s.is_connected, s.sound_mode))
            .unwrap_or((false, 0));

        if let Ok(mut st) = eng.core.status.lock() {
            st.current_bank_id = bank_id.clone();
            st.current_program = pc;
        }

        if is_conn {
            if mode != 0 {
                let _ = eng.write_dt1_slice(RolandAddress::SETUP, &[0]);
                if let Ok(mut st) = eng.core.status.lock() {
                    st.sound_mode = 0;
                }
                thread::sleep(Duration::from_millis(120));
            }
            eng.send_bytes(&[0xB0, 0x00, msb & 0x7F], "")?;
            eng.send_bytes(&[0xB0, 0x20, lsb & 0x7F], "")?;
            eng.send_bytes(
                &[0xC0, pc],
                &format!("Select {} {:03}", bank_id, pc as usize + 1),
            )?;
            thread::sleep(Duration::from_millis(140));
            if let Some(patch) = eng.read_full_patch(RolandAddress::TEMP_PATCH_MODE_PART1) {
                if let Ok(mut ap) = eng.core.active_patch.lock() {
                    *ap = patch;
                }
            }
        }
        Ok(eng.snapshot_state())
    })
    .await
    .map_err(|e| e.to_string())?
}

#[tauri::command]
async fn scan_user_bank(
    engine: State<'_, Arc<JunoMidiEngine>>,
) -> Result<Vec<UserPatchSlot>, String> {
    let eng = Arc::clone(&engine);
    tauri::async_runtime::spawn_blocking(move || {
        let is_conn = eng
            .core
            .status
            .lock()
            .map(|s| s.is_connected)
            .unwrap_or(false);
        if !is_conn {
            return Err("Connect JUNO-Di in GENERIC USB mode to scan User Bank".to_string());
        }

        for slot in 0..128 {
            let addr = RolandAddress::user_patch(slot);
            if let Some(hdr) = eng.request_data(addr, 16, 320) {
                if hdr.len() >= 15 {
                    let s: String = hdr[0..12]
                        .iter()
                        .map(|&b| if (32..=125).contains(&b) { b as char } else { ' ' })
                        .collect();
                    let trimmed = s.trim_end().to_string();
                    let name = if trimmed.is_empty() {
                        "(Unnamed)".to_string()
                    } else {
                        trimmed
                    };
                    if let Ok(mut slots) = eng.core.user_slots.lock() {
                        slots[slot] = UserPatchSlot {
                            id: slot,
                            name,
                            category_id: hdr[12],
                            level: hdr[14],
                            is_loaded: true,
                        };
                    }
                }
            }
            eng.core.emit_ui_event("scan-progress", (slot + 1, 128));
        }

        let res = eng
            .core
            .user_slots
            .lock()
            .map(|u| u.clone())
            .unwrap_or_default();
        Ok(res)
    })
    .await
    .map_err(|e| e.to_string())?
}

#[tauri::command]
async fn write_patch_to_user_slot(
    slot_index: usize,
    patch: JunoPatch,
    engine: State<'_, Arc<JunoMidiEngine>>,
) -> Result<FullAppState, String> {
    let eng = Arc::clone(&engine);
    tauri::async_runtime::spawn_blocking(move || {
        let slot = slot_index.min(127);
        let (is_conn, dev) = eng
            .core
            .status
            .lock()
            .map(|s| (s.is_connected, s.device_id))
            .unwrap_or((false, DEFAULT_DEVICE_ID));
        if !is_conn {
            return Err("JUNO-Di is offline".to_string());
        }

        let user_base = RolandAddress::user_patch(slot);
        let packets = patch.make_all_dt1_packets(dev, user_base);
        eng.send_bulk_packets(&packets, 25)?;
        thread::sleep(Duration::from_millis(100));

        let mut confirmed_name = patch.name();
        let mut confirmed_cat = patch.category_id();
        let mut confirmed_lvl = patch.level();

        if let Some(hdr) = eng.request_data(user_base, 16, 450) {
            if hdr.len() >= 15 {
                let s: String = hdr[0..12]
                    .iter()
                    .map(|&b| if (32..=125).contains(&b) { b as char } else { ' ' })
                    .collect();
                let trimmed = s.trim_end().to_string();
                if !trimmed.is_empty() {
                    confirmed_name = trimmed;
                }
                confirmed_cat = hdr[12];
                confirmed_lvl = hdr[14];
            }
        }

        if let Ok(mut slots) = eng.core.user_slots.lock() {
            slots[slot] = UserPatchSlot {
                id: slot,
                name: confirmed_name,
                category_id: confirmed_cat,
                level: confirmed_lvl,
                is_loaded: true,
            };
        }
        if let Ok(mut ap) = eng.core.active_patch.lock() {
            *ap = patch;
        }
        if let Ok(mut st) = eng.core.status.lock() {
            st.current_bank_id = "USER".to_string();
            st.current_program = slot as u8;
        }
        let _ = eng.send_bytes(&[0xB0, 0x00, 87], "");
        let _ = eng.send_bytes(&[0xB0, 0x20, 0], "");
        let _ = eng.send_bytes(&[0xC0, slot as u8], &format!("Select U{:03}", slot + 1));

        Ok(eng.snapshot_state())
    })
    .await
    .map_err(|e| e.to_string())?
}

#[tauri::command]
async fn backup_full_user_bank(
    engine: State<'_, Arc<JunoMidiEngine>>,
) -> Result<BankBackupPayload, String> {
    let eng = Arc::clone(&engine);
    tauri::async_runtime::spawn_blocking(move || {
        let (is_conn, dev) = eng
            .core
            .status
            .lock()
            .map(|s| (s.is_connected, s.device_id))
            .unwrap_or((false, DEFAULT_DEVICE_ID));
        if !is_conn {
            return Err("Connect JUNO-Di to back up all 128 User Patches".to_string());
        }

        let mut patches = Vec::with_capacity(128);
        let mut syx_bytes = Vec::new();

        for slot in 0..128 {
            let base = RolandAddress::user_patch(slot);
            let p = eng
                .read_full_patch(base)
                .unwrap_or_else(JunoPatch::new_init_patch);
            if let Ok(mut slots) = eng.core.user_slots.lock() {
                slots[slot] = UserPatchSlot {
                    id: slot,
                    name: p.name(),
                    category_id: p.category_id(),
                    level: p.level(),
                    is_loaded: true,
                };
            }
            syx_bytes.extend(p.export_sysex_bytes(dev, base));
            patches.push(p);
            eng.core.emit_ui_event("scan-progress", (slot + 1, 128));
        }

        let doc = JunoBankBackupDocument {
            format_version: 1,
            synth_model: "Roland JUNO-Di".to_string(),
            patches,
        };
        let json_text = serde_json::to_string_pretty(&doc).map_err(|e| e.to_string())?;
        Ok(BankBackupPayload {
            json_text,
            syx_bytes,
            patch_count: 128,
        })
    })
    .await
    .map_err(|e| e.to_string())?
}

#[tauri::command]
fn export_patch_syx(patch: JunoPatch, engine: State<'_, Arc<JunoMidiEngine>>) -> Vec<u8> {
    let dev = engine
        .core
        .status
        .lock()
        .map(|s| s.device_id)
        .unwrap_or(DEFAULT_DEVICE_ID);
    patch.export_sysex_bytes(dev, RolandAddress::TEMP_PATCH_MODE_PART1)
}

#[tauri::command]
async fn import_patch_bytes(
    file_name: String,
    bytes: Vec<u8>,
    engine: State<'_, Arc<JunoMidiEngine>>,
) -> Result<ImportPayloadResult, String> {
    let eng = Arc::clone(&engine);
    tauri::async_runtime::spawn_blocking(move || {
        let now_id = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .unwrap_or_default()
            .as_millis();

        if file_name.to_ascii_lowercase().ends_with(".json") {
            if let Ok(bank) = serde_json::from_slice::<JunoBankBackupDocument>(&bytes) {
                let count = bank.patches.len();
                if let Ok(mut lib) = eng.core.local_library.lock() {
                    for (idx, p) in bank.patches.into_iter().enumerate().rev() {
                        lib.insert(
                            0,
                            SavedLibraryPatch {
                                id: format!("{}-{}", now_id, idx),
                                saved_at: format!("Imported from {}", file_name),
                                notes: format!("Slot U{:03}", idx + 1),
                                patch: p,
                            },
                        );
                    }
                }
                eng.core.persist_library();
                return Ok(ImportPayloadResult {
                    state: eng.snapshot_state(),
                    message: format!("Imported {} patches from {} into Local Library", count, file_name),
                });
            } else if let Ok(single) = serde_json::from_slice::<JunoPatch>(&bytes) {
                let name = single.name();
                if let Ok(mut lib) = eng.core.local_library.lock() {
                    lib.insert(
                        0,
                        SavedLibraryPatch {
                            id: format!("{}", now_id),
                            saved_at: file_name.clone(),
                            notes: "Imported JSON".to_string(),
                            patch: single.clone(),
                        },
                    );
                }
                eng.core.persist_library();
                if let Ok(mut ap) = eng.core.active_patch.lock() {
                    *ap = single;
                }
                return Ok(ImportPayloadResult {
                    state: eng.snapshot_state(),
                    message: format!("Imported patch '{}'", name),
                });
            }
        }

        let patch = JunoPatch::import_from_sysex_bytes(&bytes)
            .ok_or_else(|| format!("No valid JUNO-Di DT1 SysEx messages found in {}", file_name))?;
        let name = patch.name();

        if let Ok(mut lib) = eng.core.local_library.lock() {
            lib.insert(
                0,
                SavedLibraryPatch {
                    id: format!("{}", now_id),
                    saved_at: file_name.clone(),
                    notes: "Imported .syx".to_string(),
                    patch: patch.clone(),
                },
            );
        }
        eng.core.persist_library();

        let (is_conn, dev) = eng
            .core
            .status
            .lock()
            .map(|s| (s.is_connected, s.device_id))
            .unwrap_or((false, DEFAULT_DEVICE_ID));
        if let Ok(mut ap) = eng.core.active_patch.lock() {
            *ap = patch.clone();
        }
        if is_conn {
            let base = eng.core.active_temp_patch_base();
            let pkts = patch.make_all_dt1_packets(dev, base);
            let _ = eng.send_bulk_packets(&pkts, 22);
        }

        Ok(ImportPayloadResult {
            state: eng.snapshot_state(),
            message: format!("Imported and loaded '{}' from {}", name, file_name),
        })
    })
    .await
    .map_err(|e| e.to_string())?
}

#[tauri::command]
fn save_to_local_library(
    notes: String,
    patch: JunoPatch,
    engine: State<'_, Arc<JunoMidiEngine>>,
) -> Result<Vec<SavedLibraryPatch>, String> {
    let now_ms = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .unwrap_or_default()
        .as_millis();
    let entry = SavedLibraryPatch {
        id: format!("{}", now_ms),
        saved_at: "Saved locally".to_string(),
        notes,
        patch,
    };
    let mut list = engine
        .core
        .local_library
        .lock()
        .map_err(|_| "Library mutex poisoned".to_string())?;
    list.insert(0, entry);
    let out = list.clone();
    drop(list);
    engine.core.persist_library();
    Ok(out)
}

#[tauri::command]
fn delete_from_local_library(
    id: String,
    engine: State<'_, Arc<JunoMidiEngine>>,
) -> Result<Vec<SavedLibraryPatch>, String> {
    let mut list = engine
        .core
        .local_library
        .lock()
        .map_err(|_| "Library mutex poisoned".to_string())?;
    list.retain(|item| item.id != id);
    let out = list.clone();
    drop(list);
    engine.core.persist_library();
    Ok(out)
}

#[tauri::command]
fn audition_notes(
    notes: Vec<u8>,
    velocity: u8,
    duration_ms: u64,
    engine: State<'_, Arc<JunoMidiEngine>>,
) -> Result<(), String> {
    let vel = velocity.clamp(1, 127);
    for &n in &notes {
        engine.send_bytes(&[0x90, n & 0x7F, vel], "")?;
    }
    let eng_clone = Arc::clone(&engine);
    thread::spawn(move || {
        thread::sleep(Duration::from_millis(duration_ms.clamp(80, 5000)));
        for n in notes {
            let _ = eng_clone.send_bytes(&[0x80, n & 0x7F, 0], "");
        }
    });
    Ok(())
}

#[tauri::command]
fn stop_all_notes(engine: State<'_, Arc<JunoMidiEngine>>) -> Result<(), String> {
    engine.send_bytes(&[0xB0, 123, 0], "All Notes Off")?;
    engine.send_bytes(&[0xB0, 120, 0], "")?;
    Ok(())
}

#[tauri::command]
fn clear_midi_logs(engine: State<'_, Arc<JunoMidiEngine>>) {
    if let Ok(mut q) = engine.core.logs.lock() {
        q.clear();
    }
}

fn run_hardware_verification_cli() {
    println!("=== Juno DI Revived v1.0.0 (Rust + midir Cross-Platform Engine) ===");
    let engine = JunoMidiEngine::new();
    let (ins, outs) = engine.enumerate_ports();
    println!(
        "Platform: {} ({}) | MIDI Inputs: {} | MIDI Outputs: {}",
        std::env::consts::OS,
        std::env::consts::ARCH,
        ins.len(),
        outs.len()
    );
    match engine.connect_ports(None, None) {
        Ok(true) => {
            if let Err(e) = engine.sync_from_hardware() {
                eprintln!("Sync error: {e}");
                std::process::exit(1);
            }
            let snap = engine.snapshot_state();
            println!(
                "Connected: '{}' -> '{}' | ID {} | FW {} | KbdVelocity={}",
                snap.status.input_name,
                snap.status.output_name,
                snap.status.device_id + 1,
                snap.status.firmware_version,
                if snap.status.keyboard_velocity == 0 {
                    "REAL (Velocity Sensitive)".to_string()
                } else {
                    format!("FIXED ({})", snap.status.keyboard_velocity)
                }
            );
            let p = &snap.active_patch;
            println!(
                "Active Patch: '{}' (Cat={}, Level={}, MFX={})",
                p.name(),
                p.category_id(),
                p.level(),
                p.mfx[0]
            );
            for t in 0..4 {
                let tn = &p.tones[t];
                let sw = p.tmt[0x05 + t * 9] != 0;
                let wl = decode_nibble4(tn[0x2C], tn[0x2D], tn[0x2E], tn[0x2F]);
                let wr = decode_nibble4(tn[0x30], tn[0x31], tn[0x32], tn[0x33]);
                println!(
                    "  Tone {} [{}] : WaveL={} WaveR={} Level={} Cutoff={} Vel={}..{}",
                    t + 1,
                    if sw { "ON " } else { "OFF" },
                    wl,
                    wr,
                    tn[0x00],
                    tn[0x49],
                    p.tmt[0x05 + t * 9 + 5],
                    p.tmt[0x05 + t * 9 + 6]
                );
            }
        }
        Ok(false) => {
            eprintln!("No Roland JUNO-Di MIDI endpoint detected.");
            std::process::exit(1);
        }
        Err(e) => {
            eprintln!("Connection error: {e}");
            std::process::exit(1);
        }
    }
}

#[cfg(target_os = "macos")]
fn setup_macos_menu(app: &mut tauri::App) -> tauri::Result<()> {
    use tauri::menu::{MenuBuilder, MenuItem, SubmenuBuilder, WINDOW_SUBMENU_ID};
    use tauri::Emitter;

    let handle = app.handle();

    let app_submenu = SubmenuBuilder::new(handle, "Juno DI Revived")
        .about(None)
        .separator()
        .services()
        .separator()
        .hide()
        .hide_others()
        .show_all()
        .separator()
        .quit()
        .build()?;

    let item_import = MenuItem::with_id(
        handle,
        "menu-import",
        "Import Patch or Bank (.syx / .json)…",
        true,
        Some("CmdOrCtrl+O"),
    )?;
    let item_save_lib = MenuItem::with_id(
        handle,
        "menu-save-lib",
        "Save to Local Library",
        true,
        Some("CmdOrCtrl+S"),
    )?;
    let item_save_as = MenuItem::with_id(
        handle,
        "menu-save-as",
        "Save Patch As (.syx)…",
        true,
        Some("CmdOrCtrl+Shift+S"),
    )?;
    let item_backup_bank = MenuItem::with_id(
        handle,
        "menu-backup-bank",
        "Backup User Bank (128 Patches)…",
        true,
        Some("CmdOrCtrl+B"),
    )?;

    let file_submenu = SubmenuBuilder::new(handle, "File")
        .item(&item_import)
        .separator()
        .item(&item_save_lib)
        .item(&item_save_as)
        .separator()
        .item(&item_backup_bank)
        .separator()
        .close_window()
        .build()?;

    let item_copy_tone = MenuItem::with_id(
        handle,
        "menu-copy-tone",
        "Copy Selected Tone",
        true,
        Some("CmdOrCtrl+Shift+C"),
    )?;
    let item_paste_tone = MenuItem::with_id(
        handle,
        "menu-paste-tone",
        "Paste into Selected Tone",
        true,
        Some("CmdOrCtrl+Shift+V"),
    )?;
    let item_init_patch = MenuItem::with_id(
        handle,
        "menu-init-patch",
        "Initialize Patch",
        true,
        Some("CmdOrCtrl+I"),
    )?;

    let edit_submenu = SubmenuBuilder::new(handle, "Edit")
        .undo()
        .redo()
        .separator()
        .cut()
        .copy()
        .paste()
        .select_all()
        .separator()
        .item(&item_copy_tone)
        .item(&item_paste_tone)
        .item(&item_init_patch)
        .build()?;

    let item_sync = MenuItem::with_id(
        handle,
        "menu-sync",
        "Sync Read from JUNO-Di",
        true,
        Some("CmdOrCtrl+R"),
    )?;
    let item_push = MenuItem::with_id(
        handle,
        "menu-push",
        "Push Patch to JUNO-Di",
        true,
        Some("CmdOrCtrl+P"),
    )?;
    let item_write_user = MenuItem::with_id(
        handle,
        "menu-write-user",
        "Write Patch to User Memory…",
        true,
        Some("CmdOrCtrl+Shift+W"),
    )?;
    let item_scan_user = MenuItem::with_id(
        handle,
        "menu-scan-user",
        "Scan 128 User Patches",
        true,
        Some("CmdOrCtrl+Shift+R"),
    )?;
    let item_mode_patch = MenuItem::with_id(
        handle,
        "menu-mode-patch",
        "Switch to Patch Mode",
        true,
        Some("CmdOrCtrl+1"),
    )?;
    let item_mode_perform = MenuItem::with_id(
        handle,
        "menu-mode-perform",
        "Switch to Performance Mode",
        true,
        Some("CmdOrCtrl+2"),
    )?;
    let item_toggle_vel = MenuItem::with_id(
        handle,
        "menu-toggle-vel",
        "Toggle Keyboard Velocity (REAL / FIXED)",
        true,
        None::<&str>,
    )?;
    let item_ports = MenuItem::with_id(
        handle,
        "menu-ports",
        "MIDI Ports…",
        true,
        Some("CmdOrCtrl+,"),
    )?;
    let item_reconnect = MenuItem::with_id(
        handle,
        "menu-reconnect",
        "Reconnect JUNO-Di",
        true,
        None::<&str>,
    )?;
    let item_monitor = MenuItem::with_id(
        handle,
        "menu-monitor",
        "Live MIDI & SysEx Monitor…",
        true,
        Some("CmdOrCtrl+L"),
    )?;
    let item_panic = MenuItem::with_id(
        handle,
        "menu-panic",
        "All Notes Off (Panic)",
        true,
        Some("CmdOrCtrl+."),
    )?;

    let juno_submenu = SubmenuBuilder::new(handle, "JUNO-Di")
        .item(&item_sync)
        .item(&item_push)
        .item(&item_write_user)
        .separator()
        .item(&item_scan_user)
        .item(&item_mode_patch)
        .item(&item_mode_perform)
        .item(&item_toggle_vel)
        .separator()
        .item(&item_ports)
        .item(&item_reconnect)
        .item(&item_monitor)
        .item(&item_panic)
        .build()?;

    let window_submenu = SubmenuBuilder::with_id(handle, WINDOW_SUBMENU_ID, "Window")
        .minimize()
        .maximize()
        .fullscreen()
        .separator()
        .bring_all_to_front()
        .build()?;

    let menu = MenuBuilder::new(handle)
        .items(&[
            &app_submenu,
            &file_submenu,
            &edit_submenu,
            &juno_submenu,
            &window_submenu,
        ])
        .build()?;

    app.set_menu(menu)?;
    app.on_menu_event(|app_handle, event| {
        let action: &str = event.id().as_ref();
        let _ = app_handle.emit("menu-action", action);
    });
    Ok(())
}

fn main() {
    if std::env::args().any(|a| a == "--verify-hardware") {
        run_hardware_verification_cli();
        return;
    }

    let engine = Arc::new(JunoMidiEngine::new());
    let engine_setup = Arc::clone(&engine);

    tauri::Builder::default()
        .manage(engine)
        .setup(move |app| {
            engine_setup.core.set_app_handle(app.handle().clone());
            #[cfg(target_os = "macos")]
            {
                setup_macos_menu(app)?;
            }
            Ok(())
        })
        .invoke_handler(tauri::generate_handler![
            get_initial_state,
            refresh_and_connect,
            sync_active_patch,
            write_patch_slice,
            push_patch_to_temp,
            initialize_patch,
            set_sound_mode,
            set_keyboard_velocity,
            select_bank_and_program,
            scan_user_bank,
            write_patch_to_user_slot,
            backup_full_user_bank,
            export_patch_syx,
            import_patch_bytes,
            save_to_local_library,
            delete_from_local_library,
            audition_notes,
            stop_all_notes,
            clear_midi_logs
        ])
        .run(tauri::generate_context!())
        .expect("error while running Juno DI Revived");
}
