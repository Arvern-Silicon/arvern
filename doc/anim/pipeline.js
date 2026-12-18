/*
 * Interactive pipeline, for the aRVern microarchitecture documentation.
 *
 * Mounts on every element with data-arv-anim="pipeline". Self-contained. Short
 * programs run through IF / ID / EX / WB one cycle per step, with zero-wait-state
 * memories, following the core's rules (microarchitecture §2-§6):
 *  - EX->ID and WB->ID forwarding: an ALU result is usable by the next instruction;
 *  - a load followed by an instruction that uses its result costs one bubble (the
 *    use waits in ID for the WB->ID bypass); a store of that value costs none;
 *  - ALU and CSR results are written from EX, loads and stores finish in WB;
 *  - branches resolve in ID, dispatched as taken: the target is fetched in the
 *    branch's dispatch cycle (SINGLE_CYCLE_BRANCH = 1) or one cycle later (= 0);
 *  - a multi-cycle multiply holds ID until it is done.
 *
 * Record mode (for the GIF on GitHub): ?record=1&preset=P&scb=0|1&mul=N&frame=N;
 * &count=1 writes the number of steps into data-count.
 */
(function () {
  'use strict';

  function I(txt, kind, rd, rs, extra) {
    var o = { txt: txt, kind: kind, rd: rd || null, rs: rs || [] };
    for (var k in extra) o[k] = extra[k];
    return o;
  }
  var PRESETS = {
    alu: {
      name: 'Dependent ALU instructions',
      hint: 'Each instruction uses the result of the one before it: forwarding hides every dependency.',
      prog: function () { return [
        I('addi x5, x0, 3', 'alu', 'x5', []),
        I('add  x6, x5, x5', 'alu', 'x6', ['x5']),
        I('sub  x7, x6, x5', 'alu', 'x7', ['x6', 'x5']),
        I('slli x8, x7, 2', 'alu', 'x8', ['x7']),
        I('xor  x9, x8, x6', 'alu', 'x9', ['x8', 'x6'])
      ]; }
    },
    load: {
      name: 'Load, then use',
      hint: 'A loaded value arrives in WB: the next instruction that computes with it waits one cycle. Storing it costs nothing.',
      prog: function () { return [
        I('lw   x5, 0(x10)', 'load', 'x5', ['x10']),
        I('add  x6, x5, x5', 'alu', 'x6', ['x5']),
        I('lw   x7, 4(x10)', 'load', 'x7', ['x10']),
        I('sw   x7, 0(x11)', 'store', null, ['x11'], { sd: 'x7' }),
        I('addi x10, x10, 8', 'alu', 'x10', ['x10'])
      ]; }
    },
    loop: {
      name: 'A loop (taken branch)',
      hint: 'The closing branch is taken: with SINGLE_CYCLE_BRANCH = 1 the loop runs without a bubble. Try 0.',
      prog: function () {
        var body = [
          I('lw   x5, 0(x10)', 'load', 'x5', ['x10']),
          I('addi x10, x10, 4', 'alu', 'x10', ['x10']),
          I('add  x6, x6, x5', 'alu', 'x6', ['x6', 'x5']),
          I('bne  x10, x11, loop', 'branch', null, ['x10', 'x11'], { taken: true })
        ];
        return body.concat(body.map(function (x) { var c = {}; for (var k in x) c[k] = x[k]; return c; }));
      }
    },
    mul: {
      name: 'A multiply',
      hint: 'MUL_TYPE 1, 2 or 3 gives a 1-, 4- or 16-cycle multiplier. The instructions behind it wait in ID.',
      prog: function () { return [
        I('mul  x5, x6, x7', 'mul', 'x5', ['x6', 'x7']),
        I('add  x8, x5, x9', 'alu', 'x8', ['x5', 'x9']),
        I('addi x9, x9, 1', 'alu', 'x9', ['x9']),
        I('sw   x8, 0(x10)', 'store', null, ['x10'], { sd: 'x8' })
      ]; }
    }
  };

  /* ---- schedule ---- */
  function schedule(prog, scb, mulN) {
    var rows = [], ifc = 0, prev = null;
    prog.forEach(function (ins, i) {
      var r = { ins: ins, IF: ifc };
      var e = prev ? Math.max(ifc + 1, prev.d + 1) : ifc + 1, d = e, why = null, fwd = [];
      if (prev && prev.ins.kind === 'mul' && d < prev.d + prev.lat) { d = prev.d + prev.lat; why = 'mul'; }
      if (prev && prev.ins.kind === 'load' && ins.rs.indexOf(prev.ins.rd) >= 0 && d < prev.d + 2) { d = prev.d + 2; why = 'load'; }
      r.e = e; r.d = d; r.why = why;
      r.lat = ins.kind === 'mul' ? mulN : 1;
      r.exS = d + 1; r.exE = d + r.lat;
      r.wb = (ins.kind === 'load' || ins.kind === 'store') ? r.exE + 1 : null;
      // where each source operand comes from at dispatch
      ins.rs.forEach(function (reg) {
        for (var k = rows.length - 1; k >= 0; k--) {
          var p = rows[k];
          if (p.squash || p.ins.rd !== reg) continue;
          var doneAt = p.wb !== null && p.ins.kind === 'load' ? p.wb : p.exE;
          if (d === p.exE && p.ins.kind !== 'load') fwd.push({ reg: reg, from: 'EX', by: p.ins.txt });
          else if (p.ins.kind === 'load' && d === p.wb) fwd.push({ reg: reg, from: 'WB', by: p.ins.txt });
          break;
        }
      });
      if (ins.sd && prev && prev.ins.kind === 'load' && prev.ins.rd === ins.sd) fwd.push({ reg: ins.sd, from: 'LSU', by: prev.ins.txt });
      r.fwd = fwd;
      rows.push(r);
      if (ins.kind === 'branch' && ins.taken) {
        if (scb) ifc = d;
        else {
          rows.push({ squash: true, ins: { txt: '(next in sequence)', kind: 'squash' }, IF: d, e: d + 1, d: d, exS: 0, exE: -1, wb: null, fwd: [] });
          ifc = d + 1;
        }
      } else ifc = Math.max(ifc + 1, e);
      prev = r;
    });
    var last = 0;
    rows.forEach(function (r) { last = Math.max(last, r.wb !== null ? r.wb : r.exE, r.IF + 1); });
    return { rows: rows, cycles: last + 1 };
  }

  function stageAt(r, c) {
    if (r.squash) return c === r.IF ? 'IF' : c === r.IF + 1 ? 'X' : '';
    if (c === r.IF) return 'IF';
    if (c > r.IF && c < r.e) return 'buf';
    if (c >= r.e && c <= r.d) return c < r.d ? 'stall' : 'ID';
    if (c >= r.exS && c <= r.exE) return 'EX';
    if (r.wb !== null && c === r.wb) return 'WB';
    return '';
  }

  function narrate(S, c, opt) {
    if (c < 0) return 'Press <b>Step</b> or <b>Play</b>: one step is one clock cycle. Instructions enter at IF and move right; ' +
      'the colour shows the stage each one is in.';
    var out = [];
    S.rows.forEach(function (r) {
      if (r.squash) {
        if (c === r.IF + 1) out.push('The instruction fetched behind the branch is <b class="ko">squashed</b>: the branch word was registered before decoding, so its target is fetched only now.');
        return;
      }
      var t = '<code>' + r.ins.txt.replace(/\s+/g, ' ') + '</code>';
      if (c >= r.e && c < r.d) {
        if (r.why === 'load') out.push(t + ' <b class="ko">waits in ID</b>: its operand comes from the load just ahead, which only returns its data in WB.');
        else out.push(t + ' <b class="ko">waits in ID</b>: the ' + opt.mul + '-cycle multiplier is still busy in EX.');
      }
      if (c === r.d) {
        r.fwd.forEach(function (f) {
          if (f.from === 'EX') out.push(t + ' takes <code>' + f.reg + '</code> from the instruction in EX (<b class="ok">EX&rarr;ID bypass</b>): no wait.');
          if (f.from === 'WB') out.push(t + ' takes <code>' + f.reg + '</code> from the load in WB (<b class="ok">WB&rarr;ID bypass</b>).');
        });
        if (r.ins.kind === 'branch') out.push(opt.scb ? t + ' is decoded and dispatched as taken: its target goes out on the instruction bus <b class="ok">in this same cycle</b>, no bubble. The comparison runs next cycle in EX and confirms it.'
          : t + ' is dispatched as taken. Its word was registered before decoding, so the target is fetched <b class="ko">one cycle later</b>.');
        if (r.ins.kind === 'mul' && opt.mul > 1) out.push(t + ' enters a ' + opt.mul + '-cycle multiplier.');
      }
      if (c === r.exS && r.ins.kind === 'store' && r.fwd.some(function (f) { return f.from === 'LSU'; }))
        out.push(t + ' takes its data straight from the load ahead, inside the LSU: <b class="ok">no bubble</b>.');
      if (c === r.exE && (r.ins.kind === 'alu' || r.ins.kind === 'mul')) out.push(t + ' writes its result in EX.');
      if (r.wb !== null && c === r.wb && r.ins.kind === 'load') out.push(t + ' returns its data in WB and writes the register.');
    });
    if (!out.length) out.push('No hazard in this cycle: every instruction moves one stage on.');
    return out.slice(0, 3).join(' ');
  }

  /* ---- styles ---- */
  var CSS = [
    '.arvp{--c-bg:var(--bg2,#101725);--c-card:var(--card,#172033);--c-line:var(--line,#2a3a57);--c-fg:var(--fg,#e6eaf2);--c-mu:var(--muted,#9aa6bd);--c-ok:#4ade80;--c-ko:#f87171;',
    '--s-if:#1f4a63;--s-id:#5a4a2c;--s-ex:#22513a;--s-wb:#4a3563;',
    'background:var(--c-bg);color:var(--c-fg);border:1px solid var(--c-line);border-radius:12px;padding:16px 18px;',
    'font:14px/1.5 Inter,-apple-system,BlinkMacSystemFont,"Segoe UI",Helvetica,Arial,sans-serif;max-width:820px}',
    '.arvp *{box-sizing:border-box}.arvp table{width:auto;font-size:inherit;border-collapse:separate;border-spacing:2px}.arvp th,.arvp td{border:0;background:none;padding:0}',
    '.arvp code{font:12.5px ui-monospace,Menlo,monospace;background:var(--c-card);padding:1px 5px;border-radius:4px}',
    '.arvp .top{display:flex;flex-wrap:wrap;gap:10px 16px;align-items:center;justify-content:space-between;margin-bottom:12px}',
    '.arvp .ttl{font-weight:700;font-size:15px}.arvp .ttl small{color:var(--c-mu);font-weight:400;margin-left:8px}',
    '.arvp .opts{display:flex;gap:12px;align-items:center;flex-wrap:wrap;font-size:12.5px;color:var(--c-mu)}',
    '.arvp .seg{display:inline-flex;border:1px solid var(--c-line);border-radius:8px;overflow:hidden;margin-left:6px;vertical-align:middle}',
    '.arvp button,.arvp select{font:inherit;color:var(--c-fg);background:var(--c-card);border:1px solid var(--c-line);border-radius:7px;padding:4px 10px}',
    '.arvp button{cursor:pointer}.arvp button:hover{border-color:var(--blue,#7cc0ea)}',
    '.arvp .seg button{border:0;border-radius:0;border-right:1px solid var(--c-line);padding:3px 9px}.arvp .seg button:last-child{border-right:0}',
    '.arvp .seg button.on{background:var(--blue,#7cc0ea);color:var(--bg,#0b0f17);font-weight:600}',
    /* stage boxes */
    '.arvp .stages{display:grid;grid-template-columns:repeat(4,1fr);gap:8px;margin-bottom:14px}',
    '.arvp .st{border:1px solid var(--c-line);border-radius:10px;padding:8px 10px;min-height:62px;background:var(--c-card)}',
    '.arvp .st b{display:block;font-size:11px;letter-spacing:.12em;color:var(--c-mu)}.arvp .st span{font:12.5px ui-monospace,Menlo,monospace}',
    '.arvp .st.if{border-top:3px solid var(--blue,#7cc0ea)}.arvp .st.id{border-top:3px solid var(--tan,#d9b48f)}.arvp .st.ex{border-top:3px solid var(--c-ok)}.arvp .st.wb{border-top:3px solid #b794f4}',
    '.arvp .st .w{color:var(--c-ko)}.arvp .st .e{color:#4a5874}',
    /* chart */
    '.arvp .chart{overflow-x:auto}',
    '.arvp th{font:600 10.5px ui-monospace,Menlo,monospace;color:var(--c-mu);text-align:center;height:18px}',
    '.arvp th.cur{color:var(--c-fg)}',
    '.arvp td.in{font:12.5px ui-monospace,Menlo,monospace;white-space:pre;padding-right:10px;color:var(--c-fg)}',
    '.arvp td.in.sq{color:#5d6b86;font-style:italic}',
    '.arvp td.c{width:34px;min-width:34px;height:24px;text-align:center;font:600 10.5px ui-monospace,Menlo,monospace;border-radius:4px;color:var(--fg,#e6eaf2)}',
    '.arvp td.c.future{opacity:0}',
    '.arvp td.IF{background:var(--s-if)}.arvp td.ID{background:var(--s-id)}.arvp td.EX{background:var(--s-ex)}.arvp td.WB{background:var(--s-wb)}',
    '.arvp td.stall{background:repeating-linear-gradient(45deg,#4a2525,#4a2525 4px,#3a1d1d 4px,#3a1d1d 8px);color:#fecaca}',
    '.arvp td.buf{color:#5d6b86}.arvp td.X{color:var(--c-ko)}',
    '.arvp td.now{box-shadow:0 0 0 2px var(--fg,#e6eaf2) inset}',
    '.arvp .say{margin:12px 0 10px;padding:10px 12px;border-left:3px solid var(--blue,#7cc0ea);background:var(--c-card);border-radius:0 8px 8px 0;min-height:66px}',
    '.arvp .ok{color:var(--c-ok)}.arvp .ko{color:var(--c-ko)}',
    '.arvp .bot{display:flex;flex-wrap:wrap;gap:8px 14px;align-items:center;justify-content:space-between}',
    '.arvp .ctl{display:flex;gap:6px;flex-wrap:wrap;align-items:center}',
    '.arvp .tally{color:var(--c-mu);font-size:13px}.arvp .tally b{color:var(--c-fg)}',
    '.arvp .hint{color:var(--c-mu);font-size:12.5px;margin-top:6px}',
    '.arvp .key{display:flex;gap:12px;flex-wrap:wrap;color:var(--c-mu);font-size:11.5px;margin-top:10px}',
    '.arvp .key i{display:inline-block;width:12px;height:12px;border-radius:3px;vertical-align:-2px;margin-right:4px}',
    '.arvp .foot{margin-top:10px;color:var(--c-mu);font-size:12px;text-align:right}',
    '.arvp.rec{border-radius:0;border:0}',
    '.arvp :focus-visible{outline:2px solid var(--blue,#7cc0ea);outline-offset:2px}.arvp .seg button:focus-visible{outline-offset:-3px}',
    '.arvp .sr{position:absolute;width:1px;height:1px;overflow:hidden;clip:rect(0 0 0 0);white-space:nowrap}',
    '@media (prefers-reduced-motion:reduce){.arvp,.arvp *{transition:none!important;animation:none!important}}'
  ].join('');
  function addStyle() {
    if (document.getElementById('arvp-style')) return;
    var s = document.createElement('style'); s.id = 'arvp-style'; s.textContent = CSS; document.head.appendChild(s);
  }

  function mount(root, opt) {
    addStyle();
    var preset = PRESETS[opt.preset] ? opt.preset : 'load', scb = opt.scb === 0 ? 0 : 1, mul = [1, 4, 16].indexOf(opt.mul) >= 0 ? opt.mul : 4;
    var S, c = -1, timer = null;
    var el = document.createElement('div'); el.className = 'arvp' + (opt.record ? ' rec' : '');
    el.setAttribute('role', 'group'); el.setAttribute('aria-label', 'Pipeline, interactive figure');
    root.innerHTML = ''; root.appendChild(el);
    var opts = '';
    for (var p in PRESETS) opts += '<option value="' + p + '">' + PRESETS[p].name + '</option>';
    el.innerHTML = '<div class="top"><div class="ttl">Pipeline<small>IF &rarr; ID &rarr; EX &rarr; WB, zero-wait-state memories</small></div>' +
      '<div class="opts"><span>SINGLE_CYCLE_BRANCH<span class="seg" data-g="scb" role="group" aria-label="SINGLE_CYCLE_BRANCH"><button data-v="1">1</button><button data-v="0">0</button></span></span>' +
      '<span>MUL cycles<span class="seg" data-g="mul" role="group" aria-label="multiplier cycles"><button data-v="1">1</button><button data-v="4">4</button><button data-v="16">16</button></span></span></div></div>' +
      '<div class="stages"></div><div class="chart"></div>' +
      '<div class="key"><span><i style="background:#1f4a63"></i>IF fetch</span><span><i style="background:#5a4a2c"></i>ID decode</span>' +
      '<span><i style="background:#22513a"></i>EX execute</span><span><i style="background:#4a3563"></i>WB load/store data</span>' +
      '<span><i style="background:#4a2525"></i>stalled in ID</span><span>&middot;&middot; waiting in the fetch buffer</span></div>' +
      '<div class="say" aria-live="polite"></div>' +
      (opt.record ? '<div class="tally"></div><div class="foot">aRVern &middot; pipeline &middot; interactive on the documentation website</div>' :
      '<div class="bot"><div class="ctl"><button data-a="reset" title="Restart" aria-label="Restart">&#x23EE;</button><button data-a="back" title="Step back" aria-label="Step back">&#x25C0;</button>' +
      '<button data-a="step">Step &#x25B6;</button><button data-a="play">Play</button><span class="tally"></span></div>' +
      '<div class="ctl"><select class="pre" aria-label="program">' + opts + '</select></div></div><div class="hint"></div>') +
'';

    function rebuild() { S = schedule(PRESETS[preset].prog(), scb, mul); c = -1; }
    function draw() {
      var stg = { IF: [], ID: [], EX: [], WB: [] };
      S.rows.forEach(function (r) {
        var s = c >= 0 ? stageAt(r, c) : '';
        if (s === 'IF') stg.IF.push(r); else if (s === 'ID' || s === 'stall') stg.ID.push({ r: r, w: s === 'stall' });
        else if (s === 'EX') stg.EX.push(r); else if (s === 'WB') stg.WB.push(r);
      });
      function box(cls, name, items, fmt) {
        return '<div class="st ' + cls + '"><b>' + name + '</b>' + (items.length ? items.map(fmt).join('<br>') : '<span class="e">&ndash;</span>') + '</div>';
      }
      var txt = function (r) { return '<span>' + r.ins.txt.replace(/\s+/g, ' ') + '</span>'; };
      el.querySelector('.stages').innerHTML = box('if', 'IF', stg.IF, txt) +
        box('id', 'ID', stg.ID, function (o) { return '<span' + (o.w ? ' class="w"' : '') + '>' + o.r.ins.txt.replace(/\s+/g, ' ') + (o.w ? ' (waits)' : '') + '</span>'; }) +
        box('ex', 'EX', stg.EX, txt) + box('wb', 'WB', stg.WB, txt);
      var h = '<table><tr><th></th>';
      for (var k = 0; k < S.cycles; k++) h += '<th' + (k === c ? ' class="cur"' : '') + '>' + k + '</th>';
      h += '</tr>';
      S.rows.forEach(function (r) {
        h += '<tr><td class="in' + (r.squash ? ' sq' : '') + '">' + r.ins.txt + '</td>';
        for (var k = 0; k < S.cycles; k++) {
          var s = stageAt(r, k), lab = s === 'stall' ? 'ID' : s === 'buf' ? '&middot;&middot;' : s === 'X' ? '&times;' : s;
          h += '<td class="c ' + s + (k > c ? ' future' : '') + (k === c && s ? ' now' : '') + '">' + (k <= c ? lab : '') + '</td>';
        }
        h += '</tr>';
      });
      el.querySelector('.chart').innerHTML = h + '</table>';
      el.querySelector('.say').innerHTML = narrate(S, c, { scb: scb, mul: mul });
      var n = S.rows.filter(function (r) { return !r.squash; }).length;
      var done = S.rows.filter(function (r) { return !r.squash && c >= (r.wb !== null ? r.wb : r.exE); }).length;
      el.querySelector('.tally').innerHTML = '&nbsp;cycle <b>' + Math.max(c, 0) + '</b> &middot; <b>' + done + '</b>/' + n + ' instructions done' +
        (c >= S.cycles - 1 ? ' &middot; <b>' + S.cycles + '</b> cycles in all' : '');
      [].forEach.call(el.querySelectorAll('.seg button'), function (b) {
        var g = b.parentNode.getAttribute('data-g'), v = +b.getAttribute('data-v');
        b.classList.toggle('on', g === 'scb' ? v === scb : v === mul); b.setAttribute('aria-pressed', String(!!(g === 'scb' ? v === scb : v === mul))); 
      });
      var kinds = S.rows.map(function (r) { return r.ins.kind; });
      [['scb', 'branch'], ['mul', 'mul']].forEach(function (x) {
        var sg = el.querySelector('[data-g=' + x[0] + ']'), used = kinds.indexOf(x[1]) >= 0;
        sg.style.opacity = used ? '' : '.45'; sg.title = used ? '' : 'no effect on this program';
      });
      var hn = el.querySelector('.hint'); if (hn) hn.textContent = PRESETS[preset].hint;
      var pb = el.querySelector('[data-a=play]'); if (pb) pb.textContent = timer ? 'Pause' : 'Play';
    }
    function stop() { if (timer) { clearTimeout(timer); timer = null; } }
    function tick() { if (c >= S.cycles - 1) { stop(); draw(); return; } c++; draw(); timer = setTimeout(tick, 1500); }

    rebuild();
    if (opt.record) {
      if (opt.count) root.setAttribute('data-count', S.cycles + 1);
      c = Math.min((opt.frame || 0) - 1, S.cycles - 1); draw(); return;
    }
    el.addEventListener('click', function (e) {
      var b = e.target.closest('button'); if (!b) return;
      var a = b.getAttribute('data-a'), g = b.parentNode.getAttribute('data-g');
      if (g) { stop(); if (g === 'scb') scb = +b.getAttribute('data-v'); else mul = +b.getAttribute('data-v'); rebuild(); }
      else if (a === 'reset') { stop(); c = -1; }
      else if (a === 'back') { stop(); c = Math.max(-1, c - 1); }
      else if (a === 'step') { stop(); c = Math.min(S.cycles - 1, c + 1); }
      else if (a === 'play') { if (timer) stop(); else { if (c >= S.cycles - 1) c = -1; tick(); return; } }
      draw();
    });
    var sel = el.querySelector('.pre'); sel.value = preset;
    sel.addEventListener('change', function () { stop(); preset = sel.value; rebuild(); draw(); });
    draw();
  }

  function init() {
    var q = {};
    location.search.replace(/[?&]([^=&]+)=([^&]*)/g, function (x, k, v) { q[k] = decodeURIComponent(v); });
    [].forEach.call(document.querySelectorAll('[data-arv-anim="pipeline"]'), function (root) {
      if (root.getAttribute('data-mounted')) return;
      root.setAttribute('data-mounted', '1');
      mount(root, q.record ? { record: 1, preset: q.preset, scb: q.scb === '0' ? 0 : 1, mul: +q.mul || 4, frame: +q.frame || 0, count: !!q.count }
                           : { preset: root.getAttribute('data-preset') || 'load', scb: 1, mul: 4 });
    });
  }
  if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', init); else init();
})();
