(function () {
  "use strict";

  const C = {
    blue: "#5E81AC",
    frost: "#81A1C1",
    teal: "#88C0D0",
    green: "#A3BE8C",
    yellow: "#EBCB8B",
    orange: "#D08770",
    red: "#BF616A",
    purple: "#B48EAD",
    gray: "#8C96A5",
    dark: "#2E3440",
    muted: "#4C566A",
    grid: "#E5E9F0"
  };

  const REG_COLORS = { EUCTR: C.blue, CTIS: C.teal, Missing: C.gray };
  const STATUS_COLORS = {
    Ongoing: C.green,
    Completed: C.blue,
    Withdrawn: C.orange,
    "Not Authorised": C.red,
    Administrative: C.purple,
    Unknown: C.gray
  };
  const AGE_COLORS = {
    Paediatric: C.blue,
    "Paediatric & Adult": C.green,
    Adult: C.orange,
    Unknown: C.gray
  };
  const FLAG_COLORS = {
    Yes: C.green,
    TRUE: C.green,
    No: C.frost,
    FALSE: C.frost,
    Unknown: C.gray,
    "Not applicable": "#CBD5E1"
  };

  const rawEl = document.getElementById("report-data");
  const D = JSON.parse(rawEl ? rawEl.textContent : "{}");

  // ── Utilities ─────────────────────────────────────────────────────────────
  const $ = (sel, ctx) => (ctx || document).querySelector(sel);
  const $$ = (sel, ctx) => Array.from((ctx || document).querySelectorAll(sel));

  function esc(v) {
    if (v === null || v === undefined) return "";
    return String(v)
      .replace(/&/g, "&amp;")
      .replace(/</g, "&lt;")
      .replace(/>/g, "&gt;")
      .replace(/"/g, "&quot;")
      .replace(/'/g, "&#39;");
  }

  function fmtN(v) {
    if (v === null || v === undefined || v === "" || Number.isNaN(Number(v))) return "—";
    return Math.round(Number(v)).toLocaleString("en-US");
  }

  function fmtNum(v, digits) {
    if (v === null || v === undefined || v === "" || Number.isNaN(Number(v))) return "—";
    return Number(v).toLocaleString("en-US", {
      minimumFractionDigits: digits || 0,
      maximumFractionDigits: digits || 0
    });
  }

  function fmtPct(v, digits) {
    if (v === null || v === undefined || Number.isNaN(Number(v))) return "—";
    return Number(v).toFixed(digits === undefined ? 1 : digits) + "%";
  }

  function arr(x) {
    return Array.isArray(x) ? x : [];
  }

  // ── Tooltip ───────────────────────────────────────────────────────────────
  const tip = $("#tooltip");
  function showTip(ev, html) {
    if (!tip) return;
    tip.innerHTML = html;
    tip.hidden = false;
    const pad = 12;
    const r = tip.getBoundingClientRect();
    let x = ev.clientX + pad;
    let y = ev.clientY + pad;
    if (x + r.width > window.innerWidth - 8) x = ev.clientX - r.width - pad;
    if (y + r.height > window.innerHeight - 8) y = ev.clientY - r.height - pad;
    tip.style.left = Math.max(8, x) + "px";
    tip.style.top = Math.max(8, y) + "px";
  }
  function hideTip() {
    if (tip) tip.hidden = true;
  }

  function bindTips(container) {
    $$("[data-tip]", container).forEach((el) => {
      el.addEventListener("mousemove", (ev) => showTip(ev, el.getAttribute("data-tip")));
      el.addEventListener("mouseleave", hideTip);
    });
  }

  // ── KPI Builder ───────────────────────────────────────────────────────────
  function renderKpis(el, items) {
    if (!el) return;
    el.innerHTML = items
      .map(
        (k) =>
          `<div class="kpi" style="border-left-color:${k.color || C.blue}">` +
          `<div class="kpi-value">${esc(k.value)}</div>` +
          `<div class="kpi-label">${esc(k.label)}</div>` +
          (k.sub ? `<div class="kpi-sub">${esc(k.sub)}</div>` : "") +
          `</div>`
      )
      .join("");
  }

  function renderLegend(pairs) {
    return (
      `<div class="chart-legend">` +
      pairs
        .map(
          ([lbl, col]) =>
            `<span class="legend-item"><span class="legend-swatch" style="background:${col}"></span>${esc(lbl)}</span>`
        )
        .join("") +
      `</div>`
    );
  }

  // ── SVG Chart Primitives ──────────────────────────────────────────────────
  function svgEmpty(el, msg) {
    if (el) el.innerHTML = `<div class="notice">${esc(msg || "No data available for this build.")}</div>`;
  }

  function svgBarH(el, rows, opts) {
    if (!el) return;
    rows = arr(rows);
    if (!rows.length) return svgEmpty(el, opts && opts.empty);
    const labelKey = opts.labelKey || "label";
    const valKey = opts.valKey || "n";
    const color = opts.color || C.blue;
    const maxVal = Math.max(1, ...rows.map((r) => Number(r[valKey]) || 0));
    const rowH = opts.rowH || 24;
    const leftW = opts.leftW || 210;
    const rightW = 68;
    const W = opts.width || 640;
    const barMax = Math.max(120, W - leftW - rightW);
    const H = rows.length * rowH + 18;
    const maxChars = Math.floor(leftW / 6.7);

    let body = "";
    rows.forEach((r, i) => {
      const y = i * rowH + 6;
      const v = Number(r[valKey]) || 0;
      const bw = (v / maxVal) * barMax;
      const fullLbl = String(r[labelKey] || "Unknown");
      const shortLbl = fullLbl.length > maxChars ? fullLbl.slice(0, maxChars - 1) + "…" : fullLbl;
      const fill = typeof color === "function" ? color(r, i) : color;
      const tipHtml = `<strong>${esc(fullLbl)}</strong><br>${esc(opts.valLabel || "Count")}: ${fmtN(v)}` +
        (opts.extraTip ? opts.extraTip(r) : "");
      body += `<g data-tip="${esc(tipHtml)}">` +
        `<text x="${leftW - 8}" y="${y + 14}" text-anchor="end" font-size="11.5" fill="${C.dark}">${esc(shortLbl)}</text>` +
        `<rect x="${leftW}" y="${y + 2}" width="${Math.max(1, bw).toFixed(1)}" height="${rowH - 7}" rx="3" fill="${fill}"></rect>` +
        `<text x="${(leftW + bw + 6).toFixed(1)}" y="${y + 14}" font-size="11" fill="${C.muted}">${fmtN(v)}</text>` +
        `</g>`;
    });

    el.innerHTML = `<svg viewBox="0 0 ${W} ${H}" role="img" aria-label="${esc(opts.title || "Bar chart")}">${body}</svg>`;
    bindTips(el);
  }

  function svgStackedBarH(el, categories, seriesOrder, colorMap, lookup, opts) {
    if (!el) return;
    if (!categories.length) return svgEmpty(el);
    const rowH = opts.rowH || 22;
    const leftW = opts.leftW || 190;
    const rightW = 62;
    const W = opts.width || 640;
    const barMax = Math.max(120, W - leftW - rightW);
    const totals = categories.map((cat) => seriesOrder.reduce((s, k) => s + (lookup(cat, k) || 0), 0));
    const maxVal = opts.isPct ? 100 : Math.max(1, ...totals);
    const H = categories.length * rowH + 16;
    const maxChars = Math.floor(leftW / 6.7);

    let body = "";
    categories.forEach((cat, i) => {
      const y = i * rowH + 5;
      const shortLbl = cat.length > maxChars ? cat.slice(0, maxChars - 1) + "…" : cat;
      body += `<text x="${leftW - 8}" y="${y + 13}" text-anchor="end" font-size="11.2" fill="${C.dark}">${esc(shortLbl)}</text>`;
      let x = leftW;
      seriesOrder.forEach((sKey) => {
        const v = lookup(cat, sKey) || 0;
        if (v <= 0) return;
        const bw = (v / maxVal) * barMax;
        const tipHtml = `<strong>${esc(cat)}</strong><br>${esc(sKey)}: ${opts.isPct ? fmtPct(v, 1) : fmtN(v)}`;
        body += `<rect x="${x.toFixed(1)}" y="${y + 2}" width="${Math.max(1, bw).toFixed(1)}" height="${rowH - 6}" fill="${colorMap[sKey] || C.gray}" data-tip="${esc(tipHtml)}"></rect>`;
        x += bw;
      });
      if (!opts.isPct) {
        body += `<text x="${(x + 5).toFixed(1)}" y="${y + 13}" font-size="10.8" fill="${C.muted}">${fmtN(totals[i])}</text>`;
      }
    });

    const legend = renderLegend(seriesOrder.map((k) => [k, colorMap[k] || C.gray]));
    el.innerHTML = `<svg viewBox="0 0 ${W} ${H}">${body}</svg>${legend}`;
    bindTips(el);
  }

  function svgStackedBarV(el, xLabels, seriesOrder, colorMap, lookup, opts) {
    if (!el) return;
    if (!xLabels.length) return svgEmpty(el);
    const W = opts.width || 720;
    const H = opts.height || 260;
    const padL = 56, padR = 16, padT = 18, padB = opts.rotateX ? 66 : 38;
    const plotW = W - padL - padR;
    const plotH = H - padT - padB;
    const mode = opts.mode || "stacked"; // stacked | grouped

    let maxVal = 1;
    if (mode === "grouped") {
      xLabels.forEach((x) => seriesOrder.forEach((s) => { maxVal = Math.max(maxVal, lookup(x, s) || 0); }));
    } else {
      xLabels.forEach((x) => {
        const tot = seriesOrder.reduce((a, s) => a + (lookup(x, s) || 0), 0);
        maxVal = Math.max(maxVal, tot);
      });
    }

    let svg = "";
    // Y gridlines
    for (let g = 0; g <= 4; g++) {
      const val = (maxVal / 4) * g;
      const y = padT + plotH - (val / maxVal) * plotH;
      svg += `<line x1="${padL}" y1="${y.toFixed(1)}" x2="${W - padR}" y2="${y.toFixed(1)}" stroke="${C.grid}" stroke-width="1"></line>`;
      svg += `<text x="${padL - 7}" y="${(y + 4).toFixed(1)}" text-anchor="end" font-size="10.5" fill="${C.muted}">${fmtN(val)}</text>`;
    }

    const stepW = plotW / xLabels.length;
    const labelEvery = xLabels.length > 20 ? 2 : 1;

    xLabels.forEach((xl, i) => {
      const cx = padL + i * stepW + stepW / 2;
      if (mode === "grouped") {
        const gw = Math.min(stepW * 0.78, 56);
        const bw = gw / seriesOrder.length;
        const startX = cx - gw / 2;
        seriesOrder.forEach((s, si) => {
          const v = lookup(xl, s) || 0;
          const bh = (v / maxVal) * plotH;
          const y = padT + plotH - bh;
          const tipHtml = `<strong>${esc(xl)}</strong><br>${esc(s)}: ${fmtN(v)}`;
          svg += `<rect x="${(startX + si * bw).toFixed(1)}" y="${y.toFixed(1)}" width="${Math.max(2, bw - 2).toFixed(1)}" height="${Math.max(0, bh).toFixed(1)}" rx="2" fill="${colorMap[s] || C.blue}" data-tip="${esc(tipHtml)}"></rect>`;
        });
      } else {
        const bw = Math.max(6, Math.min(stepW * 0.7, 54));
        let accY = padT + plotH;
        const tot = seriesOrder.reduce((a, s) => a + (lookup(xl, s) || 0), 0);
        seriesOrder.forEach((s) => {
          const v = lookup(xl, s) || 0;
          if (v <= 0) return;
          const bh = (v / maxVal) * plotH;
          accY -= bh;
          const tipHtml = `<strong>${esc(xl)}</strong><br>${esc(s)}: ${fmtN(v)} (total: ${fmtN(tot)})`;
          svg += `<rect x="${(cx - bw / 2).toFixed(1)}" y="${accY.toFixed(1)}" width="${bw.toFixed(1)}" height="${Math.max(1, bh).toFixed(1)}" fill="${colorMap[s] || C.blue}" data-tip="${esc(tipHtml)}"></rect>`;
        });
        if (opts.showTotals && tot > 0) {
          svg += `<text x="${cx.toFixed(1)}" y="${(accY - 4).toFixed(1)}" text-anchor="middle" font-size="10.5" font-weight="600" fill="${C.dark}">${fmtN(tot)}</text>`;
        }
      }

      if (i % labelEvery === 0) {
        if (opts.rotateX) {
          svg += `<text x="${cx.toFixed(1)}" y="${padT + plotH + 12}" text-anchor="end" font-size="10.5" fill="${C.muted}" transform="rotate(-28 ${cx.toFixed(1)} ${padT + plotH + 12})">${esc(xl)}</text>`;
        } else {
          svg += `<text x="${cx.toFixed(1)}" y="${padT + plotH + 16}" text-anchor="middle" font-size="10.5" fill="${C.muted}">${esc(xl)}</text>`;
        }
      }
    });

    const legend = seriesOrder.length > 1 ? renderLegend(seriesOrder.map((k) => [k, colorMap[k] || C.gray])) : "";
    el.innerHTML = `<svg viewBox="0 0 ${W} ${H}">${svg}</svg>${legend}`;
    bindTips(el);
  }

  function svgWaterfall(el, rows) {
    if (!el) return;
    rows = arr(rows);
    if (!rows.length) return svgEmpty(el);
    const W = 780, H = 270, padL = 62, padR = 20, padT = 28, padB = 64;
    const plotW = W - padL - padR, plotH = H - padT - padB;
    const maxVal = Math.max(1, ...rows.map((r) => Number(r.remaining) || 0));
    const colMap = { start: C.blue, step: C.frost, end: C.green };
    let svg = "";

    for (let g = 0; g <= 4; g++) {
      const v = (maxVal / 4) * g;
      const y = padT + plotH - (v / maxVal) * plotH;
      svg += `<line x1="${padL}" y1="${y.toFixed(1)}" x2="${W - padR}" y2="${y.toFixed(1)}" stroke="${C.grid}"></line>`;
      svg += `<text x="${padL - 8}" y="${(y + 4).toFixed(1)}" text-anchor="end" font-size="10.5" fill="${C.muted}">${fmtN(v)}</text>`;
    }

    const stepW = plotW / rows.length;
    const bw = Math.min(stepW * 0.56, 86);
    rows.forEach((r, i) => {
      const v = Number(r.remaining) || 0;
      const rem = Number(r.removed) || 0;
      const bh = (v / maxVal) * plotH;
      const x = padL + i * stepW + (stepW - bw) / 2;
      const y = padT + plotH - bh;
      const fill = colMap[r.type] || C.blue;
      const tipHtml = `<strong>${esc(r.step)}</strong><br>Remaining: ${fmtN(v)}` +
        (rem ? `<br>Change: ${rem > 0 ? "-" + fmtN(rem) : "+" + fmtN(-rem)}` : "") +
        (r.logic ? `<br><span style="opacity:.85">${esc(r.logic)}</span>` : "");
      svg += `<g data-tip="${esc(tipHtml)}">` +
        `<rect x="${x.toFixed(1)}" y="${y.toFixed(1)}" width="${bw.toFixed(1)}" height="${Math.max(2, bh).toFixed(1)}" rx="3" fill="${fill}"></rect>` +
        `<text x="${(x + bw / 2).toFixed(1)}" y="${(y - 6).toFixed(1)}" text-anchor="middle" font-size="11.5" font-weight="700" fill="${C.dark}">${fmtN(v)}</text>` +
        (rem > 0 ? `<text x="${(x + bw / 2).toFixed(1)}" y="${padT + plotH + 15}" text-anchor="middle" font-size="10.5" font-weight="600" fill="${C.red}">-${fmtN(rem)}</text>` : "") +
        `</g>`;
      // Wrap label across 2 lines
      const words = String(r.step).split(" ");
      const mid = Math.ceil(words.length / 2);
      const l1 = words.slice(0, mid).join(" ");
      const l2 = words.slice(mid).join(" ");
      const cx = x + bw / 2;
      svg += `<text x="${cx.toFixed(1)}" y="${padT + plotH + 34}" text-anchor="middle" font-size="10.5" fill="${C.muted}">${esc(l1)}</text>`;
      if (l2) svg += `<text x="${cx.toFixed(1)}" y="${padT + plotH + 47}" text-anchor="middle" font-size="10.5" fill="${C.muted}">${esc(l2)}</text>`;
    });

    el.innerHTML = `<svg viewBox="0 0 ${W} ${H}">${svg}</svg>`;
    bindTips(el);
  }

  function svgLorenz(el, points, milestones) {
    if (!el) return;
    points = arr(points);
    if (points.length < 2) return svgEmpty(el);
    const W = 580, H = 250, padL = 48, padR = 20, padT = 18, padB = 36;
    const plotW = W - padL - padR, plotH = H - padT - padB;
    const maxRank = Math.max(...points.map((p) => Number(p.rank) || 1));
    const logMax = Math.log10(maxRank);
    const sx = (r) => padL + (Math.log10(Math.max(1, r)) / logMax) * plotW;
    const sy = (pct) => padT + plotH - (pct / 100) * plotH;

    let svg = "";
    [0, 25, 50, 75, 100].forEach((p) => {
      const y = sy(p);
      svg += `<line x1="${padL}" y1="${y.toFixed(1)}" x2="${W - padR}" y2="${y.toFixed(1)}" stroke="${C.grid}"></line>`;
      svg += `<text x="${padL - 7}" y="${(y + 4).toFixed(1)}" text-anchor="end" font-size="10.5" fill="${C.muted}">${p}%</text>`;
    });
    [1, 10, 100, 1000, 10000].filter((r) => r <= maxRank * 1.2).forEach((r) => {
      const x = sx(Math.min(r, maxRank));
      svg += `<line x1="${x.toFixed(1)}" y1="${padT}" x2="${x.toFixed(1)}" y2="${padT + plotH}" stroke="${C.grid}" stroke-dasharray="3,3"></line>`;
      svg += `<text x="${x.toFixed(1)}" y="${padT + plotH + 16}" text-anchor="middle" font-size="10.5" fill="${C.muted}">${fmtN(r)}</text>`;
    });
    svg += `<text x="${padL + plotW / 2}" y="${H - 4}" text-anchor="middle" font-size="11" fill="${C.muted}">Canonical sponsor rank (log10 scale)</text>`;

    const pathD = points.map((p, i) => `${i === 0 ? "M" : "L"}${sx(p.rank).toFixed(1)},${sy(p.cum_share).toFixed(1)}`).join(" ");
    const areaD = pathD + ` L${sx(points[points.length - 1].rank).toFixed(1)},${(padT + plotH).toFixed(1)} L${sx(points[0].rank).toFixed(1)},${(padT + plotH).toFixed(1)} Z`;
    svg += `<path d="${areaD}" fill="rgba(94,129,172,0.12)"></path>`;
    svg += `<path d="${pathD}" fill="none" stroke="${C.blue}" stroke-width="2.4"></path>`;

    arr(milestones).forEach((m) => {
      const x = sx(m.rank), y = sy(m.cum_pct);
      const tipHtml = `<strong>Top ${fmtN(m.rank)} sponsors</strong><br>Account for ${fmtPct(m.cum_pct, 1)} of all trial rows`;
      svg += `<circle cx="${x.toFixed(1)}" cy="${y.toFixed(1)}" r="4.5" fill="${C.orange}" stroke="#fff" stroke-width="1.5" data-tip="${esc(tipHtml)}"></circle>`;
    });

    el.innerHTML = `<svg viewBox="0 0 ${W} ${H}">${svg}</svg>`;
    bindTips(el);
  }

  function svgHeatmap(el, rows) {
    if (!el) return;
    rows = arr(rows);
    if (!rows.length) return svgEmpty(el);
    const cols = [
      { k: "euctr_miss", label: "EUCTR (% missing)" },
      { k: "ctis_miss", label: "CTIS (% missing)" },
      { k: "all_miss", label: "Overall (% missing)" }
    ];
    const rowH = 24, leftW = 220, colW = 145, padT = 30;
    const W = leftW + cols.length * colW + 16;
    const H = padT + rows.length * rowH + 10;

    function heatColor(pct) {
      if (pct <= 1) return "#E5F1DE";
      if (pct <= 10) return "#D4E8C8";
      if (pct <= 35) return "#F7E7B4";
      if (pct <= 70) return "#F3C69F";
      return "#E8A5AB";
    }

    let svg = "";
    cols.forEach((c, ci) => {
      const x = leftW + ci * colW + colW / 2;
      svg += `<text x="${x}" y="18" text-anchor="middle" font-size="11.5" font-weight="600" fill="${C.dark}">${esc(c.label)}</text>`;
    });

    rows.forEach((r, ri) => {
      const y = padT + ri * rowH;
      svg += `<text x="${leftW - 10}" y="${y + 16}" text-anchor="end" font-size="11.5" fill="${C.dark}">${esc(r.column)}</text>`;
      cols.forEach((c, ci) => {
        const val = Number(r[c.k]);
        const x = leftW + ci * colW;
        const fill = Number.isNaN(val) ? "#ECEFF4" : heatColor(val);
        const tipHtml = `<strong>${esc(r.column)}</strong><br>${esc(c.label)}: ${fmtPct(val, 1)}`;
        svg += `<g data-tip="${esc(tipHtml)}">` +
          `<rect x="${x + 2}" y="${y + 2}" width="${colW - 4}" height="${rowH - 4}" rx="3" fill="${fill}"></rect>` +
          `<text x="${x + colW / 2}" y="${y + 16}" text-anchor="middle" font-size="11" font-weight="600" fill="${C.dark}">${fmtPct(val, 1)}</text>` +
          `</g>`;
      });
    });

    el.innerHTML = `<svg viewBox="0 0 ${W} ${H}">${svg}</svg>`;
    bindTips(el);
  }

  // ── Interactive SVG Architecture Diagrams ─────────────────────────────────
  function dagBox(x, y, w, h, title, sub1, sub2, fill, stroke, targetSec, tipHtml) {
    const attrs = (targetSec ? ` data-jump="${targetSec}"` : "") +
      (tipHtml ? ` data-tip="${esc(tipHtml)}"` : "");
    return `<g class="dag-node"${attrs}>` +
      `<rect x="${x}" y="${y}" width="${w}" height="${h}" rx="8" fill="${fill}" stroke="${stroke}" stroke-width="1.6"></rect>` +
      `<text x="${x + w / 2}" y="${y + 21}" text-anchor="middle" font-size="12" font-weight="700" fill="${C.dark}">${esc(title)}</text>` +
      (sub1 ? `<text x="${x + w / 2}" y="${y + 39}" text-anchor="middle" font-size="10.5" fill="${C.muted}">${esc(sub1)}</text>` : "") +
      (sub2 ? `<text x="${x + w / 2}" y="${y + 54}" text-anchor="middle" font-size="10" fill="${C.muted}">${esc(sub2)}</text>` : "") +
      `</g>`;
  }

  function dagArrow(x1, y1, x2, y2, dashed) {
    return `<line x1="${x1}" y1="${y1}" x2="${x2}" y2="${y2}" stroke="#6B7280" stroke-width="1.5"${dashed ? ' stroke-dasharray="4,3"' : ""} marker-end="url(#arrow)"></line>`;
  }

  const ARROW_DEF = `<defs><marker id="arrow" viewBox="0 0 10 10" refX="8.5" refY="5" markerWidth="6" markerHeight="6" orient="auto-start-reverse"><path d="M0,1 L9,5 L0,9 z" fill="#6B7280"></path></marker></defs>`;

  function bindDagJumps(el) {
    $$("[data-jump]", el).forEach((g) => {
      g.addEventListener("click", () => {
        const tgt = document.getElementById(g.getAttribute("data-jump"));
        if (tgt) tgt.scrollIntoView({ behavior: "smooth", block: "start" });
      });
    });
    bindTips(el);
  }

  function renderOverallDiagram() {
    const el = $("#diagram-overall");
    if (!el) return;
    const ov = D.overview || {};
    const sp = D.sponsors || {};
    const su = D.substances || {};
    const cu = D.curation || {};

    const svg = `<svg viewBox="0 0 1060 225">${ARROW_DEF}` +
      // Stage 1
      dagBox(10, 26, 152, 74, "1. Registry Ingest", "EUCTR + CTIS (ctrdata)", ov.n_raw_db_rows ? `${fmtN(ov.n_raw_db_rows)} SQLite rows` : "SQLite DB", "#EFF6FF", "#2563EB", "sec-dedup", "update_data.R refreshes CTIS nightly and EUCTR on demand into data/trials.sqlite") +
      dagArrow(162, 63, 188, 63) +
      // Stage 2
      dagBox(190, 26, 156, 74, "2. Cleanup & Dedup", "EUCTR first-entered", `${fmtN(ov.n_trials)} unique trials`, "#EFF6FF", "#2563EB", "sec-dedup", "Drops UUID/meta/-3RD (logged to euctr_third_country_ids.csv); collapses country records & CTIS amendments; prefers CTIS across 4 passes") +
      dagArrow(346, 63, 372, 63) +
      // Stage 3
      dagBox(374, 26, 162, 74, "3. Core Harmonisation", "Dates · Status · MedDRA", `${fmtN(ov.n_cols)} cache columns`, "#F0F9FF", "#0284C7", "sec-fields", "R/derive.R, R/countries.R, R/meddra.R, R/pip.R + Eurostat demo_pjan populations") +
      dagArrow(536, 48, 566, 48) +
      dagArrow(536, 78, 566, 148) +
      // Stage 4a Sponsors
      dagBox(568, 12, 210, 72, "4a. Sponsor Norm v2", `${fmtN(sp.n_strings)} raw → ${fmtN(sp.n_canon_displayed)} canonicals`, "S_split · B_mint · C_assign · D · E_emit", "#F5F3FF", "#7C3AED", "sec-sponsors", "Brand-level canonical registry built with HPC Qwen 5-run vote or Claude API; zero-regression gate before emit") +
      // Stage 4b Substances
      dagBox(568, 114, 210, 72, "4b. Substance v2 & Vaccines", `${fmtN(su.n_raw_unique)} raw → ${fmtN(su.n_displayed)} EU INNs`, `${fmtPct(su.det_share_pct, 1)} deterministic (ChEMBL/EPAR/vax)`, "#F5F3FF", "#7C3AED", "sec-substances", "Reference-first deterministic ChEMBL + EPAR + vaccine.R rules; LLM only on residue; Human > Registry > Model") +
      dagArrow(778, 48, 822, 82) +
      dagArrow(778, 150, 822, 116) +
      // Stage 5 Curation + Runtime
      dagBox(824, 56, 224, 86, "5. Curation & Runtime App", `${fmtN(ov.n_human_decisions)} human decision(s)`, `trials_cache.rds + live labels → app.R`, "#ECFDF5", "#059669", "sec-curation", `curation_app/ Postgres → export.R → decided_by='human' + data/trial_overrides.csv (${fmtN(cu.n_trials_with_overrides)} trials); Not Authorised hidden by default`) +
      // Curation feedback loop arrow
      `<path d="M936,142 L936,204 L673,204 L673,188" fill="none" stroke="#BF616A" stroke-width="1.5" stroke-dasharray="4,3" marker-end="url(#arrow)"></path>` +
      `<text x="805" y="199" text-anchor="middle" font-size="10.5" font-weight="600" fill="#9B2C2C">curation_app/ → export.R (Human Priority 1 feedback loop)</text>` +
      `</svg>`;
    el.innerHTML = svg;
    bindDagJumps(el);
  }

  function renderSponsorDiagram() {
    const el = $("#diagram-sponsor");
    if (!el) return;
    const sp = D.sponsors || {};
    const svg = `<svg viewBox="0 0 1040 240">${ARROW_DEF}` +
      dagBox(10, 18, 130, 66, "1_export", "trials_cache.rds", `${fmtN(sp.n_trial_rows)} rows`, "#EFF6FF", "#2563EB", null, "Applies S_split.csv joint-sponsor splits and carries register is_commercial flag") +
      dagArrow(140, 51, 162, 51) +
      dagBox(164, 18, 132, 66, "S_split & A_block", "Joint splits + canopy", `${fmtN(sp.n_blocks)} blocks`, "#EFF6FF", "#2563EB", null, "Splits multi-sponsor strings; blocks variants by dual fold + token/n-gram canopy") +
      dagArrow(296, 51, 318, 51) +
      dagBox(320, 18, 148, 66, "B_mint & B2_adj", "Brand canonicals", "HPC 5-run / API", "#F5F3FF", "#7C3AED", null, "Names each cluster once with all variants visible; B2 adjudicates <3/5 votes or ties") +
      dagArrow(468, 51, 490, 51) +
      dagBox(492, 18, 146, 66, "C_assign", "Pick-from-list ≤10", "Index bounds-checked", "#F5F3FF", "#7C3AED", null, "Matches remaining strings against live registry; 0 = abstain → mint") +
      dagArrow(638, 51, 660, 51) +
      dagBox(662, 18, 160, 66, "D_consolidate & D2", "Manual merges + native", `${fmtN(sp.n_canon_merged)} merged away`, "#F5F3FF", "#7C3AED", null, "English translation blocking + manual-review merges + D_native_names restoration") +
      dagArrow(822, 51, 844, 51) +
      dagBox(846, 18, 182, 66, "E_emit + Gate", `${fmtN(sp.n_canon_displayed)} live canonicals`, "accepted→unknown = 0", "#ECFDF5", "#059669", null, "Writes trial_sponsor_labels.csv, sponsor_normalisation_log_v2.csv, E_review_queue.csv; register is_commercial overrides model type") +
      // Bottom band: Nightly/Weekly + Human curation
      dagBox(164, 142, 230, 68, "N_nightly_resolve + hpc_cycle.sh", `Backlog: ${fmtN(sp.n_backlog)} string(s)`, "Nightly queue → Weekly HPC cycle", "#F8FAFC", "#64748B", null, "Unseen strings display raw name nightly and are resolved weekly inside snapshot guards") +
      dagArrow(394, 176, 492, 86, true) +
      dagBox(492, 142, 240, 68, "curation_app/ → export.R", `${fmtN((sp.n_human_v2 || 0) + (sp.n_human_ledger || 0))} human decision(s)`, `Queue: ${fmtN(sp.n_queue_rows)} strings`, "#FEF2F2", "#DC2626", "sec-curation", "Human priority 1: decided_by='human' never overwritten by model passes or merged away") +
      dagArrow(732, 176, 846, 86, true) +
      dagBox(846, 142, 182, 68, "Runtime attach (R/labels.R)", "1 Human · 2 Pipeline · 3 Raw", `${fmtN(sp.n_multi_sponsor_trials)} multi-sponsor trials`, "#ECFDF5", "#059669", null, "Re-attached on every app load; multi-sponsor labels joined with '; '") +
      dagArrow(937, 84, 937, 140) +
      `</svg>`;
    el.innerHTML = svg;
    bindDagJumps(el);
  }

  function renderSubstanceDiagram() {
    const el = $("#diagram-substance");
    if (!el) return;
    const su = D.substances || {};
    const rl = su.rules || {};
    const svg = `<svg viewBox="0 0 1040 240">${ARROW_DEF}` +
      dagBox(10, 18, 130, 66, "1_export", "INN else product", `${fmtN(su.n_raw_pairs)} pairs`, "#EFF6FF", "#2563EB", null, "Splits DIMP_inn_name (fallback DIMP_product_name) on ' / '") +
      dagArrow(140, 51, 162, 51) +
      dagBox(164, 18, 198, 66, "A_resolve (Deterministic)", "ChEMBL + EPAR + EU INN + vax", `${fmtPct(su.det_share_pct, 1)} of accepted`, "#DBEAFE", "#2563EB", null, `Exact ChEMBL/EPAR match, USAN→INN (${fmtN(rl.n_inn_renames)} overrides), placebo, junk filter, manual overrides (${fmtN(rl.n_manual_overrides)}), vaccine.R (${fmtN(rl.n_vaccine_products)} products + ${fmtN(rl.n_vaccine_rules)} rules)`) +
      dagArrow(362, 51, 384, 51) +
      dagBox(386, 18, 134, 66, "B_assign", "Candidate slate", "0=none · -1=reject", "#F5F3FF", "#7C3AED", null, "Pick-from-list over retrieved registry/alias candidates; unanimous vote on HPC") +
      dagArrow(520, 51, 542, 51) +
      dagBox(544, 18, 152, 66, "C_mint & C2_adj", "General + --vaccines", "snap_to_registry()", "#F5F3FF", "#7C3AED", null, "Separate vaccine prompt & family-pure blocks; C2 resolves disputes/synonyms; deterministic snap avoids duplicate entities") +
      dagArrow(696, 51, 718, 51) +
      dagBox(720, 18, 134, 66, "D_consolidate", "Salt rollup + merge", `${fmtN(su.n_salt_rollups)} salt rollups`, "#F5F3FF", "#7C3AED", null, "Deterministic salt rollup + manually reviewed model merges; never merges two ChEMBL/EPAR preferred names") +
      dagArrow(854, 51, 876, 51) +
      dagBox(878, 18, 152, 66, "E_emit + Gate", `${fmtN(su.n_displayed)} EU INNs`, `${fmtN(su.n_label_trials)} trials labelled`, "#ECFDF5", "#059669", null, "Emits trial_substance_labels.csv, substance_normalisation_log_v2.csv, substance_families.csv, E_review_queue.csv behind zero-regression gate") +
      // Bottom band
      dagBox(164, 142, 236, 68, "N_nightly_resolve + hpc_cycle.sh", `Backlog: ${fmtN(su.n_backlog)} string(s)`, "A_resolve free nightly → Weekly HPC", "#F8FAFC", "#64748B", null, "Nightly A_resolve --incremental places ~half of new strings free; residue queued for weekly HPC cycle") +
      dagArrow(400, 176, 453, 86, true) +
      dagBox(460, 142, 240, 68, "curation_app/ + check_priority.R", `${fmtN(su.n_human_v2)} human · Human > Reg > Model`, `Queue: ${fmtN(su.n_queue_rows)} · Rejected: ${fmtN(su.n_rejected_strings)}`, "#FEF2F2", "#DC2626", "sec-curation", "Human pins beat deterministic registry hits; registry hits beat model passes; no raw-string fallback") +
      dagArrow(700, 176, 878, 86, true) +
      dagBox(878, 142, 152, 68, "Runtime App", "substance_label", "+ raw alias search", "#ECFDF5", "#059669", null, "app.R attaches trial_substance_labels.csv and reads substance_normalisation_log_v2.csv for raw-string search") +
      dagArrow(954, 84, 954, 140) +
      `</svg>`;
    el.innerHTML = svg;
    bindDagJumps(el);
  }

  // ── Client-side Searchable, Sortable, Paginated, CSV-Exportable Table ─────
  function downloadBlob(content, filename, mime) {
    const blob = new Blob([content], { type: mime });
    const a = document.createElement("a");
    a.href = URL.createObjectURL(blob);
    a.download = filename;
    document.body.appendChild(a);
    a.click();
    setTimeout(() => { URL.revokeObjectURL(a.href); a.remove(); }, 300);
  }

  function toCsv(rows, cols) {
    const q = (v) => {
      if (v === null || v === undefined) return "";
      const s = String(v);
      return /[",\n\r]/.test(s) ? '"' + s.replace(/"/g, '""') + '"' : s;
    };
    const head = cols.map((c) => q(c.label || c.key)).join(",");
    const body = rows.map((r) => cols.map((c) => q(r[c.key])).join(",")).join("\n");
    return head + "\n" + body;
  }

  function renderTable(el, rows, cols, opts) {
    if (!el) return;
    opts = opts || {};
    rows = arr(rows);
    if (!rows.length) {
      el.innerHTML = `<div class="notice">${esc(opts.empty || "No rows to display.")}</div>`;
      return;
    }

    const state = {
      q: "",
      facetVal: "",
      changedOnly: false,
      sortKey: opts.defaultSort || null,
      sortDir: opts.defaultDir || -1,
      page: 1,
      pageSize: opts.pageSize || 20
    };

    const facetCol = opts.facetCol || null;
    const facetVals = facetCol
      ? Array.from(new Set(rows.map((r) => String(r[facetCol] ?? "")).filter(Boolean))).sort()
      : [];

    const hasChangedCol = opts.changedToggle && rows.some((r) => r.changed !== undefined);

    el.innerHTML =
      `<div class="dt-toolbar">` +
      `<div class="dt-controls">` +
      `<input type="search" class="dt-input" placeholder="${esc(opts.placeholder || "Search table…")}">` +
      (facetCol && facetVals.length
        ? `<select class="dt-select dt-facet"><option value="">All ${esc(opts.facetLabel || facetCol)}</option>` +
          facetVals.map((v) => `<option value="${esc(v)}">${esc(v)}</option>`).join("") +
          `</select>`
        : "") +
      (hasChangedCol
        ? `<label style="font-size:12.5px;display:inline-flex;align-items:center;gap:5px;cursor:pointer;"><input type="checkbox" class="dt-changed"> Changed only</label>`
        : "") +
      `</div>` +
      `<div class="dt-controls">` +
      `<select class="dt-select dt-pagesize"><option value="15">15 / page</option><option value="25">25 / page</option><option value="50">50 / page</option><option value="100">100 / page</option></select>` +
      `<button type="button" class="dt-btn dt-csv">Export CSV</button>` +
      `</div>` +
      `</div>` +
      `<div class="table-scroll"><table class="dt-table"><thead><tr>` +
      cols.map((c) => `<th class="sortable${c.num ? " num" : ""}" data-key="${esc(c.key)}">${esc(c.label || c.key)}</th>`).join("") +
      `</tr></thead><tbody></tbody></table></div>` +
      `<div class="dt-footer"><span class="dt-info"></span><div class="dt-pager">` +
      `<button type="button" class="dt-btn dt-prev">Prev</button>` +
      `<span class="dt-page-lbl"></span>` +
      `<button type="button" class="dt-btn dt-next">Next</button>` +
      `</div></div>`;

    const inputEl = $(".dt-input", el);
    const facetEl = $(".dt-facet", el);
    const chgEl = $(".dt-changed", el);
    const psEl = $(".dt-pagesize", el);
    const tbody = $("tbody", el);
    const infoEl = $(".dt-info", el);
    const pageLbl = $(".dt-page-lbl", el);
    const prevBtn = $(".dt-prev", el);
    const nextBtn = $(".dt-next", el);
    const csvBtn = $(".dt-csv", el);
    psEl.value = String(state.pageSize);
    if (!psEl.value) { psEl.value = "25"; state.pageSize = 25; }

    let filtered = rows;

    function applyFilter() {
      const q = state.q.trim().toLowerCase();
      filtered = rows.filter((r) => {
        if (state.facetVal && String(r[facetCol] ?? "") !== state.facetVal) return false;
        if (state.changedOnly && !(r.changed === true || r.changed === "TRUE" || r.changed === "true")) return false;
        if (!q) return true;
        for (let i = 0; i < cols.length; i++) {
          const val = r[cols[i].key];
          if (val !== null && val !== undefined && String(val).toLowerCase().includes(q)) return true;
        }
        return false;
      });
      if (state.sortKey) {
        const k = state.sortKey, dir = state.sortDir;
        filtered = filtered.slice().sort((a, b) => {
          const av = a[k], bv = b[k];
          if (av === bv) return 0;
          if (av === null || av === undefined || av === "") return 1;
          if (bv === null || bv === undefined || bv === "") return -1;
          const an = Number(av), bn = Number(bv);
          if (!Number.isNaN(an) && !Number.isNaN(bn)) return (an - bn) * dir;
          return String(av).localeCompare(String(bv)) * dir;
        });
      }
      state.page = 1;
      draw();
    }

    function draw() {
      const total = filtered.length;
      const pages = Math.max(1, Math.ceil(total / state.pageSize));
      state.page = Math.min(Math.max(1, state.page), pages);
      const start = (state.page - 1) * state.pageSize;
      const slice = filtered.slice(start, start + state.pageSize);

      tbody.innerHTML = slice.length
        ? slice
            .map(
              (r) =>
                `<tr>` +
                cols
                  .map((c) => {
                    const raw = r[c.key];
                    const html = c.render ? c.render(raw, r) : c.num ? fmtNum(raw, c.digits || 0) : esc(raw === null || raw === undefined ? "—" : raw);
                    return `<td${c.num ? ' class="num"' : ""}>${html}</td>`;
                  })
                  .join("") +
                `</tr>`
            )
            .join("")
        : `<tr><td colspan="${cols.length}" style="text-align:center;color:${C.muted};padding:14px;">No matching rows.</td></tr>`;

      infoEl.textContent = `Showing ${total ? fmtN(start + 1) : 0}–${fmtN(Math.min(total, start + state.pageSize))} of ${fmtN(total)} row(s)` +
        (total !== rows.length ? ` (filtered from ${fmtN(rows.length)})` : "");
      pageLbl.textContent = `Page ${state.page} / ${pages}`;
      prevBtn.disabled = state.page <= 1;
      nextBtn.disabled = state.page >= pages;

      $$("th.sortable", el).forEach((th) => {
        const k = th.getAttribute("data-key");
        const base = cols.find((c) => c.key === k).label || k;
        th.textContent = base + (state.sortKey === k ? (state.sortDir === 1 ? " ▲" : " ▼") : "");
      });
    }

    let timer = null;
    inputEl.addEventListener("input", () => {
      clearTimeout(timer);
      timer = setTimeout(() => { state.q = inputEl.value; applyFilter(); }, 120);
    });
    if (facetEl) facetEl.addEventListener("change", () => { state.facetVal = facetEl.value; applyFilter(); });
    if (chgEl) chgEl.addEventListener("change", () => { state.changedOnly = chgEl.checked; applyFilter(); });
    psEl.addEventListener("change", () => { state.pageSize = Number(psEl.value) || 25; state.page = 1; draw(); });
    prevBtn.addEventListener("click", () => { state.page--; draw(); });
    nextBtn.addEventListener("click", () => { state.page++; draw(); });
    csvBtn.addEventListener("click", () => downloadBlob(toCsv(filtered, cols), (opts.csvName || "audit_table") + ".csv", "text/csv;charset=utf-8"));
    $$("th.sortable", el).forEach((th) => {
      th.addEventListener("click", () => {
        const k = th.getAttribute("data-key");
        if (state.sortKey === k) state.sortDir *= -1;
        else { state.sortKey = k; state.sortDir = -1; }
        applyFilter();
      });
    });

    draw();
  }

  // ── Lazy Base64-Gzip Decoder for Full Logs ────────────────────────────────
  async function decodePackedTable(packed) {
    if (!packed || !packed.b64_gz) return [];
    const binStr = atob(packed.b64_gz);
    const bytes = new Uint8Array(binStr.length);
    for (let i = 0; i < binStr.length; i++) bytes[i] = binStr.charCodeAt(i);
    if (typeof DecompressionStream === "undefined") {
      throw new Error("Browser does not support DecompressionStream('gzip'). Use a modern Chrome, Firefox, Edge, or Safari.");
    }
    const ds = new DecompressionStream("gzip");
    const stream = new Blob([bytes]).stream().pipeThrough(ds);
    const text = await new Response(stream).text();
    const obj = JSON.parse(text);
    const cols = obj.cols || [];
    const data = obj.data || {};
    const n = obj.n_rows || 0;
    const rows = new Array(n);
    for (let i = 0; i < n; i++) {
      const r = {};
      for (let c = 0; c < cols.length; c++) {
        const k = cols[c];
        const colArr = data[k];
        r[k] = Array.isArray(colArr) ? colArr[i] : colArr;
      }
      rows[i] = r;
    }
    return rows;
  }

  const lazyLoaders = {};

  function mountLazyExplorer(slotId, packed, cols, opts) {
    const el = document.getElementById(slotId);
    if (!el) return;
    if (!packed || !packed.b64_gz) {
      el.innerHTML = `<div class="notice">Full mapping log not embedded in this build (built with <code>--compact</code> or log file absent).</div>`;
      return;
    }
    const kb = (packed.gz_bytes / 1024).toFixed(0);
    el.innerHTML =
      `<div class="lazy-banner">` +
      `<span><strong>${fmtN(packed.n_rows)} rows</strong> embedded offline (${kb} KB gzipped). Decoded lazily in your browser so initial page load stays instant.</span>` +
      `<button type="button" class="dt-btn primary lazy-go">Load &amp; Search All ${fmtN(packed.n_rows)} Rows</button>` +
      `</div>`;

    let loaded = false;
    async function load() {
      if (loaded) return;
      loaded = true;
      const btn = $(".lazy-go", el);
      if (btn) { btn.disabled = true; btn.textContent = "Decompressing…"; }
      try {
        const rows = await decodePackedTable(packed);
        renderTable(el, rows, cols, opts);
      } catch (err) {
        loaded = false;
        el.innerHTML = `<div class="notice fail">Could not decode embedded log: ${esc(err.message)}</div>`;
      }
    }
    $(".lazy-go", el).addEventListener("click", load);
    if (opts.explorerId) lazyLoaders[opts.explorerId] = load;
  }

  // ── Tabs Helper ───────────────────────────────────────────────────────────
  function wireTabs(barId) {
    const bar = document.getElementById(barId);
    if (!bar) return;
    const btns = $$(".tab-btn", bar);
    btns.forEach((b) => {
      b.addEventListener("click", () => {
        btns.forEach((x) => x.classList.remove("active"));
        b.classList.add("active");
        const target = b.getAttribute("data-tab");
        btns.forEach((x) => {
          const panel = document.getElementById(x.getAttribute("data-tab"));
          if (panel) panel.classList.toggle("active", x.getAttribute("data-tab") === target);
        });
      });
    });
  }

  // ── Render Sections ───────────────────────────────────────────────────────
  function renderHeaderAndProvenance() {
    const m = D.meta || {};
    const p = m.paths || {};
    const qcs = arr(D.quality_checks);
    const nPass = qcs.filter((q) => q.status === "pass").length;
    const nWarn = qcs.filter((q) => q.status === "warn").length;
    const nFail = qcs.filter((q) => q.status === "fail").length;

    $("#top-subtitle").textContent =
      `EU Paediatric Clinical Trials · ${m.data_processing_version || "unknown version"}` +
      (m.git_commit ? ` · git ${m.git_commit}` : "");

    $("#health-pills").innerHTML =
      `<span class="health-pill pass">${nPass} pass</span>` +
      `<span class="health-pill warn">${nWarn} warn</span>` +
      `<span class="health-pill fail">${nFail} fail</span>`;

    const sents = Object.entries(m.sentinels || {}).filter(([, v]) => v);
    $("#provenance-bar").innerHTML =
      `<span class="prov-item"><strong>Generated:</strong> ${esc(m.generated_local || m.generated_utc)}</span>` +
      `<span class="prov-item"><strong>Cache:</strong> <code>${esc(p.cache_path)}</code> (${fmtNum(p.cache_size_mb, 1)} MB, mtime ${esc(p.cache_mtime_utc || "—")})</span>` +
      `<span class="prov-item"><strong>SQLite:</strong> ${p.db_available ? `available (${esc(p.db_mtime_utc || "—")})` : "unavailable (cache-only mode)"}</span>` +
      `<span class="prov-item"><strong>Sponsor v2 dir:</strong> <code>${esc(p.sponsor_v2_dir)}</code> <span class="tag ${p.sponsor_v2_is_live ? "green" : "gray"}">${p.sponsor_v2_is_live ? "live env" : "config/"}</span></span>` +
      `<span class="prov-item"><strong>Substance v2 dir:</strong> <code>${esc(p.substance_v2_dir)}</code> <span class="tag ${p.substance_v2_is_live ? "green" : "gray"}">${p.substance_v2_is_live ? "live env" : "config/"}</span></span>` +
      (sents.length ? `<span class="tag fail">Active sentinel: ${esc(sents.map(([k]) => k).join(", "))}</span>` : `<span class="tag pass">No failure sentinels</span>`);

    $("#sidebar-meta").innerHTML =
      `Build: ${esc(m.generated_utc)}<br>` +
      `Collector: ${fmtNum(m.collect_seconds, 1)}s (cache ${fmtNum(m.cache_load_seconds, 2)}s)<br>` +
      `Schema v${esc(m.report_schema_version || "2.0")}`;

    const pl = D.packed_logs || {};
    const badgeMap = [
      ["nb-sponsor", pl.sponsor],
      ["nb-substance", pl.substance],
      ["nb-country", pl.country],
      ["nb-meddra", pl.meddra],
      ["nb-organ", pl.organ]
    ];
    badgeMap.forEach(([id, obj]) => {
      const el = document.getElementById(id);
      if (el) el.textContent = obj ? fmtN(obj.n_rows) : "—";
    });

    $("#report-footer").innerHTML =
      `<span>Generated by <code>preprocessing_report/build.R</code> (self-contained HTML, zero external CDN dependencies)</span>` +
      `<span>${esc(m.generated_local || m.generated_utc)} · ${esc(m.data_processing_version || "")}</span>`;
  }

  function renderOverview() {
    const ov = D.overview || {};
    renderKpis($("#overview-kpis"), [
      { value: fmtN(ov.n_trials), label: "Unique trials in cache", sub: `${fmtN(ov.n_cols)} columns`, color: C.blue },
      { value: fmtN(ov.n_euctr), label: "Source EUCTR records", sub: `${fmtN(ov.n_analysis_euctr)} EUCTR-era analysed`, color: C.frost },
      { value: fmtN(ov.n_ctis), label: "Source CTIS records", sub: `${fmtN(ov.n_migrated)} migrated from EUCTR`, color: C.teal },
      { value: fmtN(ov.n_paediatric_any), label: "Paediatric-eligible trials", sub: "Paediatric + Paediatric & Adult", color: C.green },
      { value: fmtN(ov.n_not_authorised), label: "Not Authorised (hidden by default)", sub: "Included on toggle in app", color: C.orange },
      { value: fmtN(ov.n_human_decisions), label: "Human curation decisions", sub: "Registries + per-trial overrides", color: C.purple }
    ]);

    renderOverallDiagram();

    svgStackedBarV(
      $("#chart-register-mix"),
      ["Source register", "Analysis register"],
      ["EUCTR", "CTIS"],
      REG_COLORS,
      (x, s) => {
        if (x === "Source register") return s === "EUCTR" ? ov.n_euctr : ov.n_ctis;
        return s === "EUCTR" ? ov.n_analysis_euctr : ov.n_analysis_ctis;
      },
      { width: 520, height: 220, mode: "grouped" }
    );
  }

  function renderLineageAndTraces() {
    const fl = arr(D.field_lineage);
    renderTable(
      $("#table-field-lineage"),
      fl,
      [
        { key: "label", label: "Dashboard Field", render: (v) => `<strong>${esc(v)}</strong>` },
        { key: "norm_col", label: "Output Column", render: (v) => `<code>${esc(v)}</code>` },
        { key: "raw_cols", label: "Raw Registry Source(s)", render: (v) => `<span style="font-size:11.8px;color:${C.muted}">${esc(v)}</span>` },
        { key: "pipeline", label: "Transformation Rule" },
        {
          key: "route",
          label: "Curation Route",
          render: (v) => {
            const cls = v === "sponsor_registry" || v === "substance_registry" ? "purple" : v === "trial_override" ? "blue" : "gray";
            return `<span class="tag ${cls}">${esc(v)}</span>`;
          }
        },
        { key: "pct_euctr", label: "EUCTR %", num: true, digits: 1, render: (v) => fmtPct(v, 1) },
        { key: "pct_ctis", label: "CTIS %", num: true, digits: 1, render: (v) => fmtPct(v, 1) }
      ],
      { pageSize: 25, facetCol: "route", facetLabel: "curation route", placeholder: "Search fields, columns, or rules…", csvName: "field_lineage_matrix" }
    );

    const traces = arr(D.trial_traces);
    const bar = $("#trace-tabs");
    const body = $("#trace-body");
    if (!traces.length) {
      body.innerHTML = `<div class="notice">No worked trial traces available.</div>`;
      return;
    }

    function showTrace(idx) {
      const t = traces[idx];
      $$(".tab-btn", bar).forEach((b, i) => b.classList.toggle("active", i === idx));
      const ex = t.extra || {};
      const changeCls = (c) => (c === "changed" ? "blue" : c === "derived" ? "purple" : c === "unchanged" ? "green" : c === "dropped" ? "red" : "gray");

      body.innerHTML =
        `<div class="trace-meta">` +
        `<div class="trace-chips">` +
        `<span class="tag blue">${esc(t.register)} record</span>` +
        `<span class="tag teal">Analysed as ${esc(t.analysis_register)} (${esc(t.analysis_year || "—")})</span>` +
        `<code>${esc(t.id)}</code>` +
        (t.url ? `<a href="${esc(t.url)}" target="_blank" rel="noopener">Open in official registry ↗</a>` : "") +
        `</div>` +
        `<div class="trace-title">${esc(t.title)}</div>` +
        `<div style="color:${C.muted};margin-bottom:6px;">${esc(t.story)}</div>` +
        `<div class="trace-chips">` +
        (ex.first_registration_source ? `<span class="tag gray">Year source: ${esc(ex.first_registration_source)}</span>` : "") +
        (ex.transition_eudract_number ? `<span class="tag purple">Transition EudraCT: ${esc(ex.transition_eudract_number)}</span>` : "") +
        (ex.sponsor_label_source ? `<span class="tag gray">Sponsor source: ${esc(ex.sponsor_label_source)}</span>` : "") +
        (ex.has_non_eea_sites ? `<span class="tag gray">Non-EEA sites: ${esc(ex.has_non_eea_sites)}</span>` : "") +
        (ex.override_fields ? `<span class="tag orange">Overrides: ${esc(ex.override_fields)}</span>` : "") +
        `</div></div>` +
        `<div class="table-scroll"><table class="static-table"><thead><tr><th>Field</th><th>Raw Registry Value</th><th>Status</th><th>Final Dashboard Value</th><th>Pipeline Rule</th></tr></thead><tbody>` +
        arr(t.fields)
          .map(
            (f) =>
              `<tr><td><strong>${esc(f.label)}</strong></td>` +
              `<td style="color:${C.muted}">${esc(f.raw)}</td>` +
              `<td><span class="tag ${changeCls(f.change)}">${esc(f.change)}</span></td>` +
              `<td><strong>${esc(f.norm)}</strong></td>` +
              `<td style="font-size:11.8px;color:${C.muted}">${esc(f.pipeline)}</td></tr>`
          )
          .join("") +
        `</tbody></table></div>`;
    }

    bar.innerHTML = traces.map((t, i) => `<button type="button" class="tab-btn${i === 0 ? " active" : ""}">${esc(t.badge)}</button>`).join("");
    $$(".tab-btn", bar).forEach((b, i) => b.addEventListener("click", () => showTrace(i)));
    showTrace(0);
  }

  function renderDedup() {
    const dd = D.dedup || {};
    const ov = D.overview || {};
    renderKpis($("#dedup-kpis"), [
      { value: fmtN(dd.n_raw), label: "Raw SQLite rows", sub: `${fmtN(dd.n_euctr_raw)} EUCTR · ${fmtN(dd.n_ctis_raw)} CTIS`, color: C.blue },
      { value: fmtN(dd.n_euctr_base), label: "Unique EUCTR base trials", sub: "Collapsed across country records", color: C.frost },
      { value: fmtN(dd.n_ctis_base), label: "Unique CTIS base trials", sub: `${fmtN(dd.n_ctis_amended)} with >1 amendment`, color: C.teal },
      { value: fmtN(ov.n_trials), label: "Final deduplicated cache", sub: `${fmtN(ov.n_migrated)} migrated CTIS → EUCTR-era`, color: C.green },
      { value: fmtN(dd.n_third_country_ledger), label: "Logged -3RD trial IDs", sub: "euctr_third_country_ids.csv", color: C.purple }
    ]);

    const srcNote = dd.source === "build_stats"
      ? "Exact per-pass counters from data/pipeline_build_stats.json"
      : dd.source === "sqlite_reconstructed"
        ? "Reconstructed from read-only SQLite IDs + trials_cache.rds (exact per-pass counters populate on next cache rebuild)"
        : "SQLite unavailable; cache-only summary";
    $("#dedup-source-note").textContent = srcNote;

    if (!dd.db_available && dd.source !== "build_stats") {
      $("#dedup-notice").innerHTML = `<div class="notice warn"><strong>SQLite database unavailable:</strong> Raw DB row counts and transitioned-record reconciliation require <code>data/trials.sqlite</code>. Cache-level audits below remain complete.</div>`;
    }

    svgWaterfall($("#chart-dedup-wf"), dd.waterfall);
    renderTable(
      $("#table-dedup-stages"),
      dd.waterfall,
      [
        { key: "step", label: "Stage", render: (v) => `<strong>${esc(v)}</strong>` },
        { key: "removed", label: "Rows Removed", num: true },
        { key: "remaining", label: "Rows Remaining", num: true },
        { key: "logic", label: "Rule / Breakdown" }
      ],
      { pageSize: 15, placeholder: "Filter stages…", csvName: "dedup_waterfall" }
    );

    const eDist = arr(dd.euctr_dist).filter((r) => r.country_rows <= 30);
    svgStackedBarV(
      $("#chart-euctr-dist"),
      eDist.map((r) => String(r.country_rows)),
      ["Trials"],
      { Trials: C.blue },
      (x) => { const f = eDist.find((r) => String(r.country_rows) === x); return f ? f.trials : 0; },
      { width: 540, height: 220 }
    );
    renderTable(
      $("#table-euctr-top"),
      dd.euctr_top,
      [
        { key: "base", label: "Base EudraCT ID", render: (v) => `<code>${esc(v)}</code>` },
        { key: "n_countries", label: "Country Rows", num: true },
        { key: "variants", label: "Country Suffixes in DB" }
      ],
      { pageSize: 15, csvName: "euctr_top_country_variants" }
    );

    const cDist = arr(dd.ctis_dist);
    svgStackedBarV(
      $("#chart-ctis-dist"),
      cDist.map((r) => String(r.versions)),
      ["Trials"],
      { Trials: C.teal },
      (x) => { const f = cDist.find((r) => String(r.versions) === x); return f ? f.trials : 0; },
      { width: 540, height: 220 }
    );
    renderTable(
      $("#table-ctis-top"),
      dd.ctis_top,
      [
        { key: "base", label: "Base CTIS ID", render: (v) => `<code>${esc(v)}</code>` },
        { key: "n_versions", label: "Versions", num: true },
        { key: "latest_id", label: "Latest Kept ID", render: (v) => `<code>${esc(v)}</code>` },
        { key: "all_vers", label: "Version Chain" }
      ],
      { pageSize: 15, csvName: "ctis_multi_version_trials" }
    );

    const ts = arr(dd.trans_summary);
    $("#dedup-trans-summary").innerHTML = ts.length
      ? `<div class="milestone-strip">` +
        ts.map((r) => `<span class="milestone"><strong>${esc(r.match_method)}:</strong> ${fmtN(r.n)}</span>`).join("") +
        `<span class="milestone"><strong>Strict residual dupes:</strong> ${fmtN(dd.n_strict_resid)}</span>` +
        `<span class="milestone"><strong>Title-only overlaps (info):</strong> ${fmtN(dd.n_title_overlap)}</span>` +
        `</div>`
      : `<div class="notice">No transitioned EUCTR records analysed (SQLite unavailable or none present).</div>`;

    renderTable(
      $("#table-trans-unmatched"),
      dd.trans_unmatched,
      [
        { key: "euctr_base", label: "EUCTR Base ID", render: (v) => `<code>${esc(v)}</code>` },
        { key: "euctr_status", label: "EUCTR Status" },
        { key: "match_method", label: "Result" }
      ],
      { pageSize: 15, empty: "All transitioned EUCTR records matched a CTIS trial.", csvName: "unmatched_transitioned_euctr" }
    );
  }

  function renderCoreFields() {
    wireTabs("fields-tabs");
    const f = D.fields || {};

    // 4.1 Dates
    const dt = f.dates || {};
    renderKpis($("#dates-kpis"), [
      { value: fmtN(dt.n_submission), label: "Parsed submission dates", color: C.blue },
      { value: fmtN(dt.n_decision), label: "Decision dates present", color: C.green },
      { value: fmtN(dt.median_days_to_dec) + " d", label: "Median days to decision", color: C.purple },
      { value: fmtN(dt.n_completed_no_dec), label: "Completed without decision date", color: C.orange },
      { value: fmtN(dt.n_duration_valid), label: "Valid trial durations (0–10y)", sub: `Median ${fmtN(dt.median_duration_days)} days`, color: C.teal }
    ]);

    const yrRows = arr(dt.year_by_an_reg);
    const years = Array.from(new Set(yrRows.map((r) => String(r.year)))).sort();
    svgStackedBarV(
      $("#chart-year"),
      years,
      ["EUCTR", "CTIS"],
      REG_COLORS,
      (y, reg) => { const r = yrRows.find((x) => String(x.year) === y && x.analysis_register === reg); return r ? r.n : 0; },
      { width: 920, height: 260, rotateX: true }
    );

    const dBins = arr(dt.days_bins);
    const dOrder = ["0-7d", "8-14d", "15-30d", "31-60d", "61-90d", "91-120d", "121-180d", "181-270d", "271-365d", "1-1.5y", "1.5-2y", "2-3y", "3-5y", "5-10y"];
    svgStackedBarV(
      $("#chart-days-dec"),
      dOrder,
      ["EUCTR", "CTIS"],
      REG_COLORS,
      (b, reg) => { const r = dBins.find((x) => x.bin === b && x.register === reg); return r ? r.n : 0; },
      { width: 540, height: 245, rotateX: true }
    );

    const durBins = arr(dt.dur_bins);
    const durOrder = ["<3m", "3-6m", "6-12m", "1-2y", "2-3y", "3-5y", "5-7y", "7-10y"];
    svgStackedBarV(
      $("#chart-duration"),
      durOrder,
      ["EUCTR", "CTIS"],
      REG_COLORS,
      (b, reg) => { const r = durBins.find((x) => x.bin === b && x.register === reg); return r ? r.n : 0; },
      { width: 540, height: 245 }
    );

    renderTable(
      $("#table-year-source"),
      dt.year_source,
      [
        { key: "register", label: "Source Register" },
        { key: "source", label: "first_registration_source" },
        { key: "n", label: "Trials", num: true }
      ],
      { pageSize: 15, csvName: "year_provenance" }
    );

    // 4.2 Status
    const st = f.status || {};
    const stRows = arr(st.by_register);
    const stOrder = ["Ongoing", "Completed", "Withdrawn", "Not Authorised", "Administrative", "Unknown"];
    svgStackedBarV(
      $("#chart-status"),
      ["EUCTR", "CTIS"],
      stOrder,
      STATUS_COLORS,
      (reg, s) => { const r = stRows.find((x) => x.register === reg && x.status === s); return r ? r.n : 0; },
      { width: 480, height: 260, showTotals: true }
    );
    renderTable(
      $("#table-status-cat"),
      st.log_category,
      [
        { key: "register", label: "Register" },
        { key: "raw", label: "Raw Value" },
        { key: "normalised", label: "Derived Category", render: (v) => `<span class="tag gray">${esc(v)}</span>` },
        { key: "n_trials", label: "Trials", num: true }
      ],
      { pageSize: 15, facetCol: "register", csvName: "status_category_log" }
    );
    renderTable(
      $("#table-status-disp"),
      st.log_display,
      [
        { key: "register", label: "Register" },
        { key: "raw", label: "Raw Value" },
        { key: "normalised", label: "Display Wording" },
        { key: "n_trials", label: "Trials", num: true }
      ],
      { pageSize: 15, facetCol: "register", csvName: "status_display_log" }
    );

    // 4.3 Age & Phase
    const ap = f.age_phase || {};
    const ageRows = arr(ap.age_by_reg);
    svgStackedBarV(
      $("#chart-age"),
      ["EUCTR", "CTIS"],
      ["Paediatric", "Paediatric & Adult", "Adult", "Unknown"],
      AGE_COLORS,
      (reg, a) => { const r = ageRows.find((x) => x.register === reg && x.age_group === a); return r ? r.n : 0; },
      { width: 460, height: 240, showTotals: true }
    );
    renderTable(
      $("#table-age"),
      ap.age_summary,
      [
        { key: "age_group", label: "Age Group" },
        { key: "n", label: "Trials", num: true },
        { key: "pct", label: "% of Cache", num: true, digits: 1, render: (v) => fmtPct(v, 1) }
      ],
      { pageSize: 15, csvName: "age_group_summary" }
    );

    const phRows = arr(ap.phase_by_reg);
    const phases = Array.from(new Set(phRows.map((r) => r.phase))).slice(0, 12);
    svgStackedBarH(
      $("#chart-phase"),
      phases,
      ["EUCTR", "CTIS"],
      REG_COLORS,
      (ph, reg) => { const r = phRows.find((x) => x.phase === ph && x.register === reg); return r ? r.n : 0; },
      { width: 540, leftW: 165 }
    );
    renderTable(
      $("#table-phase-log"),
      ap.phase_log,
      [
        { key: "register", label: "Register" },
        { key: "raw", label: "Raw Phase String" },
        { key: "normalised", label: "Normalised Phase" },
        { key: "n_trials", label: "Trials", num: true }
      ],
      { pageSize: 15, facetCol: "register", csvName: "phase_normalisation_log" }
    );

    // 4.4 Geography
    const geo = f.geography || {};
    const crm = geo.ctis_refused_ms || {};
    renderKpis($("#geo-kpis"), [
      { value: fmtN(geo.n_entries), label: "Country entries logged", color: C.blue },
      { value: fmtN(geo.n_raw_unique), label: "Unique raw country strings", color: C.frost },
      { value: fmtN(geo.n_norm_unique), label: "Unique normalised countries", color: C.green },
      { value: fmtN(geo.n_changed), label: "Entries modified by cleanup", color: C.orange },
      { value: fmtN(crm.total_excluded), label: "CTIS refused/expired/cancelled MS", sub: `9:${fmtN(crm.excluded_9_expired)} · 11:${fmtN(crm.excluded_11_not_auth)} · 12:${fmtN(crm.excluded_12_cancelled)}`, color: C.red }
    ]);
    svgBarH($("#chart-countries"), geo.top_countries, { labelKey: "country", valKey: "n", valLabel: "Trials", leftW: 150, width: 540, rowH: 21 });

    const neRows = arr(geo.non_eea_by_reg);
    svgStackedBarV(
      $("#chart-noneea"),
      ["EUCTR", "CTIS"],
      ["Yes", "No", "Unknown"],
      FLAG_COLORS,
      (reg, v) => { const r = neRows.find((x) => x.register === reg && x.val === v); return r ? r.n : 0; },
      { width: 460, height: 220, showTotals: true }
    );

    const pop = geo.population;
    $("#geo-meta-box").innerHTML = pop
      ? `<div class="notice"><strong>Eurostat population denominators (<code>config/population_by_year.csv</code>):</strong> ${fmtN(pop.n_rows)} country-year rows across <strong>${fmtN(pop.n_countries)}</strong> countries (${pop.min_year}–${pop.max_year}). Trials outside this range clamp to the nearest available year; non-EU countries fall back to static UN-based estimates.</div>`
      : "";

    mountLazyExplorer(
      "slot-explorer-country",
      (D.packed_logs || {}).country,
      [
        { key: "register", label: "Register" },
        { key: "raw", label: "Raw Country String" },
        { key: "normalised", label: "Normalised Country" },
        { key: "n_trials", label: "Trials", num: true },
        { key: "changed", label: "Changed", render: (v) => `<span class="tag ${v ? "orange" : "gray"}">${v ? "Yes" : "No"}</span>` }
      ],
      { explorerId: "explorer-country", pageSize: 25, facetCol: "register", changedToggle: true, placeholder: "Search raw or normalised countries…", csvName: "country_normalisation_log" }
    );

    // 4.5 MedDRA
    const md = f.meddra || {};
    renderKpis($("#meddra-kpis"), [
      { value: fmtN(md.organ_entries), label: "Organ-class entries", sub: `${fmtN(md.organ_raw_unique)} raw → ${fmtN(md.organ_norm_unique)} SOCs`, color: C.blue },
      { value: fmtN(md.soc_lookup_size), label: "CTIS EMA SOC lookup entries", sub: "R/meddra.R::ctis_soc_lookup", color: C.teal },
      { value: fmtN(md.term_entries), label: "MedDRA term entries", sub: `${fmtN(md.term_raw_unique)} raw → ${fmtN(md.term_norm_unique)} terms`, color: C.green },
      { value: fmtN(md.term_changed), label: "Term entries standardised", sub: "US→UK, qualifiers, case", color: C.orange }
    ]);
    svgBarH($("#chart-organ"), md.top_organ, { labelKey: "organ", valKey: "n", valLabel: "Trials", leftW: 250, width: 560, rowH: 22 });
    svgBarH($("#chart-meddra"), md.top_meddra, { labelKey: "term", valKey: "n", valLabel: "Trials", leftW: 210, width: 540, rowH: 22 });

    mountLazyExplorer(
      "slot-explorer-organ",
      (D.packed_logs || {}).organ,
      [
        { key: "register", label: "Register" },
        { key: "raw", label: "Raw Organ Class / Code" },
        { key: "normalised", label: "Resolved SOC" },
        { key: "n_trials", label: "Trials", num: true },
        { key: "changed", label: "Changed", render: (v) => `<span class="tag ${v ? "orange" : "gray"}">${v ? "Yes" : "No"}</span>` }
      ],
      { explorerId: "explorer-organ", pageSize: 25, facetCol: "register", changedToggle: true, placeholder: "Search raw codes or SOC names…", csvName: "organ_class_normalisation_log" }
    );

    mountLazyExplorer(
      "slot-explorer-meddra",
      (D.packed_logs || {}).meddra,
      [
        { key: "register", label: "Register" },
        { key: "raw", label: "Raw MedDRA Term" },
        { key: "normalised", label: "Normalised Term" },
        { key: "n_trials", label: "Trials", num: true },
        { key: "changed", label: "Changed", render: (v) => `<span class="tag ${v ? "orange" : "gray"}">${v ? "Yes" : "No"}</span>` }
      ],
      { explorerId: "explorer-meddra", pageSize: 25, facetCol: "register", changedToggle: true, placeholder: "Search raw or normalised MedDRA terms…", csvName: "meddra_term_normalisation_log" }
    );

    // 4.6 Flags & Participants
    const fl = f.flags || {};
    const fDist = arr(fl.flags_dist);
    const fCats = ["has_PIP (EUCTR)", "has_PIP (CTIS)", "is_orphan (EUCTR)", "is_orphan (CTIS)", "has_results (EUCTR)", "has_results (CTIS)"];
    svgStackedBarH(
      $("#chart-flags"),
      fCats,
      ["Yes", "TRUE", "No", "FALSE", "Unknown"],
      FLAG_COLORS,
      (cat, val) => {
        const m = cat.match(/^(.+?) \((EUCTR|CTIS)\)$/);
        if (!m) return 0;
        const r = fDist.find((x) => x.flag === m[1] && x.register === m[2] && x.value === val);
        return r ? r.pct : 0;
      },
      { width: 540, leftW: 165, isPct: true, rowH: 28 }
    );

    renderTable(
      $("#table-participants"),
      fl.participants,
      [
        { key: "register", label: "Register" },
        { key: "n_known_worldwide", label: "Worldwide Known", num: true },
        { key: "median_worldwide", label: "Median WW", num: true },
        { key: "iqr_worldwide", label: "IQR WW" },
        { key: "n_known_eea", label: "EEA Known", num: true },
        { key: "median_eea", label: "Median EEA", num: true }
      ],
      { pageSize: 15, csvName: "participants_summary" }
    );

    const pip = fl.pip || {};
    $("#pip-summary-box").innerHTML =
      `<div class="notice"><strong>PIP enrichment:</strong> <code>${fmtN(pip.placeholder_count)}</code> CTIS trial(s) carried placeholder <code>EMEA-000000-PIP00-00</code> (mapped to <code>No</code>). ` +
      `<code>config/pip_decisions.csv</code> holds <strong>${fmtN(pip.ema_decisions_rows)}</strong> EMA decisions (${fmtN(pip.ema_full_waivers)} full waivers, ${fmtN(pip.ema_deferrals)} deferrals); ` +
      `<strong>${fmtN(pip.trials_with_pip_substances)}</strong> trials carry indexed <code>pip_active_substances</code>.</div>`;

    const spk = arr(fl.spike_2021);
    if (spk.length) {
      const yrs = Object.keys(spk[0]).filter((k) => k !== "category").sort();
      renderTable(
        $("#table-spike-2021"),
        spk,
        [{ key: "category", label: "EudraCT-Era Cohort" }].concat(yrs.map((y) => ({ key: y, label: y, num: true }))),
        { pageSize: 15, csvName: "eudract_2021_spike_breakdown" }
      );
    }
  }

  function renderSponsors() {
    const sp = D.sponsors || {};
    const totalHuman = (sp.n_human_v2 || 0) + (sp.n_human_ledger || 0);
    renderKpis($("#sponsor-kpis"), [
      { value: fmtN(sp.n_strings), label: "Distinct raw sponsor strings", sub: `${fmtN(sp.n_trial_rows)} trial rows`, color: C.blue },
      { value: fmtN(sp.n_canon_displayed), label: "Canonical sponsors displayed", sub: `${fmtNum(sp.collapse_ratio, 1)}x reduction (${fmtN(sp.n_canon_merged)} merged)`, color: C.green },
      { value: fmtN(sp.n_multi_sponsor_trials), label: "Multi-sponsor split trials", sub: `${fmtN(sp.n_splits_rules)} split rule(s)`, color: C.teal },
      { value: fmtN(totalHuman), label: "Human-curated sponsors", sub: `${fmtN(sp.n_human_v2)} v2 · ${fmtN(sp.n_human_ledger)} legacy`, color: C.purple },
      { value: fmtN(sp.n_queue_rows), label: "Awaiting human review", sub: `${fmtN(sp.n_queue_trials)} trial rows`, color: C.orange },
      { value: fmtN(sp.n_unassigned), label: "Unassigned raw strings", sub: `${fmtN(sp.n_backlog)} queued in N_backlog`, color: sp.n_unassigned > 0 ? C.red : C.green }
    ]);

    renderSponsorDiagram();

    const lsrc = arr(sp.label_source_dist);
    $("#sponsor-precedence-note").innerHTML =
      `<div class="milestone-strip">` +
      `<span class="milestone"><strong>Display precedence:</strong> 1. Human curation → 2. Pipeline canonical → 3. Raw string</span>` +
      lsrc.map((r) => `<span class="milestone"><strong>${esc(r.source)}:</strong> ${fmtN(r.n)} trials</span>`).join("") +
      `</div>`;

    svgBarH($("#chart-spon-top"), sp.top_sponsors, {
      labelKey: "sponsor_clean", valKey: "n_trials", valLabel: "Trial rows",
      leftW: 215, width: 560, rowH: 22,
      extraTip: (r) => `<br>Raw variants merged: ${fmtN(r.n_variants)}`
    });

    svgLorenz($("#chart-spon-lorenz"), sp.lorenz, sp.milestones);
    $("#spon-milestones").innerHTML =
      arr(sp.milestones).map((m) => `<span class="milestone"><strong>Top ${fmtN(m.rank)}:</strong> ${fmtPct(m.cum_pct, 1)}</span>`).join("") +
      `<span class="milestone"><strong>Single-trial canonicals:</strong> ${fmtN(sp.n_single_trial_canon)} / ${fmtN(sp.n_canon_displayed)}</span>`;

    svgBarH($("#chart-spon-type"), sp.type_dist, { labelKey: "sponsor_type", valKey: "n_trials", valLabel: "Trial rows", color: C.teal, leftW: 155, width: 520, rowH: 25 });

    const cBands = arr(sp.conf_bands);
    const bandOrder = ["<= 0.50", "0.50–0.70", "0.70–0.75", "0.75–0.90", "> 0.90", "Missing"].filter((b) => cBands.some((r) => r.band === b));
    const bandCols = { "<= 0.50": C.red, "0.50–0.70": C.orange, "0.70–0.75": C.yellow, "0.75–0.90": C.frost, "> 0.90": C.green, Missing: C.gray };
    svgStackedBarV(
      $("#chart-spon-conf"),
      bandOrder,
      ["Trials"],
      { Trials: C.blue },
      (b) => { const r = cBands.find((x) => x.band === b); return r ? r.n_trials : 0; },
      { width: 520, height: 220, showTotals: true }
    );
    // Tint bars by band colour
    $$("#chart-spon-conf rect").forEach((rect, i) => {
      if (bandOrder[i] && bandCols[bandOrder[i]]) rect.setAttribute("fill", bandCols[bandOrder[i]]);
    });

    // Provenance card
    const prov = sp.provenance;
    if (prov) {
      $("#spon-prov-wrap").innerHTML =
        `<div class="milestone-strip" style="margin-bottom:10px;">` +
        arr(prov.by_decided_by).map((r) => `<span class="milestone"><strong>decided_by=${esc(r.decided_by)}:</strong> ${fmtN(r.n)}</span>`).join("") +
        `</div><div class="milestone-strip" style="margin-bottom:10px;">` +
        arr(prov.by_channel).map((r) => `<span class="milestone"><strong>channel=${esc(r.channel)}:</strong> ${fmtN(r.n)}</span>`).join("") +
        `</div><div class="milestone-strip">` +
        arr(prov.by_model).map((r) => `<span class="milestone"><strong>model=${esc(r.model_id)}:</strong> ${fmtN(r.n)}</span>`).join("") +
        `</div>` +
        (arr(prov.hpc_votes).length
          ? `<div style="margin-top:10px;font-size:12px;color:${C.muted};"><strong>HPC 5-run vote distribution:</strong> ` +
            prov.hpc_votes.map((r) => `<code>[${esc(r.vote)}]</code> ${fmtN(r.n)}`).join(" · ") + `</div>`
          : "");
    } else {
      $("#spon-prov-wrap").innerHTML = `<div class="notice">No <code>assignments.csv</code> found in <code>SPONSOR_V2_DIR</code>.</div>`;
    }

    // Ops & spend card
    const opsEl = $("#spon-ops-wrap");
    let opsHtml = "";
    if (sp.spend) {
      opsHtml += `<div class="notice"><strong>Logged API spend:</strong> $${fmtNum(sp.spend.total_usd, 2)} across ${fmtN(sp.spend.total_requests)} requests (cap $60).</div>`;
    }
    if (arr(sp.nightly_runs).length) {
      opsHtml += `<div class="table-scroll"><table class="static-table"><thead><tr><th>Run (UTC)</th><th>New</th><th>Status</th><th>Message</th></tr></thead><tbody>` +
        sp.nightly_runs.slice().reverse().slice(0, 8).map((r) =>
          `<tr><td><code>${esc(r.run_utc || r.ran_at_utc)}</code></td><td class="num">${fmtN(r.n_new)}</td><td><span class="tag gray">${esc(r.status || r.outcome)}</span></td><td style="font-size:11.8px">${esc(r.message || r.note || "")}</td></tr>`
        ).join("") + `</tbody></table></div>`;
    } else if (!opsHtml) {
      opsHtml = `<div class="notice">No nightly run or API spend logs present.</div>`;
    }
    opsEl.innerHTML = opsHtml;

    mountLazyExplorer(
      "slot-explorer-spon-queue",
      (D.packed_logs || {}).spon_queue,
      [
        { key: "raw_sponsor", label: "Raw Sponsor" },
        { key: "proposed", label: "Proposed Canonical" },
        { key: "confidence", label: "Conf", num: true, digits: 2 },
        { key: "n_trials", label: "Trials", num: true },
        { key: "review_reason", label: "Reason" }
      ],
      { pageSize: 15, facetCol: "review_reason", placeholder: "Search sponsor review queue…", csvName: "sponsor_review_queue" }
    );

    mountLazyExplorer(
      "slot-explorer-sponsor",
      (D.packed_logs || {}).sponsor,
      [
        { key: "raw_sponsor", label: "Raw Sponsor String" },
        { key: "sponsor_clean", label: "Canonical Brand" },
        { key: "sponsor_parent", label: "Parent" },
        { key: "sponsor_type", label: "Type" },
        { key: "match_status", label: "Status", render: (v) => `<span class="tag ${v === "accepted" ? "green" : "orange"}">${esc(v)}</span>` },
        { key: "confidence", label: "Conf", num: true, digits: 2 },
        { key: "decided_by", label: "Decided By" },
        { key: "n_trials", label: "Trials", num: true }
      ],
      { explorerId: "explorer-sponsor", pageSize: 25, facetCol: "sponsor_type", placeholder: "Search any of the raw sponsor strings or canonical brands…", csvName: "sponsor_normalisation_log_v2" }
    );
  }

  function renderSubstances() {
    const su = D.substances || {};
    const rl = su.rules || {};
    renderKpis($("#sub-kpis"), [
      { value: fmtN(su.n_raw_pairs), label: "Raw trial-substance pairs", sub: `${fmtN(su.n_raw_unique)} distinct raw strings`, color: C.blue },
      { value: fmtPct(su.det_share_pct, 1), label: "Deterministic (no LLM)", sub: "ChEMBL + EPAR + vaccine + overrides", color: C.green },
      { value: fmtN(su.n_displayed), label: "Canonical EU INNs displayed", sub: `${fmtN(su.n_canon_merged)} merged away`, color: C.teal },
      { value: fmtN(su.n_label_trials), label: "Trials with a substance label", sub: `${fmtN(su.n_human_v2)} human pins`, color: C.purple },
      { value: fmtN(su.n_queue_rows), label: "Awaiting human review", sub: `${fmtN(su.n_queue_trials)} trial occurrences`, color: C.orange },
      { value: fmtN(su.n_rejected_strings), label: "Auditable rejected strings", sub: `Backlog: ${fmtN(su.n_backlog)}`, color: C.red }
    ]);

    renderSubstanceDiagram();

    const sDist = arr(su.status_dist);
    const sCols = { accepted: C.green, rejected: C.orange, unknown: C.red };
    svgBarH($("#chart-sub-status"), sDist, {
      labelKey: "match_status", valKey: "n_trials", valLabel: "Trial occurrences",
      color: (r) => sCols[r.match_status] || C.gray, leftW: 110, width: 500, rowH: 34,
      extraTip: (r) => `<br>Distinct raw strings: ${fmtN(r.n_strings)}`
    });

    svgBarH($("#chart-sub-decided"), su.decided_by_dist, {
      labelKey: "decided_by", valKey: "n_trials", valLabel: "Trial occurrences",
      color: (r) => (r.decided_by === "registry" ? C.blue : r.decided_by === "human" ? C.green : C.purple),
      leftW: 110, width: 500, rowH: 34,
      extraTip: (r) => `<br>Distinct raw strings: ${fmtN(r.n_strings)}`
    });

    const topS = arr(su.top_substances);
    const topNames = Array.from(new Set(topS.map((r) => r.substance_clean)));
    svgStackedBarH(
      $("#chart-sub-top"),
      topNames,
      ["EUCTR", "CTIS"],
      REG_COLORS,
      (nm, reg) => { const r = topS.find((x) => x.substance_clean === nm && x.register === reg); return r ? r.n : 0; },
      { width: 540, leftW: 165, rowH: 20 }
    );

    svgBarH($("#chart-sub-type"), su.type_dist, { labelKey: "substance_type", valKey: "n_trials", valLabel: "Trial occurrences", color: C.frost, leftW: 155, width: 520, rowH: 22 });

    const ageS = arr(su.age_mix);
    const ageNames = Array.from(new Set(ageS.map((r) => r.substance_clean)));
    svgStackedBarH(
      $("#chart-sub-age"),
      ageNames,
      ["Paediatric", "Paediatric & Adult", "Adult", "Unknown"],
      AGE_COLORS,
      (nm, ag) => { const r = ageS.find((x) => x.substance_clean === nm && x.age_group === ag); return r ? r.pct : 0; },
      { width: 520, leftW: 155, isPct: true, rowH: 21 }
    );

    const prov = su.provenance;
    if (prov) {
      $("#sub-prov-wrap").innerHTML =
        `<div class="milestone-strip" style="margin-bottom:10px;">` +
        arr(prov.by_decided_by).map((r) => `<span class="milestone"><strong>decided_by=${esc(r.decided_by)}:</strong> ${fmtN(r.n)}</span>`).join("") +
        `</div><div class="milestone-strip" style="margin-bottom:10px;">` +
        arr(prov.by_channel).map((r) => `<span class="milestone"><strong>${esc(r.channel)}:</strong> ${fmtN(r.n)}</span>`).join("") +
        `</div><div class="milestone-strip">` +
        arr(prov.by_model).map((r) => `<span class="milestone"><strong>${esc(r.model_id)}:</strong> ${fmtN(r.n)}</span>`).join("") +
        `</div>` +
        (arr(prov.hpc_votes).length
          ? `<div style="margin-top:10px;font-size:12px;color:${C.muted};"><strong>HPC 5-run vote distribution:</strong> ` +
            prov.hpc_votes.map((r) => `<code>[${esc(r.vote)}]</code> ${fmtN(r.n)}`).join(" · ") + `</div>`
          : "");
    } else {
      $("#sub-prov-wrap").innerHTML = `<div class="notice">No <code>assignments.csv</code> found in <code>SUBSTANCE_V2_DIR</code>.</div>`;
    }

    const opsEl = $("#sub-ops-wrap");
    let opsHtml = "";
    if (su.spend) {
      opsHtml += `<div class="notice"><strong>Logged API spend:</strong> $${fmtNum(su.spend.total_usd, 2)} across ${fmtN(su.spend.total_requests)} requests.</div>`;
    }
    if (arr(su.nightly_runs).length) {
      opsHtml += `<div class="table-scroll"><table class="static-table"><thead><tr><th>Run (UTC)</th><th>New</th><th>Outcome</th><th>Note</th></tr></thead><tbody>` +
        su.nightly_runs.slice().reverse().slice(0, 8).map((r) =>
          `<tr><td><code>${esc(r.ran_at_utc || r.run_utc)}</code></td><td class="num">${fmtN(r.n_new_strings || r.n_new)}</td><td><span class="tag gray">${esc(r.outcome || r.status)}</span></td><td style="font-size:11.8px">${esc(r.note || r.message || "")}</td></tr>`
        ).join("") + `</tbody></table></div>`;
    } else if (!opsHtml) {
      opsHtml = `<div class="notice">No nightly run or API spend logs present.</div>`;
    }
    opsEl.innerHTML = opsHtml;

    // Vaccine & Hand-maintained rules
    renderKpis($("#sub-rules-kpis"), [
      { value: fmtN(rl.n_vaccine_products), label: "Vaccine product rules", sub: "vaccine_products.csv", color: C.teal },
      { value: fmtN(rl.n_vaccine_rules), label: "Vaccine component rules", sub: "vaccine_rules.csv", color: C.blue },
      { value: fmtN(rl.n_vaccine_families), label: "Vaccine families tracked", sub: "substance_families / rules", color: C.green },
      { value: fmtN(rl.n_inn_renames), label: "EU INN manual renames", sub: "inn_names.csv", color: C.purple },
      { value: fmtN(rl.n_manual_overrides), label: "Manual overrides", sub: "manual_overrides.csv", color: C.orange }
    ]);
    wireTabs("sub-rules-tabs");
    renderTable($("#sr-vax-prod"), rl.vaccine_products, [
      { key: "product_id", label: "ID" }, { key: "family", label: "Family" },
      { key: "brand_pattern", label: "Brand Pattern", render: (v) => `<code>${esc(v)}</code>` },
      { key: "canonical", label: "Canonical" }, { key: "note", label: "Note" }
    ], { pageSize: 15, facetCol: "family", csvName: "vaccine_products" });
    renderTable($("#sr-vax-rules"), rl.vaccine_rules, [
      { key: "rule_id", label: "ID" }, { key: "family", label: "Family" },
      { key: "context", label: "Context" }, { key: "pattern", label: "Pattern", render: (v) => `<code>${esc(v)}</code>` },
      { key: "canonical", label: "Canonical" }
    ], { pageSize: 15, facetCol: "family", csvName: "vaccine_rules" });
    renderTable($("#sr-inn"), rl.inn_names, [
      { key: "chembl_pref_name", label: "ChEMBL Pref Name (USAN)" },
      { key: "inn", label: "EU INN Canonical" },
      { key: "note", label: "Rationale" }
    ], { pageSize: 15, csvName: "inn_names" });
    renderTable($("#sr-manual"), rl.manual_overrides, [
      { key: "raw_substance", label: "Raw Substance" },
      { key: "canonical", label: "Canonical (blank = reject)" },
      { key: "reason", label: "Reason" }
    ], { pageSize: 15, csvName: "manual_overrides" });
    renderTable($("#sr-rejected"), su.rejected_table, [
      { key: "raw_substance", label: "Rejected Raw String" },
      { key: "n_trials", label: "Trials", num: true },
      { key: "reason", label: "Rejection Reason" }
    ], { pageSize: 15, facetCol: "reason", csvName: "substance_rejected" });

    mountLazyExplorer(
      "slot-explorer-sub-queue",
      (D.packed_logs || {}).sub_queue,
      [
        { key: "raw_substance", label: "Raw Substance" },
        { key: "proposed", label: "Proposed EU INN" },
        { key: "confidence", label: "Conf", num: true, digits: 2 },
        { key: "n_trials", label: "Trials", num: true },
        { key: "review_reason", label: "Reason" }
      ],
      { pageSize: 15, facetCol: "review_reason", placeholder: "Search substance review queue…", csvName: "substance_review_queue" }
    );

    mountLazyExplorer(
      "slot-explorer-substance",
      (D.packed_logs || {}).substance,
      [
        { key: "raw_substance", label: "Raw Substance String" },
        { key: "substance_clean", label: "EU INN Canonical" },
        { key: "substance_salt", label: "Salt" },
        { key: "substance_type", label: "Type" },
        { key: "match_status", label: "Status", render: (v) => `<span class="tag ${v === "accepted" ? "green" : v === "rejected" ? "orange" : "red"}">${esc(v)}</span>` },
        { key: "confidence", label: "Conf", num: true, digits: 2 },
        { key: "decided_by", label: "Decided By" },
        { key: "n_trials", label: "Trials", num: true }
      ],
      { explorerId: "explorer-substance", pageSize: 25, facetCol: "match_status", placeholder: "Search any of the raw substance strings or EU INN canonicals…", csvName: "substance_normalisation_log_v2" }
    );
  }

  function renderCuration() {
    const cu = D.curation || {};
    renderKpis($("#curation-kpis"), [
      { value: fmtN(cu.sponsor_human_v2), label: "Human sponsor pins (v2)", sub: `+ ${fmtN(cu.sponsor_human_ledger)} legacy ledger`, color: C.purple },
      { value: fmtN(cu.substance_human_v2), label: "Human substance pins (v2)", sub: "decided_by = 'human'", color: C.blue },
      { value: fmtN(cu.n_trial_overrides_rows), label: "Per-trial override rows", sub: cu.trial_overrides_file_present ? "data/trial_overrides.csv present" : "file not yet created", color: C.teal },
      { value: fmtN(cu.n_trials_with_overrides), label: "Trials with active overrides", sub: "override_fields non-empty", color: C.green }
    ]);

    const el = $("#curation-details");
    const totalAll = (cu.sponsor_human_v2 || 0) + (cu.sponsor_human_ledger || 0) + (cu.substance_human_v2 || 0) + (cu.n_trials_with_overrides || 0);
    if (totalAll === 0) {
      el.innerHTML = `<div class="notice warn"><strong>No live human overrides exported in this build.</strong> The curation plumbing (<code>curation_app/export.R</code>, <code>decided_by = "human"</code>, <code>attach_trial_overrides()</code>) is wired and tested; when <code>CURATION_EXPORT_APPLY=true</code> is enabled in production, approved decisions appear here automatically.</div>`;
    } else {
      let html = `<div class="notice pass"><strong>${fmtN(totalAll)}</strong> active human curation decision(s) are live in this build.</div>`;
      if (arr(cu.override_field_counts).length) {
        html += `<div id="curation-ov-counts"></div>`;
      }
      el.innerHTML = html;
      if (arr(cu.override_field_counts).length) {
        renderTable($("#curation-ov-counts"), cu.override_field_counts, [
          { key: "field", label: "Overridden Field", render: (v) => `<code>${esc(v)}</code>` },
          { key: "n_trials", label: "Trials", num: true }
        ], { pageSize: 15, csvName: "trial_overrides_by_field" });
      }
    }
  }

  function renderCompleteness() {
    const co = D.completeness || {};
    svgHeatmap($("#chart-heatmap"), co.missing_heatmap);
    renderTable(
      $("#table-schema"),
      co.schema,
      [
        { key: "column", label: "Column", render: (v) => `<code>${esc(v)}</code>` },
        { key: "type", label: "R Class" },
        { key: "non_miss", label: "Non-missing", num: true },
        { key: "pct_all", label: "All %", num: true, digits: 1, render: (v) => fmtPct(v, 1) },
        { key: "pct_euctr", label: "EUCTR %", num: true, digits: 1, render: (v) => fmtPct(v, 1) },
        { key: "pct_ctis", label: "CTIS %", num: true, digits: 1, render: (v) => fmtPct(v, 1) },
        { key: "n_unique", label: "Distinct", num: true }
      ],
      { pageSize: 25, facetCol: "type", placeholder: "Search all cache columns…", csvName: "cache_schema_completeness" }
    );
  }

  function renderQuality() {
    const qcs = arr(D.quality_checks);
    const wrap = $("#quality-scorecard");
    if (!qcs.length) {
      wrap.innerHTML = `<div class="notice">No quality checks recorded.</div>`;
      return;
    }
    wrap.innerHTML = qcs
      .map((q, idx) => {
        const ev = arr(q.evidence);
        return (
          `<div class="qc-item ${esc(q.status)}">` +
          `<div class="qc-head">` +
          `<div><span class="tag ${esc(q.status)}" style="margin-right:7px;">${esc(String(q.status).toUpperCase())}</span>` +
          `<span class="tag gray" style="margin-right:7px;">${esc(q.category)}</span>` +
          `<span class="qc-title">${esc(q.title)}</span></div>` +
          `<span class="tag ${q.count > 0 && q.status !== "info" ? q.status : "gray"}">Affected: ${fmtN(q.count)}</span>` +
          `</div>` +
          `<p class="qc-detail">${esc(q.detail)}</p>` +
          `<p class="qc-action"><strong>Guidance:</strong> ${esc(q.action)}</p>` +
          (ev.length ? `<details class="fold"><summary>Inspect sample affected records (${ev.length} shown)</summary><div id="qc-ev-${idx}"></div></details>` : "") +
          `</div>`
        );
      })
      .join("");

    qcs.forEach((q, idx) => {
      const ev = arr(q.evidence);
      if (!ev.length) return;
      const keys = Object.keys(ev[0]);
      renderTable(
        document.getElementById(`qc-ev-${idx}`),
        ev,
        keys.map((k) => ({ key: k, label: k, num: typeof ev[0][k] === "number" })),
        { pageSize: 15, csvName: `quality_${q.id}` }
      );
    });
  }

  // ── Navigation, Scroll-Spy & Topbar Actions ───────────────────────────────
  function wireShell() {
    const sidebar = $("#sidebar");
    const btnMenu = $("#btn-menu");
    if (btnMenu) btnMenu.addEventListener("click", () => sidebar.classList.toggle("open"));

    $$(".nav-link", sidebar).forEach((link) => {
      link.addEventListener("click", () => {
        sidebar.classList.remove("open");
        const href = link.getAttribute("href") || "";
        // If jumping to a lazy explorer inside a tabbed Core Field panel, activate that tab first!
        if (href === "#explorer-country") {
          const tb = $('#fields-tabs [data-tab="ft-geo"]'); if (tb) tb.click();
        } else if (href === "#explorer-organ" || href === "#explorer-meddra") {
          const tb = $('#fields-tabs [data-tab="ft-meddra"]'); if (tb) tb.click();
        }
        const exId = href.replace(/^#/, "");
        if (lazyLoaders[exId]) lazyLoaders[exId]();
      });
    });

    // Scroll-spy for main sections
    const secLinks = $$("#nav-list .nav-link");
    const secs = secLinks.map((a) => document.getElementById(a.getAttribute("data-sec"))).filter(Boolean);
    if ("IntersectionObserver" in window && secs.length) {
      const io = new IntersectionObserver(
        (entries) => {
          entries.forEach((en) => {
            if (en.isIntersecting) {
              secLinks.forEach((a) => a.classList.toggle("active", a.getAttribute("data-sec") === en.target.id));
            }
          });
        },
        { rootMargin: "-20% 0px -65% 0px" }
      );
      secs.forEach((s) => io.observe(s));
    }

    $("#btn-print").addEventListener("click", () => window.print());
    $("#btn-download-json").addEventListener("click", () => {
      const copy = Object.assign({}, D);
      delete copy.packed_logs;
      downloadBlob(JSON.stringify(copy, null, 2), "preprocessing_audit_summary.json", "application/json;charset=utf-8");
    });
  }

  // ── Boot ──────────────────────────────────────────────────────────────────
  renderHeaderAndProvenance();
  renderOverview();
  renderLineageAndTraces();
  renderDedup();
  renderCoreFields();
  renderSponsors();
  renderSubstances();
  renderCuration();
  renderCompleteness();
  renderQuality();
  wireShell();
})();
