(() => {
  const CAT = window.JUNO_CATALOGS;
  const tauriCore = window.__TAURI__ && window.__TAURI__.core;
  const tauriEvent = window.__TAURI__ && window.__TAURI__.event;
  const toneTextColor = (idx) => (idx >= 2 ? "#090b0f" : "#f7faff");

  const invoke = async (cmd, args = {}) => {
    if (!tauriCore) throw new Error("Tauri runtime unavailable");
    return tauriCore.invoke(cmd, args);
  };

  // --- Nibble Helpers matching Roland JUNO-Di MIDI Implementation ---
  const encNib2 = (v) => {
    const c = Math.max(0, Math.min(255, v | 0));
    return [(c >> 4) & 0x0f, c & 0x0f];
  };
  const decNib2 = (b0, b1) => (((b0 & 0x0f) << 4) | (b1 & 0x0f));

  const encNib4 = (v) => {
    const c = Math.max(0, Math.min(65535, v | 0));
    return [(c >> 12) & 0x0f, (c >> 8) & 0x0f, (c >> 4) & 0x0f, c & 0x0f];
  };
  const decNib4 = (b0, b1, b2, b3) =>
    (((b0 & 0x0f) << 12) | ((b1 & 0x0f) << 8) | ((b2 & 0x0f) << 4) | (b3 & 0x0f));

  const encSignedFx = (v) => encNib4(Math.max(-20000, Math.min(20000, v | 0)) + 32768);
  const decSignedFx = (b0, b1, b2, b3) => decNib4(b0, b1, b2, b3) - 32768;

  // --- App State ---
  const state = {
    inputs: [],
    outputs: [],
    status: {
      isConnected: false,
      inputName: "Not Connected",
      outputName: "Not Connected",
      selectedInputIndex: null,
      selectedOutputIndex: null,
      deviceId: 16,
      firmwareVersion: "—",
      soundMode: 0,
      currentBankId: "PR-A",
      currentProgram: 0,
      keyboardVelocity: 0,
      platform: "desktop"
    },
    activePatch: null,
    userSlots: [],
    localLibrary: [],
    logs: [],
    selectedTone: 0,
    copiedTone: null,
    edited: false,
    sidebarTab: "user",
    presetBankId: "PR-A",
    userSearch: "",
    userCatFilter: -1,
    editorTab: "common",
    auditionVelocity: 102
  };

  // Coalesced real-time DT1 queue (~55 Hz)
  const pendingSlices = new Map();
  let sliceTimer = null;

  function queueSliceWrite(subBlock, offset, bytes) {
    state.edited = true;
    document.getElementById("editedBadge").classList.remove("hidden");
    const key = `${subBlock}:${offset}:${bytes.length}`;
    pendingSlices.set(key, { subBlock, offset, bytes });
    if (!sliceTimer) {
      sliceTimer = setTimeout(async () => {
        const batch = Array.from(pendingSlices.values());
        pendingSlices.clear();
        sliceTimer = null;
        for (const item of batch) {
          try {
            await invoke("write_patch_slice", item);
          } catch (e) {
            setStatus(`MIDI write error: ${e}`);
          }
        }
      }, 18);
    }
  }

  function toneSubBlock(t) {
    return ["tone1", "tone2", "tone3", "tone4"][t] || "tone1";
  }

  function patchNameFromBytes(common) {
    if (!common || common.length < 12) return "INIT PATCH";
    let s = "";
    for (let i = 0; i < 12; i++) {
      const b = common[i];
      s += b >= 32 && b <= 125 ? String.fromCharCode(b) : " ";
    }
    return s.replace(/\s+$/, "") || "(Unnamed)";
  }

  function setStatus(msg) {
    document.getElementById("statusBanner").textContent = msg;
  }

  function applyFullSnapshot(snap, msg) {
    state.inputs = snap.inputs || [];
    state.outputs = snap.outputs || [];
    state.status = snap.status || state.status;
    state.activePatch = snap.activePatch;
    state.userSlots = snap.userSlots || [];
    state.localLibrary = snap.localLibrary || [];
    state.logs = snap.logs || [];
    state.edited = false;
    renderHeader();
    renderSidebar();
    renderEditor();
    if (msg) setStatus(msg);
  }

  // --- Header & Tone Master Strip ---
  function renderHeader() {
    const st = state.status;
    const p = state.activePatch;
    if (!p) return;

    document.getElementById("osBadge").textContent = st.platform.toUpperCase();
    const led = document.getElementById("connLed");
    led.className = `led ${st.isConnected ? "online" : "offline"}`;
    document.getElementById("connSummary").textContent = st.isConnected
      ? `${st.inputName} • ID ${st.deviceId + 1} • FW ${st.firmwareVersion}`
      : "USB Offline (Switch JUNO-Di USB Driver to GENERIC)";

    document.querySelectorAll("#modeSwitch .seg-btn").forEach((btn) => {
      btn.classList.toggle("active", Number(btn.dataset.mode) === (st.soundMode === 1 ? 1 : 0));
    });

    document.getElementById("bankProgBadge").textContent =
      `${st.currentBankId} ${String((st.currentProgram || 0) + 1).padStart(3, "0")}`;

    const nameEl = document.getElementById("patchNameInput");
    if (document.activeElement !== nameEl) {
      nameEl.value = patchNameFromBytes(p.common);
    }

    const catSel = document.getElementById("patchCategorySelect");
    catSel.value = String(p.common[0x0c] || 0);

    document.getElementById("editedBadge").classList.toggle("hidden", !state.edited);

    document.getElementById("lcdLevel").value = p.common[0x0e];
    document.getElementById("lcdLevelVal").textContent = p.common[0x0e];
    document.getElementById("lcdPan").value = p.common[0x0f];
    document.getElementById("lcdPanVal").textContent = CAT.panText(p.common[0x0f]);

    document.getElementById("btnPoly").classList.toggle("active", p.common[0x16] !== 0);
    document.getElementById("btnPoly").textContent = p.common[0x16] !== 0 ? "POLY" : "MONO";
    document.getElementById("btnPorta").classList.toggle("active", p.common[0x19] !== 0);

    const kbdBtn = document.getElementById("btnKbdVel");
    const isRealVel = st.keyboardVelocity === 0;
    kbdBtn.classList.toggle("active", isRealVel);
    kbdBtn.textContent = isRealVel ? "KBD VEL: REAL" : `KBD VEL: FIX(${st.keyboardVelocity})`;

    document.getElementById("btnPasteTone").disabled = !state.copiedTone;

    // Tone 1-4 master pills
    const grid = document.getElementById("toneMasterGrid");
    grid.innerHTML = "";
    for (let t = 0; t < 4; t++) {
      const isOn = p.tmt[0x05 + t * 9] !== 0;
      const isSel = state.selectedTone === t;
      const col = CAT.toneColors[t];
      const tn = p.tones[t];
      const waveL = decNib4(tn[0x2c], tn[0x2d], tn[0x2e], tn[0x2f]);

      const card = document.createElement("div");
      card.className = "tone-pill-card";
      if (isSel) card.style.borderColor = col;

      const top = document.createElement("div");
      top.className = "tone-pill-top";

      const dot = document.createElement("button");
      dot.className = "tone-pwr-dot";
      dot.title = `Toggle Tone ${t + 1} On/Off`;
      if (isOn) {
        dot.style.background = col;
        dot.style.boxShadow = `0 0 6px ${col}`;
      }
      dot.onclick = () => {
        const next = isOn ? 0 : 1;
        p.tmt[0x05 + t * 9] = next;
        queueSliceWrite("tmt", 0x05 + t * 9, [next]);
        renderHeader();
        if (state.editorTab === "common" || state.editorTab === "grid") renderEditor();
      };

      const selBtn = document.createElement("button");
      selBtn.className = "tone-sel-btn";
      selBtn.textContent = `T${t + 1}`;
      if (isSel) {
        selBtn.style.background = col;
        selBtn.style.borderColor = col;
        selBtn.style.color = toneTextColor(t);
      }
      selBtn.onclick = () => {
        state.selectedTone = t;
        renderHeader();
        renderEditor();
      };

      top.append(dot, selBtn);
      const wLbl = document.createElement("div");
      wLbl.className = "tone-wave-lbl";
      wLbl.style.color = isOn ? col : "";
      wLbl.textContent = `W:${waveL}`;

      card.append(top, wLbl);
      grid.appendChild(card);
    }
  }

  // --- Librarian Sidebar ---
  function renderSidebar() {
    document.querySelectorAll("#sidebarTabs .seg-btn").forEach((b) => {
      b.classList.toggle("active", b.dataset.tab === state.sidebarTab);
    });

    const ctrls = document.getElementById("sidebarControls");
    const list = document.getElementById("sidebarList");
    ctrls.innerHTML = "";
    list.innerHTML = "";

    if (state.sidebarTab === "user") {
      const search = document.createElement("input");
      search.className = "search-input";
      search.placeholder = "Search User Patches (U001–U128)…";
      search.value = state.userSearch;
      search.oninput = () => {
        state.userSearch = search.value;
        renderUserSlotRows(list);
      };

      const row1 = document.createElement("div");
      row1.className = "btn-row";

      const catFilter = document.createElement("select");
      catFilter.className = "ctrl-select";
      catFilter.innerHTML = `<option value="-1">All Categories</option>` +
        CAT.categories.map((c) => `<option value="${c.id}">[${c.code}] ${c.name}</option>`).join("");
      catFilter.value = String(state.userCatFilter);
      catFilter.onchange = () => {
        state.userCatFilter = Number(catFilter.value);
        renderUserSlotRows(list);
      };

      const btnScan = document.createElement("button");
      btnScan.className = "btn btn-sm btn-blue";
      btnScan.textContent = "Scan 128";
      btnScan.style.whiteSpace = "nowrap";
      btnScan.onclick = scanUserBankSlots;
      row1.append(catFilter, btnScan);

      const row2 = document.createElement("div");
      row2.className = "btn-row";
      const btnImp = document.createElement("button");
      btnImp.className = "btn btn-sm";
      btnImp.style.flex = "1";
      btnImp.textContent = "Import .syx/.json";
      btnImp.onclick = () => document.getElementById("hiddenFileInput").click();

      const btnBak = document.createElement("button");
      btnBak.className = "btn btn-sm";
      btnBak.style.flex = "1";
      btnBak.textContent = "Backup Bank";
      btnBak.onclick = backupFullUserBank;

      row2.append(btnImp, btnBak);
      ctrls.append(search, row1, row2);
      renderUserSlotRows(list);
    } else if (state.sidebarTab === "presets") {
      const bankSel = document.createElement("select");
      bankSel.className = "ctrl-select";
      bankSel.innerHTML = CAT.presetBanks
        .map((b) => `<option value="${b.id}">${b.name}</option>`)
        .join("");
      bankSel.value = state.presetBankId;
      bankSel.onchange = () => {
        state.presetBankId = bankSel.value;
        renderSidebar();
      };

      const hint = document.createElement("div");
      hint.style.color = "var(--silver-mid)";
      hint.style.fontSize = "10.5px";
      hint.textContent = "Click any factory preset to switch your JUNO-Di and pull all 4 Tones, Envelopes & MFX into the editor.";
      ctrls.append(bankSel, hint);

      const chosen = CAT.presetBanks.find((b) => b.id === state.presetBankId) || CAT.presetBanks[0];
      const grid = document.createElement("div");
      grid.className = "preset-grid";
      for (let pc = 0; pc < chosen.count; pc++) {
        const cell = document.createElement("div");
        const active = state.status.currentBankId === chosen.id && state.status.currentProgram === pc;
        cell.className = `preset-cell ${active ? "active" : ""}`;
        cell.innerHTML = `<div style="font-size:9px;opacity:0.75">${chosen.id}</div><div>${String(pc + 1).padStart(3, "0")}</div>`;
        cell.onclick = async () => {
          setStatus(`Loading ${chosen.id} ${String(pc + 1).padStart(3, "0")}…`);
          try {
            const snap = await invoke("select_bank_and_program", {
              bankId: chosen.id,
              msb: chosen.msb,
              lsb: chosen.lsb,
              program: pc
            });
            applyFullSnapshot(snap, `Loaded ${chosen.id} ${String(pc + 1).padStart(3, "0")} ('${patchNameFromBytes(snap.activePatch.common)}')`);
          } catch (e) {
            setStatus(`${e}`);
          }
        };
        grid.appendChild(cell);
      }
      list.appendChild(grid);
    } else {
      const row = document.createElement("div");
      row.className = "btn-row";

      const btnSave = document.createElement("button");
      btnSave.className = "btn btn-sm btn-blue";
      btnSave.style.flex = "1";
      btnSave.textContent = "+ Save Current";
      btnSave.onclick = saveCurrentToLocalLibrary;

      const btnExp = document.createElement("button");
      btnExp.className = "btn btn-sm";
      btnExp.style.flex = "1";
      btnExp.textContent = "Save As .syx";
      btnExp.onclick = () => exportPatchSyx(state.activePatch);

      row.append(btnSave, btnExp);

      const btnImp = document.createElement("button");
      btnImp.className = "btn btn-sm";
      btnImp.textContent = "Import .syx / Bank JSON";
      btnImp.onclick = () => document.getElementById("hiddenFileInput").click();

      ctrls.append(row, btnImp);

      if (state.localLibrary.length === 0) {
        list.innerHTML = `<div style="padding:24px 12px;text-align:center;color:var(--silver-mid)">No local patches saved yet.<br><br>Click <b>+ Save Current</b> (or <b>File → Save</b>) or import a <code>.syx</code> file to keep unlimited patches on your computer.</div>`;
      } else {
        state.localLibrary.forEach((item) => {
          const name = patchNameFromBytes(item.patch.common);
          const cat = CAT.catById(item.patch.common[0x0c] || 0);
          const r = document.createElement("div");
          r.className = "slot-row";
          r.innerHTML = `
            <div style="flex:1;overflow:hidden">
              <div class="slot-name" style="font-weight:700">${escapeHtml(name)}</div>
              <div style="font-size:9.5px;color:var(--silver-mid)">${cat.name} • ${escapeHtml(item.notes || item.savedAt)}</div>
            </div>
          `;
          const btnAud = document.createElement("button");
          btnAud.className = "btn btn-xs";
          btnAud.textContent = "Audition";
          btnAud.onclick = async (ev) => {
            ev.stopPropagation();
            setStatus(`Auditioning '${name}' in Temporary memory…`);
            const snap = await invoke("push_patch_to_temp", { patch: item.patch });
            applyFullSnapshot(snap, `Auditioning '${name}' on JUNO-Di`);
          };
          const btnDel = document.createElement("button");
          btnDel.className = "btn btn-xs";
          btnDel.textContent = "✕";
          btnDel.onclick = async (ev) => {
            ev.stopPropagation();
            state.localLibrary = await invoke("delete_from_local_library", { id: item.id });
            renderSidebar();
          };
          r.append(btnAud, btnDel);
          list.appendChild(r);
        });
      }
    }
  }

  function renderUserSlotRows(container) {
    container.innerHTML = "";
    const q = state.userSearch.trim().toLowerCase();
    state.userSlots.forEach((slot) => {
      if (state.userCatFilter >= 0 && slot.categoryId !== state.userCatFilter) return;
      const num = `U${String(slot.id + 1).padStart(3, "0")}`;
      const cat = CAT.catById(slot.categoryId);
      if (q && !slot.name.toLowerCase().includes(q) && !num.toLowerCase().includes(q) && !cat.name.toLowerCase().includes(q)) {
        return;
      }
      const row = document.createElement("div");
      const active = state.status.currentBankId === "USER" && state.status.currentProgram === slot.id;
      row.className = `slot-row ${active ? "active" : ""}`;
      row.innerHTML = `
        <span class="slot-num">${num}</span>
        <span class="slot-name">${escapeHtml(slot.name)}</span>
        ${slot.isLoaded ? `<span class="cat-pill">${cat.code}</span>` : ""}
      `;
      row.onclick = async () => {
        setStatus(`Selecting ${num}…`);
        try {
          const snap = await invoke("select_bank_and_program", {
            bankId: "USER",
            msb: 87,
            lsb: 0,
            program: slot.id
          });
          applyFullSnapshot(snap, `Loaded ${num} '${patchNameFromBytes(snap.activePatch.common)}'`);
        } catch (e) {
          setStatus(`${e}`);
        }
      };
      container.appendChild(row);
    });
  }

  // --- UI Control Builders (Zero Re-Render Slider Drag!) ---
  function makeCard(title, accent) {
    const card = document.createElement("div");
    card.className = "synth-card";
    const h = document.createElement("div");
    h.className = "card-title";
    h.innerHTML = `<span>${escapeHtml(title)}</span>`;
    if (accent) h.style.color = accent;
    card.appendChild(h);
    return card;
  }

  function makeSlider(label, value, min, max, opts = {}) {
    const row = document.createElement("div");
    row.className = "param-row";

    const lbl = document.createElement("span");
    lbl.className = "param-label";
    lbl.textContent = label;

    const input = document.createElement("input");
    input.type = "range";
    input.className = "param-slider";
    input.min = min;
    input.max = max;
    input.value = value;
    if (opts.accent) input.style.accentColor = opts.accent;

    const valSpan = document.createElement("span");
    valSpan.className = "param-val";
    if (opts.accent) valSpan.style.color = opts.accent;
    const fmt = opts.format || ((v) => (min < 0 && v > 0 ? `+${v}` : `${v}`));
    valSpan.textContent = fmt(Number(value));

    input.oninput = () => {
      const v = Number(input.value);
      valSpan.textContent = fmt(v);
      if (opts.onChange) opts.onChange(v);
    };
    input.ondblclick = () => {
      const def = opts.defaultValue !== undefined ? opts.defaultValue : (min <= 0 && max >= 0 ? 0 : min);
      input.value = def;
      valSpan.textContent = fmt(def);
      if (opts.onChange) opts.onChange(def);
    };

    row.append(lbl, input, valSpan);
    return row;
  }

  function makeSelect(label, value, options, onChange) {
    const row = document.createElement("div");
    row.className = "param-row";
    const lbl = document.createElement("span");
    lbl.className = "param-label";
    lbl.textContent = label;

    const sel = document.createElement("select");
    sel.className = "param-select";
    options.forEach((optText, idx) => {
      const o = document.createElement("option");
      o.value = idx;
      o.textContent = optText;
      sel.appendChild(o);
    });
    sel.value = Math.max(0, Math.min(options.length - 1, value | 0));
    sel.onchange = () => onChange(Number(sel.value));

    row.append(lbl, sel);
    return row;
  }

  function makeToggle(label, isOn, onChange) {
    return makeSelect(label, isOn ? 1 : 0, ["OFF", "ON"], (v) => onChange(v === 1));
  }

  // --- Envelope Canvas Renderer ---
  function drawEnvelopeCanvas(canvas, times, normLevels, isBipolar, color) {
    const dpr = window.devicePixelRatio || 1;
    const w = canvas.clientWidth || 380;
    const h = canvas.clientHeight || 120;
    canvas.width = w * dpr;
    canvas.height = h * dpr;
    const ctx = canvas.getContext("2d");
    ctx.scale(dpr, dpr);
    ctx.clearRect(0, 0, w, h);

    const pad = 12;
    const uw = w - 2 * pad;
    const uh = h - 2 * pad;

    ctx.strokeStyle = "rgba(255,255,255,0.08)";
    ctx.lineWidth = 1;
    for (let r = 0; r <= 4; r++) {
      const y = pad + (uh * r) / 4;
      ctx.beginPath();
      ctx.moveTo(pad, y);
      ctx.lineTo(w - pad, y);
      ctx.stroke();
    }

    if (isBipolar) {
      ctx.save();
      ctx.setLineDash([4, 3]);
      ctx.strokeStyle = "rgba(255,255,255,0.24)";
      ctx.beginPath();
      ctx.moveTo(pad, h / 2);
      ctx.lineTo(w - pad, h / 2);
      ctx.stroke();
      ctx.restore();
    }

    const susW = uw * 0.2;
    const dynW = uw - susW;
    const weights = times.map((t) => Math.max(6, t));
    const totalW = weights.reduce((a, b) => a + b, 0) || 1;

    const yOf = (n) => pad + uh * (1 - Math.max(0, Math.min(1, n)));
    const p0 = [pad, yOf(normLevels[0])];
    const p1 = [p0[0] + (weights[0] / totalW) * dynW, yOf(normLevels[1])];
    const p2 = [p1[0] + (weights[1] / totalW) * dynW, yOf(normLevels[2])];
    const p3 = [p2[0] + (weights[2] / totalW) * dynW, yOf(normLevels[3])];
    const pSus = [p3[0] + susW, yOf(normLevels[3])];
    const p4 = [pSus[0] + (weights[3] / totalW) * dynW, yOf(normLevels[4])];
    const pts = [p0, p1, p2, p3, pSus, p4];

    const baseY = isBipolar ? h / 2 : h - pad;
    ctx.fillStyle = `${color}28`;
    ctx.beginPath();
    ctx.moveTo(p0[0], baseY);
    pts.forEach(([x, y]) => ctx.lineTo(x, y));
    ctx.lineTo(p4[0], baseY);
    ctx.closePath();
    ctx.fill();

    ctx.strokeStyle = color;
    ctx.lineWidth = 2.2;
    ctx.beginPath();
    pts.forEach(([x, y], i) => (i === 0 ? ctx.moveTo(x, y) : ctx.lineTo(x, y)));
    ctx.stroke();

    ctx.fillStyle = color;
    [p0, p1, p2, p3, p4].forEach(([x, y]) => {
      ctx.beginPath();
      ctx.arc(x, y, 3.6, 0, Math.PI * 2);
      ctx.fill();
    });
  }

  // --- 8-Tab Main Editor Renderer ---
  function renderEditor() {
    document.querySelectorAll("#editorTabBar .tab-btn").forEach((b) => {
      b.classList.toggle("active", b.dataset.edtab === state.editorTab);
    });

    const root = document.getElementById("editorContent");
    root.innerHTML = "";
    const p = state.activePatch;
    if (!p) return;

    const tIdx = state.selectedTone;
    const tn = p.tones[tIdx];
    const tCol = CAT.toneColors[tIdx];
    const tBlock = toneSubBlock(tIdx);

    const addToneBanner = (title) => {
      const b = document.createElement("div");
      b.className = "tone-banner";
      b.style.background = `${tCol}1c`;
      b.style.border = `1px solid ${tCol}55`;
      b.style.color = tCol;
      const muted = p.tmt[0x05 + tIdx * 9] === 0 ? " (CURRENTLY MUTED)" : "";
      b.innerHTML = `<span>EDITING TONE ${tIdx + 1} — ${title}${muted}</span>`;
      const btns = document.createElement("div");
      btns.style.display = "flex";
      btns.style.gap = "5px";
      for (let i = 0; i < 4; i++) {
        const tb = document.createElement("button");
        tb.className = "btn btn-xs";
        tb.textContent = `Tone ${i + 1}`;
        if (i === tIdx) {
          tb.style.background = CAT.toneColors[i];
          tb.style.borderColor = CAT.toneColors[i];
          tb.style.color = toneTextColor(i);
        }
        tb.onclick = () => {
          state.selectedTone = i;
          renderHeader();
          renderEditor();
        };
        btns.appendChild(tb);
      }
      b.appendChild(btns);
      root.appendChild(b);
    };

    if (state.editorTab === "common") {
      renderCommonTab(root, p);
    } else if (state.editorTab === "wg") {
      addToneBanner("WAVE GENERATOR & PITCH");
      renderWgPitchTab(root, tn, tIdx, tCol, tBlock);
    } else if (state.editorTab === "tvf") {
      addToneBanner("TVF — TIME VARIANT FILTER");
      renderTvfTab(root, tn, tIdx, tCol, tBlock);
    } else if (state.editorTab === "tva") {
      addToneBanner("TVA — TIME VARIANT AMPLIFIER");
      renderTvaTab(root, tn, tIdx, tCol, tBlock);
    } else if (state.editorTab === "lfo") {
      addToneBanner("DUAL LFO & 16-STEP SEQUENCER");
      renderLfoTab(root, tn, tIdx, tCol, tBlock);
    } else if (state.editorTab === "matrix") {
      renderMatrixTab(root, p);
    } else if (state.editorTab === "effects") {
      renderEffectsTab(root, p);
    } else if (state.editorTab === "grid") {
      renderFourToneGridTab(root, p);
    }
  }

  function setCommon(p, off, val) {
    p.common[off] = val & 0x7f;
    queueSliceWrite("common", off, [p.common[off]]);
    if ([0x0e, 0x0f, 0x16, 0x19].includes(off)) renderHeader();
  }

  function setTone(tn, tBlock, off, val) {
    tn[off] = val & 0x7f;
    queueSliceWrite(tBlock, off, [tn[off]]);
  }

  // TAB 1: Common & TMT
  function renderCommonTab(root, p) {
    const topGrid = document.createElement("div");
    topGrid.className = "grid-2col";

    const c1 = makeCard("Patch Common & Tuning");
    c1.append(
      makeSlider("Patch Level", p.common[0x0e], 0, 127, { defaultValue: 120, onChange: (v) => setCommon(p, 0x0e, v) }),
      makeSlider("Patch Pan", p.common[0x0f], 0, 127, { defaultValue: 64, format: CAT.panText, onChange: (v) => setCommon(p, 0x0f, v) }),
      makeSlider("Coarse Tune (semi)", p.common[0x11] - 64, -48, 48, { onChange: (v) => setCommon(p, 0x11, v + 64) }),
      makeSlider("Fine Tune (cent)", p.common[0x12] - 64, -50, 50, { onChange: (v) => setCommon(p, 0x12, v + 64) }),
      makeSlider("Octave Shift", p.common[0x13] - 64, -3, 3, { onChange: (v) => setCommon(p, 0x13, v + 64) }),
      makeSelect("Stretch Tune Depth", p.common[0x14], CAT.stretchTuneDepths, (v) => setCommon(p, 0x14, v)),
      makeSlider("Analog Feel", p.common[0x15], 0, 127, { onChange: (v) => setCommon(p, 0x15, v) }),
      makeSelect("Voice Priority", p.common[0x10], CAT.patchPriorities, (v) => setCommon(p, 0x10, v)),
      makeSlider("Bend Range Up", p.common[0x29], 0, 48, { defaultValue: 2, onChange: (v) => setCommon(p, 0x29, v) }),
      makeSlider("Bend Range Down", p.common[0x2a], 0, 48, { defaultValue: 2, onChange: (v) => setCommon(p, 0x2a, v) })
    );

    const rightStack = document.createElement("div");
    rightStack.className = "col-stack";

    const c2 = makeCard("Mono / Poly & Portamento", "var(--silver)");
    c2.append(
      makeSelect("Voice Mode", p.common[0x16], CAT.monoPoly, (v) => setCommon(p, 0x16, v)),
      makeToggle("Legato Switch", p.common[0x17] !== 0, (on) => setCommon(p, 0x17, on ? 1 : 0)),
      makeToggle("Legato Retrigger", p.common[0x18] !== 0, (on) => setCommon(p, 0x18, on ? 1 : 0)),
      makeToggle("Portamento Switch", p.common[0x19] !== 0, (on) => setCommon(p, 0x19, on ? 1 : 0)),
      makeSelect("Portamento Mode", p.common[0x1a], CAT.portaModes, (v) => setCommon(p, 0x1a, v)),
      makeSelect("Portamento Type", p.common[0x1b], CAT.portaTypes, (v) => setCommon(p, 0x1b, v)),
      makeSelect("Portamento Start", p.common[0x1c], CAT.portaStarts, (v) => setCommon(p, 0x1c, v)),
      makeSlider("Portamento Time", p.common[0x1d], 0, 127, { accent: "var(--blue)", onChange: (v) => setCommon(p, 0x1d, v) })
    );

    const c3 = makeCard("Global Knob Offsets & Structure", "var(--red-bright)");
    const structures = Array.from({ length: 10 }, (_, i) => `TYPE ${i + 1}`);
    const setTmt = (off, v) => {
      p.tmt[off] = v & 0x7f;
      queueSliceWrite("tmt", off, [p.tmt[off]]);
    };
    c3.append(
      makeSlider("Cutoff Offset", p.common[0x22] - 64, -63, 63, { accent: "var(--red)", onChange: (v) => setCommon(p, 0x22, v + 64) }),
      makeSlider("Resonance Offset", p.common[0x23] - 64, -63, 63, { accent: "var(--red)", onChange: (v) => setCommon(p, 0x23, v + 64) }),
      makeSlider("Attack Offset", p.common[0x24] - 64, -63, 63, { accent: "var(--red)", onChange: (v) => setCommon(p, 0x24, v + 64) }),
      makeSlider("Release Offset", p.common[0x25] - 64, -63, 63, { accent: "var(--red)", onChange: (v) => setCommon(p, 0x25, v + 64) }),
      makeSelect("Structure 1 & 2", p.tmt[0x00], structures, (v) => setTmt(0x00, v)),
      makeSelect("Booster 1 & 2", p.tmt[0x01], CAT.boosters, (v) => setTmt(0x01, v)),
      makeSelect("Structure 3 & 4", p.tmt[0x02], structures, (v) => setTmt(0x02, v)),
      makeSelect("Booster 3 & 4", p.tmt[0x03], CAT.boosters, (v) => setTmt(0x03, v)),
      makeSelect("TMT Velocity Mode", p.tmt[0x04], CAT.tmtVelModes, (v) => setTmt(0x04, v))
    );

    rightStack.append(c2, c3);
    topGrid.append(c1, rightStack);
    root.appendChild(topGrid);

    // Visual TMT 4-Tone Keyboard & Velocity Zone Card
    const zCard = makeCard("Tone Mix Table (TMT) — 4-Tone Keyboard & Velocity Zones");
    zCard.style.marginTop = "12px";

    for (let t = 0; t < 4; t++) {
      const base = 0x05 + t * 9;
      const col = CAT.toneColors[t];
      const zr = document.createElement("div");
      zr.className = "zone-row";

      const updateZoneDom = () => {
        const on = p.tmt[base] !== 0;
        const kL = p.tmt[base + 1], kU = p.tmt[base + 2];
        const vL = Math.max(1, p.tmt[base + 5]), vU = Math.max(1, p.tmt[base + 6]);
        kTxt.textContent = `Key: ${CAT.noteName(kL)}–${CAT.noteName(kU)}`;
        vTxt.textContent = `Vel: ${vL}–${vU}`;
        kFill.style.display = on ? "block" : "none";
        kFill.style.left = `${(kL / 127) * 100}%`;
        kFill.style.width = `${Math.max(2, ((Math.max(kL, kU) - kL) / 127) * 100)}%`;
        vFill.style.display = on ? "block" : "none";
        vFill.style.left = `${((vL - 1) / 126) * 100}%`;
        vFill.style.width = `${Math.max(2, ((Math.max(vL, vU) - vL) / 126) * 100)}%`;
      };

      const tLbl = document.createElement("button");
      tLbl.className = "btn btn-xs";
      tLbl.style.color = col;
      tLbl.textContent = `Tone ${t + 1}`;
      tLbl.onclick = () => {
        state.selectedTone = t;
        renderHeader();
        renderEditor();
      };

      const kTxt = document.createElement("span");
      kTxt.style.fontFamily = "var(--mono)";
      const kTrack = document.createElement("div");
      kTrack.className = "zone-bar-track";
      const kFill = document.createElement("div");
      kFill.className = "zone-bar-fill";
      kFill.style.background = col;
      kTrack.appendChild(kFill);

      const vTxt = document.createElement("span");
      vTxt.style.fontFamily = "var(--mono)";
      vTxt.style.textAlign = "right";
      const vTrack = document.createElement("div");
      vTrack.className = "zone-bar-track";
      const vFill = document.createElement("div");
      vFill.className = "zone-bar-fill";
      vFill.style.background = col;
      vTrack.appendChild(vFill);

      zr.append(tLbl, kTxt, kTrack, vTxt, vTrack);
      zCard.appendChild(zr);
      updateZoneDom();

      if (t === state.selectedTone) {
        const sub = document.createElement("div");
        sub.className = "grid-2col";
        sub.style.padding = "8px";
        sub.style.background = "rgba(0,0,0,0.22)";
        sub.style.borderRadius = "6px";
        sub.style.margin = "6px 0";

        const sLeft = document.createElement("div");
        const sRight = document.createElement("div");
        const editZ = (fOff, v) => {
          p.tmt[base + fOff] = v & 0x7f;
          queueSliceWrite("tmt", base + fOff, [p.tmt[base + fOff]]);
          updateZoneDom();
        };
        sLeft.append(
          makeSlider("Key Lower", p.tmt[base + 1], 0, 127, { accent: col, format: CAT.noteName, onChange: (v) => editZ(1, v) }),
          makeSlider("Key Upper", p.tmt[base + 2], 0, 127, { accent: col, format: CAT.noteName, onChange: (v) => editZ(2, v) }),
          makeSlider("Key Fade Low", p.tmt[base + 3], 0, 127, { accent: col, onChange: (v) => editZ(3, v) }),
          makeSlider("Key Fade High", p.tmt[base + 4], 0, 127, { accent: col, onChange: (v) => editZ(4, v) })
        );
        sRight.append(
          makeSlider("Velocity Lower", Math.max(1, p.tmt[base + 5]), 1, 127, { accent: col, onChange: (v) => editZ(5, v) }),
          makeSlider("Velocity Upper", Math.max(1, p.tmt[base + 6]), 1, 127, { accent: col, onChange: (v) => editZ(6, v) }),
          makeSlider("Vel Fade Low", p.tmt[base + 7], 0, 127, { accent: col, onChange: (v) => editZ(7, v) }),
          makeSlider("Vel Fade High", p.tmt[base + 8], 0, 127, { accent: col, onChange: (v) => editZ(8, v) })
        );
        sub.append(sLeft, sRight);
        zCard.appendChild(sub);
      }
    }
    root.appendChild(zCard);
  }

  // TAB 2: WG & Pitch
  function renderWgPitchTab(root, tn, tIdx, col, tBlock) {
    const grid = document.createElement("div");
    grid.className = "grid-2col";

    const left = document.createElement("div");
    left.className = "col-stack";

    const wgCard = makeCard("PCM Wave Generator & FXM", col);
    const waveL = decNib4(tn[0x2c], tn[0x2d], tn[0x2e], tn[0x2f]);
    const waveR = decNib4(tn[0x30], tn[0x31], tn[0x32], tn[0x33]);
    wgCard.append(
      makeSlider("Wave Number L (Mono)", waveL, 0, 16384, {
        accent: col, defaultValue: 1, format: (v) => (v === 0 ? "OFF" : `#${v}`),
        onChange: (v) => {
          const n = encNib4(v);
          for (let i = 0; i < 4; i++) tn[0x2c + i] = n[i];
          queueSliceWrite(tBlock, 0x2c, n);
          renderHeader();
        }
      }),
      makeSlider("Wave Number R", waveR, 0, 16384, {
        accent: col, defaultValue: 0, format: (v) => (v === 0 ? "OFF" : `#${v}`),
        onChange: (v) => {
          const n = encNib4(v);
          for (let i = 0; i < 4; i++) tn[0x30 + i] = n[i];
          queueSliceWrite(tBlock, 0x30, n);
        }
      }),
      makeSelect("Wave Gain", tn[0x34], CAT.waveGains, (v) => setTone(tn, tBlock, 0x34, v)),
      makeToggle("Wave Tempo Sync", tn[0x38] !== 0, (on) => setTone(tn, tBlock, 0x38, on ? 1 : 0)),
      makeToggle("FXM Switch", tn[0x35] !== 0, (on) => setTone(tn, tBlock, 0x35, on ? 1 : 0)),
      makeSelect("FXM Color", tn[0x36], ["COLOR 1", "COLOR 2", "COLOR 3", "COLOR 4"], (v) => setTone(tn, tBlock, 0x36, v)),
      makeSlider("FXM Depth", tn[0x37], 0, 16, { accent: col, onChange: (v) => setTone(tn, tBlock, 0x37, v) })
    );

    const pCard = makeCard("Tone Pitch & Keyfollow", col);
    pCard.append(
      makeSlider("Coarse Tune (semi)", tn[0x01] - 64, -48, 48, { accent: col, onChange: (v) => setTone(tn, tBlock, 0x01, v + 64) }),
      makeSlider("Fine Tune (cent)", tn[0x02] - 64, -50, 50, { accent: col, onChange: (v) => setTone(tn, tBlock, 0x02, v + 64) }),
      makeSelect("Random Pitch Depth", tn[0x03], CAT.randomPitchDepths, (v) => setTone(tn, tBlock, 0x03, v)),
      makeSlider("Pitch Keyfollow", tn[0x39] - 64, -20, 20, { accent: col, defaultValue: 10, format: (v) => `${v * 10}%`, onChange: (v) => setTone(tn, tBlock, 0x39, v + 64) })
    );
    left.append(wgCard, pCard);

    const envCard = makeCard("Pitch Envelope (5-Stage Bipolar)", col);
    const canvas = document.createElement("canvas");
    canvas.className = "env-canvas";
    envCard.appendChild(canvas);

    const redraw = () => {
      const times = [tn[0x3f], tn[0x40], tn[0x41], tn[0x42]];
      const lvls = [tn[0x43], tn[0x44], tn[0x45], tn[0x46], tn[0x47]].map((b) => (b - 1) / 126);
      drawEnvelopeCanvas(canvas, times, lvls, true, col);
    };

    envCard.append(
      makeSlider("Pitch Env Depth", tn[0x3a] - 64, -12, 12, { accent: col, onChange: (v) => setTone(tn, tBlock, 0x3a, v + 64) }),
      makeSlider("Velocity Sens", tn[0x3b] - 64, -63, 63, { accent: col, onChange: (v) => setTone(tn, tBlock, 0x3b, v + 64) }),
      makeSlider("Time 1 Vel Sens", tn[0x3c] - 64, -63, 63, { accent: col, onChange: (v) => setTone(tn, tBlock, 0x3c, v + 64) }),
      makeSlider("Time 4 Vel Sens", tn[0x3d] - 64, -63, 63, { accent: col, onChange: (v) => setTone(tn, tBlock, 0x3d, v + 64) }),
      makeSlider("Time Keyfollow", tn[0x3e] - 64, -10, 10, { accent: col, format: (v) => `${v * 10}%`, onChange: (v) => setTone(tn, tBlock, 0x3e, v + 64) })
    );
    for (let i = 0; i < 4; i++) {
      envCard.appendChild(makeSlider(`Time ${i + 1}`, tn[0x3f + i], 0, 127, {
        accent: col, onChange: (v) => { setTone(tn, tBlock, 0x3f + i, v); redraw(); }
      }));
    }
    for (let i = 0; i < 5; i++) {
      envCard.appendChild(makeSlider(`Level ${i}`, tn[0x43 + i] - 64, -63, 63, {
        accent: col, onChange: (v) => { setTone(tn, tBlock, 0x43 + i, v + 64); redraw(); }
      }));
    }

    grid.append(left, envCard);
    root.appendChild(grid);
    requestAnimationFrame(redraw);
  }

  // TAB 3: TVF Filter
  function renderTvfTab(root, tn, tIdx, col, tBlock) {
    const grid = document.createElement("div");
    grid.className = "grid-2col";

    const fCard = makeCard("Filter Core (TVF)", col);
    fCard.append(
      makeSelect("Filter Type", tn[0x48], CAT.tvfFilterTypes, (v) => setTone(tn, tBlock, 0x48, v)),
      makeSlider("Cutoff Frequency", tn[0x49], 0, 127, { accent: col, defaultValue: 127, onChange: (v) => setTone(tn, tBlock, 0x49, v) }),
      makeSlider("Resonance", tn[0x4d], 0, 127, { accent: col, defaultValue: 0, onChange: (v) => setTone(tn, tBlock, 0x4d, v) }),
      makeSlider("Cutoff Keyfollow", tn[0x4a] - 64, -20, 20, { accent: col, format: (v) => `${v * 10}%`, onChange: (v) => setTone(tn, tBlock, 0x4a, v + 64) }),
      makeSelect("Cutoff Vel Curve", tn[0x4b], CAT.velCurves, (v) => setTone(tn, tBlock, 0x4b, v)),
      makeSlider("Cutoff Vel Sens", tn[0x4c] - 64, -63, 63, { accent: col, onChange: (v) => setTone(tn, tBlock, 0x4c, v + 64) }),
      makeSlider("Resonance Vel Sens", tn[0x4e] - 64, -63, 63, { accent: col, onChange: (v) => setTone(tn, tBlock, 0x4e, v + 64) })
    );

    const envCard = makeCard("TVF Filter Envelope", col);
    const canvas = document.createElement("canvas");
    canvas.className = "env-canvas";
    envCard.appendChild(canvas);

    const redraw = () => {
      const times = [tn[0x55], tn[0x56], tn[0x57], tn[0x58]];
      const lvls = [tn[0x59], tn[0x5a], tn[0x5b], tn[0x5c], tn[0x5d]].map((b) => b / 127);
      drawEnvelopeCanvas(canvas, times, lvls, false, col);
    };

    envCard.append(
      makeSlider("TVF Env Depth", tn[0x4f] - 64, -63, 63, { accent: col, onChange: (v) => setTone(tn, tBlock, 0x4f, v + 64) }),
      makeSelect("Env Vel Curve", tn[0x50], CAT.velCurves, (v) => setTone(tn, tBlock, 0x50, v)),
      makeSlider("Env Velocity Sens", tn[0x51] - 64, -63, 63, { accent: col, onChange: (v) => setTone(tn, tBlock, 0x51, v + 64) }),
      makeSlider("Time 1 Vel Sens", tn[0x52] - 64, -63, 63, { accent: col, onChange: (v) => setTone(tn, tBlock, 0x52, v + 64) }),
      makeSlider("Time 4 Vel Sens", tn[0x53] - 64, -63, 63, { accent: col, onChange: (v) => setTone(tn, tBlock, 0x53, v + 64) }),
      makeSlider("Time Keyfollow", tn[0x54] - 64, -10, 10, { accent: col, format: (v) => `${v * 10}%`, onChange: (v) => setTone(tn, tBlock, 0x54, v + 64) })
    );
    for (let i = 0; i < 4; i++) {
      envCard.appendChild(makeSlider(`Time ${i + 1}`, tn[0x55 + i], 0, 127, {
        accent: col, onChange: (v) => { setTone(tn, tBlock, 0x55 + i, v); redraw(); }
      }));
    }
    for (let i = 0; i < 5; i++) {
      envCard.appendChild(makeSlider(`Level ${i}`, tn[0x59 + i], 0, 127, {
        accent: col, onChange: (v) => { setTone(tn, tBlock, 0x59 + i, v); redraw(); }
      }));
    }

    grid.append(fCard, envCard);
    root.appendChild(grid);
    requestAnimationFrame(redraw);
  }

  // TAB 4: TVA Amp
  function renderTvaTab(root, tn, tIdx, col, tBlock) {
    const grid = document.createElement("div");
    grid.className = "grid-2col";

    const left = document.createElement("div");
    left.className = "col-stack";

    const aCard = makeCard("Tone Level, Pan & Delay", col);
    aCard.append(
      makeSlider("Tone Level", tn[0x00], 0, 127, { accent: col, defaultValue: 120, onChange: (v) => setTone(tn, tBlock, 0x00, v) }),
      makeSlider("Tone Pan", tn[0x04], 0, 127, { accent: col, defaultValue: 64, format: CAT.panText, onChange: (v) => setTone(tn, tBlock, 0x04, v) }),
      makeSlider("Pan Keyfollow", tn[0x05] - 64, -10, 10, { accent: col, format: (v) => `${v * 10}%`, onChange: (v) => setTone(tn, tBlock, 0x05, v + 64) }),
      makeSlider("Random Pan Depth", tn[0x06], 0, 63, { accent: col, onChange: (v) => setTone(tn, tBlock, 0x06, v) }),
      makeSlider("Alternate Pan Depth", tn[0x07] - 64, -63, 63, { accent: col, onChange: (v) => setTone(tn, tBlock, 0x07, v + 64) }),
      makeSelect("Envelope Mode", tn[0x08], CAT.toneEnvModes, (v) => setTone(tn, tBlock, 0x08, v)),
      makeSelect("Tone Delay Mode", tn[0x09], CAT.toneDelayModes, (v) => setTone(tn, tBlock, 0x09, v)),
      makeSlider("Tone Delay Time", decNib2(tn[0x0a], tn[0x0b]), 0, 149, {
        accent: col, format: CAT.rateText,
        onChange: (v) => {
          const n = encNib2(v);
          tn[0x0a] = n[0]; tn[0x0b] = n[1];
          queueSliceWrite(tBlock, 0x0a, n);
        }
      })
    );

    const bCard = makeCard("Keyboard Level Bias & MIDI Rx", col);
    bCard.append(
      makeSlider("Bias Level", tn[0x5e] - 64, -10, 10, { accent: col, format: (v) => `${v * 10}%`, onChange: (v) => setTone(tn, tBlock, 0x5e, v + 64) }),
      makeSlider("Bias Position", tn[0x5f], 0, 127, { accent: col, defaultValue: 60, format: CAT.noteName, onChange: (v) => setTone(tn, tBlock, 0x5f, v) }),
      makeSelect("Bias Direction", tn[0x60], CAT.biasDirections, (v) => setTone(tn, tBlock, 0x60, v)),
      makeToggle("Receive Pitch Bend", tn[0x12] !== 0, (on) => setTone(tn, tBlock, 0x12, on ? 1 : 0)),
      makeToggle("Receive Expression", tn[0x13] !== 0, (on) => setTone(tn, tBlock, 0x13, on ? 1 : 0)),
      makeToggle("Receive Hold-1 (Damper)", tn[0x14] !== 0, (on) => setTone(tn, tBlock, 0x14, on ? 1 : 0)),
      makeToggle("Redamper Switch", tn[0x16] !== 0, (on) => setTone(tn, tBlock, 0x16, on ? 1 : 0))
    );
    left.append(aCard, bCard);

    const envCard = makeCard("TVA Amplitude Envelope", col);
    const canvas = document.createElement("canvas");
    canvas.className = "env-canvas";
    envCard.appendChild(canvas);

    const redraw = () => {
      const times = [tn[0x66], tn[0x67], tn[0x68], tn[0x69]];
      const lvls = [0, tn[0x6a] / 127, tn[0x6b] / 127, tn[0x6c] / 127, 0];
      drawEnvelopeCanvas(canvas, times, lvls, false, col);
    };

    envCard.append(
      makeSelect("Level Velocity Curve", tn[0x61], CAT.velCurves, (v) => setTone(tn, tBlock, 0x61, v)),
      makeSlider("Level Velocity Sens", tn[0x62] - 64, -63, 63, { accent: col, onChange: (v) => setTone(tn, tBlock, 0x62, v + 64) }),
      makeSlider("Time 1 Vel Sens", tn[0x63] - 64, -63, 63, { accent: col, onChange: (v) => setTone(tn, tBlock, 0x63, v + 64) }),
      makeSlider("Time 4 Vel Sens", tn[0x64] - 64, -63, 63, { accent: col, onChange: (v) => setTone(tn, tBlock, 0x64, v + 64) }),
      makeSlider("Time Keyfollow", tn[0x65] - 64, -10, 10, { accent: col, format: (v) => `${v * 10}%`, onChange: (v) => setTone(tn, tBlock, 0x65, v + 64) })
    );
    const tLabels = ["Time 1 (Attack)", "Time 2", "Time 3", "Time 4 (Release)"];
    for (let i = 0; i < 4; i++) {
      envCard.appendChild(makeSlider(tLabels[i], tn[0x66 + i], 0, 127, {
        accent: col, onChange: (v) => { setTone(tn, tBlock, 0x66 + i, v); redraw(); }
      }));
    }
    const lLabels = ["Level 1", "Level 2", "Level 3 (Sustain)"];
    for (let i = 0; i < 3; i++) {
      envCard.appendChild(makeSlider(lLabels[i], tn[0x6a + i], 0, 127, {
        accent: col, onChange: (v) => { setTone(tn, tBlock, 0x6a + i, v); redraw(); }
      }));
    }

    grid.append(left, envCard);
    root.appendChild(grid);
    requestAnimationFrame(redraw);
  }

  // TAB 5: Dual LFO & 16-Step LFO
  function renderLfoTab(root, tn, tIdx, col, tBlock) {
    const grid = document.createElement("div");
    grid.className = "grid-2col";

    const buildLfo = (title, base) => {
      const c = makeCard(title, col);
      c.append(
        makeSelect("Waveform", tn[base], CAT.lfoWaveforms, (v) => setTone(tn, tBlock, base, v)),
        makeSlider("Rate", decNib2(tn[base + 1], tn[base + 2]), 0, 149, {
          accent: col, defaultValue: 60, format: CAT.rateText,
          onChange: (v) => {
            const n = encNib2(v);
            tn[base + 1] = n[0]; tn[base + 2] = n[1];
            queueSliceWrite(tBlock, base + 1, n);
          }
        }),
        makeSelect("Level Offset", tn[base + 3], CAT.lfoOffsets, (v) => setTone(tn, tBlock, base + 3, v)),
        makeSlider("Rate Detune", tn[base + 4], 0, 127, { accent: col, onChange: (v) => setTone(tn, tBlock, base + 4, v) }),
        makeSlider("Delay Time", tn[base + 5], 0, 127, { accent: col, onChange: (v) => setTone(tn, tBlock, base + 5, v) }),
        makeSlider("Delay Keyfollow", tn[base + 6] - 64, -10, 10, { accent: col, format: (v) => `${v * 10}%`, onChange: (v) => setTone(tn, tBlock, base + 6, v + 64) }),
        makeSelect("Fade Mode", tn[base + 7], CAT.lfoFadeModes, (v) => setTone(tn, tBlock, base + 7, v)),
        makeSlider("Fade Time", tn[base + 8], 0, 127, { accent: col, onChange: (v) => setTone(tn, tBlock, base + 8, v) }),
        makeToggle("Key Trigger", tn[base + 9] !== 0, (on) => setTone(tn, tBlock, base + 9, on ? 1 : 0)),
        makeSlider("Pitch Depth", tn[base + 10] - 64, -63, 63, { accent: col, onChange: (v) => setTone(tn, tBlock, base + 10, v + 64) }),
        makeSlider("TVF Filter Depth", tn[base + 11] - 64, -63, 63, { accent: col, onChange: (v) => setTone(tn, tBlock, base + 11, v + 64) }),
        makeSlider("TVA Amp Depth", tn[base + 12] - 64, -63, 63, { accent: col, onChange: (v) => setTone(tn, tBlock, base + 12, v + 64) }),
        makeSlider("Pan Depth", tn[base + 13] - 64, -63, 63, { accent: col, onChange: (v) => setTone(tn, tBlock, base + 13, v + 64) })
      );
      return c;
    };

    grid.append(buildLfo("LFO 1", 0x6d), buildLfo("LFO 2", 0x7b));
    root.appendChild(grid);

    // Interactive 16-Step LFO Canvas
    const sCard = makeCard("16-Step LFO Sequencer (Drag across bars — set LFO Waveform to STEP)", col);
    sCard.style.marginTop = "12px";

    const barTop = document.createElement("div");
    barTop.style.display = "flex";
    barTop.style.alignItems = "center";
    barTop.style.justifyContent = "space-between";
    barTop.style.marginBottom = "8px";

    const stepTypeWrap = makeSelect("Step Curve Type", tn[0x89], CAT.lfoStepTypes, (v) => setTone(tn, tBlock, 0x89, v));
    stepTypeWrap.style.width = "270px";

    const shapeBtns = document.createElement("div");
    shapeBtns.style.display = "flex";
    shapeBtns.style.gap = "5px";

    const stepCanvas = document.createElement("canvas");
    stepCanvas.className = "step-canvas";

    const drawSteps = () => {
      const dpr = window.devicePixelRatio || 1;
      const w = stepCanvas.clientWidth || 700;
      const h = stepCanvas.clientHeight || 145;
      stepCanvas.width = w * dpr;
      stepCanvas.height = h * dpr;
      const ctx = stepCanvas.getContext("2d");
      ctx.scale(dpr, dpr);
      ctx.clearRect(0, 0, w, h);

      const midY = (h - 16) / 2;
      ctx.strokeStyle = "rgba(255,255,255,0.2)";
      ctx.beginPath();
      ctx.moveTo(0, midY);
      ctx.lineTo(w, midY);
      ctx.stroke();

      const stepW = w / 16;
      ctx.font = "10px monospace";
      ctx.textAlign = "center";
      for (let s = 0; s < 16; s++) {
        const val = (tn[0x8a + s] || 64) - 64; // -36...+36
        const bh = (Math.abs(val) / 36) * (midY - 8);
        ctx.fillStyle = val >= 0 ? col : "#e53935";
        const x = s * stepW + 4;
        const bw = Math.max(4, stepW - 8);
        const y = val >= 0 ? midY - Math.max(2, bh) : midY;
        ctx.fillRect(x, y, bw, Math.max(2, bh));

        ctx.fillStyle = "#8b95a5";
        ctx.fillText(String(s + 1), s * stepW + stepW / 2, h - 4);
      }
    };

    const applyShape = (fn) => {
      const bytes = [];
      for (let s = 0; s < 16; s++) {
        const v = Math.max(-36, Math.min(36, fn(s) | 0)) + 64;
        tn[0x8a + s] = v;
        bytes.push(v);
      }
      queueSliceWrite(tBlock, 0x8a, bytes);
      drawSteps();
    };

    [
      ["Ramp Up", (s) => -36 + Math.round((s * 72) / 15)],
      ["Ramp Down", (s) => 36 - Math.round((s * 72) / 15)],
      ["Octave Alt", (s) => (s % 2 === 0 ? 12 : -12)],
      ["Random", () => Math.floor(Math.random() * 49) - 24],
      ["Zero", () => 0]
    ].forEach(([lbl, fn]) => {
      const b = document.createElement("button");
      b.className = "btn btn-xs";
      b.textContent = lbl;
      b.onclick = () => applyShape(fn);
      shapeBtns.appendChild(b);
    });

    let dragging = false;
    const handlePointer = (ev) => {
      const rect = stepCanvas.getBoundingClientRect();
      const x = ev.clientX - rect.left;
      const y = ev.clientY - rect.top;
      const stepIdx = Math.max(0, Math.min(15, Math.floor((x / rect.width) * 16)));
      const midY = (rect.height - 16) / 2;
      const norm = (midY - y) / Math.max(10, midY - 8);
      const val = Math.max(-36, Math.min(36, Math.round(norm * 36)));
      setTone(tn, tBlock, 0x8a + stepIdx, val + 64);
      drawSteps();
    };
    stepCanvas.onpointerdown = (ev) => { dragging = true; stepCanvas.setPointerCapture(ev.pointerId); handlePointer(ev); };
    stepCanvas.onpointermove = (ev) => { if (dragging) handlePointer(ev); };
    stepCanvas.onpointerup = () => { dragging = false; };

    barTop.append(stepTypeWrap, shapeBtns);
    sCard.append(barTop, stepCanvas);
    root.appendChild(sCard);
    requestAnimationFrame(drawSteps);
  }

  // TAB 6: Matrix Control
  function renderMatrixTab(root, p) {
    const stack = document.createElement("div");
    stack.className = "col-stack";

    for (let bus = 0; bus < 4; bus++) {
      const base = 0x2b + bus * 9;
      const card = makeCard(`Matrix Control ${bus + 1}`, "var(--silver)");
      card.appendChild(
        makeSelect("Modulation Source", p.common[base], CAT.matrixSources, (v) => setCommon(p, base, v))
      );

      for (let slot = 0; slot < 4; slot++) {
        const dstOff = base + 1 + slot * 2;
        const snsOff = base + 2 + slot * 2;

        const row = document.createElement("div");
        row.className = "matrix-dest-row";

        const dstSel = document.createElement("select");
        dstSel.className = "ctrl-select";
        CAT.matrixDestinations.forEach((d, idx) => {
          const o = document.createElement("option");
          o.value = idx;
          o.textContent = `Dest ${slot + 1}: ${d}`;
          dstSel.appendChild(o);
        });
        dstSel.value = p.common[dstOff];
        dstSel.onchange = () => setCommon(p, dstOff, Number(dstSel.value));

        const sensSlider = makeSlider("Sens", p.common[snsOff] - 64, -63, 63, {
          accent: "var(--blue)",
          onChange: (v) => setCommon(p, snsOff, v + 64)
        });

        const swGroup = document.createElement("div");
        swGroup.className = "tone-sw-group";
        for (let t = 0; t < 4; t++) {
          const swOff = 0x17 + bus * 4 + slot;
          const b = document.createElement("button");
          b.className = "btn btn-xs";
          const renderSw = () => {
            const st = p.tones[t][swOff] & 0x03;
            b.textContent = `T${t + 1}:${st === 0 ? "OFF" : st === 1 ? "ON" : "REV"}`;
            b.style.borderColor = st === 0 ? "" : CAT.toneColors[t];
            b.style.color = st === 0 ? "var(--silver-mid)" : CAT.toneColors[t];
          };
          renderSw();
          b.onclick = () => {
            const next = ((p.tones[t][swOff] & 0x03) + 1) % 3;
            setTone(p.tones[t], toneSubBlock(t), swOff, next);
            renderSw();
          };
          swGroup.appendChild(b);
        }

        row.append(dstSel, sensSlider, swGroup);
        card.appendChild(row);
      }
      stack.appendChild(card);
    }
    root.appendChild(stack);
  }

  // TAB 7: Effects (MFX, Chorus, Reverb)
  function renderEffectsTab(root, p) {
    const grid = document.createElement("div");
    grid.className = "grid-2col";

    const mCard = makeCard("Patch Multi-Effects (MFX — 80 Algorithms)", "var(--blue-bright)");
    const setMfx = (off, v) => {
      p.mfx[off] = v & 0x7f;
      queueSliceWrite("mfx", off, [p.mfx[off]]);
    };
    mCard.append(
      makeSelect("MFX Algorithm", p.mfx[0x00], CAT.mfxTypes, (v) => setMfx(0x00, v)),
      makeSlider("Dry Send Level", p.mfx[0x01], 0, 127, { accent: "var(--blue)", defaultValue: 127, onChange: (v) => setMfx(0x01, v) }),
      makeSlider("Chorus Send Level", p.mfx[0x02], 0, 127, { accent: "var(--blue)", onChange: (v) => setMfx(0x02, v) }),
      makeSlider("Reverb Send Level", p.mfx[0x03], 0, 127, { accent: "var(--blue)", onChange: (v) => setMfx(0x03, v) })
    );
    for (let i = 0; i < 16; i++) {
      const off = 0x11 + i * 4;
      const cur = decSignedFx(p.mfx[off], p.mfx[off + 1], p.mfx[off + 2], p.mfx[off + 3]);
      mCard.appendChild(makeSlider(`MFX Param ${i + 1}`, cur, -20000, 20000, {
        accent: "var(--blue)", defaultValue: 0,
        onChange: (v) => {
          const n = encSignedFx(v);
          for (let k = 0; k < 4; k++) p.mfx[off + k] = n[k];
          queueSliceWrite("mfx", off, n);
        }
      }));
    }

    const right = document.createElement("div");
    right.className = "col-stack";

    const rCard = makeCard("Patch Output & Tone Sends");
    const outSelIdx = p.common[0x27] === 13 ? 2 : Math.min(1, p.common[0x27]);
    rCard.appendChild(
      makeSelect("Patch Output Assign", outSelIdx, ["MFX", "MAIN (Bypass MFX)", "PER-TONE"], (idx) => {
        setCommon(p, 0x27, idx === 2 ? 13 : idx);
      })
    );
    for (let t = 0; t < 4; t++) {
      const col = CAT.toneColors[t];
      const tn = p.tones[t];
      const tb = toneSubBlock(t);
      const hdr = document.createElement("div");
      hdr.style.color = col;
      hdr.style.fontWeight = "800";
      hdr.style.marginTop = "6px";
      hdr.textContent = `Tone ${t + 1} Sends`;
      rCard.append(
        hdr,
        makeSlider("Dry Send", tn[0x0c], 0, 127, { accent: col, onChange: (v) => setTone(tn, tb, 0x0c, v) }),
        makeSlider("Chorus Send (MFX)", tn[0x0d], 0, 127, { accent: col, onChange: (v) => setTone(tn, tb, 0x0d, v) }),
        makeSlider("Reverb Send (MFX)", tn[0x0e], 0, 127, { accent: col, onChange: (v) => setTone(tn, tb, 0x0e, v) })
      );
    }

    const crCard = makeCard("Chorus & Reverb");
    crCard.append(
      makeSelect("Chorus Type", p.chorus[0x00], CAT.chorusTypes, (v) => { p.chorus[0x00] = v; queueSliceWrite("chorus", 0x00, [v]); }),
      makeSlider("Chorus Level", p.chorus[0x01], 0, 127, { defaultValue: 64, onChange: (v) => { p.chorus[0x01] = v; queueSliceWrite("chorus", 0x01, [v]); } }),
      makeSelect("Chorus Output", p.chorus[0x03], CAT.chorusOutputs, (v) => { p.chorus[0x03] = v; queueSliceWrite("chorus", 0x03, [v]); }),
      makeSelect("Reverb Type", p.reverb[0x00], CAT.reverbTypes, (v) => { p.reverb[0x00] = v; queueSliceWrite("reverb", 0x00, [v]); }),
      makeSlider("Reverb Level", p.reverb[0x01], 0, 127, { defaultValue: 80, onChange: (v) => { p.reverb[0x01] = v; queueSliceWrite("reverb", 0x01, [v]); } })
    );

    right.append(rCard, crCard);
    grid.append(mCard, right);
    root.appendChild(grid);
  }

  // TAB 8: Classic 4-Tone Side-by-Side Comparison Grid
  function renderFourToneGridTab(root, p) {
    const grid = document.createElement("div");
    grid.className = "grid-4col";

    for (let t = 0; t < 4; t++) {
      const col = CAT.toneColors[t];
      const tn = p.tones[t];
      const tb = toneSubBlock(t);
      const card = makeCard(`TONE ${t + 1}`, col);

      const waveL = decNib4(tn[0x2c], tn[0x2d], tn[0x2e], tn[0x2f]);
      card.append(
        makeToggle("Tone Active", p.tmt[0x05 + t * 9] !== 0, (on) => {
          p.tmt[0x05 + t * 9] = on ? 1 : 0;
          queueSliceWrite("tmt", 0x05 + t * 9, [on ? 1 : 0]);
          renderHeader();
        }),
        makeSlider("Wave L", waveL, 0, 16384, {
          accent: col, format: (v) => `#${v}`,
          onChange: (v) => {
            const n = encNib4(v);
            for (let i = 0; i < 4; i++) tn[0x2c + i] = n[i];
            queueSliceWrite(tb, 0x2c, n);
            renderHeader();
          }
        }),
        makeSlider("Level", tn[0x00], 0, 127, { accent: col, onChange: (v) => setTone(tn, tb, 0x00, v) }),
        makeSlider("Pan", tn[0x04], 0, 127, { accent: col, format: CAT.panText, onChange: (v) => setTone(tn, tb, 0x04, v) }),
        makeSlider("Coarse", tn[0x01] - 64, -48, 48, { accent: col, onChange: (v) => setTone(tn, tb, 0x01, v + 64) }),
        makeSlider("Fine", tn[0x02] - 64, -50, 50, { accent: col, onChange: (v) => setTone(tn, tb, 0x02, v + 64) }),
        makeSelect("Filter", tn[0x48], CAT.tvfFilterTypes, (v) => setTone(tn, tb, 0x48, v)),
        makeSlider("Cutoff", tn[0x49], 0, 127, { accent: col, onChange: (v) => setTone(tn, tb, 0x49, v) }),
        makeSlider("Reso", tn[0x4d], 0, 127, { accent: col, onChange: (v) => setTone(tn, tb, 0x4d, v) }),
        makeSlider("TVF Depth", tn[0x4f] - 64, -63, 63, { accent: col, onChange: (v) => setTone(tn, tb, 0x4f, v + 64) }),
        makeSlider("TVA Atk", tn[0x66], 0, 127, { accent: col, onChange: (v) => setTone(tn, tb, 0x66, v) }),
        makeSlider("TVA Dcy", tn[0x67], 0, 127, { accent: col, onChange: (v) => setTone(tn, tb, 0x67, v) }),
        makeSlider("TVA Sus", tn[0x6c], 0, 127, { accent: col, onChange: (v) => setTone(tn, tb, 0x6c, v) }),
        makeSlider("TVA Rel", tn[0x69], 0, 127, { accent: col, onChange: (v) => setTone(tn, tb, 0x69, v) }),
        makeSlider("LFO1 Rate", decNib2(tn[0x6e], tn[0x6f]), 0, 149, {
          accent: col, format: CAT.rateText,
          onChange: (v) => {
            const n = encNib2(v);
            tn[0x6e] = n[0]; tn[0x6f] = n[1];
            queueSliceWrite(tb, 0x6e, n);
          }
        }),
        makeSlider("LFO1 Pitch", tn[0x77] - 64, -63, 63, { accent: col, onChange: (v) => setTone(tn, tb, 0x77, v + 64) })
      );
      grid.appendChild(card);
    }
    root.appendChild(grid);
  }

  // --- Modals (MIDI Ports, Write User Slot, SysEx Log) ---
  function openModal(renderFn) {
    const bd = document.getElementById("modalBackdrop");
    const box = document.getElementById("modalBox");
    box.innerHTML = "";
    renderFn(box, () => bd.classList.add("hidden"));
    bd.classList.remove("hidden");
  }

  function showPortsModal() {
    openModal((box, close) => {
      box.innerHTML = `<div style="font-size:14px;font-weight:800">Select MIDI Input &amp; Output Ports</div>`;
      const inSel = document.createElement("select");
      inSel.className = "ctrl-select";
      state.inputs.forEach((p) => {
        const o = document.createElement("option");
        o.value = p.index;
        o.textContent = `IN [${p.index}]: ${p.name}`;
        inSel.appendChild(o);
      });
      if (state.status.selectedInputIndex !== null) inSel.value = state.status.selectedInputIndex;

      const outSel = document.createElement("select");
      outSel.className = "ctrl-select";
      state.outputs.forEach((p) => {
        const o = document.createElement("option");
        o.value = p.index;
        o.textContent = `OUT [${p.index}]: ${p.name}`;
        outSel.appendChild(o);
      });
      if (state.status.selectedOutputIndex !== null) outSel.value = state.status.selectedOutputIndex;

      const btns = document.createElement("div");
      btns.className = "btn-row";
      btns.style.justifyContent = "flex-end";

      const btnCancel = document.createElement("button");
      btnCancel.className = "btn";
      btnCancel.textContent = "Cancel";
      btnCancel.onclick = close;

      const btnConnect = document.createElement("button");
      btnConnect.className = "btn btn-blue";
      btnConnect.textContent = "Connect & Sync";
      btnConnect.onclick = async () => {
        close();
        setStatus("Connecting MIDI ports…");
        try {
          const snap = await invoke("refresh_and_connect", {
            inIndex: state.inputs.length ? Number(inSel.value) : null,
            outIndex: state.outputs.length ? Number(outSel.value) : null
          });
          applyFullSnapshot(snap, snap.status.isConnected ? `Connected to ${snap.status.inputName}` : "No JUNO-Di port found");
        } catch (e) {
          setStatus(`${e}`);
        }
      };

      btns.append(btnCancel, btnConnect);
      box.append(inSel, outSel, btns);
    });
  }

  function showWriteUserModal() {
    openModal((box, close) => {
      const curName = patchNameFromBytes(state.activePatch.common);
      box.innerHTML = `
        <div style="font-size:14px;font-weight:800">Write Patch to JUNO-Di User Memory (U001–U128)</div>
        <div style="color:var(--silver-mid);font-size:11px">Permanently writes <b>${escapeHtml(curName)}</b> into the selected internal User Patch slot on your JUNO-Di.</div>
      `;
      const sel = document.createElement("select");
      sel.className = "ctrl-select";
      state.userSlots.forEach((s) => {
        const o = document.createElement("option");
        const c = CAT.catById(s.categoryId);
        o.value = s.id;
        o.textContent = `U${String(s.id + 1).padStart(3, "0")} — ${s.name} [${c.code}]`;
        sel.appendChild(o);
      });
      if (state.status.currentBankId === "USER") sel.value = state.status.currentProgram;

      const btns = document.createElement("div");
      btns.className = "btn-row";
      btns.style.justifyContent = "flex-end";

      const bCancel = document.createElement("button");
      bCancel.className = "btn";
      bCancel.textContent = "Cancel";
      bCancel.onclick = close;

      const bWrite = document.createElement("button");
      bWrite.className = "btn btn-red";
      bWrite.textContent = "Write to JUNO-Di";
      bWrite.onclick = async () => {
        bWrite.disabled = true;
        bWrite.textContent = "Writing…";
        try {
          const slotIdx = Number(sel.value);
          const snap = await invoke("write_patch_to_user_slot", {
            slotIndex: slotIdx,
            patch: state.activePatch
          });
          close();
          applyFullSnapshot(snap, `Saved '${patchNameFromBytes(snap.activePatch.common)}' to U${String(slotIdx + 1).padStart(3, "0")}!`);
        } catch (e) {
          setStatus(`Write error: ${e}`);
          close();
        }
      };

      btns.append(bCancel, bWrite);
      box.append(sel, btns);
    });
  }

  function showMonitorModal() {
    openModal((box, close) => {
      const hdr = document.createElement("div");
      hdr.style.display = "flex";
      hdr.style.justifyContent = "space-between";
      hdr.style.alignItems = "center";
      hdr.innerHTML = `<span style="font-size:14px;font-weight:800">Live MIDI &amp; SysEx Monitor</span>`;

      const hBtns = document.createElement("div");
      hBtns.className = "btn-row";
      const bClear = document.createElement("button");
      bClear.className = "btn btn-sm";
      bClear.textContent = "Clear";
      bClear.onclick = async () => {
        await invoke("clear_midi_logs");
        state.logs = [];
        listDiv.innerHTML = "";
      };
      const bDone = document.createElement("button");
      bDone.className = "btn btn-sm btn-blue";
      bDone.textContent = "Done";
      bDone.onclick = close;
      hBtns.append(bClear, bDone);
      hdr.appendChild(hBtns);

      const listDiv = document.createElement("div");
      listDiv.className = "log-list";
      state.logs.forEach((entry) => {
        const d = document.createElement("div");
        d.className = "log-item";
        const col = entry.direction === "TX" ? "var(--red-bright)" : entry.direction === "RX" ? "var(--blue-bright)" : "var(--silver)";
        d.innerHTML = `<div><b style="color:${col}">[${entry.direction}]</b> ${escapeHtml(entry.summary)}</div>
          ${entry.hex ? `<div style="color:var(--silver-mid)">${escapeHtml(entry.hex)}</div>` : ""}`;
        listDiv.appendChild(d);
      });

      box.append(hdr, listDiv);
    });
  }

  // --- File Download / Import Helpers ---
  function triggerBrowserDownload(filename, uint8Array, mime = "application/octet-stream") {
    const blob = new Blob([uint8Array], { type: mime });
    const url = URL.createObjectURL(blob);
    const a = document.createElement("a");
    a.href = url;
    a.download = filename;
    document.body.appendChild(a);
    a.click();
    a.remove();
    setTimeout(() => URL.revokeObjectURL(url), 1500);
  }

  async function exportPatchSyx(patch) {
    const bytes = await invoke("export_patch_syx", { patch });
    const safe = patchNameFromBytes(patch.common).replace(/[^a-zA-Z0-9_-]/g, "_") || "JunoDiPatch";
    triggerBrowserDownload(`${safe}.syx`, new Uint8Array(bytes));
    setStatus(`Exported ${safe}.syx (${bytes.length} bytes)`);
  }

  async function backupFullUserBank() {
    try {
      setStatus("Backing up all 128 User Patches from JUNO-Di…");
      document.getElementById("scanProgressWrap").classList.remove("hidden");
      const res = await invoke("backup_full_user_bank");
      const dateTag = new Date().toISOString().slice(0, 10);
      triggerBrowserDownload(
        `JUNO-Di-UserBank-${dateTag}.junobank.json`,
        new TextEncoder().encode(res.jsonText),
        "application/json"
      );
      triggerBrowserDownload(
        `JUNO-Di-UserBank-${dateTag}.syx`,
        new Uint8Array(res.syxBytes)
      );
      setStatus(`Backed up ${res.patchCount} User Patches (.junobank.json + .syx)`);
      const snap = await invoke("get_initial_state");
      applyFullSnapshot(snap);
    } catch (e) {
      setStatus(`Backup error: ${e}`);
    } finally {
      document.getElementById("scanProgressWrap").classList.add("hidden");
    }
  }

  function escapeHtml(s) {
    return String(s == null ? "" : s).replace(/[&<>"']/g, (c) => ({
      "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;"
    }[c]));
  }

  // --- Shared Actions for Toolbar & Native macOS Menu Bar ---
  async function saveCurrentToLocalLibrary() {
    if (!state.activePatch) return;
    try {
      const lib = await invoke("save_to_local_library", {
        notes: `${state.status.currentBankId} ${String((state.status.currentProgram || 0) + 1).padStart(3, "0")}`,
        patch: state.activePatch
      });
      state.localLibrary = lib;
      state.sidebarTab = "library";
      renderSidebar();
      setStatus(`Saved '${patchNameFromBytes(state.activePatch.common)}' to Local Library`);
    } catch (e) {
      setStatus(`Save error: ${e}`);
    }
  }

  async function scanUserBankSlots() {
    try {
      state.sidebarTab = "user";
      renderSidebar();
      setStatus("Scanning 128 User Patches from JUNO-Di…");
      document.getElementById("scanProgressWrap").classList.remove("hidden");
      const slots = await invoke("scan_user_bank");
      state.userSlots = slots;
      renderSidebar();
      setStatus("Loaded 128 User Patch slots from JUNO-Di");
    } catch (e) {
      setStatus(`${e}`);
    } finally {
      document.getElementById("scanProgressWrap").classList.add("hidden");
    }
  }

  async function syncFromHardware() {
    setStatus("Reading active patch from JUNO-Di…");
    try {
      const snap = await invoke("sync_active_patch");
      applyFullSnapshot(snap, `Synced '${patchNameFromBytes(snap.activePatch.common)}' from JUNO-Di`);
    } catch (e) {
      setStatus(`${e}`);
    }
  }

  async function pushToSynthTemp() {
    if (!state.activePatch) return;
    setStatus("Pushing editor patch to JUNO-Di Temporary memory…");
    try {
      const snap = await invoke("push_patch_to_temp", { patch: state.activePatch });
      applyFullSnapshot(snap, `Pushed '${patchNameFromBytes(snap.activePatch.common)}' to JUNO-Di`);
    } catch (e) {
      setStatus(`${e}`);
    }
  }

  async function reconnectHardware() {
    setStatus("Scanning MIDI ports & handshaking with JUNO-Di…");
    try {
      const snap = await invoke("refresh_and_connect", { inIndex: null, outIndex: null });
      applyFullSnapshot(
        snap,
        snap.status.isConnected
          ? `Synced '${patchNameFromBytes(snap.activePatch.common)}' from ${snap.status.inputName}`
          : "JUNO-Di not detected — ensure USB Driver is set to GENERIC"
      );
    } catch (e) {
      setStatus(`${e}`);
    }
  }

  async function switchSynthSoundMode(mode) {
    setStatus(`Switching JUNO-Di to ${mode === 1 ? "PERFORM" : "PATCH"} mode…`);
    try {
      const snap = await invoke("set_sound_mode", { mode });
      applyFullSnapshot(snap, `Switched to ${mode === 1 ? "PERFORM" : "PATCH"} mode`);
    } catch (e) {
      setStatus(`${e}`);
    }
  }

  async function toggleHardwareVelocity() {
    const next = state.status.keyboardVelocity === 0 ? 100 : 0;
    try {
      state.status.keyboardVelocity = await invoke("set_keyboard_velocity", { velocityMode: next });
      renderHeader();
      setStatus(next === 0
        ? "Hardware Keyboard Velocity set to REAL (velocity-sensitive)"
        : "Hardware Keyboard Velocity set to FIXED (100)");
    } catch (e) {
      setStatus(`${e}`);
    }
  }

  function copySelectedTone() {
    if (!state.activePatch) return;
    state.copiedTone = [...state.activePatch.tones[state.selectedTone]];
    renderHeader();
    setStatus(`Copied Tone ${state.selectedTone + 1}`);
  }

  async function pasteSelectedTone() {
    if (!state.copiedTone || !state.activePatch) return;
    state.activePatch.tones[state.selectedTone] = [...state.copiedTone];
    const snap = await invoke("push_patch_to_temp", { patch: state.activePatch });
    applyFullSnapshot(snap, `Pasted into Tone ${state.selectedTone + 1}`);
  }

  async function initActivePatch() {
    const snap = await invoke("initialize_patch");
    applyFullSnapshot(snap, "Initialized INIT PATCH in Temporary memory");
  }

  function handleMenuAction(action) {
    switch (action) {
      case "menu-import":
        document.getElementById("hiddenFileInput").click();
        break;
      case "menu-save-lib":
        saveCurrentToLocalLibrary();
        break;
      case "menu-save-as":
        if (state.activePatch) exportPatchSyx(state.activePatch);
        break;
      case "menu-backup-bank":
        backupFullUserBank();
        break;
      case "menu-copy-tone":
        copySelectedTone();
        break;
      case "menu-paste-tone":
        pasteSelectedTone();
        break;
      case "menu-init-patch":
        initActivePatch();
        break;
      case "menu-sync":
        syncFromHardware();
        break;
      case "menu-push":
        pushToSynthTemp();
        break;
      case "menu-write-user":
        showWriteUserModal();
        break;
      case "menu-scan-user":
        scanUserBankSlots();
        break;
      case "menu-mode-patch":
        switchSynthSoundMode(0);
        break;
      case "menu-mode-perform":
        switchSynthSoundMode(1);
        break;
      case "menu-toggle-vel":
        toggleHardwareVelocity();
        break;
      case "menu-ports":
        showPortsModal();
        break;
      case "menu-reconnect":
        reconnectHardware();
        break;
      case "menu-monitor":
        showMonitorModal();
        break;
      case "menu-panic":
        invoke("stop_all_notes").catch(() => {});
        break;
      default:
        break;
    }
  }

  // --- Wire Static Event Listeners ---
  function wireDomEvents() {
    const catSel = document.getElementById("patchCategorySelect");
    catSel.innerHTML = CAT.categories
      .map((c) => `<option value="${c.id}">[${c.code}] ${c.name}</option>`)
      .join("");
    catSel.onchange = () => {
      setCommon(state.activePatch, 0x0c, Number(catSel.value));
    };

    const nameEl = document.getElementById("patchNameInput");
    nameEl.oninput = () => {
      const s = nameEl.value.slice(0, 12);
      const bytes = [];
      for (let i = 0; i < 12; i++) {
        const code = i < s.length ? s.charCodeAt(i) : 32;
        const clean = code >= 32 && code <= 125 ? code : 32;
        state.activePatch.common[i] = clean;
        bytes.push(clean);
      }
      queueSliceWrite("common", 0x00, bytes);
    };

    document.getElementById("lcdLevel").oninput = (e) => {
      const v = Number(e.target.value);
      document.getElementById("lcdLevelVal").textContent = v;
      setCommon(state.activePatch, 0x0e, v);
    };
    document.getElementById("lcdPan").oninput = (e) => {
      const v = Number(e.target.value);
      document.getElementById("lcdPanVal").textContent = CAT.panText(v);
      setCommon(state.activePatch, 0x0f, v);
    };

    document.getElementById("btnPoly").onclick = () => {
      const next = state.activePatch.common[0x16] !== 0 ? 0 : 1;
      setCommon(state.activePatch, 0x16, next);
      if (state.editorTab === "common") renderEditor();
    };
    document.getElementById("btnPorta").onclick = () => {
      const next = state.activePatch.common[0x19] !== 0 ? 0 : 1;
      setCommon(state.activePatch, 0x19, next);
      if (state.editorTab === "common") renderEditor();
    };

    document.getElementById("btnKbdVel").onclick = toggleHardwareVelocity;

    document.querySelectorAll("#modeSwitch .seg-btn").forEach((btn) => {
      btn.onclick = () => switchSynthSoundMode(Number(btn.dataset.mode));
    });

    document.getElementById("btnPorts").onclick = showPortsModal;
    document.getElementById("btnReconnect").onclick = reconnectHardware;
    document.getElementById("btnSaveLib").onclick = saveCurrentToLocalLibrary;
    document.getElementById("btnSync").onclick = syncFromHardware;
    document.getElementById("btnPush").onclick = pushToSynthTemp;
    document.getElementById("btnWriteUser").onclick = showWriteUserModal;
    document.getElementById("btnMonitor").onclick = showMonitorModal;

    // Audition velocity & chord buttons
    const velSlider = document.getElementById("auditionVel");
    velSlider.oninput = () => {
      state.auditionVelocity = Number(velSlider.value);
      document.getElementById("auditionVelVal").textContent = state.auditionVelocity;
    };
    document.querySelectorAll("[data-chord]").forEach((btn) => {
      btn.onclick = async () => {
        const notes = btn.dataset.chord.split(",").map(Number);
        try {
          await invoke("audition_notes", {
            notes,
            velocity: state.auditionVelocity,
            durationMs: 850
          });
        } catch (e) {
          setStatus(`${e}`);
        }
      };
    });
    document.getElementById("btnPanic").onclick = () => invoke("stop_all_notes").catch(() => {});

    // Tone utilities
    document.getElementById("btnCopyTone").onclick = copySelectedTone;
    document.getElementById("btnPasteTone").onclick = pasteSelectedTone;
    document.getElementById("btnInitPatch").onclick = initActivePatch;

    // Sidebar & Editor Tabs
    document.querySelectorAll("#sidebarTabs .seg-btn").forEach((b) => {
      b.onclick = () => {
        state.sidebarTab = b.dataset.tab;
        renderSidebar();
      };
    });
    document.querySelectorAll("#editorTabBar .tab-btn").forEach((b) => {
      b.onclick = () => {
        state.editorTab = b.dataset.edtab;
        renderEditor();
      };
    });

    // File import input
    document.getElementById("hiddenFileInput").onchange = async (ev) => {
      const file = ev.target.files && ev.target.files[0];
      if (!file) return;
      const buf = new Uint8Array(await file.arrayBuffer());
      try {
        const res = await invoke("import_patch_bytes", {
          fileName: file.name,
          bytes: Array.from(buf)
        });
        state.sidebarTab = "library";
        applyFullSnapshot(res.state, res.message);
      } catch (e) {
        setStatus(`Import error: ${e}`);
      }
      ev.target.value = "";
    };

    document.getElementById("modalBackdrop").onclick = (ev) => {
      if (ev.target.id === "modalBackdrop") {
        ev.currentTarget.classList.add("hidden");
      }
    };

    // Fallback keyboard shortcuts on Windows / Linux (macOS uses native Menu Bar accelerators)
    window.addEventListener("keydown", (ev) => {
      if (state.status.platform === "macos") return;
      if (!(ev.ctrlKey || ev.metaKey)) return;
      const k = (ev.key || "").toLowerCase();
      if (k === "s" && ev.shiftKey) {
        ev.preventDefault();
        handleMenuAction("menu-save-as");
      } else if (k === "s") {
        ev.preventDefault();
        handleMenuAction("menu-save-lib");
      } else if (k === "o") {
        ev.preventDefault();
        handleMenuAction("menu-import");
      } else if (k === "b") {
        ev.preventDefault();
        handleMenuAction("menu-backup-bank");
      } else if (k === "r" && ev.shiftKey) {
        ev.preventDefault();
        handleMenuAction("menu-scan-user");
      } else if (k === "r") {
        ev.preventDefault();
        handleMenuAction("menu-sync");
      } else if (k === "p") {
        ev.preventDefault();
        handleMenuAction("menu-push");
      } else if (k === "w" && ev.shiftKey) {
        ev.preventDefault();
        handleMenuAction("menu-write-user");
      } else if (k === "l") {
        ev.preventDefault();
        handleMenuAction("menu-monitor");
      } else if (k === ".") {
        ev.preventDefault();
        handleMenuAction("menu-panic");
      }
    });
  }

  // --- Subscribe to Live Backend MIDI & Native Menu Events ---
  async function subscribeBackendEvents() {
    if (!tauriEvent) return;
    await tauriEvent.listen("menu-action", (ev) => {
      handleMenuAction(ev.payload);
    });
    await tauriEvent.listen("patch-updated", (ev) => {
      state.activePatch = ev.payload;
      renderHeader();
      renderEditor();
    });
    await tauriEvent.listen("midi-log", (ev) => {
      state.logs.unshift(ev.payload);
      if (state.logs.length > 240) state.logs.pop();
    });
    await tauriEvent.listen("scan-progress", (ev) => {
      const [cur, total] = ev.payload;
      document.getElementById("scanProgressBar").style.width = `${Math.round((cur / total) * 100)}%`;
    });
    let pcTimer = null;
    await tauriEvent.listen("hardware-program-changed", () => {
      clearTimeout(pcTimer);
      pcTimer = setTimeout(async () => {
        try {
          const snap = await invoke("sync_active_patch");
          applyFullSnapshot(snap, `Hardware switched to '${patchNameFromBytes(snap.activePatch.common)}'`);
        } catch (_) {}
      }, 150);
    });
  }

  // --- Boot ---
  window.addEventListener("DOMContentLoaded", async () => {
    wireDomEvents();
    await subscribeBackendEvents();
    try {
      const snap = await invoke("get_initial_state");
      applyFullSnapshot(
        snap,
        snap.status.isConnected
          ? `Connected to ${snap.status.inputName} — Synced '${patchNameFromBytes(snap.activePatch.common)}'`
          : "Ready — connect Roland JUNO-Di in GENERIC USB mode"
      );
    } catch (e) {
      setStatus(`Startup error: ${e}`);
    }
  });
})();
