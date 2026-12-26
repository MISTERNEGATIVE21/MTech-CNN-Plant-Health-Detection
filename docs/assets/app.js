// Verified datasets extracted strictly from thesis, synthesis reports, and simulation logs

const ARCH_VARIANTS = {
  industrial: {
    title: "Rolled Industrial RTL (cnn_top_industrial)",
    path: "rtl/industrial_rolled/cnn_top_industrial.v",
    summary: "Pure Verilog-2001 sequential FSM with single shared Q7.8 MAC datapath, block SRAM activation buffers, and translate_off/on FC1 ROM wrapper. Synthesized across ASAP7 7nm, SAED 32nm, Nangate 45nm, and TSMC 180nm, and verified 2/2 bit-exact in Synopsys VCS, Cadence Xcelium, and Icarus Verilog.",
    specs: [
      { label: "Input Tensor", value: "64 x 64 x 3 (12,288 Q7.8 pixels)" },
      { label: "Weights", value: "263,642 (Q0.7 8-bit signed)" },
      { label: "SAED 32nm Cells", value: "1,277 (Genus) / 1,440 (DC)" },
      { label: "Clock Target", value: "50 MHz (20.0 ns period)" }
    ]
  },
  synthesizable: {
    title: "Yosys Synthesizable Rolled RTL (cnn_full_synth)",
    path: "rtl/synthesizable_rolled/cnn_full_synth.v",
    summary: "Full 64x64x3 CNN tailored for open-source Yosys synthesis with -nomem2reg Block RAM/ROM inference. Eliminates 2.3M combinational multipliers and 980K activation flip-flops, compiling in under 2 seconds with 190 MB RAM.",
    specs: [
      { label: "Yosys Total Primitives", value: "429 cells" },
      { label: "Inferred Memories", value: "8 $mem_v2 (7 RAM + 1 ROM)" },
      { label: "Registers / Multipliers", value: "17 regs / 6 $mul" },
      { label: "Compile Footprint", value: "< 2 s / 190 MB RAM" }
    ]
  },
  behavioral: {
    title: "Behavioral & Verilator Unrolled Model (cnn_top_vl)",
    path: "rtl/behavioral_unrolled/cnn_top_vl.v",
    summary: "High-speed unrolled simulation model used for 40-image Verilator C++ batch validation and cross-engine verification against Icarus Verilog and Python NumPy. Attempting flat Cadence Genus synthesis hit 166.5 GB RAM and Linux OOM Kill (~200M gates).",
    specs: [
      { label: "Verilator Benchmark", value: "32/40 (80.0%), 95% Unhealthy Recall" },
      { label: "Cross-Engine Match", value: "100% Bit-Identical (VL/IVL/Py)" },
      { label: "QAT Validation Acc", value: "89.29% (PyTorch QAT)" },
      { label: "Genus Elaboration", value: "166.5 GB OOM (Proves Rolled Need)" }
    ]
  },
  asic4x4: {
    title: "4x4x3 OpenROAD Physical Design Demonstrator (cnn_asic_top)",
    path: "rtl/asic_demo_4x4/cnn_asic_top.v",
    summary: "Compact 4x4x3 (Conv1 3->4, 2x2 MaxPool, FC1 16->8, FC2 8->2) RTL pushed end-to-end through SiliconCompiler, Yosys, OpenROAD floorplanning/CTS/routing, and KLayout GDSII streamout across SkyWater 130nm, IHP 130nm, and GF 180nm.",
    specs: [
      { label: "SkyWater 130nm Area", value: "21,785.80 um2 (1.00x)" },
      { label: "IHP 130nm Area", value: "40,691.00 um2 (1.87x)" },
      { label: "GF 180nm Area", value: "85,764.10 um2 (3.94x)" },
      { label: "GDSII Outputs", value: "skywater130 / ihp130 / gf180" }
    ]
  },
  fpga: {
    title: "FPGA SoC Wrappers & QEMU ARM Cortex-A9 DMA",
    path: "fpga/rtl/cnn_zybo_z10_top.v",
    summary: "Board wrappers for Digilent Zybo Z10 (xc7z010, 125 MHz) and Avnet ZedBoard (xc7z020, 100 MHz) with UART 115200 baud pixel streaming and LED confidence bar, paired with a bare-metal QEMU xilinx-zynq-a9 AXI DMA co-simulation harness.",
    specs: [
      { label: "Target FPGAs", value: "Zybo Z10 & ZedBoard" },
      { label: "Host Interface", value: "UART 115200 + AXI DMA (QEMU)" },
      { label: "Zybo Testbench", value: "3/4 (75.0%) + Idle LED Pass" },
      { label: "QEMU Memory Map", value: "0x4000_0000 Accel / 0x4001_0000 DMA" }
    ]
  },
  edge: {
    title: "Arduino UNO Q Edge AI Container (LiteRT + Docker)",
    path: "edge_ai_uno_q/src/object-detection.py",
    summary: "Dockerized python:3.10-slim application serving a Flask Web UI (port 5000), headless OpenCV USB camera inference, and Tkinter GUI across 9 Float32 & INT8 quantized TFLite models.",
    specs: [
      { label: "Runtime", value: "ai-edge-litert (TFLite)" },
      { label: "Model Count", value: "9 Models (16 KiB - 56.6 MiB)" },
      { label: "Input Formats", value: "RGB888 / RGB565 / Grayscale" },
      { label: "Deployment", value: "Single-stage Docker + /dev/video0" }
    ]
  }
};

