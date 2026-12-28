#![allow(dead_code)]

use serde::{Deserialize, Serialize};

/// 4-byte 7-bit Roland parameter address (`aa bb cc dd`, each byte `0x00..=0x7F`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, PartialOrd, Ord, Serialize, Deserialize)]
pub struct RolandAddress(pub [u8; 4]);

impl RolandAddress {
    pub const SETUP: Self = Self([0x01, 0x00, 0x00, 0x00]);
    pub const SYSTEM_COMMON: Self = Self([0x02, 0x00, 0x00, 0x00]);
    pub const SYSTEM_CONTROLLER: Self = Self([0x02, 0x00, 0x40, 0x00]);
    pub const TEMP_PERFORMANCE: Self = Self([0x10, 0x00, 0x00, 0x00]);
    pub const TEMP_PATCH_MODE_PART1: Self = Self([0x1F, 0x00, 0x00, 0x00]);

    pub fn new(b0: u8, b1: u8, b2: u8, b3: u8) -> Self {
        Self([b0 & 0x7F, b1 & 0x7F, b2 & 0x7F, b3 & 0x7F])
    }

    pub fn to_linear(self) -> u32 {
        ((self.0[0] as u32) << 21)
            | ((self.0[1] as u32) << 14)
            | ((self.0[2] as u32) << 7)
            | (self.0[3] as u32)
    }

    pub fn from_linear(val: u32) -> Self {
        Self([
            ((val >> 21) & 0x7F) as u8,
            ((val >> 14) & 0x7F) as u8,
            ((val >> 7) & 0x7F) as u8,
            (val & 0x7F) as u8,
        ])
    }

    pub fn adding_byte_offset(self, delta: usize) -> Self {
        Self::from_linear(self.to_linear().saturating_add(delta as u32))
    }

    pub fn adding_sub_block(self, o1: u8, o2: u8, o3: u8) -> Self {
        let sub_linear = (((o1 & 0x7F) as u32) << 14)
            | (((o2 & 0x7F) as u32) << 7)
            | ((o3 & 0x7F) as u32);
        Self::from_linear(self.to_linear() + sub_linear)
    }

    /// Temporary Patch in Performance Mode Part 1..=16 (`part_index` 0..=15 -> `11 00 00 00` .. `14 60 00 00`).
    pub fn temp_performance_patch(part_index: usize) -> Self {
        let p = part_index.min(15);
        let msb = 0x11 + (p / 4) as u8;
        let mid = ((p % 4) * 0x20) as u8;
        Self::new(msb, mid, 0x00, 0x00)
    }

    /// User Patch 001..=128 (`slot_index` 0..=127 -> `30 00 00 00` .. `30 7F 00 00`).
    pub fn user_patch(slot_index: usize) -> Self {
        let s = slot_index.min(127) as u8;
        Self::new(0x30, s, 0x00, 0x00)
    }

    pub fn to_hex(self) -> String {
        format!(
            "{:02X} {:02X} {:02X} {:02X}",
            self.0[0], self.0[1], self.0[2], self.0[3]
        )
    }
}

pub const ROLAND_MANUFACTURER_ID: u8 = 0x41;
pub const JUNO_DI_MODEL_ID: [u8; 3] = [0x00, 0x00, 0x3A];
pub const CMD_RQ1: u8 = 0x11;
pub const CMD_DT1: u8 = 0x12;
pub const DEFAULT_DEVICE_ID: u8 = 0x10; // Device ID 17
pub const MAX_DT1_PAYLOAD: usize = 256;

pub fn encode_size(byte_count: usize) -> [u8; 4] {
    let c = byte_count as u32;
    [
        ((c >> 21) & 0x7F) as u8,
        ((c >> 14) & 0x7F) as u8,
        ((c >> 7) & 0x7F) as u8,
        (c & 0x7F) as u8,
    ]
}

pub fn decode_size(bytes: &[u8]) -> usize {
    if bytes.len() < 4 {
        return 0;
    }
    (((bytes[0] & 0x7F) as usize) << 21)
        | (((bytes[1] & 0x7F) as usize) << 14)
        | (((bytes[2] & 0x7F) as usize) << 7)
        | ((bytes[3] & 0x7F) as usize)
}

/// Roland SysEx checksum (JUNO-Di MIDI Implementation p. 24).
pub fn roland_checksum(bytes: &[u8]) -> u8 {
    let mut sum: u32 = 0;
    for &b in bytes {
        sum = (sum + (b & 0x7F) as u32) & 0x7F;
    }
    ((128 - sum) & 0x7F) as u8
}

pub fn encode_nibble2(val: u16) -> [u8; 2] {
    let v = val.min(0xFF);
    [((v >> 4) & 0x0F) as u8, (v & 0x0F) as u8]
}

