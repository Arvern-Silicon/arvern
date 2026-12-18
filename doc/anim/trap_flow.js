/*
 * Interactive trap entry and return, for the aRVern traps documentation.
 *
 * Mounts on every element with data-arv-anim="trap-flow". Self-contained. Short
 * scenarios step through the CSR updates of the core (traps_and_interrupts §2, §7,
 * §10, §11): the boot sequence (NMIE then MDT), trap entry into M, MRET, the
 * double-trap divert to the RNMI handler, the critical-error state, and the
 * data-bus error delivered as a resumable NMI.
 *
 * Record mode (for the GIF on GitHub): ?record=1&preset=P&frame=N;
 * &count=1 writes the number of steps into data-count.
 */
(function () {
  'use strict';

  var MTVEC = 0x20000008, NMVEC = 0x20000004;
  function hex(v) { var s = (v >>> 0).toString(16).toUpperCase(); while (s.length < 8) s = '0' + s; return '0x' + s; }
  var CAUSES = { 0x80000007: 'machine timer interrupt', 2: 'illegal instruction', 4: 'load address misaligned', 8: 'environment call from U-mode',
                 0x80000003: 'RNMI: data-bus error' };

  function base(su) {
    return { priv: 'M', pc: 0x20000000, MIE: 0, MPIE: 0, MPP: 'M', MDT: 1, mepc: 0, mcause: null, mtval: 0,
             NMIE: 0, MNPP: 'M', mnepc: 0, mncause: null, eaddr: null, epc: null, estat: null, lockup: 0, su: su, trapped: 0 };
  }
  function clone(o) { var c = {}; for (var k in o) c[k] = o[k]; return c; }

  /* ---- the architectural rules ---- */
  function trapM(s, cause, isIrq, epc, tval) {
    var unexpected = s.MDT === 1 || (s.priv === 'M' && s.NMIE === 0);
    var code = (isIrq ? 0x80000000 : 0) + cause;
    if (unexpected && s.NMIE === 1) {
      s.mnepc = epc; s.mncause = cause; s.MNPP = 'M'; s.NMIE = 0; s.priv = 'M'; s.pc = NMVEC;
      return 'divert';
    }
    if (unexpected) { s.lockup = 1; return 'lockup'; }
    s.mepc = epc; s.mcause = code >>> 0; s.mtval = tval || 0; s.trapped = 1;
    s.MPP = s.priv; s.MPIE = s.MIE; s.MIE = 0; s.MDT = 1; s.priv = 'M'; s.pc = MTVEC;
    return 'trap';
  }
  function mret(s) {
    s.pc = s.mepc; s.priv = s.MPP; s.MIE = s.MPIE; s.MPIE = 1; s.MPP = s.su ? 'U' : 'M'; s.MDT = 0;
  }
  function rnmi(s, code, epc) {
    s.mnepc = epc; s.mncause = (0x80000000 + code) >>> 0; s.MNPP = s.priv; s.NMIE = 0; s.priv = 'M'; s.pc = NMVEC;
  }
  function mnret(s) {
    s.pc = s.mnepc; var np = s.MNPP; s.priv = np; s.NMIE = 1; s.MNPP = 'M'; if (np !== 'M') s.MDT = 0;
  }

  /* ---- scenarios: each step is [label, function(state) -> narration] ---- */
  var PRESETS = {
    timer: {
      name: 'Boot, then a timer interrupt', su: 0,
      steps: [
        ['reset', function (s) { return 'Out of reset <code>NMIE = 0</code> and <code>MDT = 1</code>: the hart cannot take a trap yet. A trap now would be <b class="ko">unexpected</b> and stop the hart (critical error), so the boot code is protected until it is ready.'; }],
        ['j _start', function (s) { s.pc = 0x20000100; return 'The reset vector is the first slot of a jump table (the next slots are <code>marv_nmvec</code> and <code>mtvec</code>): it jumps to the boot code.'; }],
        ['csrsi 0x744, 8', function (s) { s.NMIE = 1; s.pc += 4; return 'Boot step 1: set <code>mnstatus.NMIE</code> (CSR 0x744, bit 3). Non-maskable interrupts are now deliverable, and a double trap has somewhere to go.'; }],
        ['csrw mstatush, x0', function (s) { s.MDT = 0; s.pc += 4; return 'Boot step 2: clear <code>mstatush.MDT</code>; traps into M are now expected. NMIE comes first so that a trap between the two writes, while MDT is still 1, is diverted to the RNMI handler instead of stopping the hart.'; }],
        ['csrsi mstatus, 8', function (s) { s.MIE = 1; s.pc = 0x20000140; return 'With <code>mie.MTIE</code> set (not shown), enabling <code>mstatus.MIE</code> lets the timer interrupt in; MIE can be set only now that MDT is 0. The main loop runs.'; }],
        ['timer interrupt', function (s) { trapM(s, 7, true, 0x20000144); return 'The timer fires. <code>mepc</code> takes the next instruction to execute, <code>mcause</code> the interrupt (bit 31 set, code 7). <code>MIE</code> moves to <code>MPIE</code> and clears, the previous privilege goes to <code>MPP</code>, <code>MDT</code> sets, and the PC jumps to <code>mtvec</code>.'; }],
        ['handler: rearm timer', function (s) { s.pc = 0x20000400; return 'The jump in the <code>mtvec</code> slot leads to the handler. It runs with interrupts masked (<code>MIE = 0</code>) and <code>MDT = 1</code>: a fault here would be a double trap. It writes the timer compare register, which clears the interrupt.'; }],
        ['mret', function (s) { mret(s); return '<code>mret</code> returns to <code>mepc</code>: <code>MIE</code> comes back from <code>MPIE</code>, <code>MDT</code> clears, and the privilege comes back from <code>MPP</code> (always M in an M-only build).'; }]
      ]
    },
    ecall: {
      name: 'A system call from user mode', su: 1,
      steps: [
        ['running in U-mode', function (s) { s.priv = 'U'; s.NMIE = 1; s.MDT = 0; s.pc = 0x20001010; s.MPP = 'U'; return 'An application runs in U-mode (<code>SU_MODE_EN = 1</code>). Boot is done: <code>NMIE = 1</code>, <code>MDT = 0</code>.'; }],
        ['ecall', function (s) { trapM(s, 8, false, 0x20001010, 0); return '<code>ecall</code> traps to M: <code>mcause = 8</code> (environment call from U-mode), <code>mepc</code> is the <code>ecall</code> itself, <code>MPP</code> records U and the privilege becomes M.'; }],
        ['handler: mepc += 4', function (s) { s.mepc += 4; s.pc = 0x20000400; return 'The handler does the work, then adds 4 to <code>mepc</code>: an exception returns to the instruction that trapped, and a system call should not run twice.'; }],
        ['mret', function (s) { mret(s); return '<code>mret</code> resumes the application after the <code>ecall</code>, back in U-mode (from <code>MPP</code>), and resets <code>MPP</code> to U.'; }]
      ]
    },
    double: {
      name: 'A fault inside a trap handler', su: 0,
      steps: [
        ['running in M-mode', function (s) { s.NMIE = 1; s.MDT = 0; s.MIE = 1; s.pc = 0x20000200; return 'Firmware runs in M-mode after a normal boot.'; }],
        ['illegal instruction', function (s) { trapM(s, 2, false, 0x20000200, 0); return 'An illegal instruction traps: <code>mepc</code> names it, <code>mcause = 2</code>, and <code>mtval = 0</code> (a handler that needs the encoding reads it at <code>mepc</code>). <code>MDT</code> sets on entry.'; }],
        ['handler: misaligned load', function (s) { var r = trapM(s, 4, false, 0x20000448, 0x20008001); return 'A bug in the handler: a misaligned load, before the handler cleared <code>MDT</code>. This trap into M is <b class="ko">unexpected</b> (a double trap). Since <code>NMIE</code> was 1 it is <b>diverted to the RNMI handler</b>: <code>mncause</code> has bit 31 clear and the cause in the low bits. <code>mepc</code> and <code>mcause</code> still describe the first trap.'; }],
        ['RNMI handler', function (s) { s.pc = 0x20000600; return 'The RNMI handler can report both faults: the second in <code>mnepc</code> / <code>mncause</code>, the first in <code>mepc</code> / <code>mcause</code>. It runs with <code>NMIE = 0</code>: nothing may trap here.'; }],
        ['another fault', function (s) { trapM(s, 2, false, s.pc, 0); return 'A fault inside the RNMI handler has no escape (<code>NMIE = 0</code> in M-mode): the hart enters the <b class="ko">critical-error state</b>. Nothing changes, not even the PC, and <code>lockup_o</code> rises for the platform watchdog. Only a reset clears it.'; }]
      ]
    },
    buserr: {
      name: 'A data-bus error', su: 0,
      steps: [
        ['running in M-mode', function (s) { s.NMIE = 1; s.MDT = 0; s.MIE = 1; s.pc = 0x20000300; return 'Firmware runs in M-mode after a normal boot.'; }],
        ['sw to 0x30000000', function (s) { s.pc += 4; return 'A store to an address with no device behind it. The store is posted: the core carries on while the bus completes it.'; }],
        ['bus answers ERROR', function (s) { rnmi(s, 3, 0x20000308); s.eaddr = 0x30000000; s.epc = 0x20000300; s.estat = 'valid, store'; return 'The fabric answers ERROR. aRVern reports a data-bus error as a <b>resumable NMI</b> (<code>mncause = 0x80000003</code>), never as <code>mcause</code> 5 or 7: those come only from PMP. <code>mnepc</code> points past the faulting access; the evidence is in <code>marv_epc</code> (the store), <code>marv_eaddr</code> and <code>marv_estat</code>.'; }],
        ['clear marv_estat', function (s) { s.pc = 0x20000600 + 0x20; s.estat = 'cleared'; return 'The handler logs the evidence, then writes 0x5 to <code>marv_estat</code> (write-1-to-clear) so the next fault is captured. To retry instead, it would check <code>marv_estat.restartable</code> and copy <code>marv_epc</code> into <code>mnepc</code>.'; }],
        ['mnret', function (s) { mnret(s); return '<code>mnret</code> resumes at <code>mnepc</code>, past the store, and sets <code>NMIE</code> again.'; }]
      ]
    }
  };

  function timeline(preset) {
    var P = PRESETS[preset], s = base(P.su), out = [];
    P.steps.forEach(function (st, i) {
      var before = clone(s), txt = st[1](s);
      out.push({ i: i, label: st[0], text: txt, s: clone(s), prev: i ? before : null });
    });
    return out;
  }

  /* ---- styles ---- */
  var CSS = [
    '.arvt{container-type:inline-size;--c-bg:var(--bg2,#101725);--c-card:var(--card,#172033);--c-line:var(--line,#2a3a57);--c-fg:var(--fg,#e6eaf2);--c-mu:var(--muted,#9aa6bd);--c-ok:#4ade80;--c-ko:#f87171;--c-t:var(--orange,#f07f2e);',
    'background:var(--c-bg);color:var(--c-fg);border:1px solid var(--c-line);border-radius:12px;padding:16px 18px;',
    'font:14px/1.5 Inter,-apple-system,BlinkMacSystemFont,"Segoe UI",Helvetica,Arial,sans-serif;max-width:820px}',
    '.arvt *{box-sizing:border-box}',
    '.arvt code{font:12.5px ui-monospace,Menlo,monospace;background:var(--c-card);padding:1px 5px;border-radius:4px}',
    '.arvt .top{display:flex;flex-wrap:wrap;gap:10px 16px;align-items:center;justify-content:space-between;margin-bottom:12px}',
    '.arvt .ttl{font-weight:700;font-size:15px}.arvt .ttl small{color:var(--c-mu);font-weight:400;margin-left:8px}',
    '.arvt button,.arvt select{font:inherit;color:var(--c-fg);background:var(--c-card);border:1px solid var(--c-line);border-radius:7px;padding:4px 10px}',
    '.arvt button{cursor:pointer}.arvt button:hover{border-color:var(--blue,#7cc0ea)}',
    '.arvt .grid{display:grid;grid-template-columns:200px 1fr;gap:16px}',
    '.arvt ol{list-style:none;margin:0;padding:0;counter-reset:s}',
    '.arvt li{cursor:pointer;position:relative;padding:5px 8px 5px 30px;border-radius:7px;font:12.5px ui-monospace,Menlo,monospace;color:var(--c-mu)}',
    '.arvt li::before{counter-increment:s;content:counter(s);position:absolute;left:6px;top:5px;width:18px;height:18px;border-radius:50%;background:var(--c-card);border:1px solid var(--c-line);font-size:10.5px;line-height:16px;text-align:center}',
    '.arvt li.done{color:var(--c-fg)}.arvt li.cur{background:var(--c-card);color:var(--c-fg);box-shadow:inset 3px 0 0 var(--blue,#7cc0ea)}',
    '.arvt li.b{padding:0}.arvt li.b button{display:block;width:100%;text-align:left;font:inherit;color:inherit;background:none;border:0;border-radius:7px;padding:5px 8px 5px 30px;cursor:pointer}',
    '.arvt li.cur::before{background:var(--blue,#7cc0ea);color:var(--bg,#0b0f17);border-color:var(--blue,#7cc0ea)}',
    '.arvt .hart{display:flex;gap:10px;align-items:center;margin-bottom:10px;flex-wrap:wrap}',
    '.arvt .priv{font:700 13px ui-monospace,Menlo,monospace;padding:4px 10px;border-radius:8px;border:1px solid}',
    '.arvt .priv.M{color:var(--orange,#f07f2e);border-color:var(--orange,#f07f2e)}.arvt .priv.U{color:#4ade80;border-color:#4ade80}.arvt .priv.S{color:var(--blue,#7cc0ea);border-color:var(--blue,#7cc0ea)}',
    '.arvt .pc{font:13px ui-monospace,Menlo,monospace;color:var(--c-mu)}.arvt .pc b{color:var(--c-fg)}',
    '.arvt .lock{font:700 12px ui-monospace,Menlo,monospace;color:var(--bg,#0b0f17);background:var(--c-ko);padding:3px 8px;border-radius:6px}',
    '.arvt .csr{display:grid;grid-template-columns:repeat(2,1fr);gap:8px}',
    '.arvt .grp{border:1px solid var(--c-line);border-radius:10px;padding:8px 10px;background:var(--c-card)}',
    '.arvt .grp h4{margin:0 0 4px;font-size:11px;letter-spacing:.1em;text-transform:uppercase;color:var(--c-mu)}',
    '.arvt .row{display:flex;justify-content:space-between;gap:8px;font:12.5px ui-monospace,Menlo,monospace;padding:2px 4px;border-radius:4px}',
    '.arvt .row span:first-child{color:var(--c-mu)}',
    '.arvt .row.ch{background:rgba(240,127,46,.18)}.arvt .row.ch span:last-child{color:#ffd2ad}',
    '.arvt .row small{color:var(--c-mu);font-size:10.5px;margin-left:6px}',
    '.arvt .say{margin:12px 0 10px;padding:10px 12px;border-left:3px solid var(--blue,#7cc0ea);background:var(--c-card);border-radius:0 8px 8px 0;min-height:86px}',
    '.arvt .ok{color:var(--c-ok)}.arvt .ko{color:var(--c-ko)}',
    '.arvt .bot{display:flex;flex-wrap:wrap;gap:8px 14px;align-items:center;justify-content:space-between}',
    '.arvt .ctl{display:flex;gap:6px;flex-wrap:wrap;align-items:center}',
    '.arvt .foot{margin-top:10px;color:var(--c-mu);font-size:12px;text-align:right}',
    '.arvt.rec{border-radius:0;border:0}',
    '@container (max-width:700px){.arvt .grid{grid-template-columns:1fr}.arvt .steps{display:flex;flex-wrap:wrap;gap:4px}}','@container (max-width:560px){.arvt .csr{grid-template-columns:1fr}}',
    '.arvt :focus-visible{outline:2px solid var(--blue,#7cc0ea);outline-offset:2px}.arvt .seg button:focus-visible{outline-offset:-3px}',
    '.arvt .sr{position:absolute;width:1px;height:1px;overflow:hidden;clip:rect(0 0 0 0);white-space:nowrap}',
    '@media (prefers-reduced-motion:reduce){.arvt,.arvt *{transition:none!important;animation:none!important}}'
  ].join('');
  function addStyle() {
    if (document.getElementById('arvt-style')) return;
    var s = document.createElement('style'); s.id = 'arvt-style'; s.textContent = CSS; document.head.appendChild(s);
  }

  function row(name, val, ch, note) {
    return '<div class="row' + (ch ? ' ch' : '') + '"><span>' + name + '</span><span>' + val + (note ? '<small>' + note + '</small>' : '') + '</span></div>';
  }

  function mount(root, opt) {
    addStyle();
    var preset = PRESETS[opt.preset] ? opt.preset : 'timer', tl, pos = 0, timer = null;
    var el = document.createElement('div'); el.className = 'arvt' + (opt.record ? ' rec' : '');
    el.setAttribute('role', 'group'); el.setAttribute('aria-label', 'Trap entry and return, interactive figure');
    root.innerHTML = ''; root.appendChild(el);
    var opts = '';
    for (var p in PRESETS) opts += '<option value="' + p + '">' + PRESETS[p].name + '</option>';
    el.innerHTML = '<div class="top"><div class="ttl">Traps<small>entry, return and the double-trap rules</small></div>' +
      (opt.record ? '' : '<select class="pre" aria-label="scenario">' + opts + '</select>') + '</div>' +
      '<div class="grid"><ol class="steps" aria-label="Steps: choose one to jump to it"></ol><div class="state"></div></div><div class="say" aria-live="polite"></div>' +
      (opt.record ? '<div class="foot">aRVern &middot; traps &middot; interactive on the documentation website</div>' :
      '<div class="bot"><div class="ctl"><button data-a="reset" title="Restart" aria-label="Restart">&#x23EE;</button><button data-a="back" title="Step back" aria-label="Step back">&#x25C0;</button>' +
      '<button data-a="step">Step &#x25B6;</button><button data-a="play">Play</button></div></div>');

    function rebuild() { tl = timeline(preset); pos = 0; }
    function draw() {
      var st = tl[pos], s = st.s, pv = st.prev || s, P = PRESETS[preset];
      var foc = document.activeElement, fi = foc && el.contains(foc) && foc.getAttribute('data-f');
      el.querySelector('.steps').innerHTML = tl.map(function (t, i) {
        var cls = i < pos ? 'done' : i === pos ? 'cur' : '';
        if (opt.record) return '<li data-i="' + i + '" class="' + cls + '">' + t.label + '</li>';
        return '<li data-i="' + i + '" class="b ' + cls + '"><button type="button" data-f="s' + i + '"' + (i === pos ? ' aria-current="step"' : '') +
          ' aria-label="Step ' + (i + 1) + ': ' + t.label + '">' + t.label + '</button></li>';
      }).join('');
      if (fi) { var nf = el.querySelector('[data-f="' + fi + '"]'); if (nf) nf.focus(); }
      function c(k) { return st.prev && pv[k] !== s[k]; }
      var h = '<div class="hart"><span class="priv ' + s.priv + '">' + s.priv + '-mode</span><span class="pc">pc <b>' + hex(s.pc) + '</b>' +
        (s.pc === MTVEC ? ' = mtvec' : s.pc === NMVEC ? ' = marv_nmvec' : '') + '</span>' + (s.lockup ? '<span class="lock">lockup_o = 1</span>' : '') +
        '<span class="pc">' + (P.su ? 'SU_MODE_EN = 1' : 'M-only build') + '</span></div><div class="csr">';
      h += '<div class="grp"><h4>mstatus / mstatush</h4>' + row('MIE', s.MIE, c('MIE'), 'interrupts on') + row('MPIE', s.MPIE, c('MPIE'), 'MIE before trap') +
        row('MPP', s.MPP, c('MPP'), 'mode before trap') + row('MDT', s.MDT, c('MDT'), 'trap into M = double') + '</div>';
      h += '<div class="grp"><h4>machine trap</h4>' + row('mepc', s.trapped ? hex(s.mepc) : '&ndash;', c('mepc')) +
        row('mcause', s.mcause === null ? '&ndash;' : hex(s.mcause), c('mcause'), s.mcause !== null ? CAUSES[s.mcause] || '' : '') +
        row('mtval', s.trapped ? hex(s.mtval) : '&ndash;', c('mtval')) + '</div>';
      h += '<div class="grp"><h4>resumable NMI</h4>' + row('NMIE', s.NMIE, c('NMIE'), 'NMI deliverable') + row('MNPP', s.MNPP, c('MNPP')) +
        row('mnepc', s.mncause === null ? '&ndash;' : hex(s.mnepc), c('mnepc')) +
        row('mncause', s.mncause === null ? '&ndash;' : hex(s.mncause), c('mncause'), s.mncause !== null ? (s.mncause >>> 31 ? CAUSES[s.mncause] || 'RNMI' : 'double trap: ' + (CAUSES[s.mncause] || s.mncause)) : '') + '</div>';
      h += '<div class="grp"><h4>vectors</h4>' + row('mtvec', hex(MTVEC), false, '+8') + row('marv_nmvec', hex(NMVEC), false, '+4') +
        (s.eaddr !== null ? row('marv_epc', hex(s.epc), c('epc'), 'what faulted') + row('marv_eaddr', hex(s.eaddr), c('eaddr'), 'where') + row('marv_estat', s.estat, c('estat')) : '') + '</div>';
      el.querySelector('.state').innerHTML = h + '</div>';
      el.querySelector('.say').innerHTML = st.text;
      var pb = el.querySelector('[data-a=play]'); if (pb) pb.textContent = timer ? 'Pause' : 'Play';
    }
    function stop() { if (timer) { clearTimeout(timer); timer = null; } }
    function tick() { if (pos >= tl.length - 1) { stop(); draw(); return; } pos++; draw(); timer = setTimeout(tick, 3200); }
    rebuild();
    if (opt.record) {
      if (opt.count) root.setAttribute('data-count', tl.length);
      pos = Math.max(0, Math.min(opt.frame || 0, tl.length - 1)); draw(); return;
    }
    el.addEventListener('click', function (e) {
      var li = e.target.closest('li[data-i]'); if (li) { stop(); pos = +li.getAttribute('data-i'); draw(); return; }
      var b = e.target.closest('button'); if (!b) return;
      var a = b.getAttribute('data-a');
      if (a === 'reset') { stop(); pos = 0; }
      else if (a === 'back') { stop(); pos = Math.max(0, pos - 1); }
      else if (a === 'step') { stop(); pos = Math.min(tl.length - 1, pos + 1); }
      else if (a === 'play') { if (timer) stop(); else { if (pos >= tl.length - 1) pos = 0; timer = setTimeout(tick, 1200); } }
      draw();
    });
    var sel = el.querySelector('.pre'); sel.value = preset;
    sel.addEventListener('change', function () { stop(); preset = sel.value; rebuild(); draw(); });
    draw();
  }

  function init() {
    var q = {};
    location.search.replace(/[?&]([^=&]+)=([^&]*)/g, function (x, k, v) { q[k] = decodeURIComponent(v); });
    [].forEach.call(document.querySelectorAll('[data-arv-anim="trap-flow"]'), function (root) {
      if (root.getAttribute('data-mounted')) return;
      root.setAttribute('data-mounted', '1');
      mount(root, q.record ? { record: 1, preset: q.preset, frame: +q.frame || 0, count: !!q.count }
                           : { preset: root.getAttribute('data-preset') || 'timer' });
    });
  }
  if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', init); else init();
})();