const PPA_DATASETS = {
  genus_pdk: {
    label: "Cadence Genus 4-PDK Synthesis (50 MHz, TT Corner)",
    metrics: {
      area: { label: "Standard Cell Area (um2)", unit: "um2", values: [
        { name: "ASAP7 7nm", val: 181.48, color: "#34d399" },
        { name: "Nangate 45nm", val: 3036.39, color: "#38bdf8" },
        { name: "SAED 32nm", val: 4099.60, color: "#60a5fa" },
        { name: "TSMC 180nm", val: 25293.09, color: "#f59e0b" }
      ]},
      power: { label: "Total Power (uW at 50 MHz)", unit: "uW", values: [
        { name: "Nangate 45nm", val: 52.08, color: "#34d399" },
        { name: "ASAP7 7nm", val: 52.65, color: "#38bdf8" },
        { name: "SAED 32nm", val: 73.36, color: "#60a5fa" },
        { name: "TSMC 180nm", val: 2073.63, color: "#f87171" }
      ]},
      delay: { label: "Max Data Path Delay (ns)", unit: "ns", values: [
        { name: "ASAP7 7nm", val: 0.88, color: "#34d399" },
        { name: "SAED 32nm", val: 0.89, color: "#38bdf8" },
        { name: "TSMC 180nm", val: 1.14, color: "#60a5fa" },
        { name: "Nangate 45nm", val: 13.90, color: "#f59e0b" }
      ]},
      cells: { label: "Mapped Standard Cell Count", unit: "cells", values: [
        { name: "TSMC 180nm", val: 1195, color: "#34d399" },
        { name: "SAED 32nm", val: 1277, color: "#38bdf8" },
        { name: "ASAP7 7nm", val: 1767, color: "#60a5fa" },
        { name: "Nangate 45nm", val: 1814, color: "#f59e0b" }
      ]}
    },
    rows: [
      ["ASAP7 7nm", "Predictive FinFET", "1,767", "181.48 um2", "+14.10 ns", "0.88 ns", "0.63 uW", "52.65 uW"],
      ["SAED 32nm", "Planar RVT", "1,277", "4,099.60 um2", "+14.02 ns", "0.89 ns", "7.81 uW", "73.36 uW"],
      ["Nangate 45nm", "Planar Metal-Gate", "1,814", "3,036.39 um2", "+4.99 ns", "13.90 ns", "1.69 uW", "52.08 uW"],
      ["TSMC 180nm", "Planar CMOS", "1,195", "25,293.09 um2", "+13.51 ns", "1.14 ns", "0.08 uW", "2.07 mW"]
    ],
    headers: ["PDK Node", "Class", "Cells", "Area", "Slack (50 MHz)", "Max Delay", "Leakage", "Total Power"]
  },
  saed_pvt: {
    label: "SAED 32nm Multi-Corner PVT Analysis (Genus & Synopsys DC)",
    metrics: {
      delay: { label: "Max Data Delay Across PVT Corners (ns)", unit: "ns", values: [
        { name: "Genus TT (0.78V,-40C)", val: 0.89, color: "#34d399" },
        { name: "DC TT (0.78V,-40C)", val: 1.43, color: "#38bdf8" },
        { name: "DC FF (1.16V,125C)", val: 13.11, color: "#60a5fa" },
        { name: "Genus SS (0.70V,-40C)", val: 14.78, color: "#f59e0b" },
        { name: "DC SS (0.70V,-40C)", val: 19.29, color: "#f87171" }
      ]},
      power: { label: "Total Power Across Corners (uW — FF hits 34.19 mW)", unit: "uW", values: [
        { name: "DC SS (0.70V,-40C)", val: 41.79, color: "#34d399" },
        { name: "DC TT (0.78V,-40C)", val: 59.68, color: "#38bdf8" },
        { name: "Genus SS (0.70V,-40C)", val: 61.80, color: "#60a5fa" },
        { name: "Genus TT (0.78V,-40C)", val: 73.36, color: "#f59e0b" },
        { name: "DC FF (1.16V,125C)", val: 34187, color: "#f87171" }
      ]},
      area: { label: "Standard Cell Area (um2)", unit: "um2", values: [
        { name: "Genus TT", val: 4099.60, color: "#34d399" },
        { name: "Genus SS", val: 4380.43, color: "#38bdf8" },
        { name: "DC TT", val: 4443.71, color: "#60a5fa" },
        { name: "DC SS", val: 4498.35, color: "#f59e0b" },
        { name: "DC FF", val: 4527.32, color: "#f87171" }
      ]}
    },
    headers: ["Tool & Corner", "PVT Condition", "Cells", "Cell Area", "Slack (50 MHz)", "Max Delay", "Leakage", "Total Power"],
    rows: [
      ["Genus (TT)", "0.78V, -40C", "1,277", "4,099.60 um2", "+14.02 ns", "0.89 ns", "7.81 uW", "73.36 uW"],
      ["DC (TT)", "0.78V, -40C", "1,440", "4,443.71 um2", "+13.47 ns", "1.43 ns", "7.49 uW", "59.68 uW"],
      ["Genus (SS)", "0.70V, -40C", "1,400", "4,380.43 um2", "+4.60 ns", "14.78 ns", "8.86 uW", "61.80 uW"],
      ["DC (SS)", "0.70V, -40C", "1,464", "4,498.35 um2", "+0.12 ns", "19.29 ns", "0.55 uW", "41.79 uW"],
      ["DC (FF)", "1.16V, 125C", "1,494", "4,527.32 um2", "+1.87 ns", "13.11 ns", "34.12 mW", "34.19 mW"]
    ]
  },
  openroad: {
    label: "OpenROAD Multi-PDK RTL-to-GDSII (cnn_asic_top)",
    metrics: {
      area: { label: "Total Silicon Footprint (um2)", unit: "um2", values: [
        { name: "SkyWater 130nm", val: 21785.80, color: "#34d399" },
        { name: "IHP 130nm", val: 40691.00, color: "#38bdf8" },
        { name: "GF 180nm", val: 85764.10, color: "#f59e0b" }
      ]},
      stdcell: { label: "Standard Cell Area (um2)", unit: "um2", values: [
        { name: "SkyWater 130nm", val: 7096.81, color: "#34d399" },
        { name: "IHP 130nm", val: 11846.20, color: "#38bdf8" },
        { name: "GF 180nm", val: 30202.50, color: "#f59e0b" }
      ]},
      vias: { label: "Post-Route Signal & Power Vias", unit: "vias", values: [
        { name: "GF 180nm", val: 3077, color: "#34d399" },
        { name: "IHP 130nm", val: 3556, color: "#38bdf8" },
        { name: "SkyWater 130nm", val: 3688, color: "#60a5fa" }
      ]}
    },
    headers: ["PDK Node", "Tech", "Synth / Total Cells", "Routing Vias", "StdCell Area", "Total Silicon Area", "Approx Die", "Area Factor"],
    rows: [
      ["SkyWater 130nm (sky130hd)", "130nm HD", "499 / 824", "3,688", "7,096.81 um2", "21,785.80 um2", "147 x 147 um", "1.00x"],
      ["IHP 130nm (sg13g2)", "130nm BiCMOS", "553 / 659", "3,556", "11,846.20 um2", "40,691.00 um2", "202 x 202 um", "1.87x"],
      ["GlobalFoundries 180nm (gf180mcu)", "180nm MCU", "552 / 954", "3,077", "30,202.50 um2", "85,764.10 um2", "293 x 293 um", "3.94x"]
    ]
  }
};

