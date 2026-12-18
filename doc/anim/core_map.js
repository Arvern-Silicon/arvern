/*
 * Interactive block diagram of the aRVern core, for the microarchitecture document (§1).
 *
 * Mounts on every element with data-arv-anim="core-map". Self-contained. The blocks and
 * connections of §1; hovering or tapping a block shows its role and links to its
 * section, and the path buttons light the blocks and connections an instruction class
 * uses (§2-§8, §13). On GitHub the static diagram of §1 stands in its place.
 */
(function () {
  'use strict';
  var B = {
    iahb: { x: 14, y: 210, w: 108, h: 50, t: 'Instruction AHB', ext: 1, d: 'The instruction AHB-Lite manager port: read-only fetches.', s: '' },
    fetch: { x: 180, y: 210, w: 116, h: 50, t: 'Fetch', d: 'Drives the instruction bus, keeps the speculative PC, buffers parcels for compressed instructions, and applies branch, trap and return redirects.', s: '3-fetch-arv_fetchv' },
    decode: { x: 340, y: 210, w: 130, h: 50, t: 'Decode', d: 'One-pass RV32I + compressed decoder, branch-target adders, and the central stall arbiter; it reads the operands (with forwarding) and issues the redirect target.', s: '4-decode-arv_decodev' },
    uop: { x: 340, y: 312, w: 130, h: 50, t: 'uOP sequencer', d: 'Expands Zcmp / Zcmt instructions into micro-op sequences, driving the ALU, LSU and register file while Decode is held.', s: '9-uop-sequencer-arv_uop_sequencerv' },
    lsu: { x: 520, y: 104, w: 124, h: 48, t: 'LSU', d: 'Load/store unit and data AHB-Lite manager: address, size and data lanes, load extract and extend, misalignment and PMP checks.', s: '7-loadstore-unit-arv_load_storev' },
    alu: { x: 520, y: 212, w: 124, h: 48, t: 'ALU + MUL/DIV', d: 'Combinational base and B-extension ALU; the M / Zmmul multiplier and divider when present.', s: '6-alu-and-muldiv-arv_aluv-arv_alu_muldivv' },
    csr: { x: 520, y: 304, w: 124, h: 66, t: 'CSR subsystem', d: 'Traps and interrupts, PMP state, counters, IDs, triggers and the custom CSR port; the trap controller also drives the WFI clock gate and the critical-error output.', s: '8-csr-subsystem-arv_csr_v' },
    reg: { x: 690, y: 210, w: 112, h: 50, t: 'Integer regfile', d: 'Flop-array register file (32 or 16 registers) with two write ports (EX and WB) and the JALR shadow register.', s: '5-register-file-arv_int_registersv' },
    dahb: { x: 690, y: 6, w: 112, h: 44, t: 'Data AHB', ext: 1, d: 'The data AHB-Lite manager port: loads, stores and memory-mapped I/O.', s: '' },
    dm: { x: 690, y: 330, w: 112, h: 44, t: 'Debug Module', opt: 1, d: 'RISC-V Debug 1.0 Debug Module (DEBUG_EN = 1): halt, resume, step, abstract register access and system bus access.', s: '13-external-debug-debug_en' },
    dtm: { x: 690, y: 424, w: 112, h: 36, t: 'DTM', ext: 1, d: 'A debug transport module (JTAG, cJTAG, UART, I2C) from arvern-ips, on the DMI APB4 bus.', s: '13-external-debug-debug_en' },
    irq: { x: 380, y: 424, w: 92, h: 36, t: 'IRQs + NMI', ext: 1, d: 'Interrupt and NMI inputs, latched into mip by the CSR subsystem.', s: '8-csr-subsystem-arv_csr_v' },
    time: { x: 480, y: 424, w: 92, h: 36, t: 'Zicntr time', ext: 1, d: 'The time port that the time / timeh CSRs read.', s: '8-csr-subsystem-arv_csr_v' },
    ccsr: { x: 580, y: 424, w: 92, h: 36, t: 'Custom CSR', ext: 1, d: 'The custom CSR interface to SoC-side registers (CCSR_EN).', s: '8-csr-subsystem-arv_csr_v' },
    hclk: { x: 826, y: 290, w: 82, h: 28, t: 'hclk_en_o', ext: 1, d: 'Clock-enable output: the SoC may gate the core clock while it sleeps in WFI.', s: 'wfi-clock-gating-hclk_en_o' },
    lock: { x: 826, y: 332, w: 82, h: 28, t: 'lockup_o', ext: 1, d: 'Critical-error output, for a watchdog reset.', s: '8-csr-subsystem-arv_csr_v' }
  };
  function c(k, side) {
    var b = B[k];
    return side === 'l' ? [b.x, b.y + b.h / 2] : side === 'r' ? [b.x + b.w, b.y + b.h / 2] : side === 't' ? [b.x + b.w / 2, b.y] : [b.x + b.w / 2, b.y + b.h];
  }
  function p(a, z) { return 'M' + a[0] + ',' + a[1] + ' L' + z[0] + ',' + z[1]; }
  var E = {
    ifetch: { d: p(c('iahb', 'r'), c('fetch', 'l')), both: 1 },
    fd: { d: p(c('fetch', 'r'), c('decode', 'l')) },
    redirect: { d: 'M' + (B.decode.x + 30) + ',' + B.decode.y + ' C' + (B.decode.x + 30) + ',160 ' + (B.fetch.x + 58) + ',160 ' + (B.fetch.x + 58) + ',' + B.fetch.y, lab: 'branch / trap redirect', lx: 262, ly: 166 },
    du: { d: p(c('decode', 'b'), c('uop', 't')), both: 1 },
    dalu: { d: p(c('decode', 'r'), c('alu', 'l')) },
    dlsu: { d: 'M' + (B.decode.x + B.decode.w) + ',' + (B.decode.y + 14) + ' L496,' + (B.decode.y + 14) + ' L496,128 L' + B.lsu.x + ',128' },
    dcsr: { d: 'M' + (B.decode.x + B.decode.w) + ',' + (B.decode.y + 36) + ' L496,' + (B.decode.y + 36) + ' L496,330 L' + B.csr.x + ',330' },
    alureg: { d: p(c('alu', 'r'), c('reg', 'l')) },
    lsureg: { d: 'M' + (B.lsu.x + B.lsu.w) + ',140 L666,140 L666,222 L' + B.reg.x + ',222' },
    csrreg: { d: 'M' + (B.csr.x + B.csr.w) + ',318 L668,318 L668,248 L' + B.reg.x + ',248' },
    regdec: { d: 'M' + (B.reg.x + 56) + ',' + B.reg.y + ' L' + (B.reg.x + 56) + ',88 L' + (B.decode.x + 100) + ',88 L' + (B.decode.x + 100) + ',' + B.decode.y, lab: 'operands + forwarding', lx: 470, ly: 82 },
    lsudata: { d: 'M' + (B.lsu.x + 62) + ',' + B.lsu.y + ' L' + (B.lsu.x + 62) + ',28 L' + B.dahb.x + ',28', both: 1 },
    trap: { d: 'M' + B.csr.x + ',352 L486,352 L486,250 L' + (B.decode.x + B.decode.w) + ',250' },
    irq: { d: p(c('irq', 't'), [B.irq.x + 46, 392]) + ' L' + (B.csr.x + 20) + ',392 L' + (B.csr.x + 20) + ',' + (B.csr.y + B.csr.h) },
    time: { d: p(c('time', 't'), [B.time.x + 46, B.csr.y + B.csr.h]) },
    ccsr: { d: p(c('ccsr', 't'), [B.ccsr.x + 20, B.csr.y + B.csr.h]), both: 1 },
    hclk: { d: 'M' + (B.csr.x + B.csr.w) + ',' + (B.csr.y + 50) + ' L812,' + (B.csr.y + 50) + ' L812,304 L' + B.hclk.x + ',304' },
    lock: { d: 'M' + (B.csr.x + B.csr.w) + ',' + (B.csr.y + 60) + ' L816,' + (B.csr.y + 60) + ' L816,346 L' + B.lock.x + ',346' },
    dmi: { d: p(c('dtm', 't'), c('dm', 'b')), lab: 'DMI (APB4)', lx: 752, ly: 410 },
    dmcsr: { d: p([B.dm.x, B.dm.y + 22], [B.csr.x + B.csr.w, B.dm.y + 22]), both: 1 },
    dmreg: { d: p(c('dm', 't'), [B.dm.x + 56, B.reg.y + B.reg.h]), both: 1 },
    sba: { d: 'M' + (B.dm.x + B.dm.w) + ',' + (B.dm.y + 14) + ' L820,' + (B.dm.y + 14) + ' L820,28 L' + (B.dahb.x + B.dahb.w) + ',28', dash: 1, lab: 'SBA', lx: 826, ly: 180 }
  };
  var PATHS = {
    alu: { name: 'An ALU instruction', b: ['iahb', 'fetch', 'decode', 'alu', 'reg'], e: ['ifetch', 'fd', 'regdec', 'dalu', 'alureg'],
      t: 'Fetched over the instruction bus, decoded with its operands read (and forwarded) in ID, computed in EX, and written to the register file from EX.' },
    load: { name: 'A load', b: ['iahb', 'fetch', 'decode', 'lsu', 'dahb', 'reg'], e: ['ifetch', 'fd', 'regdec', 'dlsu', 'lsudata', 'lsureg'],
      t: 'The base register is read in ID, the address goes out on the data bus in EX, the data come back in WB and are written to the register file from WB.' },
    branch: { name: 'A taken branch', b: ['iahb', 'fetch', 'decode', 'alu'], e: ['ifetch', 'fd', 'regdec', 'redirect', 'dalu'],
      t: 'Decode computes the target and sends it to Fetch at once (dispatched as taken); the comparison runs in EX one cycle later and confirms it.' },
    trap: { name: 'A trap', b: ['irq', 'csr', 'decode', 'fetch'], e: ['irq', 'trap', 'redirect'],
      t: 'The CSR subsystem takes the interrupt or exception, updates the trap CSRs and redirects fetch to the handler through Decode\'s slow-branch path.' },
    debug: { name: 'A debugger access', b: ['dtm', 'dm', 'csr', 'reg', 'dahb'], e: ['dmi', 'dmcsr', 'dmreg', 'sba'],
      t: 'The DTM reaches the Debug Module over DMI; abstract commands read registers and CSRs through side ports, and system bus access shares the data port.' }
  };

  var CSS = [
    '.arvk{--c-bg:var(--bg2,#101725);--c-card:var(--card,#172033);--c-line:var(--line,#2a3a57);--c-fg:var(--fg,#e6eaf2);--c-mu:var(--muted,#9aa6bd);background:var(--c-bg);color:var(--c-fg);',
    'border:1px solid var(--c-line);border-radius:12px;padding:14px 16px;font:14px/1.5 Inter,-apple-system,BlinkMacSystemFont,"Segoe UI",Helvetica,Arial,sans-serif;max-width:900px}',
    '.arvk *{box-sizing:border-box}',
    '.arvk .top{display:flex;flex-wrap:wrap;gap:8px 12px;align-items:center;justify-content:space-between;margin-bottom:8px}',
    '.arvk .ttl{font-weight:700;font-size:15px}.arvk .ttl small{color:var(--c-mu);font-weight:400;margin-left:8px}',
    '.arvk .paths{display:flex;flex-wrap:wrap;gap:6px}',
    '.arvk button{font:12.5px Inter,system-ui,sans-serif;color:var(--c-fg);background:var(--c-card);border:1px solid var(--c-line);border-radius:7px;padding:4px 10px;cursor:pointer}',
    '.arvk button.on{background:var(--blue,#7cc0ea);color:var(--bg,#0b0f17);border-color:var(--blue,#7cc0ea);font-weight:600}',
    '.arvk svg{display:block;width:100%;height:auto}',
    '.arvk .blk{cursor:pointer}.arvk .blk:focus{outline:none}.arvk .blk:focus-visible rect{stroke:var(--fg,#e6eaf2);stroke-width:3}.arvk .blk rect{transition:stroke .15s,fill .15s}',
    '.arvk .info{margin-top:8px;padding:10px 12px;border-left:3px solid var(--blue,#7cc0ea);background:var(--c-card);border-radius:0 8px 8px 0;min-height:62px;font-size:13.5px}',
    '.arvk .info b{color:var(--fg,#e6eaf2)}.arvk .info a{color:var(--blue,#7cc0ea)}',
    '.arvk :focus-visible{outline:2px solid var(--blue,#7cc0ea);outline-offset:2px}.arvk .seg button:focus-visible{outline-offset:-3px}',
    '.arvk .sr{position:absolute;width:1px;height:1px;overflow:hidden;clip:rect(0 0 0 0);white-space:nowrap}',
    '@media (prefers-reduced-motion:reduce){.arvk,.arvk *{transition:none!important;animation:none!important}}'
  ].join('');
  function addStyle() {
    if (document.getElementById('arvk-style')) return;
    var s = document.createElement('style'); s.id = 'arvk-style'; s.textContent = CSS; document.head.appendChild(s);
  }

  function mount(root) {
    addStyle();
    var el = document.createElement('div'); el.className = 'arvk';
    el.setAttribute('role', 'group'); el.setAttribute('aria-label', 'aRVern core block diagram, interactive figure');
    root.innerHTML = ''; root.appendChild(el);
    var sel = null, path = null;
    el.innerHTML = '<div class="top"><div class="ttl">The aRVern core<small>hover a block; light a path</small></div><div class="paths">' +
      Object.keys(PATHS).map(function (k) { return '<button data-p="' + k + '">' + PATHS[k].name + '</button>'; }).join('') + '</div></div><div class="pic"></div><div class="info" aria-live="polite"></div>';
    function draw() {
      var P = path ? PATHS[path] : null, lit = function (k, list) { return P && list.indexOf(k) >= 0; };
      var s = '<svg viewBox="0 0 920 476" role="group" aria-label="aRVern core block diagram: each block is a button"><defs>' +
        '<marker id="arvka" viewBox="0 0 10 10" refX="9" refY="5" markerWidth="6" markerHeight="6" orient="auto-start-reverse"><path d="M0,0L10,5L0,10z" fill="#5d6b86"/></marker>' +
        '<marker id="arvkb" viewBox="0 0 10 10" refX="9" refY="5" markerWidth="6" markerHeight="6" orient="auto-start-reverse"><path d="M0,0L10,5L0,10z" style="fill:var(--orange,#f07f2e)"/></marker></defs>';
      s += '<rect x="160" y="62" width="652" height="332" rx="14" fill="#0f1626" style="stroke:var(--orange,#f07f2e)" stroke-width="1.4"/>';
      s += '<text x="174" y="82" style="fill:var(--orange,#f07f2e)" font-size="13" font-weight="700" font-family="Inter,system-ui,sans-serif">arvern core</text>';
      for (var k in E) {
        var e = E[k], on = lit(k, P ? P.e : []);
        s += '<path d="' + e.d + '" fill="none" stroke="' + (on ? '#f07f2e' : '#3d4d6b') + '" stroke-width="' + (on ? 2.4 : 1.4) + '"' + (e.dash ? ' stroke-dasharray="5 4"' : '') +
          ' marker-end="url(#' + (on ? 'arvkb' : 'arvka') + ')"' + (e.both ? ' marker-start="url(#' + (on ? 'arvkb' : 'arvka') + ')"' : '') + (P && !on ? ' opacity=".45"' : '') + '/>';
        if (e.lab) s += '<text x="' + e.lx + '" y="' + e.ly + '" fill="' + (on ? '#f0a46e' : '#6b7891') + '" font-size="10.5" font-family="Inter,system-ui,sans-serif">' + e.lab + '</text>';
      }
      for (k in B) {
        var b = B[k], bl = lit(k, P ? P.b : []), isSel = sel === k;
        var fill = b.ext ? '#1b1f2e' : b.opt ? '#221a33' : '#172a22', stroke = isSel ? '#e6eaf2' : bl ? '#f07f2e' : b.ext ? '#4a5874' : b.opt ? '#8b6fc0' : '#3f7a55';
        s += '<g class="blk" data-b="' + k + '" data-f="' + k + '" tabindex="0" role="button" aria-label="' + b.t + '"' + (isSel ? ' aria-pressed="true"' : '') + (P && !bl ? ' opacity=".5"' : '') + '><rect x="' + b.x + '" y="' + b.y + '" width="' + b.w + '" height="' + b.h + '" rx="' + (b.ext ? 6 : 9) + '" fill="' + fill + '" stroke="' + stroke + '" stroke-width="' + (isSel || bl ? 2 : 1.2) + '"' + (b.opt ? ' stroke-dasharray="5 3"' : '') + '/>' +
          '<text x="' + (b.x + b.w / 2) + '" y="' + (b.y + b.h / 2 + 4) + '" text-anchor="middle" style="fill:var(--fg,#e6eaf2)" font-size="' + (b.h < 32 ? 11 : 12.5) + '" font-weight="600" font-family="' + (b.t.indexOf('_') > 0 ? 'ui-monospace,Menlo,monospace' : 'Inter,system-ui,sans-serif') + '">' + b.t + '</text></g>';
      }
      var foc = document.activeElement, fi = foc && el.contains(foc) && foc.getAttribute('data-f');
      el.querySelector('.pic').innerHTML = s + '</svg>';
      if (fi) { var nf = el.querySelector('[data-f="' + fi + '"]'); if (nf) nf.focus(); }
      var info = el.querySelector('.info');
      if (sel) info.innerHTML = '<b>' + B[sel].t + '</b>: ' + B[sel].d + (B[sel].s ? ' <a href="#' + B[sel].s + '">Read more &rarr;</a>' : '');
      else if (P) info.innerHTML = '<b>' + P.name + '</b>: ' + P.t;
      else info.innerHTML = 'Hover or tap a block to see what it does, or light the path of an instruction class with the buttons above.';
      [].forEach.call(el.querySelectorAll('[data-p]'), function (bt) { bt.classList.toggle('on', bt.getAttribute('data-p') === path); bt.setAttribute('aria-pressed', String(!!(bt.getAttribute('data-p') === path))); });
    }
    el.addEventListener('click', function (e) {
      var bt = e.target.closest('[data-p]');
      if (bt) { var k = bt.getAttribute('data-p'); path = path === k ? null : k; sel = null; draw(); return; }
      var g = e.target.closest('[data-b]'); if (g) { sel = g.getAttribute('data-b'); draw(); }
    });
    el.addEventListener('keydown', function (e) {
      var g = e.target.closest('[data-b]'); if (!g || (e.key !== 'Enter' && e.key !== ' ')) return;
      e.preventDefault(); sel = g.getAttribute('data-b'); draw();
    });
    el.addEventListener('focusin', function (e) { var g = e.target.closest('[data-b]'); if (g && sel !== g.getAttribute('data-b')) { sel = g.getAttribute('data-b'); draw(); } });
    el.addEventListener('mouseover', function (e) { var g = e.target.closest('[data-b]'); if (g && sel !== g.getAttribute('data-b')) { sel = g.getAttribute('data-b'); draw(); } });
    draw();
  }

  function init() {
    [].forEach.call(document.querySelectorAll('[data-arv-anim="core-map"]'), function (root) {
      if (root.getAttribute('data-mounted')) return;
      root.setAttribute('data-mounted', '1');
      mount(root);
    });
  }
  if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', init); else init();
})();
