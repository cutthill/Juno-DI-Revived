use serde::{Deserialize, Serialize};

use crate::sysex::{
    encode_nibble2, encode_nibble4, encode_signed_effect_param, make_chunked_dt1, parse_sysex,
    split_sysex_stream, ParsedSysEx, RolandAddress,
};

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum PatchSubBlock {
    Common,
    Mfx,
    Chorus,
    Reverb,
    Tmt,
    Tone1,
    Tone2,
    Tone3,
    Tone4,
}

impl PatchSubBlock {
    pub const ALL: [Self; 9] = [
        Self::Common,
        Self::Mfx,
        Self::Chorus,
        Self::Reverb,
        Self::Tmt,
        Self::Tone1,
        Self::Tone2,
        Self::Tone3,
        Self::Tone4,
    ];

    pub fn sub_block_offset(self) -> (u8, u8, u8) {
        match self {
            Self::Common => (0x00, 0x00, 0x00),
            Self::Mfx => (0x00, 0x02, 0x00),
            Self::Chorus => (0x00, 0x04, 0x00),
            Self::Reverb => (0x00, 0x06, 0x00),
            Self::Tmt => (0x00, 0x10, 0x00),
            Self::Tone1 => (0x00, 0x20, 0x00),
            Self::Tone2 => (0x00, 0x22, 0x00),
            Self::Tone3 => (0x00, 0x24, 0x00),
            Self::Tone4 => (0x00, 0x26, 0x00),
        }
    }

    pub fn byte_count(self) -> usize {
        match self {
            Self::Common => 80,
            Self::Mfx => 145,
            Self::Chorus => 84,
            Self::Reverb => 83,
            Self::Tmt => 41,
            Self::Tone1 | Self::Tone2 | Self::Tone3 | Self::Tone4 => 154,
        }
    }

    pub fn address_from_base(self, base: RolandAddress) -> RolandAddress {
        let (o1, o2, o3) = self.sub_block_offset();
        base.adding_sub_block(o1, o2, o3)
    }
}

/// Complete byte-preserving 9-block Roland JUNO-Di Patch (1,049 parameter bytes).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct JunoPatch {
    pub common: Vec<u8>,
    pub mfx: Vec<u8>,
    pub chorus: Vec<u8>,
    pub reverb: Vec<u8>,
    pub tmt: Vec<u8>,
    pub tones: [Vec<u8>; 4],
}

impl Default for JunoPatch {
    fn default() -> Self {
        Self::new_init_patch()
    }
}

impl JunoPatch {
    pub fn new_init_patch() -> Self {
        let mut common = vec![0u8; 80];
        for (i, &b) in b"INIT PATCH  ".iter().enumerate() {
            common[i] = b;
        }
        common[0x0C] = 1; // PNO
        common[0x0E] = 120;
        common[0x0F] = 64;
        common[0x11] = 64;
        common[0x12] = 64;
        common[0x13] = 64;
        common[0x16] = 1; // POLY
        for off in 0x22..=0x26 {
            common[off] = 64;
        }
        common[0x29] = 2;
        common[0x2A] = 2;
        for bus in 0..4 {
            let base = 0x2B + bus * 9;
            for dst in 0..4 {
                common[base + 2 + dst * 2] = 64;
            }
        }
        common[0x4F] = 1;

        let mut mfx = vec![0u8; 145];
        mfx[0x01] = 127;
        mfx[0x06] = 64;
        mfx[0x08] = 64;
        mfx[0x0A] = 64;
        mfx[0x0C] = 64;
        let z4 = encode_signed_effect_param(0);
        for p in 0..32 {
            let off = 0x11 + p * 4;
            mfx[off..off + 4].copy_from_slice(&z4);
        }

        let mut chorus = vec![0u8; 84];
        chorus[0x00] = 1;
        chorus[0x01] = 64;
        for p in 0..20 {
            let off = 0x04 + p * 4;
            chorus[off..off + 4].copy_from_slice(&z4);
        }

        let mut reverb = vec![0u8; 83];
        reverb[0x00] = 4;
        reverb[0x01] = 80;
        for p in 0..20 {
            let off = 0x03 + p * 4;
            reverb[off..off + 4].copy_from_slice(&z4);
        }

        let mut tmt = vec![0u8; 41];
        for t in 0..4 {
            let base = 0x05 + t * 9;
            tmt[base] = if t == 0 { 1 } else { 0 };
            tmt[base + 1] = 0;
            tmt[base + 2] = 127;
            tmt[base + 5] = 1;
            tmt[base + 6] = 127;
        }

        let tone = Self::default_tone();
        Self {
            common,
            mfx,
            chorus,
            reverb,
            tmt,
            tones: [tone.clone(), tone.clone(), tone.clone(), tone],
        }
    }