function renderArch(key) {
  const data = ARCH_VARIANTS[key];
  const container = document.getElementById("arch-panel");
  if (!data || !container) return;
  container.innerHTML = `
    <div style="display:flex;justify-content:space-between;flex-wrap:wrap;gap:0.5rem;align-items:center;">
      <h3 style="margin:0;">${data.title}</h3>
      <code style="font-family:var(--font-mono);font-size:0.8rem;color:var(--accent-2);">${data.path}</code>
    </div>
    <p style="color:var(--text-muted);margin:0.65rem 0 0;">${data.summary}</p>
    <div class="spec-grid">
      ${data.specs.map(s => `<div class="spec-item"><span>${s.label}</span><strong>${s.value}</strong></div>`).join("")}
    </div>
  `;
}

let currentDataset = "genus_pdk";
let currentMetric = "area";

function renderChart(datasetKey, metricKey) {
  const ds = PPA_DATASETS[datasetKey];
  if (!ds) return;
  const metricKeys = Object.keys(ds.metrics);
  if (!ds.metrics[metricKey]) metricKey = metricKeys[0];
  currentMetric = metricKey;

  const metricButtons = document.getElementById("metric-tabs");
  metricButtons.innerHTML = metricKeys.map(k =>
    `<button class="tab-btn ${k === metricKey ? "active" : ""}" data-metric="${k}">${ds.metrics[k].label}</button>`
  ).join("");
  metricButtons.querySelectorAll("button").forEach(btn => {
    btn.addEventListener("click", () => renderChart(currentDataset, btn.dataset.metric));
  });

  const metric = ds.metrics[metricKey];
  const maxVal = Math.max(...metric.values.map(v => v.val));
  const rowH = 44;
  const leftW = 190;
  const rightW = 110;
  const barAreaW = 460;
  const svgW = leftW + barAreaW + rightW;
  const svgH = metric.values.length * rowH + 24;

  const bars = metric.values.map((item, idx) => {
    const y = idx * rowH + 14;
    const w = Math.max(6, (item.val / maxVal) * barAreaW);
    return `
      <g>
        <text x="${leftW - 12}" y="${y + 19}" text-anchor="end" fill="currentColor" font-size="13" font-family="var(--font-sans)">${item.name}</text>
        <rect x="${leftW}" y="${y + 4}" width="${w.toFixed(1)}" height="22" rx="5" fill="${item.color}" opacity="0.9">
          <title>${item.name}: ${item.val} ${metric.unit}</title>
        </rect>
        <text x="${leftW + w + 10}" y="${y + 19}" fill="var(--text-muted)" font-size="12.5" font-family="var(--font-mono)">${item.val.toLocaleString()} ${metric.unit}</text>
      </g>
    `;
  }).join("");

  document.getElementById("ppa-chart").innerHTML = `
    <div style="font-weight:600;margin-bottom:0.4rem;">${ds.label} &mdash; ${metric.label}</div>
    <svg viewBox="0 0 ${svgW} ${svgH}" width="100%" style="max-width:${svgW}px;height:auto;" role="img" aria-label="${metric.label}">
      ${bars}
    </svg>
  `;

  document.getElementById("ppa-table").innerHTML = `
    <table>
      <thead><tr>${ds.headers.map(h => `<th>${h}</th>`).join("")}</tr></thead>
      <tbody>${ds.rows.map(r => `<tr>${r.map((c, i) => `<td class="${i > 0 ? "mono" : ""}">${c}</td>`).join("")}</tr>`).join("")}</tbody>
    </table>
  `;
}

