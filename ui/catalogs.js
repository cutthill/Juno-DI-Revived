// Official Roland JUNO-Di Parameter Tables & Catalogs
window.JUNO_CATALOGS = {
  // Roland JUNO Series Palette: Cobalt Blue, Roland Red, Anodized Silver, Ice Blue
  toneColors: ["#2f8cff", "#e53935", "#cfd7e3", "#6eb5ff"],

  categories: [
    { id: 0, code: "---", name: "No Assign" },
    { id: 1, code: "PNO", name: "Ac.Piano" },
    { id: 2, code: "EP",  name: "El.Piano" },
    { id: 3, code: "KEY", name: "Keyboards" },
    { id: 4, code: "BEL", name: "Bell" },
    { id: 5, code: "MLT", name: "Mallet" },
    { id: 6, code: "ORG", name: "Organ" },
    { id: 7, code: "ACD", name: "Accordion" },
    { id: 8, code: "HRM", name: "Harmonica" },
    { id: 9, code: "AGT", name: "Ac.Guitar" },
    { id: 10, code: "EGT", name: "El.Guitar" },
    { id: 11, code: "DGT", name: "Dist.Guitar" },
    { id: 12, code: "BS",  name: "Bass" },
    { id: 13, code: "SBS", name: "Synth Bass" },
    { id: 14, code: "STR", name: "Strings" },
    { id: 15, code: "ORC", name: "Orchestra" },
    { id: 16, code: "HIT", name: "Hit & Stab" },
    { id: 17, code: "WND", name: "Wind" },
    { id: 18, code: "FLT", name: "Flute" },
    { id: 19, code: "BRS", name: "Ac.Brass" },
    { id: 20, code: "SBR", name: "Synth Brass" },
    { id: 21, code: "SAX", name: "Sax" },
    { id: 22, code: "HLD", name: "Hard Lead" },
    { id: 23, code: "SLD", name: "Soft Lead" },
    { id: 24, code: "TEC", name: "Techno Synth" },
    { id: 25, code: "PLS", name: "Pulsating" },
    { id: 26, code: "FX",  name: "Synth FX" },
    { id: 27, code: "SYN", name: "Other Synth" },
    { id: 28, code: "BPD", name: "Bright Pad" },
    { id: 29, code: "SPD", name: "Soft Pad" },
    { id: 30, code: "VOX", name: "Vox / Choir" },
    { id: 31, code: "PLK", name: "Plucked" },
    { id: 32, code: "ETH", name: "Ethnic" },
    { id: 33, code: "FRT", name: "Fretted" },
    { id: 34, code: "PRC", name: "Percussion" },
    { id: 35, code: "SFX", name: "Sound FX" },
    { id: 36, code: "BTS", name: "Beat & Groove" },
    { id: 37, code: "DRM", name: "Drums" },
    { id: 38, code: "CMB", name: "Combination" }
  ],

  presetBanks: [
    { id: "PR-A", name: "Preset Bank A (001–128)", msb: 87, lsb: 64, count: 128 },
    { id: "PR-B", name: "Preset Bank B (129–256)", msb: 87, lsb: 65, count: 128 },
    { id: "PR-C", name: "Preset Bank C (257–384)", msb: 87, lsb: 66, count: 128 },
    { id: "PR-D", name: "Preset Bank D (385–512)", msb: 87, lsb: 67, count: 128 },
    { id: "PR-E", name: "Preset Bank E (513–640)", msb: 87, lsb: 68, count: 128 },
    { id: "PR-F", name: "Preset Bank F (641–768)", msb: 87, lsb: 69, count: 128 },
    { id: "PR-G", name: "Preset Bank G (769–896)", msb: 87, lsb: 70, count: 128 },
    { id: "PR-H", name: "Preset Bank H (897–1024)", msb: 87, lsb: 71, count: 128 },
    { id: "PR-I", name: "Preset Bank I (1025–1082)", msb: 87, lsb: 72, count: 58 },
    { id: "GM2",  name: "GM2 Bank (001–128)", msb: 121, lsb: 0, count: 128 }
  ],

  stretchTuneDepths: ["OFF", "1", "2", "3"],
  patchPriorities: ["LAST", "LOUDEST"],
  monoPoly: ["MONO", "POLY"],
  portaModes: ["NORMAL", "LEGATO"],
  portaTypes: ["RATE", "TIME"],
  portaStarts: ["PITCH", "NOTE"],
  boosters: ["0 dB", "+6 dB", "+12 dB", "+18 dB"],
  tmtVelModes: ["OFF", "ON", "RANDOM", "CYCLE"],
  waveGains: ["-6 dB", "0 dB", "+6 dB", "+12 dB"],
  toneEnvModes: ["NO-SUS", "SUSTAIN"],
  toneDelayModes: ["NORMAL", "HOLD", "KEY-OFF-NORMAL", "KEY-OFF-DECAY"],
  tvfFilterTypes: ["OFF", "LPF", "BPF", "HPF", "PKG", "LPF2", "LPF3"],
  velCurves: ["FIXED", "1", "2", "3", "4", "5", "6", "7"],
  biasDirections: ["LOWER", "UPPER", "LOWER & UPPER", "ALL"],
  lfoWaveforms: ["SIN", "TRI", "SAW-UP", "SAW-DW", "SQR", "RND", "BEND-UP", "BEND-DW", "TRP", "S&H", "CHS", "VSIN", "STEP"],
  lfoOffsets: ["-100", "-50", "0", "+50", "+100"],
  lfoFadeModes: ["ON-IN", "ON-OUT", "OFF-IN", "OFF-OUT"],
  lfoStepTypes: ["TYPE 1", "TYPE 2"],
  randomPitchDepths: ["0","1","2","3","4","5","6","7","8","9","10","20","30","40","50","60","70","80","90","100","200","300","400","500","600","700","800","900","1000","1100","1200"],
  musicalNotes: ["1/64T","1/64","1/32T","1/32","1/16T","1/32.","1/16","1/8T","1/16.","1/8","1/4T","1/8.","1/4","1/2T","1/4.","1/2","1/1T","1/2.","1/1","2/1T","1/1.","2/1"],
  chorusTypes: ["OFF", "CHORUS", "DELAY", "GM2 CHORUS"],
  chorusOutputs: ["MAIN", "REV", "MAIN+REV"],
  reverbTypes: ["ROOM 1", "ROOM 2", "STAGE 1", "STAGE 2", "HALL 1", "HALL 2"],

  matrixDestinations: [
    "OFF", "PCH (Pitch)", "CUT (Cutoff)", "RES (Resonance)", "LEV (Level)", "PAN",
    "DRY Send", "CHO Send", "REV Send",
    "PIT-LFO1", "PIT-LFO2", "TVF-LFO1", "TVF-LFO2",
    "TVA-LFO1", "TVA-LFO2", "PAN-LFO1", "PAN-LFO2",
    "LFO1-RATE", "LFO2-RATE",
    "PIT-ATK", "PIT-DCY", "PIT-REL",
    "TVF-ATK", "TVF-DCY", "TVF-REL",
    "TVA-ATK", "TVA-DCY", "TVA-REL",
    "TMT", "FXM", "MFX-CTRL 1", "MFX-CTRL 2", "MFX-CTRL 3", "MFX-CTRL 4"
  ],

  mfxTypes: [
    "00: THROUGH", "01: EQUALIZER", "02: SPECTRUM", "03: ISOLATOR", "04: LOW BOOST",
    "05: SUPER FILTER", "06: STEP FILTER", "07: ENHANCER", "08: AUTO WAH", "09: HUMANIZER",
    "10: SPEAKER SIMULATOR", "11: PHASER", "12: STEP PHASER", "13: MULTI STAGE PHASER",
    "14: INFINITE PHASER", "15: RING MODULATOR", "16: TREMOLO", "17: AUTO PAN", "18: SLICER",
    "19: ROTARY", "20: VK ROTARY", "21: CHORUS", "22: HEXA-CHORUS", "23: TREMOLO CHORUS",
    "24: SPACE-D", "25: FLANGER", "26: STEP FLANGER", "27: OVERDRIVE", "28: DISTORTION",
    "29: GUITAR AMP SIM", "30: COMPRESSOR", "31: LIMITER", "32: GATE", "33: DELAY",
    "34: MODULATION DELAY", "35: 3TAP PAN DELAY", "36: 4TAP PAN DELAY", "37: MULTI TAP DELAY",
    "38: REVERSE DELAY", "39: TIME CTRL DELAY", "40: LOFI COMPRESS", "41: BIT CRUSHER",
    "42: PITCH SHIFTER", "43: 2VOICE PITCH SHIFTER", "44: OVERDRIVE → CHORUS",
    "45: OVERDRIVE → FLANGER", "46: OVERDRIVE → DELAY", "47: DISTORTION → CHORUS",
    "48: DISTORTION → FLANGER", "49: DISTORTION → DELAY", "50: ENHANCER → CHORUS",
    "51: ENHANCER → FLANGER", "52: ENHANCER → DELAY", "53: CHORUS → DELAY",
    "54: FLANGER → DELAY", "55: CHORUS → FLANGER", "56: JD MULTI", "57: GTR MULTI A",
    "58: GTR MULTI B", "59: GTR MULTI C", "60: CLEAN GTR MULTI A", "61: CLEAN GTR MULTI B",
    "62: BASS MULTI", "63: RHODES MULTI", "64: KEYBOARD MULTI", "65: CHORUS / DELAY",
    "66: FLANGER / DELAY", "67: CHORUS / FLANGER", "68: OVERDRIVE 1 / OD 2",
    "69: OD/DIST / ROTARY", "70: OD/DIST / PHASER", "71: OD/DIST / AUTO WAH",
    "72: PHASER / ROTARY", "73: PHASER / AUTO WAH", "74: PHONOGRAPH", "75: PIANO AMBIENCE",
    "76: CENTER CANCELER", "77: SUBSONIC", "78: SYMPATHETIC RESONANCE", "79: VOCODER"
  ]
};