    pub fn default_tone() -> Vec<u8> {
        let mut b = vec![0u8; 154];
        b[0x00] = 120;
        b[0x01] = 64;
        b[0x02] = 64;
        b[0x04] = 64;
        b[0x05] = 64;
        b[0x07] = 64;
        b[0x08] = 1; // SUSTAIN
        b[0x0C] = 127;
        b[0x12] = 1;
        b[0x13] = 1;
        b[0x14] = 1;
        b[0x17] = 1;
        let w1 = encode_nibble4(1);
        b[0x2C..0x30].copy_from_slice(&w1);
        b[0x34] = 1; // 0dB
        b[0x39] = 74; // +100% keyfollow
        for i in 0x3A..=0x3E {
            b[i] = 64;
        }
        for i in 0x43..=0x47 {
            b[i] = 64;
        }
        b[0x48] = 1; // LPF
        b[0x49] = 127;
        b[0x4A] = 64;
        b[0x4B] = 1;
        b[0x4C] = 64;
        b[0x4E] = 64;
        b[0x4F] = 64;
        b[0x50] = 1;
        for i in 0x51..=0x54 {
            b[i] = 64;
        }
        b[0x5A] = 127;
        b[0x5B] = 100;
        b[0x5C] = 100;
        b[0x5E] = 64;
        b[0x5F] = 60;
        b[0x61] = 1;
        b[0x62] = 96;
        b[0x63] = 64;
        b[0x64] = 64;
        b[0x65] = 64;
        b[0x66] = 0;
        b[0x67] = 50;
        b[0x68] = 50;
        b[0x69] = 40;
        b[0x6A] = 127;
        b[0x6B] = 110;
        b[0x6C] = 100;

        let rate = encode_nibble2(60);
        b[0x6E..0x70].copy_from_slice(&rate);
        b[0x70] = 2;
        b[0x73] = 64;
        b[0x76] = 1;
        for i in 0x77..=0x7A {
            b[i] = 64;
        }
        b[0x7C..0x7E].copy_from_slice(&rate);
        b[0x7E] = 2;
        b[0x81] = 64;
        b[0x84] = 1;
        for i in 0x85..=0x88 {
            b[i] = 64;
        }
        for step in 0..16 {
            b[0x8A + step] = 64;
        }
        b
    }

    pub fn name(&self) -> String {
        if self.common.len() < 12 {
            return "INIT PATCH".to_string();
        }
        let s: String = self.common[0..12]
            .iter()
            .map(|&b| {
                if (32..=125).contains(&b) {
                    b as char
                } else {
                    ' '
                }
            })
            .collect();
        let trimmed = s.trim_end().to_string();
        if trimmed.is_empty() {
            "(Unnamed)".to_string()
        } else {
            trimmed
        }
    }

    pub fn category_id(&self) -> u8 {
        self.common.get(0x0C).copied().unwrap_or(0)
    }

    pub fn level(&self) -> u8 {
        self.common.get(0x0E).copied().unwrap_or(100)
    }

    pub fn block_slice(&self, block: PatchSubBlock) -> &[u8] {
        match block {
            PatchSubBlock::Common => &self.common,
            PatchSubBlock::Mfx => &self.mfx,
            PatchSubBlock::Chorus => &self.chorus,
            PatchSubBlock::Reverb => &self.reverb,
            PatchSubBlock::Tmt => &self.tmt,
            PatchSubBlock::Tone1 => &self.tones[0],
            PatchSubBlock::Tone2 => &self.tones[1],
            PatchSubBlock::Tone3 => &self.tones[2],
            PatchSubBlock::Tone4 => &self.tones[3],
        }
    }

    pub fn block_mut(&mut self, block: PatchSubBlock) -> &mut Vec<u8> {
        match block {
            PatchSubBlock::Common => &mut self.common,
            PatchSubBlock::Mfx => &mut self.mfx,
            PatchSubBlock::Chorus => &mut self.chorus,
            PatchSubBlock::Reverb => &mut self.reverb,
            PatchSubBlock::Tmt => &mut self.tmt,
            PatchSubBlock::Tone1 => &mut self.tones[0],
            PatchSubBlock::Tone2 => &mut self.tones[1],
            PatchSubBlock::Tone3 => &mut self.tones[2],
            PatchSubBlock::Tone4 => &mut self.tones[3],
        }
    }