pub fn decode_nibble2(b0: u8, b1: u8) -> u16 {
    (((b0 & 0x0F) as u16) << 4) | ((b1 & 0x0F) as u16)
}

pub fn encode_nibble4(val: u16) -> [u8; 4] {
    [
        ((val >> 12) & 0x0F) as u8,
        ((val >> 8) & 0x0F) as u8,
        ((val >> 4) & 0x0F) as u8,
        (val & 0x0F) as u8,
    ]
}

pub fn decode_nibble4(b0: u8, b1: u8, b2: u8, b3: u8) -> u16 {
    (((b0 & 0x0F) as u16) << 12)
        | (((b1 & 0x0F) as u16) << 8)
        | (((b2 & 0x0F) as u16) << 4)
        | ((b3 & 0x0F) as u16)
}

pub fn encode_signed_effect_param(val: i32) -> [u8; 4] {
    let clamped = val.clamp(-20000, 20000);
    encode_nibble4((clamped + 32768) as u16)
}

pub fn decode_signed_effect_param(b0: u8, b1: u8, b2: u8, b3: u8) -> i32 {
    (decode_nibble4(b0, b1, b2, b3) as i32) - 32768
}

pub fn make_identity_request(device_id: u8) -> Vec<u8> {
    vec![0xF0, 0x7E, device_id & 0x7F, 0x06, 0x01, 0xF7]
}

pub fn make_rq1(device_id: u8, address: RolandAddress, byte_count: usize) -> Vec<u8> {
    let size = encode_size(byte_count);
    let mut body = Vec::with_capacity(8);
    body.extend_from_slice(&address.0);
    body.extend_from_slice(&size);
    let sum = roland_checksum(&body);

    let mut msg = Vec::with_capacity(17);
    msg.push(0xF0);
    msg.push(ROLAND_MANUFACTURER_ID);
    msg.push(device_id & 0x7F);
    msg.extend_from_slice(&JUNO_DI_MODEL_ID);
    msg.push(CMD_RQ1);
    msg.extend_from_slice(&body);
    msg.push(sum);
    msg.push(0xF7);
    msg
}

pub fn make_dt1(device_id: u8, address: RolandAddress, data: &[u8]) -> Vec<u8> {
    let mut body = Vec::with_capacity(4 + data.len());
    body.extend_from_slice(&address.0);
    for &b in data {
        body.push(b & 0x7F);
    }
    let sum = roland_checksum(&body);

    let mut msg = Vec::with_capacity(9 + body.len());
    msg.push(0xF0);
    msg.push(ROLAND_MANUFACTURER_ID);
    msg.push(device_id & 0x7F);
    msg.extend_from_slice(&JUNO_DI_MODEL_ID);
    msg.push(CMD_DT1);
    msg.extend_from_slice(&body);
    msg.push(sum);
    msg.push(0xF7);
    msg
}