// Populate 0...109 Matrix Control Sources
window.JUNO_CATALOGS.matrixSources = Array.from({ length: 110 }, (_, i) => {
  if (i === 0) return "OFF";
  if (i >= 1 && i <= 31) return `CC${String(i).padStart(2, "0")}`;
  if (i === 32) return "--- (CC32)";
  if (i >= 33 && i <= 95) return `CC${String(i).padStart(2, "0")}`;
  const tail = [
    "PITCH BEND", "AFTERTOUCH", "SYS-CTRL 1", "SYS-CTRL 2", "SYS-CTRL 3", "SYS-CTRL 4",
    "VELOCITY", "KEYFOLLOW", "TEMPO", "LFO 1", "LFO 2", "PITCH ENV", "TVF ENV", "TVA ENV"
  ];
  return tail[i - 96] || `SRC ${i}`;
});

window.JUNO_CATALOGS.noteName = (n) => {
  const names = ["C", "C#", "D", "Eb", "E", "F", "F#", "G", "G#", "A", "Bb", "B"];
  const c = Math.max(0, Math.min(127, n));
  return `${names[c % 12]}${Math.floor(c / 12) - 1}`;
};

window.JUNO_CATALOGS.panText = (v) => {
  const d = v - 64;
  return d === 0 ? "C" : d < 0 ? `L${Math.abs(d)}` : `R${d}`;
};

window.JUNO_CATALOGS.rateText = (v) => {
  if (v <= 127) return String(v);
  return `♩ ${window.JUNO_CATALOGS.musicalNotes[v - 128] || v}`;
};

window.JUNO_CATALOGS.catById = (id) =>
  window.JUNO_CATALOGS.categories[id] || { id, code: `C${id}`, name: `Category ${id}` };
