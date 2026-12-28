use std::collections::VecDeque;
use std::fs;
use std::path::PathBuf;
use std::sync::{Arc, Condvar, Mutex};
use std::thread;
use std::time::{Duration, Instant, SystemTime, UNIX_EPOCH};

use midir::{Ignore, MidiInput, MidiInputConnection, MidiOutput, MidiOutputConnection};
use serde::{Deserialize, Serialize};
use tauri::{AppHandle, Emitter};

use crate::patch::{JunoPatch, PatchSubBlock, SavedLibraryPatch, UserPatchSlot};
use crate::sysex::{
    hex_preview, make_dt1, make_identity_request, make_rq1, parse_sysex, ParsedSysEx,
    RolandAddress, DEFAULT_DEVICE_ID,
};

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct MidiPortInfo {
    pub index: usize,
    pub name: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct MidiLogEntry {
    pub direction: String,
    pub summary: String,
    pub hex: String,
    pub timestamp: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ConnectionStatus {
    pub is_connected: bool,
    pub input_name: String,
    pub output_name: String,
    pub selected_input_index: Option<usize>,
    pub selected_output_index: Option<usize>,
    pub device_id: u8,
    pub firmware_version: String,
    pub sound_mode: u8,
    pub current_bank_id: String,
    pub current_program: u8,
    pub keyboard_velocity: u8, // 0 = REAL (velocity-sensitive), 1..=127 = Fixed
    pub platform: String,
}

impl Default for ConnectionStatus {
    fn default() -> Self {
        Self {
            is_connected: false,
            input_name: "Not Connected".to_string(),
            output_name: "Not Connected".to_string(),
            selected_input_index: None,
            selected_output_index: None,
            device_id: DEFAULT_DEVICE_ID,
            firmware_version: "—".to_string(),
            sound_mode: 0,
            current_bank_id: "PR-A".to_string(),
            current_program: 0,
            keyboard_velocity: 0,
            platform: std::env::consts::OS.to_string(),
        }
    }
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct FullAppState {
    pub inputs: Vec<MidiPortInfo>,
    pub outputs: Vec<MidiPortInfo>,
    pub status: ConnectionStatus,
    pub active_patch: JunoPatch,
    pub user_slots: Vec<UserPatchSlot>,
    pub local_library: Vec<SavedLibraryPatch>,
    pub logs: Vec<MidiLogEntry>,
}

struct PendingWaiter {
    id: u64,
    start_linear: u32,
    end_linear: u32,
    collected: Vec<u8>,
    received: Vec<bool>,
    done: bool,
}

/// Real-time MIDI 1.0 stream parser that ignores `0xF8..=0xFF` (Active Sensing `0xFE`) mid-SysEx.
#[derive(Default)]
struct MidiStreamParser {
    in_sysex: bool,
    sysex_buf: Vec<u8>,
    running_status: u8,
    ch_buf: Vec<u8>,
}

enum IncomingEvent {
    SysEx(Vec<u8>),
    ControlChange { cc: u8, val: u8 },
    ProgramChange { pc: u8 },
}

impl MidiStreamParser {
    fn consume(&mut self, bytes: &[u8]) -> Vec<IncomingEvent> {
        let mut out = Vec::new();
        for &b in bytes {
            if b >= 0xF8 {
                continue;
            }
            if b == 0xF0 {
                self.in_sysex = true;
                self.running_status = 0;
                self.sysex_buf.clear();
                self.sysex_buf.push(0xF0);
                continue;
            }
            if self.in_sysex {
                if b == 0xF7 {
                    self.sysex_buf.push(0xF7);
                    out.push(IncomingEvent::SysEx(std::mem::take(&mut self.sysex_buf)));
                    self.in_sysex = false;
                } else if b < 0x80 {
                    self.sysex_buf.push(b);
                } else {
                    self.sysex_buf.clear();
                    self.in_sysex = false;
                }
                continue;
            }
            if b >= 0x80 {
                if b < 0xF0 {
                    self.running_status = b;
                    self.ch_buf.clear();
                } else {
                    self.running_status = 0;
                    self.ch_buf.clear();
                }
            } else if self.running_status >= 0x80 {
                self.ch_buf.push(b);
                let kind = self.running_status & 0xF0;
                let needed = if kind == 0xC0 || kind == 0xD0 { 1 } else { 2 };
                if self.ch_buf.len() >= needed {
                    let d0 = self.ch_buf[0];
                    let d1 = if needed == 2 { self.ch_buf[1] } else { 0 };
                    self.ch_buf.clear();
                    if kind == 0xB0 {
                        out.push(IncomingEvent::ControlChange { cc: d0, val: d1 });
                    } else if kind == 0xC0 {
                        out.push(IncomingEvent::ProgramChange { pc: d0 });
                    }
                }
            }
        }
        out
    }
}

pub struct SharedCore {
    pub status: Mutex<ConnectionStatus>,
    pub active_patch: Mutex<JunoPatch>,
    pub user_slots: Mutex<Vec<UserPatchSlot>>,
    pub local_library: Mutex<Vec<SavedLibraryPatch>>,
    pub logs: Mutex<VecDeque<MidiLogEntry>>,
    waiters: (Mutex<Vec<PendingWaiter>>, Condvar),
    next_waiter_id: Mutex<u64>,
    observed_msb: Mutex<u8>,
    observed_lsb: Mutex<u8>,
    app_handle: Mutex<Option<AppHandle>>,
    library_path: PathBuf,
}

impl SharedCore {
    pub fn new() -> Arc<Self> {
        let base_dir = dirs::data_dir()
            .unwrap_or_else(std::env::temp_dir)
            .join("JunoDiRevived");
        let _ = fs::create_dir_all(&base_dir);
        let library_path = base_dir.join("LocalPatchLibrary.json");

        let local_library = fs::read(&library_path)
            .ok()
            .and_then(|bytes| serde_json::from_slice::<Vec<SavedLibraryPatch>>(&bytes).ok())
            .unwrap_or_default();

        let slots = (0..128)
            .map(|id| UserPatchSlot {
                id,
                name: "—".to_string(),
                category_id: 0,
                level: 100,
                is_loaded: false,
            })
            .collect();

        Arc::new(Self {
            status: Mutex::new(ConnectionStatus::default()),
            active_patch: Mutex::new(JunoPatch::new_init_patch()),
            user_slots: Mutex::new(slots),
            local_library: Mutex::new(local_library),
            logs: Mutex::new(VecDeque::with_capacity(260)),
            waiters: (Mutex::new(Vec::new()), Condvar::new()),
            next_waiter_id: Mutex::new(1),
            observed_msb: Mutex::new(87),
            observed_lsb: Mutex::new(64),
            app_handle: Mutex::new(None),
            library_path,
        })
    }

    pub fn set_app_handle(&self, handle: AppHandle) {
        if let Ok(mut g) = self.app_handle.lock() {
            *g = Some(handle);
        }
    }

    pub fn emit_ui_event<S: Serialize + Clone>(&self, event: &str, payload: S) {
        if let Ok(g) = self.app_handle.lock() {
            if let Some(app) = g.as_ref() {
                let _ = app.emit(event, payload);
            }
        }
    }

    pub fn log(&self, direction: &str, summary: impl Into<String>, hex: impl Into<String>) {
        let now_secs = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .unwrap_or_default()
            .as_secs();
        let entry = MidiLogEntry {
            direction: direction.to_string(),
            summary: summary.into(),
            hex: hex.into(),
            timestamp: format!("{}s", now_secs % 86400),
        };
        if let Ok(mut q) = self.logs.lock() {
            q.push_front(entry.clone());
            while q.len() > 240 {
                q.pop_back();
            }
        }
        self.emit_ui_event("midi-log", entry);
    }

    pub fn persist_library(&self) {
        if let Ok(lib) = self.local_library.lock() {
            if let Ok(json) = serde_json::to_vec_pretty(&*lib) {
                let _ = fs::write(&self.library_path, json);
            }
        }
    }

    pub fn active_temp_patch_base(&self) -> RolandAddress {
        let mode = self.status.lock().map(|s| s.sound_mode).unwrap_or(0);
        if mode == 1 {
            RolandAddress::temp_performance_patch(0)
        } else {
            RolandAddress::TEMP_PATCH_MODE_PART1
        }
    }

    fn handle_incoming_events(&self, events: Vec<IncomingEvent>) {
        for ev in events {
            match ev {
                IncomingEvent::SysEx(raw) => {
                    match parse_sysex(&raw) {
                        ParsedSysEx::IdentityReply {
                            device_id,
                            software_revision,
                            ..
                        } => {
                            let fw = format!(
                                "{:02X}.{:02X}.{:02X}.{:02X}",
                                software_revision[0],
                                software_revision[1],
                                software_revision[2],
                                software_revision[3]
                            );
                            if let Ok(mut st) = self.status.lock() {
                                st.device_id = device_id;
                                st.firmware_version = fw.clone();
                            }
                            self.log(
                                "RX",
                                format!("Identity Reply (ID {}, FW {})", device_id + 1, fw),
                                hex_preview(&raw, 32),
                            );
                        }
                        ParsedSysEx::Dt1 {
                            address,
                            data,
                            checksum_valid,
                            ..
                        } => {
                            self.log(
                                "RX",
                                format!(
                                    "DT1 @ {} ({}B{})",
                                    address.to_hex(),
                                    data.len(),
                                    if checksum_valid { "" } else { " BAD SUM" }
                                ),
                                hex_preview(&raw, 36),
                            );
                            if !checksum_valid {
                                continue;
                            }

                            // Wake any matching RQ1 waiters
                            let p_start = address.to_linear();
                            let p_end = p_start + data.len() as u32;
                            let (lock, cvar) = &self.waiters;
                            if let Ok(mut list) = lock.lock() {
                                let mut woke = false;
                                for w in list.iter_mut() {
                                    let ov_s = p_start.max(w.start_linear);
                                    let ov_e = p_end.min(w.end_linear);
                                    if ov_s < ov_e {
                                        for lin in ov_s..ov_e {
                                            let dst_i = (lin - w.start_linear) as usize;
                                            let src_i = (lin - p_start) as usize;
                                            w.collected[dst_i] = data[src_i];
                                            w.received[dst_i] = true;
                                        }
                                        if w.received.iter().all(|&r| r) {
                                            w.done = true;
                                            woke = true;
                                        }
                                    }
                                }
                                if woke {
                                    cvar.notify_all();
                                }
                            }

                            // Apply live front-panel edits to active_patch
                            let base = self.active_temp_patch_base();
                            let mut changed_patch: Option<JunoPatch> = None;
                            if let Ok(mut patch) = self.active_patch.lock() {
                                if patch.apply_incoming_dt1(base, address, &data) {
                                    changed_patch = Some(patch.clone());
                                }
                            }
                            if let Some(updated) = changed_patch {
                                self.emit_ui_event("patch-updated", updated);
                            }
                        }
                        _ => {
                            self.log(
                                "RX",
                                format!("SysEx ({}B)", raw.len()),
                                hex_preview(&raw, 32),
                            );
                        }
                    }
                }
                IncomingEvent::ControlChange { cc, val } => {
                    if cc == 0 {
                        if let Ok(mut m) = self.observed_msb.lock() {
                            *m = val;
                        }
                    } else if cc == 32 {
                        if let Ok(mut l) = self.observed_lsb.lock() {
                            *l = val;
                        }
                    } else if (80..=83).contains(&cc) {
                        let tone_idx = (cc - 80) as usize;
                        if let Ok(mut p) = self.active_patch.lock() {
                            p.tones[tone_idx][0x00] = val;
                            self.emit_ui_event("patch-updated", p.clone());
                        }
                    }
                }
                IncomingEvent::ProgramChange { pc } => {
                    let msb = self.observed_msb.lock().map(|g| *g).unwrap_or(87);
                    let lsb = self.observed_lsb.lock().map(|g| *g).unwrap_or(64);
                    let bank_id = bank_id_from_msb_lsb(msb, lsb);
                    if let Ok(mut st) = self.status.lock() {
                        st.current_bank_id = bank_id.clone();
                        st.current_program = pc;
                    }
                    self.emit_ui_event("hardware-program-changed", (bank_id, pc));
                }
            }
        }
    }
}

pub fn bank_id_from_msb_lsb(msb: u8, lsb: u8) -> String {
    match (msb, lsb) {
        (87, 0) => "USER".to_string(),
        (87, 64) => "PR-A".to_string(),
        (87, 65) => "PR-B".to_string(),
        (87, 66) => "PR-C".to_string(),
        (87, 67) => "PR-D".to_string(),
        (87, 68) => "PR-E".to_string(),
        (87, 69) => "PR-F".to_string(),
        (87, 70) => "PR-G".to_string(),
        (87, 71) => "PR-H".to_string(),
        (87, 72) => "PR-I".to_string(),
        (121, _) => "GM2".to_string(),
        _ => format!("{}:{}", msb, lsb),
    }
}

pub struct JunoMidiEngine {
    pub core: Arc<SharedCore>,
    conn_in: Mutex<Option<MidiInputConnection<()>>>,
    conn_out: Mutex<Option<MidiOutputConnection>>,
}

impl JunoMidiEngine {
    pub fn new() -> Self {
        Self {
            core: SharedCore::new(),
            conn_in: Mutex::new(None),
            conn_out: Mutex::new(None),
        }
    }

    pub fn enumerate_ports(&self) -> (Vec<MidiPortInfo>, Vec<MidiPortInfo>) {
        let mut inputs = Vec::new();
        if let Ok(midi_in) = MidiInput::new("JunoDiRevivedEnumIn") {
            for (index, p) in midi_in.ports().iter().enumerate() {
                let name = midi_in
                    .port_name(p)
                    .unwrap_or_else(|_| format!("MIDI Input {}", index));
                inputs.push(MidiPortInfo { index, name });
            }
        }

        let mut outputs = Vec::new();
        if let Ok(midi_out) = MidiOutput::new("JunoDiRevivedEnumOut") {
            for (index, p) in midi_out.ports().iter().enumerate() {
                let name = midi_out
                    .port_name(p)
                    .unwrap_or_else(|_| format!("MIDI Output {}", index));
                outputs.push(MidiPortInfo { index, name });
            }
        }

        (inputs, outputs)
    }

    fn is_juno_name(name: &str) -> bool {
        let lower = name.to_ascii_lowercase();
        lower.contains("juno") || lower.contains("roland juno")
    }

    pub fn connect_ports(
        &self,
        preferred_in: Option<usize>,
        preferred_out: Option<usize>,
    ) -> Result<bool, String> {
        // Close existing connections cleanly first (critical for Windows WinMM single-client ports)
        if let Ok(mut cin) = self.conn_in.lock() {
            if let Some(old) = cin.take() {
                old.close();
            }
        }
        if let Ok(mut cout) = self.conn_out.lock() {
            if let Some(old) = cout.take() {
                old.close();
            }
        }

        let mut midi_in =
            MidiInput::new("JunoDiRevivedIn").map_err(|e| format!("MIDI input init error: {e}"))?;
        // Receive SysEx cleanly; Active Sensing is also filtered in MidiStreamParser
        midi_in.ignore(Ignore::None);

        let midi_out = MidiOutput::new("JunoDiRevivedOut")
            .map_err(|e| format!("MIDI output init error: {e}"))?;

        let in_ports = midi_in.ports();
        let out_ports = midi_out.ports();

        let chosen_in = preferred_in.filter(|&i| i < in_ports.len()).or_else(|| {
            in_ports.iter().enumerate().find_map(|(idx, p)| {
                let n = midi_in.port_name(p).unwrap_or_default();
                if Self::is_juno_name(&n) {
                    Some(idx)
                } else {
                    None
                }
            })
        });

        let chosen_out = preferred_out.filter(|&i| i < out_ports.len()).or_else(|| {
            out_ports.iter().enumerate().find_map(|(idx, p)| {
                let n = midi_out.port_name(p).unwrap_or_default();
                if Self::is_juno_name(&n) {
                    Some(idx)
                } else {
                    None
                }
            })
        });

        let (Some(in_idx), Some(out_idx)) = (chosen_in, chosen_out) else {
            if let Ok(mut st) = self.core.status.lock() {
                st.is_connected = false;
                st.input_name = "Not Connected".to_string();
                st.output_name = "Not Connected".to_string();
                st.selected_input_index = None;
                st.selected_output_index = None;
                st.firmware_version = "—".to_string();
            }
            return Ok(false);
        };

        let in_name = midi_in
            .port_name(&in_ports[in_idx])
            .unwrap_or_else(|_| "MIDI In".to_string());
        let out_name = midi_out
            .port_name(&out_ports[out_idx])
            .unwrap_or_else(|_| "MIDI Out".to_string());

        let core_cb = Arc::clone(&self.core);
        let mut parser = MidiStreamParser::default();
        let in_conn = midi_in
            .connect(
                &in_ports[in_idx],
                "juno-di-in",
                move |_stamp, message, _| {
                    let events = parser.consume(message);
                    if !events.is_empty() {
                        core_cb.handle_incoming_events(events);
                    }
                },
                (),
            )
            .map_err(|e| format!("Failed to open MIDI Input '{in_name}': {e}"))?;

        let out_conn = midi_out
            .connect(&out_ports[out_idx], "juno-di-out")
            .map_err(|e| format!("Failed to open MIDI Output '{out_name}': {e}"))?;

        if let Ok(mut cin) = self.conn_in.lock() {
            *cin = Some(in_conn);
        }
        if let Ok(mut cout) = self.conn_out.lock() {
            *cout = Some(out_conn);
        }

        if let Ok(mut st) = self.core.status.lock() {
            st.is_connected = true;
            st.input_name = in_name.clone();
            st.output_name = out_name.clone();
            st.selected_input_index = Some(in_idx);
            st.selected_output_index = Some(out_idx);
        }
        self.core.log(
            "INFO",
            format!("Connected to '{in_name}' -> '{out_name}'"),
            "",
        );
        Ok(true)
    }

    pub fn send_bytes(&self, bytes: &[u8], label: &str) -> Result<(), String> {
        let mut guard = self
            .conn_out
            .lock()
            .map_err(|_| "MIDI output mutex poisoned".to_string())?;
        let Some(conn) = guard.as_mut() else {
            return Err("JUNO-Di MIDI output is not connected".to_string());
        };
        if !label.is_empty() {
            self.core.log("TX", label, hex_preview(bytes, 36));
        }
        conn.send(bytes)
            .map_err(|e| format!("MIDI send failed: {e}"))
    }

    pub fn send_bulk_packets(&self, packets: &[Vec<u8>], delay_ms: u64) -> Result<(), String> {
        let total = packets.len();
        for (i, pkt) in packets.iter().enumerate() {
            self.send_bytes(pkt, &format!("Bulk DT1 [{}/{}]", i + 1, total))?;
            if i + 1 < total {
                thread::sleep(Duration::from_millis(delay_ms));
            }
        }
        Ok(())
    }

    pub fn perform_identity_handshake(&self) -> bool {
        let req = make_identity_request(0x7F);
        if self.send_bytes(&req, "Identity Request").is_err() {
            return false;
        }
        thread::sleep(Duration::from_millis(220));
        self.core
            .status
            .lock()
            .map(|s| s.firmware_version != "—")
            .unwrap_or(false)
    }

    pub fn request_data(
        &self,
        address: RolandAddress,
        byte_count: usize,
        timeout_ms: u64,
    ) -> Option<Vec<u8>> {
        if byte_count == 0 {
            return None;
        }
        let dev = self
            .core
            .status
            .lock()
            .map(|s| s.device_id)
            .unwrap_or(DEFAULT_DEVICE_ID);
        let rq1 = make_rq1(dev, address, byte_count);

        let waiter_id = {
            let mut id_g = self.core.next_waiter_id.lock().ok()?;
            let id = *id_g;
            *id_g += 1;
            id
        };

        let start_lin = address.to_linear();
        let end_lin = start_lin + byte_count as u32;
        let (lock, cvar) = &self.core.waiters;
        {
            let mut list = lock.lock().ok()?;
            list.push(PendingWaiter {
                id: waiter_id,
                start_linear: start_lin,
                end_linear: end_lin,
                collected: vec![0u8; byte_count],
                received: vec![false; byte_count],
                done: false,
            });
        }

        if self
            .send_bytes(
                &rq1,
                &format!("RQ1 @ {} ({}B)", address.to_hex(), byte_count),
            )
            .is_err()
        {
            if let Ok(mut list) = lock.lock() {
                list.retain(|w| w.id != waiter_id);
            }
            return None;
        }

        let deadline = Instant::now() + Duration::from_millis(timeout_ms);
        let mut list = lock.lock().ok()?;
        loop {
            if let Some(pos) = list.iter().position(|w| w.id == waiter_id) {
                if list[pos].done {
                    return Some(list.remove(pos).collected);
                }
            } else {
                return None;
            }
            let now = Instant::now();
            if now >= deadline {
                list.retain(|w| w.id != waiter_id);
                return None;
            }
            let rem = deadline - now;
            let (new_list, _) = cvar.wait_timeout(list, rem).ok()?;
            list = new_list;
        }
    }

    pub fn sync_from_hardware(&self) -> Result<(), String> {
        let is_conn = self
            .core
            .status
            .lock()
            .map(|s| s.is_connected)
            .unwrap_or(false);
        if !is_conn {
            return Err("JUNO-Di is not connected".to_string());
        }

        let _ = self.perform_identity_handshake();

        // Read Setup (01 00 00 00, 52 bytes)
        if let Some(setup) = self.request_data(RolandAddress::SETUP, 52, 500) {
            if setup.len() >= 7 {
                let mode = setup[0] & 0x07;
                let msb = setup[4];
                let lsb = setup[5];
                let pc = setup[6];
                if let Ok(mut m) = self.core.observed_msb.lock() {
                    *m = msb;
                }
                if let Ok(mut l) = self.core.observed_lsb.lock() {
                    *l = lsb;
                }
                if let Ok(mut st) = self.core.status.lock() {
                    st.sound_mode = mode;
                    st.current_bank_id = bank_id_from_msb_lsb(msb, lsb);
                    st.current_program = pc;
                }
            }
        }

        // Read System Controller Keyboard Velocity (02 00 40 02, 1 byte: 0 = REAL, 1..=127 = fixed)
        if let Some(sys_ctrl) =
            self.request_data(RolandAddress::SYSTEM_CONTROLLER.adding_byte_offset(2), 1, 350)
        {
            if let Some(&vel_mode) = sys_ctrl.first() {
                if let Ok(mut st) = self.core.status.lock() {
                    st.keyboard_velocity = vel_mode;
                }
            }
        }

        let base = self.core.active_temp_patch_base();
        let patch = self
            .read_full_patch(base)
            .ok_or_else(|| "Timed out reading active patch from JUNO-Di".to_string())?;

        if let Ok(mut ap) = self.core.active_patch.lock() {
            *ap = patch;
        }
        Ok(())
    }

    pub fn read_full_patch(&self, base: RolandAddress) -> Option<JunoPatch> {
        let mut patch = JunoPatch::new_init_patch();
        let mut ok_blocks = 0;

        for block in PatchSubBlock::ALL {
            let addr = block.address_from_base(base);
            if let Some(bytes) = self.request_data(addr, block.byte_count(), 600) {
                *patch.block_mut(block) = bytes;
                ok_blocks += 1;
            } else if block == PatchSubBlock::Common {
                return None;
            }
        }

        if ok_blocks > 0 {
            Some(patch)
        } else {
            None
        }
    }

    pub fn write_dt1_slice(&self, address: RolandAddress, data: &[u8]) -> Result<(), String> {
        let dev = self
            .core
            .status
            .lock()
            .map(|s| s.device_id)
            .unwrap_or(DEFAULT_DEVICE_ID);
        let dt1 = make_dt1(dev, address, data);
        self.send_bytes(&dt1, &format!("DT1 @ {}", address.to_hex()))
    }

    pub fn snapshot_state(&self) -> FullAppState {
        let (inputs, outputs) = self.enumerate_ports();
        let status = self
            .core
            .status
            .lock()
            .map(|s| s.clone())
            .unwrap_or_default();
        let active_patch = self
            .core
            .active_patch
            .lock()
            .map(|p| p.clone())
            .unwrap_or_default();
        let user_slots = self
            .core
            .user_slots
            .lock()
            .map(|u| u.clone())
            .unwrap_or_default();
        let local_library = self
            .core
            .local_library
            .lock()
            .map(|l| l.clone())
            .unwrap_or_default();
        let logs = self
            .core
            .logs
            .lock()
            .map(|q| q.iter().cloned().collect())
            .unwrap_or_default();

        FullAppState {
            inputs,
            outputs,
            status,
            active_patch,
            user_slots,
            local_library,
            logs,
        }
    }
}