function initUI() {
  // Theme toggle (persisted in localStorage)
  const toggle = document.getElementById("theme-toggle");
  const savedTheme = localStorage.getItem("theme");
  if (savedTheme === "light" || savedTheme === "dark") {
    document.documentElement.setAttribute("data-theme", savedTheme);
    toggle.textContent = savedTheme === "light" ? "Dark Mode" : "Light Mode";
  }
  toggle.addEventListener("click", () => {
    const next = document.documentElement.getAttribute("data-theme") === "light" ? "dark" : "light";
    document.documentElement.setAttribute("data-theme", next);
    localStorage.setItem("theme", next);
    toggle.textContent = next === "light" ? "Dark Mode" : "Light Mode";
  });

  // Active nav highlight on scroll
  const navLinks = Array.from(document.querySelectorAll(".nav-links a[href^='#']"));
  const sections = navLinks.map(a => document.querySelector(a.getAttribute("href"))).filter(Boolean);
  if ("IntersectionObserver" in window && sections.length) {
    const obs = new IntersectionObserver((entries) => {
      entries.forEach(entry => {
        if (entry.isIntersecting) {
          navLinks.forEach(a => a.classList.toggle("active", a.getAttribute("href") === `#${entry.target.id}`));
        }
      });
    }, { rootMargin: "-35% 0px -55% 0px" });
    sections.forEach(s => obs.observe(s));
  }

  // Architecture tabs
  const archTabs = document.querySelectorAll("[data-arch]");
  archTabs.forEach(btn => {
    btn.addEventListener("click", () => {
      archTabs.forEach(b => b.classList.remove("active"));
      btn.classList.add("active");
      renderArch(btn.dataset.arch);
    });
  });
  renderArch("industrial");

  // PPA dataset tabs
  const dsTabs = document.querySelectorAll("[data-dataset]");
  dsTabs.forEach(btn => {
    btn.addEventListener("click", () => {
      dsTabs.forEach(b => b.classList.remove("active"));
      btn.classList.add("active");
      currentDataset = btn.dataset.dataset;
      renderChart(currentDataset, currentMetric);
    });
  });
  renderChart("genus_pdk", "area");

  // Verification explorer tabs
  const verifTabs = document.querySelectorAll("[data-verif]");
  verifTabs.forEach(btn => {
    btn.addEventListener("click", () => {
      verifTabs.forEach(b => b.classList.remove("active"));
      btn.classList.add("active");
      renderVerif(btn.dataset.verif);
    });
  });
  renderVerif("coverage");

  // Lightbox gallery
  const lightbox = document.getElementById("lightbox");
  const lbImg = document.getElementById("lightbox-img");
  const lbCap = document.getElementById("lightbox-caption");
  document.querySelectorAll(".gallery-card").forEach(card => {
    card.addEventListener("click", () => {
      lbImg.src = card.dataset.src;
      lbCap.textContent = card.dataset.caption;
      lightbox.classList.add("open");
    });
  });
  lightbox.addEventListener("click", (e) => {
    if (e.target === lightbox || e.target.id === "lightbox-close") {
      lightbox.classList.remove("open");
    }
  });
  document.addEventListener("keydown", (e) => {
    if (e.key === "Escape") lightbox.classList.remove("open");
  });
}