pub fn make_chunked_dt1(device_id: u8, address: RolandAddress, data: &[u8]) -> Vec<Vec<u8>> {
    if data.is_empty() {
        return Vec::new();
    }
    if data.len() <= MAX_DT1_PAYLOAD {
        return vec![make_dt1(device_id, address, data)];
    }
    let mut packets = Vec::new();
    let mut offset = 0;
    while offset < data.len() {
        let end = (offset + MAX_DT1_PAYLOAD).min(data.len());
        let chunk_addr = address.adding_byte_offset(offset);
        packets.push(make_dt1(device_id, chunk_addr, &data[offset..end]));
        offset = end;
    }
    packets
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum ParsedSysEx {
    IdentityReply {
        device_id: u8,
        family_code: [u8; 2],
        family_number: [u8; 2],
        software_revision: [u8; 4],
    },
    Dt1 {
        device_id: u8,
        address: RolandAddress,
        data: Vec<u8>,
        checksum_valid: bool,
    },
    Rq1 {
        device_id: u8,
        address: RolandAddress,
        size: usize,
        checksum_valid: bool,
    },
    Other(Vec<u8>),
}

pub fn parse_sysex(msg: &[u8]) -> ParsedSysEx {
    if msg.len() < 6 || msg[0] != 0xF0 || msg[msg.len() - 1] != 0xF7 {
        return ParsedSysEx::Other(msg.to_vec());
    }

    if msg.len() >= 15
        && msg[1] == 0x7E
        && msg[3] == 0x06
        && msg[4] == 0x02
        && msg[5] == ROLAND_MANUFACTURER_ID
    {
        return ParsedSysEx::IdentityReply {
            device_id: msg[2],
            family_code: [msg[6], msg[7]],
            family_number: [msg[8], msg[9]],
            software_revision: [msg[10], msg[11], msg[12], msg[13]],
        };
    }

    if msg.len() >= 13
        && msg[1] == ROLAND_MANUFACTURER_ID
        && msg[3..6] == JUNO_DI_MODEL_ID
    {
        let dev = msg[2];
        let cmd = msg[6];
        let addr = RolandAddress::new(msg[7], msg[8], msg[9], msg[10]);
        let sum_byte = msg[msg.len() - 2];
        let body = &msg[7..(msg.len() - 2)];
        let valid = sum_byte == roland_checksum(body);

        if cmd == CMD_DT1 {
            let data = msg[11..(msg.len() - 2)].to_vec();
            return ParsedSysEx::Dt1 {
                device_id: dev,
                address: addr,
                data,
                checksum_valid: valid,
            };
        } else if cmd == CMD_RQ1 && msg.len() == 17 {
            let size = decode_size(&msg[11..15]);
            return ParsedSysEx::Rq1 {
                device_id: dev,
                address: addr,
                size,
                checksum_valid: valid,
            };
        }
    }

    ParsedSysEx::Other(msg.to_vec())
}

pub fn split_sysex_stream(raw: &[u8]) -> Vec<Vec<u8>> {
    let mut out = Vec::new();
    let mut cur = Vec::new();
    let mut inside = false;

    for &b in raw {
        if b >= 0xF8 {
            continue;
        }
        if b == 0xF0 {
            inside = true;
            cur.clear();
            cur.push(0xF0);
        } else if inside {
            if b == 0xF7 {
                cur.push(0xF7);
                out.push(std::mem::take(&mut cur));
                inside = false;
            } else if b < 0x80 {
                cur.push(b);
            } else {
                cur.clear();
                inside = false;
            }
        }
    }
    out
}

pub fn hex_preview(bytes: &[u8], max_len: usize) -> String {
    if bytes.len() <= max_len {
        bytes
            .iter()
            .map(|b| format!("{:02X}", b))
            .collect::<Vec<_>>()
            .join(" ")
    } else {
        let head = bytes[..max_len]
            .iter()
            .map(|b| format!("{:02X}", b))
            .collect::<Vec<_>>()
            .join(" ");
        format!("{} … ({}B)", head, bytes.len())
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn roland_manual_page_24_checksum_example() {
        let dt1 = make_dt1(0x10, RolandAddress::new(0x10, 0x00, 0x04, 0x00), &[0x02]);
        assert_eq!(
            dt1,
            vec![0xF0, 0x41, 0x10, 0x00, 0x00, 0x3A, 0x12, 0x10, 0x00, 0x04, 0x00, 0x02, 0x6A, 0xF7]
        );
        match parse_sysex(&dt1) {
            ParsedSysEx::Dt1 {
                device_id,
                address,
                data,
                checksum_valid,
            } => {
                assert_eq!(device_id, 0x10);
                assert_eq!(address, RolandAddress::new(0x10, 0x00, 0x04, 0x00));
                assert_eq!(data, vec![0x02]);
                assert!(checksum_valid);
            }
            _ => panic!("Expected DT1"),
        }
    }

    #[test]
    fn identity_reply_live_hardware_sample() {
        let raw = [
            0xF0, 0x7E, 0x10, 0x06, 0x02, 0x41, 0x3A, 0x02, 0x00, 0x00, 0x00, 0x03, 0x00, 0x00, 0xF7,
        ];
        match parse_sysex(&raw) {
            ParsedSysEx::IdentityReply {
                device_id,
                family_code,
                software_revision,
                ..
            } => {
                assert_eq!(device_id, 0x10);
                assert_eq!(family_code, [0x3A, 0x02]);
                assert_eq!(software_revision, [0x00, 0x03, 0x00, 0x00]);
            }
            _ => panic!("Expected IdentityReply"),
        }
    }

    #[test]
    fn seven_bit_address_math_and_nibbles() {
        assert_eq!(decode_size(&[0x00, 0x00, 0x01, 0x1A]), 154);
        assert_eq!(decode_size(&[0x00, 0x00, 0x01, 0x11]), 145);
        assert_eq!(
            RolandAddress::temp_performance_patch(15),
            RolandAddress::new(0x14, 0x60, 0x00, 0x00)
        );
        assert_eq!(encode_nibble4(1258), [0x00, 0x04, 0x0E, 0x0A]);
        assert_eq!(decode_nibble4(0x00, 0x04, 0x0E, 0x0A), 1258);

        for v in [-20000, -450, 0, 1200, 20000] {
            let e = encode_signed_effect_param(v);
            assert_eq!(decode_signed_effect_param(e[0], e[1], e[2], e[3]), v);
        }
    }
}
