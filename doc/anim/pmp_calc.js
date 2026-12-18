/*
 * Interactive PMP encoder and checker, for the aRVern software guide (§12).
 *
 * Mounts on every element with data-arv-anim="pmp-calc". Self-contained.
 * Encoder: a region and its permissions -> pmpaddr / pmpcfg values (NA4, NAPOT,
 * or TOR over two entries; granularity G = 0), with the assembly to write them.
 * Checker: an access tried against an example policy, with the rules of §12: the
 * lowest-numbered matching entry decides, an unlocked entry does not bind M-mode,
 * and an S/U access that matches nothing is denied (M-mode allowed, MMWP = 0).
 *
 * Record mode (for the GIF on GitHub): ?record=1&frame=N draws one of the demo
 * states; &count=1 writes their number into data-count.
 */
(function () {
  'use strict';

  function hex(v, d) { var s = (v >>> 0).toString(16).toUpperCase(); while (s.length < (d || 8)) s = '0' + s; return '0x' + s; }
  function pow2(n) { return n > 0 && (n & (n - 1)) === 0; }
  function parse(s) { s = String(s).trim().replace(/_/g, ''); var v = /^0x/i.test(s) ? parseInt(s, 16) : parseInt(s, 10); return isNaN(v) ? null : v >>> 0; }
  function parseSize(s) {
    var m = String(s).trim().match(/^(0x[0-9a-f]+|\d+)\s*(k|kb|kib|m|mb|mib|g|gb|gib)?$/i);
    if (!m) return null;
    var v = parse(m[1]); if (v === null) return null;
    var u = (m[2] || '').toLowerCase();
    return v * (u[0] === 'k' ? 1024 : u[0] === 'm' ? 1048576 : u[0] === 'g' ? 1073741824 : 1);
  }
  function human(n) { return n >= 1048576 && n % 1048576 === 0 ? n / 1048576 + ' MB' : n >= 1024 && n % 1024 === 0 ? n / 1024 + ' KB' : n + ' B'; }
  var ANAME = ['OFF', 'TOR', 'NA4', 'NAPOT'];

  function encode(base, size, r, w, x, l, idx) {
    var res = { err: null, warn: null, entries: [] };
    if (base === null || size === null || size === 0) { res.err = 'Enter a base address and a size.'; return res; }
    if (base % 4 || size % 4) { res.err = 'PMP works on 4-byte granules: the base and the size must be multiples of 4.'; return res; }
    if (base + size > 0x100000000) { res.err = 'The region runs past the end of the 32-bit address space.'; return res; }
    var perm = (r ? 1 : 0) | (w ? 2 : 0) | (x ? 4 : 0) | (l ? 0x80 : 0);
    if (w && !r) res.warn = 'W without R is a reserved encoding (with Smepmp MML it marks a shared region instead).';
    if (size === 4) {
      res.entries.push({ i: idx, a: 2, addr: base >>> 2, cfg: perm | (2 << 3), why: 'A 4-byte region: NA4 (available because G = 0).' });
    } else if (pow2(size) && base % size === 0) {
      var ones = size / 8 - 1;
      res.entries.push({ i: idx, a: 3, addr: ((base >>> 2) | ones) >>> 0, cfg: perm | (3 << 3), ones: Math.log2(size) - 3,
        why: 'A naturally aligned power of two: NAPOT, one entry. The size is in the trailing ones of pmpaddr: ' + (Math.log2(size) - 3) + ' trailing 1' + (Math.log2(size) - 3 === 1 ? '' : 's') + ' = ' + human(size) + '.' });
    } else {
      if (base + size === 0x100000000) { res.err = 'A TOR region cannot end at the 4 GB boundary on aRVern: its top would need pmpaddr = 0x40000000, and pmpaddr[31:30] are read-only 0. End it at a lower address, or use a NAPOT region.'; return res; }
      if (idx === 0) { res.err = 'This region needs TOR, which takes its lower bound from the entry below: choose an entry above 0 (entry 0 TOR always starts at address 0).'; return res; }
      res.entries.push({ i: idx - 1, a: 0, addr: base >>> 2, cfg: 0, why: 'Lower bound only (A = OFF): TOR takes it from the neighbouring register.' });
      res.entries.push({ i: idx, a: 1, addr: ((base + size) >>> 2) >>> 0, cfg: perm | (1 << 3),
        why: (pow2(size) ? 'A power of two, but not aligned to its size' : 'Not a power of two') + ': TOR over two entries, [pmpaddr' + (idx - 1) + ', pmpaddr' + idx + ').' });
    }
    return res;
  }

  /* ---- example policy for the checker ---- */
  var POLICY = [
    { i: 0, a: 3, lo: 0x80000400, hi: 0x80000410, r: 1, w: 0, x: 0, l: 1, desc: 'Locked boot constants (16 B, read-only)' },
    { i: 1, a: 0, lo: 0, hi: 0, bound: 0x20000000, desc: 'OFF: pmpaddr1 = 0x08000000, the lower bound of entry 2' },
    { i: 2, a: 1, lo: 0x20000000, hi: 0x20006000, r: 1, w: 0, x: 1, l: 0, desc: 'Application code, 24 KB (TOR, read + execute)' },
    { i: 3, a: 3, lo: 0x80000000, hi: 0x80010000, r: 1, w: 1, x: 0, l: 0, desc: 'Application data (64 KB, read + write)' }
  ];
  function check(addr, type, mode) {
    for (var k = 0; k < POLICY.length; k++) {
      var e = POLICY[k];
      if (e.a === 0) continue;
      if (addr >= e.lo && addr < e.hi) {
        if (mode === 'M' && !e.l) return { hit: k, ok: true, why: 'Entry ' + e.i + ' matches but is not locked: an unlocked rule does not bind M-mode, so the access is allowed.' };
        var ok = type === 'R' ? e.r : type === 'W' ? e.w : e.x;
        return { hit: k, ok: !!ok, why: 'Entry ' + e.i + ' is the lowest-numbered match' + (e.l ? ' (locked: it binds M-mode too)' : '') + '. It ' + (ok ? 'grants' : 'does not grant') + ' ' +
          (type === 'R' ? 'read' : type === 'W' ? 'write' : 'execute') + (ok ? '.' : ': the access faults (cause ' + (type === 'R' ? 5 : type === 'W' ? 7 : 1) + ', mtval = the address).') };
      }
    }
    return mode === 'M' ? { hit: -1, ok: true, why: 'No entry matches. Machine mode is allowed (mseccfg.MMWP = 0).' }
      : { hit: -1, ok: false, why: 'No entry matches, and an S/U access that matches nothing is denied: cause ' + (type === 'R' ? 5 : type === 'W' ? 7 : 1) + ', mtval = the address.' };
  }

  var DEMOS = [
    { base: '0x80000400', size: '16', r: 1, w: 0, x: 0, l: 1, idx: 0, addr: '0x80000404', type: 'W', mode: 'M' },
    { base: '0x80000000', size: '64K', r: 1, w: 1, x: 0, l: 0, idx: 3, addr: '0x80008000', type: 'W', mode: 'U' },
    { base: '0x20000000', size: '0x6000', r: 1, w: 0, x: 1, l: 0, idx: 2, addr: '0x20009000', type: 'X', mode: 'U' },
    { base: '0x20000000', size: '0x6000', r: 1, w: 0, x: 1, l: 0, idx: 2, addr: '0x20004000', type: 'X', mode: 'M' }
  ];

  /* ---- styles ---- */
  var CSS = [
    '.arvm{--c-bg:var(--bg2,#101725);--c-card:var(--card,#172033);--c-line:var(--line,#2a3a57);--c-fg:var(--fg,#e6eaf2);--c-mu:var(--muted,#9aa6bd);--c-ok:#4ade80;--c-ko:#f87171;',
    'background:var(--c-bg);color:var(--c-fg);border:1px solid var(--c-line);border-radius:12px;padding:16px 18px;',
    'font:14px/1.5 Inter,-apple-system,BlinkMacSystemFont,"Segoe UI",Helvetica,Arial,sans-serif;max-width:820px}',
    '.arvm *{box-sizing:border-box}.arvm table{width:100%;font-size:12.5px;border-collapse:collapse}.arvm th,.arvm td{border:0;background:none;text-align:left;padding:4px 6px}',
    '.arvm code,.arvm .mono{font:12.5px ui-monospace,Menlo,monospace}',
    '.arvm h4{margin:0 0 8px;font-size:12px;letter-spacing:.1em;text-transform:uppercase;color:var(--tan,#d9b48f)}',
    '.arvm .card{border:1px solid var(--c-line);border-radius:10px;padding:12px 14px;background:#131c2d;margin-bottom:12px}',
    '.arvm .ttl{font-weight:700;font-size:15px;margin-bottom:10px}.arvm .ttl small{color:var(--c-mu);font-weight:400;margin-left:8px}',
    '.arvm .in{display:flex;flex-wrap:wrap;gap:10px 14px;align-items:center;font-size:13px;color:var(--c-mu)}',
    '.arvm input[type=text],.arvm select{font:12.5px ui-monospace,Menlo,monospace;color:var(--c-fg);background:var(--c-card);border:1px solid var(--c-line);border-radius:7px;padding:4px 8px;width:120px}',
    '.arvm select{width:auto}.arvm label{display:inline-flex;align-items:center;gap:4px;cursor:pointer}',
    '.arvm .out{margin-top:10px;display:grid;gap:8px}',
    '.arvm .ent{border:1px solid var(--c-line);border-radius:8px;padding:8px 10px;background:var(--c-card)}',
    '.arvm .ent .h{display:flex;flex-wrap:wrap;gap:6px 16px;font:12.5px ui-monospace,Menlo,monospace}',
    '.arvm .ent .h b{color:var(--blue,#7cc0ea);font-weight:600}.arvm .ent .why{color:var(--c-mu);font-size:12.5px;margin-top:4px}',
    '.arvm .bits{display:flex;gap:1px;margin-top:6px;flex-wrap:wrap}.arvm .bits span{width:15px;text-align:center;font:10.5px/18px ui-monospace,Menlo,monospace;border-radius:2px;background:#0d1320;color:#8d9ab2}',
    '.arvm .bits span.one{background:#1f4a63;color:var(--fg,#e6eaf2)}.arvm .bits span.t{background:#5a4a2c;color:#ffe2bf}',
    '.arvm .bits.cfg span{width:auto;padding:0 6px}.arvm .bits.cfg span.on{background:#22513a;color:var(--fg,#e6eaf2)}',
    '.arvm .bl{color:var(--c-mu);font-size:11px;margin-top:3px}',
    '.arvm pre{margin:8px 0 0;padding:8px 10px;background:#0b111c;border:1px solid var(--c-line);border-radius:8px;font:12px/1.5 ui-monospace,Menlo,monospace;color:#cfd8e6;overflow-x:auto}',
    '.arvm .err{color:var(--c-ko);font-size:13px}.arvm .warn{color:#f0b46e;font-size:12.5px}',
    '.arvm tr.hit td{background:rgba(124,192,234,.14)}.arvm tr.hit td:first-child{box-shadow:inset 3px 0 0 var(--blue,#7cc0ea)}',
    '.arvm td.p{font:12px ui-monospace,Menlo,monospace}.arvm th{color:var(--c-mu);font-weight:600;font-size:11.5px}',
    '.arvm .res{margin-top:10px;padding:8px 12px;border-radius:0 8px 8px 0;background:var(--c-card);border-left:3px solid}',
    '.arvm .res.ok{border-color:var(--c-ok)}.arvm .res.ko{border-color:var(--c-ko)}.arvm .res b.ok{color:var(--c-ok)}.arvm .res b.ko{color:var(--c-ko)}',
    '.arvm .foot{margin-top:6px;color:var(--c-mu);font-size:12px;text-align:right}',
    '.arvm.rec{border-radius:0;border:0}',
    '.arvm :focus-visible{outline:2px solid var(--blue,#7cc0ea);outline-offset:2px}.arvm .seg button:focus-visible{outline-offset:-3px}',
    '.arvm .sr{position:absolute;width:1px;height:1px;overflow:hidden;clip:rect(0 0 0 0);white-space:nowrap}',
    '@media (prefers-reduced-motion:reduce){.arvm,.arvm *{transition:none!important;animation:none!important}}'
  ].join('');
  function addStyle() {
    if (document.getElementById('arvm-style')) return;
    var s = document.createElement('style'); s.id = 'arvm-style'; s.textContent = CSS; document.head.appendChild(s);
  }

  function addrBits(e) {
    var h = '<div class="bits">';
    for (var b = 31; b >= 0; b--) {
      var one = (e.addr >>> b) & 1, t = e.a === 3 && b < e.ones;
      h += '<span class="' + (t ? 't' : one ? 'one' : '') + '">' + one + '</span>';
    }
    return h + '</div><div class="bl">pmpaddr' + e.i + ' = address[33:2]' + (e.a === 3 ? (e.ones ? '; the ' + e.ones + ' trailing 1' + (e.ones > 1 ? 's' : '') + ' (tan) give the size' : '; no trailing 1 = 8 bytes') : '') + '</div>';
  }
  function cfgBits(e) {
    var c = e.cfg, f = [['L', 7], ['A=' + ANAME[(c >> 3) & 3], -1], ['X', 2], ['W', 1], ['R', 0]];
    return '<div class="bits cfg">' + f.map(function (x) {
      var on = x[1] < 0 ? ((c >> 3) & 3) !== 0 : (c >> x[1]) & 1;
      return '<span class="' + (on ? 'on' : '') + '">' + x[0] + '</span>';
    }).join('') + '</div>';
  }

  function mount(root, opt) {
    addStyle();
    var el = document.createElement('div'); el.className = 'arvm' + (opt.record ? ' rec' : '');
    el.setAttribute('role', 'group'); el.setAttribute('aria-label', 'PMP encoder and checker, interactive figure');
    root.innerHTML = ''; root.appendChild(el);
    var d = DEMOS[opt.record ? Math.max(0, Math.min(opt.frame || 0, DEMOS.length - 1)) : 0];
    var idxOpts = ''; for (var k = 0; k < 16; k++) idxOpts += '<option>' + k + '</option>';
    el.innerHTML = '<div class="ttl">PMP<small>encode a region, then try an access</small></div>' +
      '<div class="card"><h4>Encode a region</h4><div class="in">' +
      '<span>base <input type="text" name="base" aria-label="region base address"></span><span>size <input type="text" name="size" title="bytes; 16, 0x400, 64K or 1M" aria-label="region size in bytes (16, 0x400, 64K or 1M)"></span>' +
      '<label><input type="checkbox" name="r">R</label><label><input type="checkbox" name="w">W</label><label><input type="checkbox" name="x">X</label>' +
      '<label><input type="checkbox" name="l">L (lock)</label><span>entry <select name="idx" aria-label="PMP entry">' + idxOpts + '</select></span></div><div class="out enc"></div><div class="sr encsay" aria-live="polite"></div></div>' +
      '<div class="card"><h4>Try an access against an example policy</h4><table><tr><th>entry</th><th>A</th><th>range</th><th>L R W X</th><th>purpose</th></tr>' +
      POLICY.map(function (e) {
        return '<tr data-k="' + e.i + '"><td class="p">' + e.i + '</td><td class="p">' + ANAME[e.a] + '</td><td class="p">' + (e.a ? hex(e.lo) + ' &ndash; ' + hex(e.hi - 1) : 'bound ' + hex(e.bound)) + '</td><td class="p">' +
          (e.a ? (e.l ? 'L' : '&middot;') + ' ' + (e.r ? 'R' : '&middot;') + ' ' + (e.w ? 'W' : '&middot;') + ' ' + (e.x ? 'X' : '&middot;') : '') + '</td><td>' + e.desc + '</td></tr>';
      }).join('') + '</table><div class="in" style="margin-top:10px"><span>address <input type="text" name="addr" aria-label="address to check"></span>' +
      '<span>access <select name="type" aria-label="access type"><option value="R">read</option><option value="W">write</option><option value="X">execute</option></select></span>' +
      '<span>mode <select name="mode" aria-label="privilege mode"><option value="M">M</option><option value="S">S</option><option value="U">U</option></select></span></div><div class="chk" aria-live="polite"></div></div>' +
      (opt.record ? '<div class="foot">aRVern &middot; PMP &middot; interactive on the documentation website</div>' : '');

    function q(n) { return el.querySelector('[name=' + n + ']'); }
    q('base').value = d.base; q('size').value = d.size; q('r').checked = !!d.r; q('w').checked = !!d.w; q('x').checked = !!d.x; q('l').checked = !!d.l;
    q('idx').value = String(d.idx); q('addr').value = d.addr; q('type').value = d.type; q('mode').value = d.mode;

    function draw() {
      var res = encode(parse(q('base').value), parseSize(q('size').value), q('r').checked, q('w').checked, q('x').checked, q('l').checked, +q('idx').value);
      var h = '';
      if (res.err) h = '<div class="err">' + res.err + '</div>';
      else {
        res.entries.forEach(function (e) {
          h += '<div class="ent"><div class="h"><span>pmpaddr' + e.i + ' = <b>' + hex(e.addr) + '</b></span><span>pmp' + e.i + 'cfg = <b>' + hex(e.cfg, 2) + '</b> (' + ANAME[e.a] + ', byte ' + (e.i % 4) + ' of pmpcfg' + Math.floor(e.i / 4) + ')</span></div>' +
            addrBits(e) + cfgBits(e) + '<div class="why">' + e.why + '</div></div>';
        });
        var asm = '';
        res.entries.forEach(function (e) {
          var sh = (e.i % 4) * 8;
          var cr = 'pmpcfg' + Math.floor(e.i / 4);
          asm += '    li   t0, ' + hex(e.addr) + '\n    csrw pmpaddr' + e.i + ', t0\n';
          asm += '    li   t0, ' + hex((0xFF << sh) >>> 0) + '       # entry ' + e.i + ' = byte ' + (e.i % 4) + ' of ' + cr + '\n    csrc ' + cr + ', t0\n';
          if (e.cfg) asm += '    li   t0, ' + hex((e.cfg << sh) >>> 0) + '\n    csrs ' + cr + ', t0\n';
        });
        h += '<pre>' + asm + '</pre>';
        if (res.warn) h += '<div class="warn">' + res.warn + '</div>';
        if (q('l').checked) h += '<div class="bl">Locked: the entry binds M-mode too, and its pmpcfg and pmpaddr' + (res.entries.length > 1 ? ' (and the lower bound)' : '') + ' become read-only until reset (unless mseccfg.RLB is set).</div>';
      }
      el.querySelector('.enc').innerHTML = h;
      el.querySelector('.encsay').textContent = res.err ? res.err : res.entries.map(function (e) { return 'pmpaddr' + e.i + ' = ' + hex(e.addr) + ', pmp' + e.i + 'cfg = ' + hex(e.cfg, 2); }).join('; ');
      var a = parse(q('addr').value), c = el.querySelector('.chk');
      [].forEach.call(el.querySelectorAll('tr[data-k]'), function (tr) { tr.classList.remove('hit'); });
      if (a === null) { c.innerHTML = '<div class="err">Enter an address.</div>'; return; }
      var r = check(a, q('type').value, q('mode').value);
      if (r.hit >= 0) el.querySelector('tr[data-k="' + POLICY[r.hit].i + '"]').classList.add('hit');
      c.innerHTML = '<div class="res ' + (r.ok ? 'ok' : 'ko') + '"><b class="' + (r.ok ? 'ok' : 'ko') + '">' + (r.ok ? 'Allowed' : 'Denied') + '.</b> ' + r.why + '</div>';
    }
    [].forEach.call(el.querySelectorAll('input,select'), function (i) { i.addEventListener('input', draw); i.addEventListener('change', draw); });
    if (opt.record && opt.count) root.setAttribute('data-count', DEMOS.length);
    draw();
  }

  function init() {
    var qs = {};
    location.search.replace(/[?&]([^=&]+)=([^&]*)/g, function (x, k, v) { qs[k] = decodeURIComponent(v); });
    [].forEach.call(document.querySelectorAll('[data-arv-anim="pmp-calc"]'), function (root) {
      if (root.getAttribute('data-mounted')) return;
      root.setAttribute('data-mounted', '1');
      mount(root, qs.record ? { record: 1, frame: +qs.frame || 0, count: !!qs.count } : {});
    });
  }
  if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', init); else init();
})();
