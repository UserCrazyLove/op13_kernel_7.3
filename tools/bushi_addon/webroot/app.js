(() => {
  'use strict';

  const CTL = '/data/adb/modules/bushi_addon/bin/bushi_ctl.sh';
  const UFCS_MAX = 13700, PPS_MAX = 6000, SV_MAX = 11000, TTL = 15000;
  const $ = (id) => document.getElementById(id);
  const qsa = (sel, r = document) => r.querySelectorAll(sel);

  // ---- I18N & Theme ----
  let theme = localStorage.getItem('bushi_theme') || 'auto';
  if (!['auto', 'dark', 'light'].includes(theme)) theme = 'auto';
  let lang = localStorage.getItem('bushi_lang') || ((navigator.language || '').toLowerCase().startsWith('zh') ? 'zh' : 'en');
  if (lang !== 'zh' && lang !== 'en') lang = 'zh';

  const DICT = {
    zh: {
      nav_home: '仪表', nav_perf: '性能', nav_chg: '充电', nav_batt: '电池',
      h_power: '电源状态', batt_t: '电池温', shell_t: '壳温', cells_v: '双电芯', vbus_v: '总线',
      t_gpu: 'GPU 降压', t_sched: '调度与存储', t_mem: '内存与压缩', t_batt: '电池与解容',
      h_sys: '系统概览', kver: '内核', uptime: '运行', sleep_s: '深睡', mods_s: '组件',
      seg_gpu: 'GPU 降压', seg_sched: '调度 · UFS', seg_sys: '内存 · 系统',
      gpu_h: 'GPU 降压控制', gpu_pick: '选择档位', gpu_keep: '重启后保持此档位',
      gpu_keep_d: '与上方档位统一控制；异常重启或故障回退时自动关闭保护。',
      gpu_apply: '立即应用', gpu_reset: '恢复原厂', gpu_kill_boot: '强制关闭开机自启',
      gpu_tbl_h: '频点 ARC 档位表', freq: '频率', arc_col: '原厂 → 目标 ARC',
      walt_h: 'WALT 调度', w_sys: '系统接管', w_sys_d: '交由 ColorOS 原厂策略',
      w_ps: '续航', w_ps_d: '快降频省电', w_bal: '均衡', w_bal_d: '120Hz 推荐',
      w_eff: '效率', w_eff_d: '多窗口提效', w_perf: '性能', w_perf_d: '积极提频',
      ufs_h: 'UFS 预读与休眠', u_sys: '系统接管', u_sys_d: '原厂参数', u_ra: '仅 128KB', u_ra_d: '系统休眠',
      u_def: '默认推荐', u_def_d: '6s / 1s', u_ps: '快休眠', u_ps_d: '2s / 1s', live_node: '实时节点',
      mem_h: '内存与启动压缩', mc_lz4_d: '低延迟 · 支持去重/重压', mc_zstd_d: '高压缩率 · 后台留存',
      mc_stat: '算法状态', mc_save: '保存算法（重启生效）',
      pt_t: 'PTShare 页表共享', pt_d: '立即生效，跨进程共享只读页表',
      rc_t: '冷数据二次压缩', rc_d: '仅 LZ4 可用，日常建议关闭',
      dd_t: '内存页去重', dd_d: '仅 LZ4 可用，日常建议关闭',
      ds_t: '深度休眠投票释放', ds_d: '重启生效', art_t: 'Oryon ART 指令集加速', art_d: '重启生效',
      vm_adv: 'VM 与压缩数值微调', th_h: '充电温控放宽', th_en: '启用温控放宽',
      th_en_d: '仅插电且电池 <48°C 生效，拔线自动还原', th_ho: '暂停 Horae 限频', th_ga: '电量计 1 秒快刷',
      slp_h: '休眠与日志', log_h: '展开运行日志',
      seg_curve: '功率曲线', seg_ctl: '快充与旁路', curve_h: '实时功率', sess_live: '当前实时 ▾',
      peak: '峰值', avg: '平均', delta: '电量', chart_empty: '插电后自动记录功率曲线',
      hs_h: '握手详情', hs_adp: '协议 / 充电头', hs_pwr: '适配器功率', hs_cbl: '线缆 E-Mark',
      quick_chg: '快捷充电控制', plc_t: '一键旁路供电', lim_t: '停充上限', full: '充满', stock: '原厂',
      sv_more: 'SVOOC 限流与壳温设置', sv_dis: '禁用 SVOOC（重插生效）',
      cv_h: '恒压快充 (UFCS / PPS)', cv_en: '启用恒压接管', cv_sh: '解除壳温降速',
      cv_more: '温控、电流与保护参数', cv_bk: '旁路时强制断充', cv_fh: '防高电量早退 5V',
      cv_lh: '提升高电量电压上限', cv_rst: '重启服务', cv_clr: '清除接管',
      uv_h: '电池解容', uv_en: '启用电池解容', uv_a1: '零写入推荐', uv_a2: '0 循环门槛', uv_b: '驱动模式',
      uv_ps: '禁止 1% 强制超级省电', uv_rs: '显示贴近真实电量',
      bh_h: '电池健康', rm: '剩余 RM', cycles: '循环次数', real_fcc: '真实 FCC', ddrc: '原厂 VBAT0/1', cell_info: '电芯 / 出厂',
      apply: '应用', save: '保存并应用', reset: '恢复默认', refresh: '刷新', export: '导出', clear: '清空'
    },
    en: {
      nav_home: 'Home', nav_perf: 'Perf', nav_chg: 'Charge', nav_batt: 'Battery',
      h_power: 'Power', batt_t: 'Batt', shell_t: 'Shell', cells_v: 'Cells', vbus_v: 'VBUS',
      t_gpu: 'GPU UV', t_sched: 'Sched & UFS', t_mem: 'Memory', t_batt: 'Battery',
      h_sys: 'System', kver: 'Kernel', uptime: 'Uptime', sleep_s: 'Sleep', mods_s: 'Services',
      seg_gpu: 'GPU UV', seg_sched: 'Sched · UFS', seg_sys: 'Mem · Sys',
      gpu_h: 'GPU Undervolt', gpu_pick: 'Select Step', gpu_keep: 'Keep After Reboot',
      gpu_keep_d: 'Unified with the selected step; auto-disables on abnormal reboot or rollback.',
      gpu_apply: 'Apply Now', gpu_reset: 'Restore Stock', gpu_kill_boot: 'Disable Boot Auto-Apply',
      gpu_tbl_h: 'Frequency ARC Table', freq: 'Freq', arc_col: 'Stock → Target ARC',
      walt_h: 'WALT Scheduler', w_sys: 'System', w_sys_d: 'Stock ColorOS',
      w_ps: 'Power Save', w_ps_d: 'Faster ramp-down', w_bal: 'Balanced', w_bal_d: '120Hz Rec',
      w_eff: 'Efficiency', w_eff_d: 'Multi-window', w_perf: 'Performance', w_perf_d: 'Snappier ramp',
      ufs_h: 'UFS Read-Ahead & Sleep', u_sys: 'System', u_sys_d: 'Stock', u_ra: '128KB Only', u_ra_d: 'OS sleep',
      u_def: 'Default', u_def_d: '6s / 1s', u_ps: 'Fast Sleep', u_ps_d: '2s / 1s', live_node: 'Live Sysfs',
      mem_h: 'Memory & Compressor', mc_lz4_d: 'Low latency · recomp/dedup', mc_zstd_d: 'Higher ratio',
      mc_stat: 'Status', mc_save: 'Save Algorithm (Reboot)',
      pt_t: 'PTShare Page Tables', pt_d: 'Immediate read-only PTE sharing',
      rc_t: 'Cold Recompression', rc_d: 'LZ4 only; off recommended',
      dd_t: 'Page Deduplication', dd_d: 'LZ4 only; off recommended',
      ds_t: 'Deep Sleep Vote Sync', ds_d: 'Applies on reboot', art_t: 'Oryon ART ISA', art_d: 'Applies on reboot',
      vm_adv: 'VM & memcomp Numbers', th_h: 'Thermal Relax', th_en: 'Enable Thermal Relax',
      th_en_d: 'Active while charging <48°C; auto-reverts on unplug', th_ho: 'Pause Horae', th_ga: '1s Fast Gauge',
      slp_h: 'Sleep & Logs', log_h: 'Show Module Logs',
      seg_curve: 'Curve', seg_ctl: 'Controls', curve_h: 'Live Power', sess_live: 'Live ▾',
      peak: 'Peak', avg: 'Avg', delta: 'SOC', chart_empty: 'Logs power while charging',
      hs_h: 'Handshake', hs_adp: 'Protocol / Adapter', hs_pwr: 'Adapter', hs_cbl: 'E-Mark Cable',
      quick_chg: 'Quick Charge Controls', plc_t: 'Bypass Charging', lim_t: 'Stop Limit', full: 'Full', stock: 'Stock',
      sv_more: 'SVOOC Cap & Shell', sv_dis: 'Disable SVOOC (re-plug)',
      cv_h: 'CV Fast Charge (UFCS / PPS)', cv_en: 'Enable CV Controller', cv_sh: 'Lift Shell Cap',
      cv_more: 'Thermal, Current & Protection', cv_bk: 'Zero Trickle on Bypass', cv_fh: 'Prevent Early 5V Drop',
      cv_lh: 'Raise High-SOC Cap', cv_rst: 'Restart Service', cv_clr: 'Clear Overrides',
      uv_h: 'Battery Unlock', uv_en: 'Enable Unlock', uv_a1: 'Zero-write rec', uv_a2: '0-cycle reset', uv_b: 'Driver mode',
      uv_ps: 'Disable 1% Super Save', uv_rs: 'Closer Real SOC',
      bh_h: 'Battery Health', rm: 'RM', cycles: 'Cycles', real_fcc: 'Real FCC', ddrc: 'Stock VBAT0/1', cell_info: 'Cell / Mfg',
      apply: 'Apply', save: 'Save & Apply', reset: 'Reset', refresh: 'Refresh', export: 'Export', clear: 'Clear'
    }
  };
  const tr = (k) => (DICT[lang] && DICT[lang][k]) || DICT.zh[k] || k;
  const zh = (a, b) => (lang === 'zh' ? a : b);

  function applyTheme() {
    if (theme === 'auto') document.documentElement.removeAttribute('data-theme');
    else document.documentElement.setAttribute('data-theme', theme);
    $('ico-theme').innerHTML = theme === 'dark'
      ? '<path d="M21 12.79A9 9 0 1 1 11.21 3 7 7 0 0 0 21 12.79z"/>'
      : theme === 'light'
        ? '<circle cx="12" cy="12" r="4"/><path d="M12 2v2M12 20v2M4.93 4.93l1.41 1.41M17.66 17.66l1.41 1.41M2 12h2M20 12h2M4.93 19.07l1.41-1.41M17.66 6.34l1.41-1.41"/>'
        : '<circle cx="12" cy="12" r="9"/><path d="M12 3v18"/><path d="M12 7a5 5 0 0 1 0 10z" fill="currentColor"/>';
  }

  function applyI18n() {
    document.documentElement.lang = lang === 'zh' ? 'zh-CN' : 'en';
    $('btn-lang').textContent = lang === 'zh' ? 'EN' : '中';
    qsa('[data-i18n]').forEach((el) => {
      const v = DICT[lang][el.getAttribute('data-i18n')];
      if (v !== undefined) el.textContent = v;
    });
  }

  // ---- Core Helpers & KSU Bridge ----
  let toastT = 0;
  function toast(msg, cls = '') {
    if (!msg) return;
    const el = $('toast');
    el.textContent = msg;
    el.className = 'toast on' + (cls ? ' ' + cls : '');
    clearTimeout(toastT);
    toastT = setTimeout(() => el.classList.remove('on'), 2400);
  }

  function setAlert(id, msg, cls = '') {
    const el = $(id);
    if (!el) return;
    const s = msg ? String(msg).trim() : '';
    el.hidden = !s;
    el.textContent = s;
    el.className = 'alert' + (cls ? ' ' + cls : '');
  }

  const getWarn = (o) => (o && typeof o === 'object' && String(o.warning || o.WARNING || '').trim()) || '';
  const intVal = (id) => {
    const raw = String($(id)?.value ?? '').trim();
    return /^-?\d+$/.test(raw) ? Number(raw) : null;
  };
  const visible = () => !(document.hidden || document.visibilityState === 'hidden');
  const pad2 = (n) => String(n).padStart(2, '0');
  const fmtHM = (ts) => { if (!ts) return '--:--'; const d = new Date(ts * 1000); return `${pad2(d.getHours())}:${pad2(d.getMinutes())}`; };
  const fmtMDHM = (ts) => { if (!ts) return '--'; const d = new Date(ts * 1000); return `${pad2(d.getMonth() + 1)}-${pad2(d.getDate())} ${pad2(d.getHours())}:${pad2(d.getMinutes())}`; };
  const fmtUp = (s) => { const h = Math.floor(s / 3600), m = Math.floor((s % 3600) / 60); return h > 0 ? `${h}h ${m}m` : `${m}m`; };
  const fmtT = (v) => (v != null && v !== '' && Number.isFinite(Number(v)) && Number(v) > -200 && Number(v) < 1250) ? `${(Number(v) / 10).toFixed(1)}°C` : '--';
  const fmtMs = (ms) => { const n = Number(ms); if (!Number.isFinite(n) || n < 0) return '--'; const s = Math.floor(n / 1000); return s < 60 ? `${s}s` : `${Math.floor(s / 60)}m`; };

  let seq = 0;
  function exec(cmd) {
    return new Promise((res, rej) => {
      if (!window.ksu || typeof window.ksu.exec !== 'function') return rej(new Error('KSU WebUI API unavailable'));
      const cb = '_b2_' + (++seq) + '_' + Date.now();
      window[cb] = (errno, stdout, stderr) => { delete window[cb]; res({ errno, stdout: stdout || '', stderr: stderr || '' }); };
      window.ksu.exec(cmd, '{}', cb);
    });
  }

  function parseKv(raw) {
    const out = {};
    raw.split('\n').forEach((l) => { const i = l.indexOf('='); if (i > 0) out[l.slice(0, i).trim()] = l.slice(i + 1).trim(); });
    return out;
  }

  async function ctlRaw(args) {
    const r = await exec(`sh ${CTL} ${args}`);
    const out = r.stdout.trim();
    if (out.startsWith('{')) {
      let j; try { j = JSON.parse(out); } catch (_) { throw new Error(r.stderr.trim() || out || 'Invalid JSON'); }
      if (j.ok === false) throw new Error(j.error || r.stderr.trim() || 'Failed');
    } else if (out.includes('RESULT=err')) {
      const kv = parseKv(out);
      throw new Error(kv.MSG || kv.ERROR || r.stderr.trim() || 'Failed');
    }
    if (Number(r.errno)) throw new Error(r.stderr.trim() || out || 'Failed');
    return out;
  }

  async function ctlJ(args) {
    const raw = await ctlRaw(args);
    const j = JSON.parse(raw);
    if (!j || j.ok === false) throw new Error((j && j.error) || 'Failed');
    return j;
  }

  async function ctlK(args) {
    const kv = parseKv(await ctlRaw(args));
    if (kv.RESULT && kv.RESULT !== 'ok') throw new Error(kv.MSG || kv.ERROR || 'Failed');
    return kv;
  }

  async function busy(btn, fn) {
    if (!btn) return fn();
    if (btn.dataset.busy === '1') return;
    btn.dataset.busy = '1';
    const prevD = btn.disabled, prevT = btn.textContent;
    btn.disabled = true;
    btn.textContent = zh('处理中…', 'Working…');
    try { return await fn(); }
    finally {
      btn.dataset.busy = '0';
      if (btn.textContent === '处理中…' || btn.textContent === 'Working…') btn.textContent = prevT;
      btn.disabled = prevD;
    }
  }

  // ---- App State & SWR Cache ----
  const S = {
    page: 'home',
    sub: { perf: 'gpu', chg: 'curve' },
    ts: {},
    flight: {},
    fullDone: false,
    scriptOk: true,
    paused: false,
    cvConf: '', uvConf: '',
    usbOn: 0,
    shellHal: null,
    batt: { qmax: 0, fcc: 0, soh: 0, cc: 0, shut: 0, type: '', manu: '', rsoc: '' },
    cvHealth: null, cvHealthTs: 0,
    gpu: { data: null, pick: 0, keep: false, armed: false, armT: 0, busy: false, railKey: '' },
    walt: { data: null, pick: 'balanced' },
    ufs: { data: null, pick: 'default' },
    mc: { data: null, pick: 'lz4', sup: false, actual: 'lz4' },
    th: null,
    sv: null,
    cv: { st: null, en: true, ufcs: null, pps: null },
    uv: { data: null, mode: 'a1', min: 2800, max: 3500 },
    sess: 'live',
    hsKey: '', hsInfo: null
  };
  const fresh = (k, ttl = TTL) => (Date.now() - (S.ts[k] || 0)) < ttl;

  // ---- Chips Sync ----
  function syncChips(id) {
    const row = document.querySelector(`.chips[data-chips="${id}"]`);
    if (!row) return;
    const val = String($(id)?.value ?? '').trim();
    qsa('.chip', row).forEach((c) => c.classList.toggle('sel', c.getAttribute('data-v') === val));
    if (id === 'sv-ma') {
      const n = intVal('sv-ma'), h = $('sv-ma-h');
      if (n === null || (n !== 0 && (n < 1000 || n > SV_MAX))) { h.className = 'hint err'; h.textContent = zh('0 或 1000~11000 mA', '0 or 1000–11000 mA'); }
      else { h.className = 'hint'; h.textContent = n === 0 ? zh('原厂默认不限流', 'Stock (no cap)') : `≈ ${Math.round(n * 8.5 / 1000)} W`; }
    }
  }
  qsa('.chips[data-chips]').forEach((row) => {
    const id = row.getAttribute('data-chips');
    qsa('.chip', row).forEach((c) => c.addEventListener('click', () => {
      const inp = $(id);
      if (inp) { inp.value = c.getAttribute('data-v'); syncChips(id); }
    }));
    const inp = $(id);
    if (inp) inp.addEventListener('input', () => syncChips(id));
  });

  // ---- Home / Overview ----
  function protoLabel(p, on) {
    if (!on) return zh('未插电', 'Unplugged');
    const m = { 0: '5V', 1: 'VOOC', 2: 'SVOOC', 3: 'PD', 4: 'QC', 5: 'PPS', 6: 'UFCS', 8: 'PPS', 14: 'SVOOC', 15: 'UFCS' };
    return m[p] || `#${p}`;
  }

  async function loadHome(full = false, force = false) {
    if (!force && !visible()) return;
    if (S.flight.home) return;
    S.flight.home = true;
    try {
      const d = await ctlJ(full ? 'overview' : 'overview quick');
      const nowTs = Number(d.sample_ts) || Math.floor(Date.now() / 1000);
      if (full || Number(d.detail_included) === 1) S.fullDone = true;
      S.ts.home = Date.now();
      S.scriptOk = !!d.script_active;
      S.paused = d.ko_release_match === 0 || !d.script_active;
      S.usbOn = Number(d.battery?.usb_online) === 1 ? 1 : 0;

      $('hdr-dot').className = 'dot' + (!S.scriptOk ? ' err' : S.paused ? ' warn' : '');
      $('h-kstatus').textContent = S.scriptOk ? zh('运行中', 'Running') : zh('已暂停', 'Paused');
      $('h-kstatus').className = 'tag ' + (S.scriptOk ? 'green' : 'amber');
      $('h-kver').textContent = (d.kver || '--').replace(/-ab\d+-4k$/, '');
      $('h-uptime').textContent = fmtUp(d.uptime_s || 0);

      if (d.services) {
        S.cvConf = d.services.cvchg_conflict || '';
        S.uvConf = d.services.uvctl_conflict || '';
        const conf = [...new Set([S.cvConf, S.uvConf].filter(Boolean))].join(', ');
        if (!S.scriptOk) setAlert('global-warn', zh('模块已暂停，需要 PJZ110 7.3 内核。', 'Paused: requires PJZ110 Linux 7.3.'), 'err');
        else if (S.paused) setAlert('global-warn', zh(`内核版本与 ${d.expected_release} 不匹配，驱动组件已暂停。`, `Kernel mismatch (${d.expected_release}); driver controls paused.`));
        else if (conf) setAlert('global-warn', zh(`检测到冲突模块：${conf}。`, `Conflict detected: ${conf}.`));
        else setAlert('global-warn', '');

        const cvS = S.cvConf ? 'cvchg 暂停' : d.services.cvchg_running ? zh('快充就绪', 'CV OK') : zh('快充停', 'CV Off');
        const uvS = S.uvConf ? 'uvctl 暂停' : d.services.uvctl_ko ? zh('深度解容', 'Deep UV') : zh('解容就绪', 'UV OK');
        $('h-mods').textContent = `${cvS} · ${uvS} · ${d.display_ok ? zh('显示正常', 'Disp OK') : '--'}`;
      }

      const b = d.battery || {};
      if (b.qmax > 0) S.batt.qmax = b.qmax;
      if (b.fcc > 0) S.batt.fcc = b.fcc;
      if (b.soh > 0) S.batt.soh = b.soh;
      if (b.cc > 0) S.batt.cc = b.cc;
      if (b.shutdown_mv > 0) S.batt.shut = b.shutdown_mv;
      if (b.type) S.batt.type = b.type;
      if (b.manu_date) S.batt.manu = b.manu_date;
      if (b.real_soc_str) S.batt.rsoc = b.real_soc_str;

      $('h-proto').textContent = protoLabel(b.proto, b.usb_online);
      $('h-proto').className = 'tag ' + (b.usb_online ? 'green' : '');
      $('h-soc').textContent = `${b.soc ?? '--'}%`;
      $('h-soc-bar').style.width = `${Math.max(0, Math.min(100, Number(b.soc) || 0))}%`;
      const rs = S.batt.rsoc ? `${S.batt.rsoc}%` : `${b.chip_soc ?? '--'}%`;
      $('h-soc-sub').textContent = `${zh('真实', 'Real')} ${rs} · SOH ${S.batt.soh || '--'}%`;

      const pW = ((b.power_mw || 0) / 1000).toFixed(2);
      const pEl = $('h-pwr');
      if (b.ibat_ma < 0) { pEl.textContent = `+${pW} W`; pEl.className = 'hero-pwr num chg'; }
      else if (b.ibat_ma > 0) { pEl.textContent = `-${pW} W`; pEl.className = 'hero-pwr num'; }
      else { pEl.textContent = '0.00 W'; pEl.className = 'hero-pwr num'; }
      $('h-cur').textContent = `${b.ibat_ma ?? 0} mA`;
      $('h-btemp').textContent = fmtT(b.batt_temp_deci);
      if (b.shell_temp_src === 'skin_hal' && b.shell_temp_deci != null) S.shellHal = { v: b.shell_temp_deci, ts: nowTs };
      const st = b.shell_temp_deci != null ? fmtT(b.shell_temp_deci) : (b.shell_temp_src === 'skipped_hal' && S.shellHal ? fmtT(S.shellHal.v) : '--');
      $('h-stemp').textContent = st;
      $('h-vcells').textContent = `${b.vbat1_mv || 0}/${b.vbat2_mv || 0}`;
      $('h-vbus').textContent = `${((b.vbus_mv || 0) / 1000).toFixed(2)}V`;

      // Bento Tiles
      if (d.walt || d.ufs) {
        const wNames = { system: zh('系统', 'Sys'), powersave: zh('续航', 'Save'), balanced: zh('均衡', 'Bal'), efficiency: zh('效率', 'Eff'), performance: zh('性能', 'Perf') };
        if (d.walt) $('b-sched-v').textContent = `${wNames[d.walt.configured] || d.walt.configured} ${d.walt.matched}/${d.walt.available}`;
        if (d.ufs) $('b-sched-s').textContent = `UFS ${d.ufs.matched}/${d.ufs.available}`;
      }
      const mc = d.memcomp || {}, pt = d.ptshare || {};
      const ratio = mc.comp_bytes > 0 ? `${(mc.orig_bytes / mc.comp_bytes).toFixed(2)}×` : '--';
      $('b-mem-v').textContent = `${(mc.boot_compressor || mc.algo || 'OFF').toUpperCase()} · ${ratio}`;
      $('ov-ptshare').textContent = pt.ok && pt.auto ? `PTShare · ${pt.vmas || 0} VMA` : 'PTShare Off';
      $('b-batt-v').textContent = S.batt.shut > 0 ? `${S.batt.shut} mV` : '--';
      $('b-batt-s').textContent = `SOH ${S.batt.soh || '--'}% · ${S.batt.cc || '--'} ${zh('循环', 'cyc')}`;

      if (d.deep_sleep) renderSleep(d.deep_sleep);
      renderBattHealth(b.rm);

      if (full && !S.paused && !S.cvConf && (!S.cvHealth || Date.now() - S.cvHealthTs > 30000)) {
        S.cvHealth = await ctlK('cvchg status').catch(() => null);
        S.cvHealthTs = Date.now();
        renderBattHealth(b.rm);
      }
    } catch (e) {
      if (force) toast(e.message, 'err');
    } finally {
      S.flight.home = false;
    }
  }

  function renderBattHealth(liveRm) {
    $('bh-soh').textContent = S.batt.soh > 0 ? `SOH ${S.batt.soh}%` : '--';
    $('bh-qmax').textContent = S.batt.qmax > 0 ? `${S.batt.qmax}` : '--';
    $('bh-fcc').textContent = S.batt.fcc > 0 ? `${S.batt.fcc}` : '--';
    if (liveRm > 0) $('bh-rm').textContent = `${liveRm}`;
    $('bh-cc').textContent = S.batt.cc > 0 ? `${S.batt.cc}` : '--';
    $('bh-info').textContent = [S.batt.type, S.batt.manu].filter(Boolean).join(' · ') || '--';
    const cv = S.cvHealth || {};
    const rfcc = Number(cv.BATT_REAL_FCC);
    $('bh-rfcc').textContent = (cv.BATT_REAL_FCC_SRC === 'bs' || cv.BATT_REAL_FCC_SRC === 'mms') && rfcc > 0 ? `${rfcc} mAh` : '--';
    const v0 = Number(cv.UV_ORIG_VBAT0_MV), v1 = Number(cv.UV_ORIG_VBAT1_MV);
    $('bh-ddrc').textContent = v0 > 0 && v1 > 0 ? `${v0} / ${v1} mV` : '--';
  }

  // ---- UNIFIED GPU UNDERVOLT (Single Stepper + Keep-On-Reboot Toggle) ----
  const gpuStepLbl = (n) => n <= 0 ? zh('原厂 0 档', 'Stock (0)') : zh(`降压 ${n} 档`, `Step ${n}`);

  function clearGpuArm() {
    S.gpu.armed = false;
    clearTimeout(S.gpu.armT);
  }

  function renderGpu() {
    const g = S.gpu, d = g.data;
    const avail = !!(d && d.supported === 1 && d.max_step >= 1);
    const locked = !!(avail && d.rollbacks > 0);
    const canEdit = !!(avail && d.can_step === 1 && !locked && !g.busy);

    // Home Bento sync
    if (!avail) {
      $('b-gpu-v').textContent = d ? zh('不支持', 'N/A') : '--';
      $('b-gpu-s').textContent = '--';
    } else {
      $('b-gpu-v').textContent = gpuStepLbl(d.active);
      $('b-gpu-s').textContent = d.rollbacks > 0
        ? zh('回退已锁定', 'Rollback locked')
        : d.pending ? zh(`等待冷启动 → ${d.requested} 档`, `Pending → Step ${d.requested}`)
        : d.boot_step > 0 ? zh(`重启保持 ${d.boot_step} 档`, `Boot: Step ${d.boot_step}`)
        : zh('仅本次开机', 'This boot only');
    }

    // Header & Hero
    const badge = $('g-badge'), modeTag = $('g-mode-tag');
    if (!avail) {
      badge.textContent = d ? zh('不可用', 'N/A') : '--';
      badge.className = 'tag';
      $('g-active').textContent = '--';
      $('g-meta').textContent = d ? zh('内核未提供 GPU 降压接口', 'Interface unavailable') : '';
      modeTag.textContent = '--';
      modeTag.className = 'tag';
    } else {
      $('g-active').textContent = gpuStepLbl(d.active);
      const bootTxt = d.boot_step > 0 ? zh(`重启保持 ${d.boot_step} 档`, `Boot: Step ${d.boot_step}`) : zh('重启恢复原厂', 'Reset on reboot');
      $('g-meta').textContent = `${bootTxt} · ${zh('回退', 'Rollbacks')} ${d.rollbacks}`;
      if (locked) { badge.textContent = zh('回退锁定', 'Locked'); badge.className = 'tag red'; }
      else if (d.pending) { badge.textContent = zh(`待冷启动 → ${d.requested}`, `Pending → ${d.requested}`); badge.className = 'tag amber'; }
      else if (d.active > 0) { badge.textContent = zh('已生效', 'Active'); badge.className = 'tag green'; }
      else { badge.textContent = zh('原厂', 'Stock'); badge.className = 'tag'; }

      modeTag.textContent = d.immediate ? zh('即时生效', 'Immediate') : zh('冷启动生效', 'Cold-Start');
      modeTag.className = 'tag ' + (d.immediate ? 'blue' : '');
    }

    // Alerts
    if (locked) {
      setAlert('g-alert', d.boot_step > 0
        ? zh('本次开机已发生 GPU 回退并锁定原厂，请立即关闭开机自启！', 'GPU rollback locked to Stock; disable boot auto-apply immediately!')
        : zh('本次开机已发生 GPU 回退，驱动已锁定原厂，请重启后再试较低档位。', 'GPU rollback occurred; locked to Stock until reboot.'), 'err');
    } else if (d && d.warning) {
      setAlert('g-alert', d.warning);
    } else {
      setAlert('g-alert', '');
    }

    $('g-cap').textContent = avail ? `0 ~ ${d.max_step}` : '--';

    // Build single unified 0..max_step rail
    const rail = $('g-rail');
    const rKey = `${avail ? d.max_step : 0}:${lang}`;
    if (rKey !== g.railKey) {
      g.railKey = rKey;
      rail.innerHTML = '';
      if (avail) {
        rail.classList.toggle('compact', d.max_step <= 1);
        for (let i = 0; i <= d.max_step; i++) {
          const b = document.createElement('button');
          b.type = 'button';
          b.className = 'step-pill';
          b.dataset.step = String(i);
          b.innerHTML = `<span class="n num">${i}</span><span class="l">${i === 0 ? zh('原厂', 'Stk') : zh('档', 'Stp')}</span>`;
          b.addEventListener('click', () => {
            if (g.busy || !canEdit) return;
            g.pick = i;
            if (i === 0) g.keep = false;
            clearGpuArm();
            renderGpu();
          });
          rail.appendChild(b);
        }
      }
    }

    qsa('.step-pill', rail).forEach((b) => {
      const s = Number(b.dataset.step);
      b.classList.toggle('sel', avail && g.pick === s);
      b.classList.toggle('live', avail && d.active === s && s > 0);
      b.disabled = !canEdit;
    });

    // Unified Keep-on-Reboot Switch
    const keepEl = $('g-keep');
    keepEl.checked = avail && g.pick > 0 && g.keep;
    keepEl.disabled = !canEdit || g.pick === 0 || !S.scriptOk;

    // Action Buttons (Unified Apply + Reset)
    const applyBtn = $('g-apply'), resetBtn = $('g-reset');
    const sameStep = avail && g.pick === d.requested;
    const sameBoot = avail && ((g.keep ? g.pick : 0) === d.boot_step);
    const hasDiff = avail && (!sameStep || (g.pick > 0 && !sameBoot));

    if (!avail || locked || !hasDiff) {
      applyBtn.disabled = true;
      applyBtn.className = 'btn pri';
      applyBtn.textContent = sameStep && avail && d.active > 0 ? zh(`当前已生效 ${d.active} 档`, `Active: Step ${d.active}`) : tr('gpu_apply');
    } else if (g.pick === 0) {
      applyBtn.disabled = g.busy;
      applyBtn.className = 'btn pri';
      applyBtn.textContent = tr('gpu_reset');
    } else if (sameStep && !sameBoot) {
      applyBtn.disabled = g.busy;
      applyBtn.className = 'btn pri';
      applyBtn.textContent = g.keep ? zh(`开启 ${g.pick} 档开机保持`, `Keep Step ${g.pick} on Boot`) : zh('关闭开机保持', 'Disable Boot Keep');
    } else if (g.armed) {
      applyBtn.disabled = g.busy;
      applyBtn.className = 'btn confirm';
      applyBtn.textContent = zh(`再次点击确认 ${g.pick} 档${g.keep ? ' + 开机保持' : ''}`, `Tap Again: Step ${g.pick}${g.keep ? ' + Boot' : ''}`);
    } else {
      applyBtn.disabled = g.busy;
      applyBtn.className = 'btn pri';
      applyBtn.textContent = zh(`${d.immediate ? '立即应用' : '应用'} ${g.pick} 档${g.keep ? ' · 开机保持' : ''}`, `Apply Step ${g.pick}${g.keep ? ' · Boot' : ''}`);
    }

    resetBtn.disabled = !avail || g.busy || d.can_reset !== 1;
    $('g-boot-kill-wrap').hidden = !(locked && d.boot_step > 0);

    // Table
    const fold = $('g-tbl-fold');
    fold.hidden = !avail;
    if (avail) {
      const lines = (d.table || '').split(/\r?\n/).map((l) => l.trim()).filter(Boolean);
      $('g-tbl-cnt').textContent = `${lines.length}`;
      const tb = $('g-tbl-body');
      tb.innerHTML = '';
      lines.forEach((l) => {
        const m = l.match(/^lvl\d*@(\d+)\s+.*?\bstock=(\d+)\b.*?\btarget=(\d+)\b/i);
        const trEl = document.createElement('tr');
        if (m) {
          if (m[2] !== m[3]) trEl.className = 'hi';
          trEl.innerHTML = `<td>${Number((Number(m[1]) / 1000).toFixed(1))} MHz</td><td>ARC ${m[2]} → ${m[3]}</td>`;
        } else {
          trEl.innerHTML = `<td colspan="2">${l}</td>`;
        }
        tb.appendChild(trEl);
      });
    }
  }

  async function loadGpu(force = false, syncPick = true) {
    if (!force && fresh('gpu')) return;
    if (S.gpu.busy) return;
    S.gpu.busy = true;
    try {
      const raw = await ctlJ('gpu_uv_get');
      const norm = {
        supported: Number(raw.supported) === 1 ? 1 : 0,
        active: Number(raw.active) || 0,
        requested: Number(raw.requested) || 0,
        max_step: Number(raw.max_step) || 0,
        pending: Number(raw.pending) === 1 || Number(raw.active) !== Number(raw.requested) ? 1 : 0,
        rollbacks: Number(raw.rollbacks) || 0,
        can_step: Number(raw.can_step) === 1 ? 1 : 0,
        can_reset: Number(raw.can_reset) === 1 ? 1 : 0,
        immediate: Number(raw.immediate) === 1,
        boot_step: Number(raw.boot_step) || 0,
        table: String(raw.table || ''),
        warning: getWarn(raw)
      };
      S.gpu.data = norm;
      S.ts.gpu = Date.now();
      if (syncPick) {
        S.gpu.pick = norm.requested;
        S.gpu.keep = norm.boot_step > 0 && norm.boot_step === norm.requested;
      }
    } catch (e) {
      if (force) toast(e.message, 'err');
    } finally {
      S.gpu.busy = false;
      renderGpu();
    }
  }

  async function applyGpuUnified() {
    const g = S.gpu, d = g.data;
    if (!d || g.busy) return;
    if (g.pick === 0) return resetGpu();

    const sameStep = g.pick === d.requested;
    const wantBoot = g.keep ? g.pick : 0;

    // Two-tap safety confirm when changing to an undervolt step (zero checkbox annoyance!)
    if (!sameStep && !g.armed) {
      g.armed = true;
      renderGpu();
      clearTimeout(g.armT);
      g.armT = setTimeout(() => { g.armed = false; renderGpu(); }, 3500);
      return;
    }
    clearGpuArm();

    g.busy = true;
    renderGpu();
    try {
      let res;
      if (!sameStep) {
        res = await ctlJ(`gpu_uv_set step ${g.pick} confirm`);
        if (wantBoot > 0) {
          try {
            res = await ctlJ(`gpu_uv_boot ${wantBoot} confirm`);
          } catch (be) {
            toast(zh(`已生效 ${g.pick} 档，但开机保持设置失败：${be.message}`, `Step ${g.pick} active, boot keep failed: ${be.message}`), 'warn');
          }
        }
      } else {
        res = await ctlJ(`gpu_uv_boot ${wantBoot} confirm`);
      }
      if (res) {
        S.gpu.data = {
          supported: Number(res.supported) === 1 ? 1 : 0,
          active: Number(res.active) || 0,
          requested: Number(res.requested) || 0,
          max_step: Number(res.max_step) || 0,
          pending: Number(res.pending) === 1 || Number(res.active) !== Number(res.requested) ? 1 : 0,
          rollbacks: Number(res.rollbacks) || 0,
          can_step: Number(res.can_step) === 1 ? 1 : 0,
          can_reset: Number(res.can_reset) === 1 ? 1 : 0,
          immediate: Number(res.immediate) === 1,
          boot_step: Number(res.boot_step) || 0,
          table: String(res.table || ''),
          warning: getWarn(res)
        };
        S.gpu.pick = S.gpu.data.requested;
        S.gpu.keep = S.gpu.data.boot_step > 0 && S.gpu.data.boot_step === S.gpu.data.requested;
        S.ts.gpu = Date.now();
        toast(zh(
          S.gpu.data.pending ? `已提交 ${S.gpu.data.requested} 档，待冷启动` : `已生效 ${gpuStepLbl(S.gpu.data.active)}${S.gpu.data.boot_step > 0 ? ' · 已开启重启保持' : ''}`,
          S.gpu.data.pending ? `Queued Step ${S.gpu.data.requested}` : `Active: ${gpuStepLbl(S.gpu.data.active)}`
        ));
      }
    } catch (e) {
      toast(e.message, 'err');
      await loadGpu(true, true);
    } finally {
      g.busy = false;
      renderGpu();
    }
  }

  async function resetGpu() {
    if (S.gpu.busy) return;
    clearGpuArm();
    S.gpu.busy = true;
    renderGpu();
    try {
      await ctlJ('gpu_uv_set reset');
      toast(zh('已恢复原厂档位并关闭开机自启', 'Restored to Stock & boot keep off'));
    } catch (e) {
      toast(e.message, 'err');
    } finally {
      S.gpu.busy = false;
      await loadGpu(true, true);
    }
  }

  $('g-keep').addEventListener('change', (e) => {
    S.gpu.keep = e.target.checked;
    clearGpuArm();
    renderGpu();
  });
  $('g-apply').addEventListener('click', applyGpuUnified);
  $('g-reset').addEventListener('click', resetGpu);
  $('g-boot-kill').addEventListener('click', () => busy($('g-boot-kill'), async () => {
    try { await ctlJ('gpu_uv_boot 0 confirm'); toast(zh('已关闭开机自启', 'Boot auto-apply disabled')); await loadGpu(true, true); }
    catch (e) { toast(e.message, 'err'); }
  }));

  // ---- WALT & UFS ----
  function renderWalt(w, sync = true) {
    if (!w) return;
    S.walt.data = w;
    if (sync) S.walt.pick = w.configured || 'balanced';
    qsa('#w-grid .choice').forEach((b) => b.classList.toggle('sel', b.dataset.w === S.walt.pick));
    const st = w.effective_state || 'system';
    const b = $('w-badge');
    b.textContent = st === 'applied' ? `${w.matched}/${w.available}` : st === 'system' ? zh('系统', 'Sys') : st;
    b.className = 'tag ' + (st === 'applied' ? 'green' : st === 'system' ? '' : 'amber');
    const lv = w.live || {};
    $('w-live').textContent = `P0(${w.gov_p0 || '-'}): HL=${lv.p0_hl || '-'}% up/dn=${lv.p0_up || '-'}/${lv.p0_down || '-'}us\nP6(${w.gov_p6 || '-'}): HL=${lv.p6_hl || '-'}% up/dn=${lv.p6_up || '-'}/${lv.p6_down || '-'}us`;
  }

  function renderUfs(u, sync = true) {
    if (!u) return;
    S.ufs.data = u;
    if (sync) S.ufs.pick = u.configured || 'default';
    qsa('#u-grid .choice').forEach((b) => b.classList.toggle('sel', b.dataset.u === S.ufs.pick));
    const st = u.effective_state || 'system';
    const b = $('u-badge');
    b.textContent = st === 'applied' ? `${u.matched}/${u.available}` : st === 'system' ? zh('系统', 'Sys') : st;
    b.className = 'tag ' + (st === 'applied' ? 'green' : st === 'system' ? '' : 'amber');
    const lv = u.live || {};
    $('u-live').textContent = `ra=${lv.ra_sample || '--'}KB · LUN0=${lv.lun0_delay || '-'}ms · others=${lv.lun_other_delay || '-'}ms`;
  }

  async function loadSched(force = false) {
    if (!force && fresh('sched')) return;
    if (S.flight.sched) return;
    S.flight.sched = true;
    try {
      const [w, u] = await Promise.all([ctlJ('walt_get').catch(() => null), ctlJ('ufs_get').catch(() => null)]);
      if (w?.walt) renderWalt(w.walt, true);
      if (u?.ufs) renderUfs(u.ufs, true);
      S.ts.sched = Date.now();
    } finally { S.flight.sched = false; }
  }

  qsa('#w-grid .choice').forEach((b) => b.addEventListener('click', () => { S.walt.pick = b.dataset.w; renderWalt(S.walt.data || { configured: S.walt.pick }, false); }));
  qsa('#u-grid .choice').forEach((b) => b.addEventListener('click', () => { S.ufs.pick = b.dataset.u; renderUfs(S.ufs.data || { configured: S.ufs.pick }, false); }));
  $('w-apply').addEventListener('click', () => busy($('w-apply'), async () => {
    try { const r = await ctlJ(`walt_set ${S.walt.pick}`); if (r.walt) renderWalt(r.walt, true); toast(getWarn(r) || zh('WALT 已应用', 'WALT applied')); }
    catch (e) { setAlert('w-alert', e.message, 'err'); toast(e.message, 'err'); }
  }));
  $('u-apply').addEventListener('click', () => busy($('u-apply'), async () => {
    try { const r = await ctlJ(`ufs_set ${S.ufs.pick}`); if (r.ufs) renderUfs(r.ufs, true); toast(getWarn(r) || zh('UFS 已应用', 'UFS applied')); }
    catch (e) { setAlert('u-alert', e.message, 'err'); toast(e.message, 'err'); }
  }));

  // ---- Memory, Thermal, Sleep & Logs ----
  function renderMc(mc, sync = true) {
    S.mc.data = mc;
    S.mc.sup = Number(mc.boot_compressor_supported) === 1;
    S.mc.actual = (mc.boot_compressor || mc.algo || 'lz4').toLowerCase();
    if (sync) S.mc.pick = mc.next_compressor === 'zstd' ? 'zstd' : 'lz4';
    qsa('#mc-grid .choice').forEach((b) => { b.classList.toggle('sel', b.dataset.mc === S.mc.pick); b.disabled = !S.mc.sup; });
    const isLz4 = S.mc.actual === 'lz4';
    $('m-rc').disabled = !isLz4;
    $('m-dd').disabled = !isLz4;
    $('mc-stat').textContent = `${S.mc.actual.toUpperCase()} → ${zh('下次', 'Next')} ${S.mc.pick.toUpperCase()}`;
    setAlert('mc-alert', mc.boot_state === 'mismatch' ? zh('下次启动算法与当前不同，重启后生效。', 'Differs from active; takes effect after reboot.') : '', 'info');
    $('mc-save').disabled = !S.mc.sup;
  }

  function renderSleep(s) {
    if (!s) return;
    $('slp-sync').textContent = `${s.sync_ok || 0}/${s.sync_total || 13}`;
    $('slp-hw').textContent = `AOSD ${s.aosd_count ?? '--'} (${fmtMs(s.aosd_ms)}) · CXSD ${s.cxsd_count ?? '--'}`;
    $('slp-sus').textContent = `ok=${s.suspend_success ?? '--'} · fail=${s.suspend_fail ?? '--'}`;
    const b = $('slp-badge');
    b.textContent = s.actual_state === 'aosd_recorded' ? zh('已深睡', 'AOSD OK') : zh('同步就绪', 'Synced');
    b.className = 'tag ' + (s.actual_state === 'aosd_recorded' ? 'green' : '');
    $('h-sleep').textContent = `${s.sync_ok || 0}/${s.sync_total || 13} · AOSD ${s.aosd_count ?? 0}`;
  }

  function renderThermal(th, sync = true) {
    if (!th) return;
    S.th = th;
    if (sync) { $('th-en').checked = !!th.enabled; $('th-ho').checked = !!th.disable_horae; $('th-ga').checked = !!th.gauge_fast; }
    const b = $('th-badge');
    b.textContent = !th.enabled ? zh('已关', 'Off') : (Number(th.active) === 1 || S.usbOn ? zh('充电生效', 'Active') : zh('待插电', 'Idle'));
    b.className = 'tag ' + (!th.enabled ? '' : (Number(th.active) === 1 || S.usbOn ? 'green' : 'amber'));
  }

  async function loadSys(force = false) {
    if (!force && fresh('sys')) return;
    if (S.flight.sys) return;
    S.flight.sys = true;
    try {
      const [tRes, thRes] = await Promise.all([ctlJ('tuning_get').catch(() => null), ctlJ('thermal_get').catch(() => null)]);
      if (tRes && tRes.ok) {
        if (tRes.ram_gb) $('m-tier').textContent = `${tRes.ram_gb}GB · ${((tRes.ram_gb * Number(tRes.max_comp_pct || 60)) / 100).toFixed(1)}GB`;
        $('tun-ptshare').checked = tRes.ptshare_auto === undefined ? true : Number(tRes.ptshare_auto) === 1;
        $('m-rc').checked = Number(tRes.recomp) === 1;
        $('m-dd').checked = Number(tRes.dedup) === 1;
        $('m-sync').checked = Number(tRes.deep_sleep_sync) === 1;
        $('m-art').checked = Number(tRes.art_isa_opt) === 1;
        $('m-ks').value = tRes.kswapd_swappiness; $('m-ds').value = tRes.direct_swappiness;
        $('m-mp').value = tRes.max_comp_pct; $('m-wm').value = tRes.watermark_scale_factor;
        $('m-vfs').value = tRes.vfs_cache_pressure; $('m-cp').value = tRes.compaction_proactiveness;
        $('m-dr').value = tRes.dirty_ratio; $('m-dbr').value = tRes.dirty_background_ratio;
        renderMc({ algo: tRes.mc_algo, boot_compressor: tRes.mc_boot_compressor, boot_compressor_supported: tRes.mc_boot_supported, boot_state: tRes.mc_boot_state, next_compressor: tRes.mc_next_compressor }, true);
        if (tRes.deep_sleep) renderSleep(tRes.deep_sleep);
        if (tRes.walt) renderWalt(tRes.walt, true);
        if (tRes.ufs) renderUfs(tRes.ufs, true);
        S.ts.sched = Date.now();
      }
      if (thRes && thRes.ok) renderThermal(thRes, true);
      S.ts.sys = Date.now();
    } finally { S.flight.sys = false; }
  }

  async function loadLogs(force = false) {
    if (!force && fresh('logs')) return;
    try {
      const d = await ctlJ('logs_get');
      const box = $('log-box');
      box.textContent = (d.log && d.log.trim()) || zh('暂无日志', 'No logs');
      box.scrollTop = box.scrollHeight;
      S.ts.logs = Date.now();
    } catch (e) { toast(e.message, 'err'); }
  }

  $('log-fold').addEventListener('toggle', (e) => { if (e.target.open) loadLogs(false); });
  $('log-ref').addEventListener('click', () => busy($('log-ref'), () => loadLogs(true)));
  $('log-exp').addEventListener('click', () => busy($('log-exp'), async () => { try { const r = await ctlJ('logs_export'); toast(r.path || zh('已导出', 'Exported')); } catch (e) { toast(e.message, 'err'); } }));
  $('log-clr').addEventListener('click', () => busy($('log-clr'), async () => { try { await ctlJ('logs_clear'); await loadLogs(true); toast(zh('已清空', 'Cleared')); } catch (e) { toast(e.message, 'err'); } }));

  qsa('#mc-grid .choice').forEach((b) => b.addEventListener('click', () => { S.mc.pick = b.dataset.mc; renderMc(S.mc.data || { boot_compressor_supported: 1 }, false); }));
  $('mc-save').addEventListener('click', () => busy($('mc-save'), async () => {
    try { const r = await ctlJ(`memcomp_set ${S.mc.pick}`); renderMc(r, true); toast(zh('已保存，重启后生效', 'Saved for next boot')); }
    catch (e) { toast(e.message, 'err'); }
  }));
  $('m-save').addEventListener('click', () => busy($('m-save'), async () => {
    const bds = [['m-ks', 'kswapd_swappiness', 0, 200], ['m-ds', 'direct_swappiness', 0, 200], ['m-mp', 'max_comp_pct', 10, 90], ['m-wm', 'watermark_scale_factor', 10, 500], ['m-vfs', 'vfs_cache_pressure', 10, 200], ['m-dr', 'dirty_ratio', 5, 60], ['m-dbr', 'dirty_background_ratio', 1, 30], ['m-cp', 'compaction_proactiveness', 0, 100]];
    const p = [];
    for (const [id, k, mn, mx] of bds) { const v = intVal(id); if (v === null || v < mn || v > mx) return toast(`${k}: ${mn}~${mx}`, 'err'); p.push(`${k}=${v}`); }
    p.push(`deep_sleep_sync=${$('m-sync').checked ? 1 : 0}`, `art_isa_opt=${$('m-art').checked ? 1 : 0}`, `ptshare_auto=${$('tun-ptshare').checked ? 1 : 0}`);
    if (S.mc.actual === 'lz4') p.push(`recomp=${$('m-rc').checked ? 1 : 0}`, `dedup=${$('m-dd').checked ? 1 : 0}`);
    try { const r = await ctlJ(`tuning_set ${p.join(' ')}`); toast(getWarn(r) || zh('已保存并应用', 'Saved')); await loadSys(true); }
    catch (e) { setAlert('m-alert', e.message, 'err'); toast(e.message, 'err'); }
  }));
  $('m-reset').addEventListener('click', () => busy($('m-reset'), async () => {
    try { await ctlJ('tuning_reset'); toast(zh('已恢复默认', 'Reset')); await loadSys(true); } catch (e) { toast(e.message, 'err'); }
  }));
  $('th-save').addEventListener('click', () => busy($('th-save'), async () => {
    try { const r = await ctlJ(`thermal_set enabled=${$('th-en').checked ? 1 : 0} disable_horae=${$('th-ho').checked ? 1 : 0} gauge_fast=${$('th-ga').checked ? 1 : 0}`); renderThermal(r, true); toast(getWarn(r) || zh('已保存', 'Saved')); }
    catch (e) { setAlert('th-alert', e.message, 'err'); toast(e.message, 'err'); }
  }));
  $('th-reset').addEventListener('click', () => busy($('th-reset'), async () => {
    try { const r = await ctlJ('thermal_reset'); renderThermal(r, true); toast(zh('已恢复默认', 'Reset')); } catch (e) { toast(e.message, 'err'); }
  }));

  // ---- Charging: Curve & Controls ----
  async function loadCurve(sess = S.sess) {
    S.sess = sess || 'live';
    if (S.flight.curve) return;
    S.flight.curve = true;
    try {
      const d = await ctlJ(`chg_session_data ${S.sess}`);
      S.ts.curve = Date.now();
      $('c-peak').textContent = d.max_w10 ? `${(d.max_w10 / 10).toFixed(1)}W` : '--';
      $('c-avg').textContent = d.avg_w10 ? `${(d.avg_w10 / 10).toFixed(1)}W` : '--';
      $('c-soc').textContent = d.points?.length ? `${d.start_soc}→${d.end_soc}%` : '--';
      $('btn-sess').textContent = S.sess === 'live' || d.is_live ? zh('当前实时 ▾', 'Live ▾') : `${fmtMDHM(d.points?.[0]?.[0])} ▾`;
      $('c-tip').classList.remove('on');

      const pts = d.points || [], maxS = Math.max(100, d.max_w10 || 0), box = $('c-box');
      $('c-max').textContent = `${(maxS / 10).toFixed(0)} W`;
      qsa('.chart-svg,.chart-empty', box).forEach((e) => e.remove());
      if (!pts.length) {
        const emp = document.createElement('div'); emp.className = 'chart-empty'; emp.textContent = tr('chart_empty'); box.appendChild(emp);
        $('c-t0').textContent = '--:--'; $('c-t1').textContent = '--:--';
      } else {
        const W = 320, H = 128, px = 8, pt = 14, pb = 10, iw = W - px * 2, ih = H - pt - pb, ns = 'http://www.w3.org/2000/svg';
        const svg = document.createElementNS(ns, 'svg');
        svg.setAttribute('class', 'chart-svg'); svg.setAttribute('viewBox', `0 0 ${W} ${H}`); svg.setAttribute('preserveAspectRatio', 'none');
        [0, 0.5, 1].forEach((r) => {
          const gl = document.createElementNS(ns, 'line');
          gl.setAttribute('class', 'chart-grid'); gl.setAttribute('x1', px); gl.setAttribute('x2', W - px);
          gl.setAttribute('y1', pt + ih * r); gl.setAttribute('y2', pt + ih * r); svg.appendChild(gl);
        });
        const cs = pts.map((p, i) => ({ x: pts.length === 1 ? W / 2 : px + (i / (pts.length - 1)) * iw, y: pt + ih - Math.max(0, Math.min(1, p[2] / maxS)) * ih, p }));
        if (cs.length >= 2) {
          const dl = cs.map((c, i) => `${i ? 'L' : 'M'}${c.x.toFixed(1)},${c.y.toFixed(1)}`).join(' ');
          const ar = document.createElementNS(ns, 'path');
          ar.setAttribute('d', `${dl} L${cs[cs.length - 1].x.toFixed(1)},${pt + ih} L${cs[0].x.toFixed(1)},${pt + ih} Z`);
          ar.setAttribute('fill', 'var(--blue)'); ar.setAttribute('fill-opacity', '0.13'); svg.appendChild(ar);
          const ln = document.createElementNS(ns, 'path'); ln.setAttribute('class', 'chart-line'); ln.setAttribute('d', dl); svg.appendChild(ln);
        }
        cs.forEach((c) => {
          const dot = document.createElementNS(ns, 'circle');
          dot.setAttribute('class', 'chart-dot'); dot.setAttribute('cx', c.x.toFixed(1)); dot.setAttribute('cy', c.y.toFixed(1)); dot.setAttribute('r', cs.length <= 24 ? '3.3' : '2.2');
          dot.addEventListener('click', () => {
            qsa('.chart-dot.on', svg).forEach((e) => e.classList.remove('on')); dot.classList.add('on');
            $('c-tip-l').textContent = `${fmtHM(c.p[0])} · ${c.p[1]}% · ${fmtT(c.p[3])}`;
            $('c-tip-r').textContent = `${(c.p[2] / 10).toFixed(1)} W`;
            $('c-tip').classList.add('on');
          });
          svg.appendChild(dot);
        });
        box.appendChild(svg);
        $('c-t0').textContent = fmtHM(pts[0][0]); $('c-t1').textContent = fmtHM(pts[pts.length - 1][0]);
      }
      $('c-eta').textContent = d.is_live && d.online
        ? (d.eta_min === 0 ? zh(`已充 ${d.elapsed_min}m · 已充满`, `${d.elapsed_min}m · Full`) : d.eta_min > 0 ? zh(`已充 ${d.elapsed_min}m · 预计还需 ~${d.eta_min}m`, `${d.elapsed_min}m · ~${d.eta_min}m left`) : zh(`已插电 ${d.elapsed_min}m`, `Plugged ${d.elapsed_min}m`))
        : pts.length ? zh(`历史 · ${d.elapsed_min}m · ${d.start_soc}%→${d.end_soc}%`, `History · ${d.elapsed_min}m`) : zh('未插电 · 点击右上角看历史', 'Unplugged');
    } catch (_) {} finally { S.flight.curve = false; }
  }

  async function loadHs() {
    if (S.flight.hs) return;
    S.flight.hs = true;
    try {
      const cv = await ctlK('cvchg status');
      if (cv.WIRED_ONLINE !== '1') {
        $('hs-tag').textContent = zh('未插电', 'Unplugged'); $('hs-adp').textContent = '--'; $('hs-pwr').textContent = '--'; $('hs-cbl').textContent = '--'; $('hs-pdo').hidden = true;
        return;
      }
      const key = `${cv.CHARGE_TYPE}|${cv.ADV_SIG}|${cv.ADAPTER_POWER}`;
      if (!cv.ADV_SIG || key !== S.hsKey || !S.hsInfo) {
        const a = await ctlK('cvchg adv_info');
        if (a.ONLINE === '1') { S.hsInfo = a; S.hsKey = key; }
      }
      const a = S.hsInfo || {};
      const name = { 6: 'PD', 8: 'PPS', 13: 'VOOC', 14: 'SVOOC', 15: 'UFCS' }[a.CHARGE_TYPE] || a.USB_REAL_TYPE || '--';
      $('hs-tag').textContent = a.CAPTURED === '1' ? zh('已捕获', 'Captured') : 'Sysfs';
      $('hs-adp').textContent = [name, a.ADAPTER_ID && `ID ${a.ADAPTER_ID}`].filter(Boolean).join(' · ');
      const pw = Number(a.LIVE_ADAPTER_POWER_MW) || Number(a.ADAPTER_POWER_MW) || 0;
      $('hs-pwr').textContent = pw > 0 ? `${pw / 1000} W` : '--';
      $('hs-cbl').textContent = [a.EMARK_CABLE_TYPE, a.EMARK_CURR_MAX_MA > 0 && `${a.EMARK_CURR_MAX_MA / 1000}A`, a.EMARK_VOL_MAX_MV > 0 && `${a.EMARK_VOL_MAX_MV / 1000}V`].filter(Boolean).join(' · ') || '--';
      const pdo = a.CAPTURED === '1' ? (name === 'UFCS' ? a.UFCS_PDOS : name === 'PPS' ? (a.PPS_PDO_ACTIVE || a.PPS_PDOS) : name === 'PD' ? a.PD_SOURCE_CAPS : '') : '';
      $('hs-pdo').hidden = !pdo; $('hs-pdo').textContent = pdo ? `${name} · ${pdo.split('|').join(' · ')}` : '';
    } catch (_) {} finally { S.flight.hs = false; }
  }

  function renderSv(sv) {
    S.sv = sv;
    $('sv-plc').checked = !!sv.plc_bypass;
    $('sv-lim').value = Number(sv.chg_up_limit) || 0;
    $('sv-ma').value = Number(sv.svooc_max_ma) || 0;
    $('sv-sh').value = Number(sv.svooc_shell_emul_c) || 0;
    $('sv-dis').checked = !!sv.vooc_disable;
    syncChips('sv-lim'); syncChips('sv-ma');
    $('sv-plc-s').textContent = `${zh('实测', 'Live')}: ${sv.plc_live || '--'}`;
    $('sv-lim-s').textContent = `${zh('实测', 'Live')}: ${sv.limit_live || '--'}`;
    $('sv-tag').textContent = sv.plc_bypass ? zh('旁路', 'Bypass') : (Number(sv.chg_up_limit) >= 60 && Number(sv.chg_up_limit) <= 99 ? `${sv.chg_up_limit}%` : zh('默认', 'Stock'));
    setAlert('sv-alert', getWarn(sv));
  }

  async function loadChgCtl(force = false) {
    if (!force && fresh('chgctl')) return;
    if (S.flight.chgctl) return;
    S.flight.chgctl = true;
    try {
      const [sv, en, cv] = await Promise.all([ctlJ('svooc_get').catch(() => null), ctlJ('cvchg_enabled').catch(() => null), ctlK('cvchg status').catch(() => null)]);
      if (sv?.ok) renderSv(sv);
      if (en?.ok) { S.cv.en = !!en.enabled; $('cv-en').checked = S.cv.en; }
      if (cv?.RESULT === 'ok') {
        S.cv.st = cv; S.cv.ufcs = Number(cv.CFG_UFCS_ENABLE) === 1; S.cv.pps = Number(cv.CFG_PPS_ENABLE) === 1;
        $('cv-ufcs').checked = S.cv.ufcs; $('cv-pps').checked = S.cv.pps;
        $('cv-sh').checked = Number(cv.CFG_SHELL_TEMP_INJECT) === 1;
        $('cv-bk').checked = Number(cv.CFG_BYPASS_FORCE_BUCK) === 1;
        $('cv-fh').checked = Number(cv.CFG_FULL_HOOK_ENABLE) === 1;
        $('cv-lh').checked = Number(cv.CFG_LADDER_HOOK_ENABLE) === 1;
        if (cv.CFG_THERMAL_TARGET) $('cv-th').value = cv.CFG_THERMAL_TARGET;
        if (cv.CFG_SETPOINT) $('cv-sp').value = cv.CFG_SETPOINT;
        if (cv.CFG_UFCS_CAP_MAX) $('cv-um').value = Number(cv.CFG_UFCS_CAP_MAX) >= UFCS_MAX ? 0 : cv.CFG_UFCS_CAP_MAX;
        if (cv.CFG_PPS_CAP_MAX) $('cv-pm').value = Number(cv.CFG_PPS_CAP_MAX) >= PPS_MAX ? 0 : cv.CFG_PPS_CAP_MAX;
        syncChips('cv-th');
        const pid = Number(cv.SVC_PID) || 0, ph = (cv.CTL_PHASE || 'idle').toLowerCase();
        $('cv-tag').textContent = !S.cv.en ? zh('已关', 'Off') : ph === 'engaged' ? zh('接管中', 'Engaged') : ph === 'unsupported' ? zh('协议不支持', 'Unsup') : zh('待机', 'Idle');
        $('cv-tag').className = 'tag ' + (!S.cv.en ? '' : ph === 'engaged' ? 'green' : ph === 'unsupported' ? 'amber' : '');
        $('cv-svc').textContent = pid > 0 ? `PID ${pid} · ${ph}` : zh('未运行', 'Stopped');
      }
      S.ts.chgctl = Date.now();
    } finally { S.flight.chgctl = false; }
  }

  $('c-ref').addEventListener('click', () => busy($('c-ref'), () => Promise.all([loadCurve(S.sess), loadHs()])));
  $('c-exp').addEventListener('click', () => busy($('c-exp'), async () => { try { const r = await ctlJ(`chg_session_export ${S.sess}`); toast(r.path || zh('已导出', 'Exported')); } catch (e) { toast(e.message, 'err'); } }));
  $('c-clr').addEventListener('click', () => busy($('c-clr'), async () => { try { await ctlJ('chg_sessions_clear'); S.sess = 'live'; await loadCurve('live'); toast(zh('已清空', 'Cleared')); } catch (e) { toast(e.message, 'err'); } }));

  const closeSheet = () => { $('scrim').classList.remove('on'); $('sheet').classList.remove('on'); };
  $('scrim').addEventListener('click', closeSheet);
  $('btn-sess').addEventListener('click', async () => {
    try {
      const d = await ctlJ('chg_sessions'), list = $('sheet-list');
      list.innerHTML = '';
      const add = (id, t1, t2) => {
        const b = document.createElement('button');
        b.type = 'button'; b.className = 'sheet-opt' + (S.sess === id ? ' sel' : '');
        b.innerHTML = `<div class="row-t">${t1}</div><div class="row-d">${t2}</div>`;
        b.addEventListener('click', () => { closeSheet(); loadCurve(id); });
        list.appendChild(b);
      };
      add('live', zh('当前实时充电', 'Live Session'), zh('实时功率曲线与预估', 'Live power & ETA'));
      (d.sessions || []).forEach((s) => add(s.id, `${fmtMDHM(s.start_ts)}${s.active ? ' · Live' : ''}`, `${s.start_soc}%→${s.end_soc}% · ${(s.max_w10 / 10).toFixed(1)}W`));
      $('scrim').classList.add('on'); $('sheet').classList.add('on');
    } catch (e) { toast(e.message, 'err'); }
  });

  $('sv-save').addEventListener('click', () => busy($('sv-save'), async () => {
    const ma = intVal('sv-ma'), sh = intVal('sv-sh'), lm = intVal('sv-lim');
    if (ma === null || (ma !== 0 && (ma < 1000 || ma > SV_MAX))) return toast('SVOOC mA: 0 / 1000~11000', 'err');
    if (sh === null || (sh !== 0 && (sh < 350 || sh > 440))) return toast('Shell: 0 / 350~440', 'err');
    if (lm === null || (lm !== 0 && (lm < 60 || lm > 100))) return toast('Limit: 0 / 60~100', 'err');
    try { const r = await ctlJ(`svooc_set svooc_max_ma=${ma} svooc_shell_emul_c=${sh} chg_up_limit=${lm} plc_bypass=${$('sv-plc').checked ? 1 : 0} vooc_disable=${$('sv-dis').checked ? 1 : 0}`); renderSv(r); toast(getWarn(r) || zh('已保存并应用', 'Saved')); }
    catch (e) { setAlert('sv-alert', e.message, 'err'); toast(e.message, 'err'); }
  }));
  $('sv-reset').addEventListener('click', () => busy($('sv-reset'), async () => {
    try { renderSv(await ctlJ('svooc_reset')); toast(zh('已恢复默认', 'Reset')); } catch (e) { toast(e.message, 'err'); }
  }));

  $('cv-en').addEventListener('change', async (e) => {
    const v = e.target.checked; e.target.disabled = true;
    try { await ctlJ(`cvchg_toggle ${v ? 1 : 0}`); toast(v ? zh('已开启恒压快充', 'CV Enabled') : zh('已关闭并交还原厂', 'CV Disabled')); await loadChgCtl(true); }
    catch (err) { e.target.checked = !v; toast(err.message, 'err'); }
    finally { e.target.disabled = S.paused || !!S.cvConf; }
  });
  $('cv-save').addEventListener('click', () => busy($('cv-save'), async () => {
    const th = intVal('cv-th'), sp = intVal('cv-sp'), um = intVal('cv-um'), pm = intVal('cv-pm');
    if (th === null || th < 300 || th > 495) return toast('温控: 300~495', 'err');
    if (sp === null || sp < 4300 || sp > 4565) return toast('电压: 4300~4565', 'err');
    if (um === null || (um !== 0 && (um < 500 || um > UFCS_MAX))) return toast(`UFCS: 0 / 500~${UFCS_MAX}`, 'err');
    if (pm === null || (pm !== 0 && (pm < 500 || pm > PPS_MAX))) return toast(`PPS: 0 / 500~${PPS_MAX}`, 'err');
    const lh = $('cv-lh').checked ? 1 : 0;
    const args = `UFCS_ENABLE=${$('cv-ufcs').checked ? 1 : 0} PPS_ENABLE=${$('cv-pps').checked ? 1 : 0} SHELL_TEMP_INJECT=${$('cv-sh').checked ? 1 : 0} BYPASS_FORCE_BUCK=${$('cv-bk').checked ? 1 : 0} FULL_HOOK_ENABLE=${$('cv-fh').checked ? 1 : 0} LADDER_HOOK_ENABLE=${lh} THERMAL_TARGET=${th} UFCS_CAP_MAX=${um === 0 ? UFCS_MAX : um} PPS_CAP_MAX=${pm === 0 ? PPS_MAX : pm} SETPOINT=${sp} FV_TARGET=${Math.max(4560, sp)} PPS_SETPOINT=${lh ? 4550 : 4475}`;
    try { await ctlK(`cvchg set_conf ${args}`); toast(zh('已保存并应用', 'Saved')); await loadChgCtl(true); }
    catch (e) { setAlert('cv-alert', e.message, 'err'); toast(e.message, 'err'); }
  }));
  $('cv-def').addEventListener('click', () => busy($('cv-def'), async () => {
    try { await ctlJ('cvchg_toggle 1'); await ctlK(`cvchg set_conf UFCS_ENABLE=1 PPS_ENABLE=1 SHELL_TEMP_INJECT=1 BYPASS_FORCE_BUCK=0 FULL_HOOK_ENABLE=1 LADDER_HOOK_ENABLE=1 THERMAL_TARGET=450 UFCS_CAP_MAX=${UFCS_MAX} PPS_CAP_MAX=${PPS_MAX} SETPOINT=4560 FV_TARGET=4560 PPS_SETPOINT=4550`); toast(zh('已恢复默认', 'Reset')); await loadChgCtl(true); }
    catch (e) { toast(e.message, 'err'); }
  }));
  $('cv-rst').addEventListener('click', () => busy($('cv-rst'), async () => { try { await ctlK('cvchg restart_service'); toast(zh('服务已重启', 'Restarted')); await loadChgCtl(true); } catch (e) { toast(e.message, 'err'); } }));
  $('cv-clr').addEventListener('click', () => busy($('cv-clr'), async () => { try { await ctlK('cvchg clear_forces'); toast(zh('已清除接管', 'Cleared')); await loadChgCtl(true); } catch (e) { toast(e.message, 'err'); } }));

  // ---- Battery Unlock ----
  function setUvMode(m) {
    S.uv.mode = ['a1', 'a2', 'b'].includes(m) ? m : 'a1';
    qsa('#uv-grid .choice').forEach((b) => b.classList.toggle('sel', b.dataset.uv === S.uv.mode));
    $('uv-mv-wrap').style.opacity = S.uv.mode === 'a2' ? '0.45' : '1';
  }
  qsa('#uv-grid .choice').forEach((b) => b.addEventListener('click', () => setUvMode(b.dataset.uv)));

  async function loadUv(force = false) {
    if (!force && fresh('uv')) return;
    if (S.flight.uv) return;
    S.flight.uv = true;
    try {
      const u = await ctlJ('uvctl status');
      S.uv.data = u; S.ts.uv = Date.now();
      const cfg = u.config || {}, dev = u.device || {}, batt = u.battery || {};
      const eff = Number(batt.effective_shutdown_mv) || Number(u.active_mv) || 0;
      $('uv-tag').textContent = cfg.enabled ? (eff ? `${eff} mV` : zh('已开', 'On')) : zh('已关', 'Off');
      $('uv-tag').className = 'tag ' + (cfg.enabled ? 'green' : '');
      $('uv-sub').textContent = eff ? `${zh('当前生效', 'Active')} ${eff} mV` : zh('原厂关机电压', 'Stock cutoff');
      if (dev.slider_min_mv && dev.slider_max_mv) {
        S.uv.min = Number(dev.slider_min_mv); S.uv.max = Number(dev.slider_max_mv);
        $('uv-rng').textContent = `${S.uv.min}~${S.uv.max} mV`;
      }
      $('uv-en').checked = !!cfg.enabled;
      const map = { shutdown_only: 'a1', ddrc_zero: 'a2', deep_calib: 'b', a1: 'a1', a2: 'a2', b: 'b' };
      setUvMode(map[(cfg.mode || 'a1').toLowerCase()] || 'a1');
      if (cfg.target_mv) $('uv-mv').value = cfg.target_mv;
      syncChips('uv-mv');
      $('uv-ps').checked = !!cfg.no_super_ps;
      $('uv-rs').checked = !!cfg.real_soc;
      setAlert('uv-alert', getWarn(u));
    } catch (e) { setAlert('uv-alert', e.message, 'err'); }
    finally { S.flight.uv = false; }
  }

  async function saveUv(en) {
    let mvArg = '-';
    if (en && S.uv.mode !== 'a2') {
      const mv = intVal('uv-mv');
      if (mv === null || mv < S.uv.min || mv > S.uv.max) { toast(`${S.uv.min}~${S.uv.max} mV`, 'err'); return false; }
      mvArg = String(mv);
    }
    const r = en ? await ctlJ(`uvctl save ${S.uv.mode} ${mvArg} ${$('uv-ps').checked ? 1 : 0} ${$('uv-rs').checked ? 1 : 0}`) : await ctlJ('uvctl restore');
    toast(getWarn(r) || (en ? zh('已保存并应用', 'Saved') : zh('已恢复原厂', 'Restored')));
    await loadUv(true);
    return true;
  }
  $('uv-en').addEventListener('change', async (e) => {
    const v = e.target.checked; e.target.disabled = true;
    try { if (!(await saveUv(v))) e.target.checked = !v; } catch (err) { e.target.checked = !v; toast(err.message, 'err'); }
    finally { e.target.disabled = S.paused || !!S.uvConf; }
  });
  $('uv-save').addEventListener('click', () => busy($('uv-save'), async () => { try { await saveUv(true); } catch (e) { toast(e.message, 'err'); } }));
  $('uv-reset').addEventListener('click', () => busy($('uv-reset'), async () => { try { await saveUv(false); } catch (e) { toast(e.message, 'err'); } }));

  // ---- Navigation & Bento Jumps ----
  function scheduleLoad(page, sub, force) {
    requestAnimationFrame(() => setTimeout(() => triggerLoad(page, sub, force), 0));
  }

  function goPage(page, sub) {
    S.page = page;
    qsa('.nav-btn').forEach((b) => b.classList.toggle('on', b.dataset.page === page));
    qsa('.page').forEach((p) => p.classList.toggle('on', p.id === 'p-' + page));
    if (sub && S.sub[page] !== undefined) goSub(page, sub);
    else scheduleLoad(page, S.sub[page], false);
  }

  function goSub(group, sub) {
    S.sub[group] = sub;
    const bar = document.querySelector(`.seg[data-seg="${group}"]`);
    if (bar) qsa('.seg-btn', bar).forEach((b) => b.classList.toggle('on', b.dataset.sub === sub));
    qsa('.sub', $('p-' + group)).forEach((el) => el.classList.toggle('on', el.id === 's-' + sub));
    scheduleLoad(group, sub, false);
  }

  function triggerLoad(page, sub, force) {
    if (page === 'home') { if (force || !fresh('home', 5000)) loadHome(!S.fullDone || force, force); if (force || !fresh('gpu')) loadGpu(force, true); }
    else if (page === 'perf') {
      if (sub === 'gpu') loadGpu(force, true);
      else if (sub === 'sched') loadSched(force);
      else if (sub === 'sys') loadSys(force);
    } else if (page === 'chg') {
      if (sub === 'curve') { if (force || !fresh('curve', 8000)) { loadCurve(S.sess); loadHs(); } }
      else loadChgCtl(force);
    } else if (page === 'batt') {
      loadUv(force);
    }
  }

  qsa('.nav-btn').forEach((b) => b.addEventListener('click', () => goPage(b.dataset.page)));
  qsa('.seg').forEach((bar) => qsa('.seg-btn', bar).forEach((b) => b.addEventListener('click', () => goSub(bar.dataset.seg, b.dataset.sub))));
  qsa('[data-jump]').forEach((t) => t.addEventListener('click', () => {
    const [p, s] = t.dataset.jump.split(':');
    goPage(p, s);
  }));

  // ---- Top Actions ----
  $('btn-theme').addEventListener('click', () => {
    theme = theme === 'auto' ? 'dark' : theme === 'dark' ? 'light' : 'auto';
    localStorage.setItem('bushi_theme', theme);
    applyTheme();
    toast(zh({ auto: '跟随系统', dark: '深色模式', light: '浅色模式' }[theme], theme));
  });
  $('btn-lang').addEventListener('click', () => {
    lang = lang === 'zh' ? 'en' : 'zh';
    localStorage.setItem('bushi_lang', lang);
    applyI18n();
    S.gpu.railKey = '';
    renderGpu();
  });
  $('btn-refresh').addEventListener('click', async () => {
    const b = $('btn-refresh'); b.classList.add('spin');
    try { await triggerLoad(S.page, S.sub[S.page], true); }
    finally { setTimeout(() => b.classList.remove('spin'), 300); }
  });

  // ---- Init, Background Prewarm & Minimal Smart Polling ----
  applyTheme();
  applyI18n();
  syncChips('sv-lim'); syncChips('sv-ma'); syncChips('cv-th'); syncChips('uv-mv');
  if (visible()) {
    Promise.all([loadHome(true, false), loadGpu(false, true)]).then(() => {
      // Quietly prewarm secondary tabs one by one so tab switches render instantly with live data
      setTimeout(async () => {
        if (!visible()) return;
        await loadSched(false).catch(() => {});
        if (!visible()) return;
        await loadChgCtl(false).catch(() => {});
        if (!visible()) return;
        await loadUv(false).catch(() => {});
      }, 450);
    });
  }

  setInterval(() => {
    if (!visible()) return;
    if (S.page === 'home') loadHome(!S.fullDone, false);
    else if (S.page === 'chg' && S.sub.chg === 'curve' && S.sess === 'live' && !fresh('curve', 8000)) { loadCurve('live'); loadHs(); }
    else if (S.page === 'perf' && S.sub.perf === 'gpu' && S.gpu.data?.pending === 1) loadGpu(true, false);
  }, 6000);
})();