function renderVerif(key) {
  const el = document.getElementById("verif-panel");
  if (!el) return;
  if (key === "coverage") {
    el.innerHTML = `
      <div class="verif-grid">
        <div>
          <h3 style="margin:0 0 0.75rem;font-size:1.02rem;">DUT Code Coverage (Verilator 5.054)</h3>
          <div class="vbar-row"><span>Line (57/57)</span><div class="vbar-track"><div class="vbar-fill" style="width:100%;background:#34d399;"></div></div><span class="mono" style="text-align:right;font-weight:700;">100.0%</span></div>
          <div class="vbar-row"><span>Branch (64/64)</span><div class="vbar-track"><div class="vbar-fill" style="width:100%;background:#34d399;"></div></div><span class="mono" style="text-align:right;font-weight:700;">100.0%</span></div>
          <div class="vbar-row"><span>Expr (72/72)</span><div class="vbar-track"><div class="vbar-fill" style="width:100%;background:#34d399;"></div></div><span class="mono" style="text-align:right;font-weight:700;">100.0%</span></div>
          <div class="vbar-row"><span>Toggle (3755/4470)</span><div class="vbar-track"><div class="vbar-fill" style="width:84%;background:#f59e0b;"></div></div><span class="mono" style="text-align:right;font-weight:700;">84.0%</span></div>
          <p style="font-size:0.82rem;color:var(--text-muted);margin:0.65rem 0 0;">
            All 715 uncovered toggles are structural (615 ROM constants, 44 memory-port corners, 38 ReLU sign bits, 14 <code>class_out[7:1]</code>, 4 over-provisioned counter MSBs).
          </p>
        </div>
        <div>
          <h3 style="margin:0 0 0.75rem;font-size:1.02rem;">Functional Coverage (59 SVA cover bins)</h3>
          <div class="vbar-row"><span>1 Uploaded Leaf</span><div class="vbar-track"><div class="vbar-fill" style="width:72.9%;background:#38bdf8;"></div></div><span class="mono" style="text-align:right;font-weight:700;">43 / 59</span></div>
          <div class="vbar-row"><span>4 znn Real Photos</span><div class="vbar-track"><div class="vbar-fill" style="width:78%;background:#2dd4bf;"></div></div><span class="mono" style="text-align:right;font-weight:700;">46 / 59</span></div>
          <div class="vbar-row"><span>Full 22 + Fault Suite</span><div class="vbar-track"><div class="vbar-fill" style="width:98.3%;background:#34d399;"></div></div><span class="mono" style="text-align:right;font-weight:700;">58 / 59</span></div>
          <p style="font-size:0.82rem;color:var(--text-muted);margin:0.65rem 0 0;">
            Single open bin <code>c_lat_long</code> is an intentional latency-regression guard (fires only if inference exceeds 2,340,000 cycles; nominal is exactly 2,339,011 cycles = 46.78 ms @ 50 MHz).
          </p>
        </div>
      </div>
    `;
  } else if (key === "confusion") {
    el.innerHTML = `
      <div class="verif-grid">
        <div>
          <h3 style="margin:0 0 0.3rem;font-size:1.02rem;">40-Image Dataset Confusion Matrix (Q7.8 RTL)</h3>
          <p style="font-size:0.84rem;color:var(--text-muted);margin:0 0 0.5rem;">Hardware verification is 100% bit-exact to the Q7.8 model. Model classification performance on <code>sim/test_data/sim_data/</code>:</p>
          <div class="cm-matrix">
            <div class="cm-head"></div>
            <div class="cm-head">Pred: Healthy (0)</div>
            <div class="cm-head">Pred: Unhealthy (1)</div>
            <div class="cm-head">True: Healthy</div>
            <div class="cm-box cm-ok"><strong>13</strong><span>TN (65.0% spec)</span></div>
            <div class="cm-box cm-bad"><strong>7</strong><span>FP (false alarm)</span></div>
            <div class="cm-head">True: Unhealthy</div>
            <div class="cm-box cm-warn"><strong>1</strong><span>FN (missed #8)</span></div>
            <div class="cm-box cm-ok"><strong>19</strong><span>TP (95.0% recall)</span></div>
          </div>
        </div>
        <div class="spec-grid" style="margin-top:0;">
          <div class="spec-item"><span>Overall (All 40 files)</span><strong>32 / 40 (80.0%)</strong></div>
          <div class="spec-item"><span>Unique 37 images</span><strong>29 / 37 (78.4%)</strong></div>
          <div class="spec-item"><span>Unhealthy Recall</span><strong>19 / 20 (95.0%)</strong></div>
          <div class="spec-item"><span>Healthy Specificity</span><strong>13 / 20 (65.0%)</strong></div>
          <div class="spec-item"><span>Unhealthy Precision</span><strong>19 / 26 (73.1%)</strong></div>
          <div class="spec-item"><span>Dataset Imbalance</span><strong>182 U : 91 H (2:1)</strong></div>
        </div>
      </div>
    `;
  } else if (key === "probes") {
    el.innerHTML = `
      <p style="margin:0 0 0.8rem;font-size:0.88rem;color:var(--text-muted);">
        Independent real-leaf photos and adversarial compute probes executed live through Verilator 5.054 (<code>cnn_reg_sim</code>, 0 SVA errors, 2,339,011 cycles each):
      </p>
      <div class="table-wrap">
        <table>
          <thead><tr><th>Test Input</th><th>Ground Truth</th><th>Verilator Prediction</th><th>score_0</th><th>score_1</th><th>Margin</th><th>Status</th></tr></thead>
          <tbody>
            <tr><td class="mono">znn/image_1.png</td><td>Healthy green leaf</td><td><span class="badge-ok">Healthy (0)</span></td><td class="mono">1026</td><td class="mono">-822</td><td class="mono">1848</td><td><span class="badge-ok">PASS</span></td></tr>
            <tr><td class="mono">znn/image_2.png</td><td>Rust disease leaf</td><td><span class="badge-ok">Unhealthy (1)</span></td><td class="mono">3</td><td class="mono">1899</td><td class="mono">1896</td><td><span class="badge-ok">PASS</span></td></tr>
            <tr><td class="mono">znn/image_3.png</td><td>Angular spots leaf</td><td><span class="badge-ok">Unhealthy (1)</span></td><td class="mono">-77</td><td class="mono">882</td><td class="mono">959</td><td><span class="badge-ok">PASS</span></td></tr>
            <tr><td class="mono">znn/image_4.png</td><td>Healthy green leaf</td><td><span class="badge-ok">Healthy (0)</span></td><td class="mono">748</td><td class="mono">-408</td><td class="mono">1156</td><td><span class="badge-ok">PASS</span></td></tr>
            <tr><td class="mono">uploaded_leaf.jpg</td><td>Brown lesions leaf</td><td><span class="badge-ok">Unhealthy (1)</span></td><td class="mono">422</td><td class="mono">546</td><td class="mono">124</td><td><span class="badge-ok">PASS</span></td></tr>
            <tr><td class="mono">probe_rand_20261226</td><td>Unseen random seed</td><td><span class="badge-info">cls=1 (exact)</span></td><td class="mono">-14119</td><td class="mono">33627</td><td class="mono">47746</td><td><span class="badge-info">EXACT</span></td></tr>
            <tr><td class="mono">probe_fc2_zero_w</td><td>Zeroed FC2 weights</td><td><span class="badge-info">cls=0 (biases)</span></td><td class="mono">8</td><td class="mono">-8</td><td class="mono">16</td><td><span class="badge-info">EXACT</span></td></tr>
          </tbody>
        </table>
      </div>
    `;
  } else if (key === "audit") {
    el.innerHTML = `
      <h3 style="margin:0 0 0.4rem;font-size:1.02rem;">Transparent Audit Findings (No RTL Math Bugs)</h3>
      <ol class="audit-list">
        <li><strong>Width truncation in <code>cnn_checker.sv:372</code> / <code>:271</code>:</strong> <span><code>c_rom_oor</code> compares <code>fc1_rom_addr == 18'd262144</code>, which truncates in 18 bits to <code>0</code> (48 hits = start + wrap); <code>A_ROM_DOUT_VALID</code> is always true for 18 bits. Widen to 19 bits to isolate the wrap cycle.</span></li>
        <li><strong><code>coverification_package</code> unreachable-bin claim:</strong> <span>Marks <code>conv2.clamp_saturate_high</code> unreachable assuming all 16 kernel sums are negative. Direct check of <code>conv2_weights.mem</code> shows 5/16 channels (<code>oc=5,7,10,12,13</code>) are positive; <code>verify_sim</code> hits <code>c_c2_clamp_hi</code> 245&times; on corner cases.</span></li>
        <li><strong>Verilator 5.054 compatibility (FIXED in repo):</strong> <span><code>cov_summary.py</code> now handles the new <code>\\x01t\\x02&lt;type&gt;</code> key field, and all <code>run_*.sh</code> / Python scripts use portable relative paths (no hardcoded <code>/home/z/</code>).</span></li>
        <li><strong>Dataset imbalance &amp; duplicates:</strong> <span><code>test_meta.json</code> has 182 Unhealthy vs 91 Healthy images (explaining the 7 false positives), plus 3 exact MD5 duplicate pairs (<code>h8&equiv;h17</code>, <code>h9&equiv;h19</code>, <code>u9&equiv;u19</code>).</span></li>
        <li><strong>RTL hardening suggestions:</strong> <span>Qualify <code>pixel_we</code> with <code>state == S_IDLE</code> in <code>cnn_top_industrial.v</code> and mask <code>fc1_rom_addr</code> on the benign wrap cycle for gate-level X-safety.</span></li>
      </ol>
    `;
  }
}

document.addEventListener("DOMContentLoaded", initUI);