    pub fn apply_incoming_dt1(
        &mut self,
        patch_base: RolandAddress,
        addr: RolandAddress,
        data: &[u8],
    ) -> bool {
        let mut matched = false;
        let in_start = addr.to_linear() as usize;
        let in_end = in_start + data.len();

        for block in PatchSubBlock::ALL {
            let b_start = block.address_from_base(patch_base).to_linear() as usize;
            let b_end = b_start + block.byte_count();
            let ov_start = in_start.max(b_start);
            let ov_end = in_end.min(b_end);
            if ov_start < ov_end {
                let target = self.block_mut(block);
                if target.len() < block.byte_count() {
                    target.resize(block.byte_count(), 0);
                }
                for lin in ov_start..ov_end {
                    target[lin - b_start] = data[lin - in_start] & 0x7F;
                }
                matched = true;
            }
        }
        matched
    }

    pub fn make_all_dt1_packets(&self, device_id: u8, base: RolandAddress) -> Vec<Vec<u8>> {
        let mut packets = Vec::new();
        for block in PatchSubBlock::ALL {
            let addr = block.address_from_base(base);
            packets.extend(make_chunked_dt1(device_id, addr, self.block_slice(block)));
        }
        packets
    }

    pub fn export_sysex_bytes(&self, device_id: u8, base: RolandAddress) -> Vec<u8> {
        self.make_all_dt1_packets(device_id, base)
            .into_iter()
            .flatten()
            .collect()
    }

    pub fn import_from_sysex_bytes(raw: &[u8]) -> Option<Self> {
        let msgs = split_sysex_stream(raw);
        if msgs.is_empty() {
            return None;
        }
        let mut patch = Self::new_init_patch();
        let mut inferred_base: Option<RolandAddress> = None;
        let mut applied = false;

        for msg in msgs {
            if let ParsedSysEx::Dt1 {
                address,
                data,
                checksum_valid: true,
                ..
            } = parse_sysex(&msg)
            {
                if inferred_base.is_none() {
                    if address.0[0] == 0x30 {
                        inferred_base = Some(RolandAddress::new(0x30, address.0[1], 0x00, 0x00));
                    } else if address.0[0] == 0x1F {
                        inferred_base =
                            Some(RolandAddress::new(0x1F, address.0[1] & 0x60, 0x00, 0x00));
                    } else if (0x11..=0x14).contains(&address.0[0]) {
                        inferred_base = Some(RolandAddress::new(
                            address.0[0],
                            address.0[1] & 0x60,
                            0x00,
                            0x00,
                        ));
                    }
                }
                if let Some(base) = inferred_base {
                    if patch.apply_incoming_dt1(base, address, &data) {
                        applied = true;
                    }
                }
            }
        }

        if applied {
            Some(patch)
        } else {
            None
        }
    }
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct UserPatchSlot {
    pub id: usize,
    pub name: String,
    pub category_id: u8,
    pub level: u8,
    pub is_loaded: bool,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct SavedLibraryPatch {
    pub id: String,
    pub saved_at: String,
    pub notes: String,
    pub patch: JunoPatch,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct JunoBankBackupDocument {
    pub format_version: u32,
    pub synth_model: String,
    pub patches: Vec<JunoPatch>,
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn sysex_round_trip_patch_export_import() {
        let mut p = JunoPatch::new_init_patch();
        p.common[0..12].copy_from_slice(b"CrossPlatLD ");
        p.common[0x0C] = 23; // Soft Lead
        let w = encode_nibble4(512);
        p.tones[0][0x2C..0x30].copy_from_slice(&w);
        p.tones[0][0x49] = 92; // Cutoff
        p.mfx[0x00] = 33; // DELAY
        let mfx_p0 = encode_signed_effect_param(420);
        p.mfx[0x11..0x15].copy_from_slice(&mfx_p0);

        let raw = p.export_sysex_bytes(0x10, RolandAddress::user_patch(7));
        let imported = JunoPatch::import_from_sysex_bytes(&raw).expect("Should import .syx");
        assert_eq!(imported.name(), "CrossPlatLD");
        assert_eq!(imported.category_id(), 23);
        assert_eq!(&imported.tones[0][0x2C..0x30], &w);
        assert_eq!(imported.tones[0][0x49], 92);
        assert_eq!(imported.mfx[0x00], 33);
        assert_eq!(&imported.mfx[0x11..0x15], &mfx_p0);
    }
}
