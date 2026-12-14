const $ = (id) => document.getElementById(id);
const canvas = $('screen');
const ctx = canvas.getContext('2d');
const SAVE_KEY = 'graduation30.save2'; // 改了存档结构就换一个名字，旧存档不会读错
const SPEED = 4.2; // 格/秒
const LOOKS = {
  me: { shirt: '#4d7cc1', hair: '#2b2030' },
  xiaoman: { shirt: '#f2849e', hair: '#5a3526' },
  zhouye: { shirt: '#67b26f', hair: '#1f1a14' },
  tingyu: { shirt: '#9a8cc9', hair: '#222a3a' },
  dazhuang: { shirt: '#e0883a', hair: '#1a1a1a' },
  suwan: { shirt: '#4cb5b0', hair: '#7a3b2e' },
};

let state;          // 会被存档的部分
let map, player, others = [];
let busy = true;    // 对话或过场中，角色不能动
const keys = new Set();
const stick = { x: 0, y: 0, id: null };

const newState = () => ({
  day: 0, slot: 0, loc: 'classroom',
  rel: { xiaoman: 0, zhouye: 0, tingyu: 0, dazhuang: 0, suwan: 0 }, // 和每个人相处的次数
  love: { me: 0, zhou: 0 }, // 隐藏：小满对你、小满对周野
  flags: [], done: [],
  pending: null, // 随机事件触发了但还没播完，读档后接着播
});
const leftDays = () => 30 - state.day;
const timeCtx = () => ({ weekday: state.day % 7, slot: state.slot, left: leftDays() });
const placeOpen = (mapName) => PLACES.find((p) => p.map === mapName).open(timeCtx());
const sleep = (ms) => new Promise((resolve) => setTimeout(resolve, ms));
const save = () => localStorage.setItem(SAVE_KEY, JSON.stringify(state));
function load() {
  try { return JSON.parse(localStorage.getItem(SAVE_KEY)); } catch { return null; }
}

// ---------- 事件 ----------
function available(ev, mapName) {
  const left = leftDays();
  return !state.done.includes(ev.id)
    && ev.map === mapName && ev.slots.includes(state.slot)
    && left <= ev.from && left >= ev.to
    && (!ev.after || state.done.includes(ev.after))
    && Object.entries(ev.rel || {}).every(([who, n]) => state.rel[who] >= n)
    && (!ev.flag || state.flags.includes(ev.flag));
}

function apply(step) {
  if (step.love) state.love[step.love[0]] += step.love[1];
  if (step.flag && !state.flags.includes(step.flag)) state.flags.push(step.flag);
}

// 事件播完才存档，中途关掉网页就从事件开头重来
async function runEvent(ev) {
  const spendsSlot = !ev.auto && !ev.free && !ev.random;
  await scene(ev.script, spendsSlot);
  state.done.push(ev.id);
  state.pending = null;
  (ev.gain || []).forEach((who) => { state.rel[who] += 1; });
  save();
  if (spendsSlot) await endSlot();
  else refresh();
}

async function runAutos() {
  for (const ev of EVENTS.filter((e) => e.auto && available(e, state.loc))) await runEvent(ev);
}

// 时段开始时，按概率撞上一个随机事件：主角被送到事件发生的地方，播完留在原地，这个时段还能继续。
async function rollRandomEvent() {
  if (leftDays() === 30) return; // 第一天是教学
  const pool = EVENTS.filter((e) => e.random && placeOpen(e.map) && available(e, e.map));
  if (!pool.length || Math.random() >= RANDOM_CHANCE) return;
  const ev = pool[Math.floor(Math.random() * pool.length)];
  state.pending = ev.id;
  enter(ev.map);
  save();
  await runEvent(ev);
}

// ---------- 场景 ----------
function enter(name, from) {
  map = MAPS[name];
  state.loc = name;
  player = { who: 'me', ...((from && map.from && map.from[from]) || map.spawn) };
  refresh();
}

// 这个时段谁在哪。一个人同一时刻只出现在一处，按事件的先后顺序先到先得。
// 返回 { 地图名: [{ who, ev, x, y }] }，小地图、大地图、场景里的人都用它。
function placement() {
  const byMap = {};
  const used = new Set();
  const put = (mapName, ev, who) => {
    const m = MAPS[mapName];
    const at = (ev && ev.spots && ev.spots[who]) || (m.spots && m.spots[who]) || { x: m.w / 2, y: m.h / 2 };
    used.add(who);
    (byMap[mapName] ||= []).push({ who, ev, ...at });
  };
  const byCastSize = [...EVENTS].sort((a, b) => (b.cast ? b.cast.length : 0) - (a.cast ? a.cast.length : 0)); // 稳定排序，同样人数保持原顺序
  for (const ev of byCastSize) {
    if (ev.auto || !ev.cast || !placeOpen(ev.map) || !available(ev, ev.map)) continue;
    if (ev.cast.some((who) => used.has(who))) continue;
    for (const who of ev.cast) put(ev.map, ev, who);
  }
  const ctxNow = timeCtx();
  if (ctxNow.weekday < 5 && ctxNow.slot === 0) {
    for (const [who, home] of Object.entries(DAY_HOME)) if (!used.has(who)) put(home, null, who);
  }
  return byMap;
}

let placed = {};
const peopleAt = (mapName) => placed[mapName] || [];

function refresh() {
  placed = placement();
  others = peopleAt(state.loc);
  updateHud();
}

function updateHud() {
  const c = timeCtx();
  $('week').textContent = WEEK[c.weekday];
  $('slotName').textContent = SLOT_NAMES[c.slot];
  $('where').textContent = map.name;
  $('countdown').textContent = `距离毕业 ${c.left} 天`;
  [...$('dots').children].forEach((dot, i) => dot.classList.toggle('on', i === c.slot));
  $('cal').classList.toggle('weekend', c.weekday >= 5);
}

// ---------- 对话 ----------
function showLine(who, text, options) {
  $('dialog').hidden = false;
  $('speaker').textContent = who ? NAMES[who] : '';
  $('line').textContent = text;
  $('choices').replaceChildren();
  return new Promise((resolve) => {
    if (options) {
      advance = null;
      for (const option of options) {
        const button = document.createElement('button');
        button.type = 'button';
        button.textContent = option.text;
        button.onclick = (e) => { e.stopPropagation(); resolve(option); };
        $('choices').append(button);
      }
    } else {
      const shownAt = performance.now();
      // 短暂忽略输入，避免连点跳过下一句
      advance = () => { if (performance.now() - shownAt > 180) { advance = null; resolve(); } };
    }
  });
}
let advance = null;

async function play(script) {
  for (const step of script) {
    if (Array.isArray(step)) await showLine(step[0], step[1]);
    else if (step.choose) {
      const picked = await showLine('', '要怎么做？', step.choose);
      apply(picked);
      await play(picked.then || []);
    } else apply(step);
  }
}

// keepBusy：播完后紧接着还有过场，不要让角色在中间动起来
async function scene(script, keepBusy) {
  busy = true;
  stick.x = stick.y = 0;
  keys.clear();
  await play(script);
  $('dialog').hidden = true;
  busy = keepBusy || false;
}

// ---------- 过场卡片 ----------
function card(title, lines, buttons) {
  busy = true;
  $('hud').hidden = true;
  const el = $('card');
  el.hidden = false;
  const h = document.createElement('h1');
  h.textContent = title;
  el.replaceChildren(h, ...lines.map((t) => Object.assign(document.createElement('p'), { textContent: t })));
  return new Promise((resolve) => {
    for (const [label, value] of buttons) {
      const b = Object.assign(document.createElement('button'), { type: 'button', textContent: label });
      b.onclick = () => { el.hidden = true; $('hud').hidden = false; resolve(value); };
      el.append(b);
    }
  });
}

// ---------- 时间 ----------
// 切换时段时从左边划过的横幅，约 1.4 秒自动消失，点一下可以跳过。
function banner() {
  const el = $('banner');
  $('bannerTop').textContent = `距离毕业 ${leftDays()} 天`;
  $('bannerMain').textContent = `${WEEK[state.day % 7]} · ${SLOT_NAMES[state.slot]}`;
  el.hidden = false;
  el.classList.remove('show');
  void el.offsetWidth; // 重新触发动画
  el.classList.add('show');
  return new Promise((resolve) => {
    let finished = false;
    const finish = () => { if (finished) return; finished = true; el.hidden = true; el.onclick = null; resolve(); };
    el.onclick = finish;
    setTimeout(finish, 1400);
  });
}

// 每天三个时段：早上、下午、晚上。每个时段开始时主角回到默认位置（上学日在学校，晚上在家；周末见 defaultPlace）。
// 做完一件事，这个时段就过去了；也可以手动结束。
async function startSlot() {
  busy = true;
  stick.x = stick.y = 0;
  keys.clear();
  enter(defaultPlace(state.day % 7, state.slot));
  save();
  $('hud').hidden = true;
  await banner();
  $('hud').hidden = false;
  const hasFixedStory = EVENTS.some((e) => e.auto && available(e, e.map)); // 要在播放之前看，播完就算"已完成"了
  await runAutos();
  if (!hasFixedStory) await rollRandomEvent();
  busy = false;
}

async function endSlot() {
  busy = true;
  stick.x = stick.y = 0;
  keys.clear();
  state.slot += 1;
  if (state.slot > 2) {
    state.day += 1;
    state.slot = 0;
    if (state.day >= DEMO_DAYS) return finish();
  }
  save();
  return startSlot();
}

async function finish() {
  localStorage.removeItem(SAVE_KEY);
  const met = Object.entries(state.rel).filter(([, n]) => n > 0).map(([who, n]) => `${NAMES[who]} ${n} 次`);
  await card('试玩版结束', [
    `剩下的 ${30 - DEMO_DAYS} 天，还在写。`,
    `你和这些人相处过：${met.length ? met.join('、') : '谁也没有'}`,
    // 隐藏数值会剧透，只在网址后面加 ?debug 才显示
    ...(typeof location !== 'undefined' && /[?&]debug\b/.test(location.search)
      ? [`（调试：小满对你 ${state.love.me}，小满对周野 ${state.love.zhou}）`] : []),
  ], [['回到标题', 1]]);
  title();
}

async function menu() {
  if (busy) return;
  busy = true;
  stick.x = stick.y = 0;
  keys.clear();
  const endLabel = ['结束早上', '结束下午', '睡觉（结束这一天）'][state.slot];
  const picked = await showLine('', '要结束这个时段吗？', [{ text: endLabel, end: true }, { text: '继续逛逛' }]);
  $('dialog').hidden = true;
  if (picked.end) await endSlot();
  else busy = false;
}

async function title() {
  state = newState();
  const old = load();
  enter('classroom');
  const buttons = [['开始游戏', false]];
  if (old && old.day < DEMO_DAYS) buttons.unshift(['继续上次', true]);
  const resume = await card('毕业前三十天', ['试玩版'], buttons);
  if (!resume) return startSlot();
  state = old;
  enter(state.loc);
  const pending = state.pending && EVENTS.find((e) => e.id === state.pending);
  if (pending) return runEvent(pending);
  await runAutos();
  busy = false;
}

// ---------- 互动 ----------
function distanceTo(o) {
  const dx = Math.max(o.x - player.x, 0, player.x - (o.x + (o.w || 0)));
  const dy = Math.max(o.y - player.y, 0, player.y - (o.y + (o.h || 0)));
  return Math.hypot(dx, dy);
}

function nearest() {
  const targets = [...others, ...map.objects.filter((o) => o.id)];
  let best = null, bestDistance = 0.9;
  for (const t of targets) {
    const d = distanceTo(t);
    if (d < bestDistance) { best = t; bestDistance = d; }
  }
  return best;
}

async function go(to) {
  if (!placeOpen(to)) return scene([['', to === 'mall' ? '商场已经打烊了。' : '现在去不了。']]);
  enter(to, state.loc);
  save();
}

// 自己房间里的两个固定动作
const ACTIONS = {
  async bed() {
    if (state.slot !== 2) return scene([['', '还不到睡觉的时候。']]);
    await scene([['', '你躺下了。']], true);
    await endSlot();
  },
  async study() {
    await scene([['', '你坐下来做了一阵子题。']], true);
    await endSlot();
  },
};

async function interact() {
  const target = nearest();
  if (!target) return;
  if (target.to) return go(target.to);
  if (target.who) {
    if (target.ev) return runEvent(target.ev);
    const lines = CHAT[target.who];
    return scene([[target.who, lines[state.day % lines.length]]]);
  }
  const ev = EVENTS.find((e) => !e.auto && !e.random && e.obj === target.id && available(e, state.loc));
  if (ev) return runEvent(ev);
  if (ACTIONS[target.id]) return ACTIONS[target.id]();
  if (FLAVOR[target.id]) await scene(FLAVOR[target.id]);
}

// ---------- 移动 ----------
function blocked(x, y) {
  const r = 0.28;
  if (x < r || y < 0.6 || x > map.w - r || y > map.h - 0.1) return true;
  return map.objects.some((o) => x + r > o.x && x - r < o.x + o.w && y > o.y && y - 0.35 < o.y + o.h);
}

function update(dt) {
  if (busy) return;
  let dx = stick.x, dy = stick.y;
  if (keys.has('arrowleft') || keys.has('a')) dx -= 1;
  if (keys.has('arrowright') || keys.has('d')) dx += 1;
  if (keys.has('arrowup') || keys.has('w')) dy -= 1;
  if (keys.has('arrowdown') || keys.has('s')) dy += 1;
  const length = Math.hypot(dx, dy);
  if (length < 0.15) return;
  const step = (SPEED * dt) / Math.max(length, 1);
  if (!blocked(player.x + dx * step, player.y)) player.x += dx * step;
  if (!blocked(player.x, player.y + dy * step)) player.y += dy * step;
}

// ---------- 绘制 ----------
let view = { w: 0, h: 0, tile: 48 };
function resize() {
  const ratio = window.devicePixelRatio || 1;
  view.w = canvas.clientWidth;
  view.h = canvas.clientHeight;
  view.tile = Math.max(32, Math.min(view.h / 9, view.w / 13));
  canvas.width = view.w * ratio;
  canvas.height = view.h * ratio;
  ctx.setTransform(ratio, 0, 0, ratio, 0, 0);
}

function cameraAxis(focus, size, screen) {
  const world = size * view.tile;
  if (world <= screen) return (world - screen) / 2;
  return Math.max(0, Math.min(world - screen, focus * view.tile - screen / 2));
}

function rect(x, y, w, h, color) {
  ctx.fillStyle = color;
  ctx.fillRect(Math.floor(x), Math.floor(y), Math.ceil(w), Math.ceil(h));
}

function text(content, x, y, size, color) {
  ctx.font = `bold ${size}px system-ui, sans-serif`;
  ctx.textAlign = 'center';
  ctx.lineWidth = 3;
  ctx.strokeStyle = 'rgba(0,0,0,.65)';
  ctx.strokeText(content, x, y);
  ctx.fillStyle = color;
  ctx.fillText(content, x, y);
}

function drawPerson(p, T) {
  const look = LOOKS[p.who];
  const x = p.x * T, y = p.y * T, u = T / 16;
  ctx.fillStyle = 'rgba(0,0,0,.2)';
  ctx.beginPath();
  ctx.ellipse(x, y, 5 * u, 2 * u, 0, 0, Math.PI * 2);
  ctx.fill();
  rect(x - 3 * u, y - 4 * u, 2 * u, 4 * u, '#33304a');
  rect(x + u, y - 4 * u, 2 * u, 4 * u, '#33304a');
  rect(x - 4 * u, y - 11 * u, 8 * u, 7 * u, look.shirt);
  rect(x - 5 * u, y - 20 * u, 10 * u, 10 * u, '#f3c9a5');
  rect(x - 5 * u, y - 21 * u, 10 * u, 4 * u, look.hair);
  if (p.who === 'xiaoman' || p.who === 'tingyu') {
    rect(x - 6 * u, y - 19 * u, 2 * u, 10 * u, look.hair);
    rect(x + 4 * u, y - 19 * u, 2 * u, 10 * u, look.hair);
  }
  rect(x - 3 * u, y - 15 * u, u, 2 * u, '#2b2030');
  rect(x + 2 * u, y - 15 * u, u, 2 * u, '#2b2030');
  if (p.who !== 'me') text(NAMES[p.who], x, y - 23 * u, 12, '#fff');
}

function drawObject(o, T) {
  const x = o.x * T, y = o.y * T, w = o.w * T, h = o.h * T, tall = o.tall * T;
  rect(x, y - tall, w, h + tall, o.color);
  rect(x, y - tall, w, h, 'rgba(255,255,255,.22)'); // 顶面
  rect(x, y + h - 3, w, 3, 'rgba(0,0,0,.3)');
  if (o.label) text(o.label, Math.max(x + w / 2, 24), y + h - tall / 2, 13, '#fff');
}

function draw() {
  const T = view.tile;
  ctx.clearRect(0, 0, view.w, view.h);
  // 镜头永远跟着 focus。转折点那一幕只需要换掉它。
  const focus = player;
  const camX = cameraAxis(focus.x, map.w, view.w);
  const WALL = 1.6; // 顶部墙面的高度（格），镜头要能看到它
  const camY = cameraAxis(focus.y - 0.5 + WALL, map.h + WALL, view.h) - WALL * T;
  ctx.save();
  ctx.translate(-Math.round(camX), -Math.round(camY));

  rect(0, -WALL * T, map.w * T, WALL * T, map.wall);
  for (let y = 0; y < map.h; y++) {
    for (let x = 0; x < map.w; x++) rect(x * T, y * T, T, T, map.floor[(x + y) % 2]);
  }

  // 按脚下位置从远到近画，才能互相遮挡
  const items = [
    ...map.objects.map((o) => ({ depth: o.y + o.h, paint: () => drawObject(o, T) })),
    ...[player, ...others].map((p) => ({ depth: p.y, paint: () => drawPerson(p, T) })),
  ];
  items.sort((a, b) => a.depth - b.depth).forEach((i) => i.paint());

  // 找他能触发剧情：头顶一闪一闪的感叹号。最后画才不会被挡住；对话中不画
  if (!busy) {
    ctx.globalAlpha = 0.45 + 0.55 * (Math.sin(performance.now() / 180) + 1) / 2;
    for (const p of others) if (p.ev) text('!', p.x * T, p.y * T - 1.8 * T - 22, 22, '#ffd166'); // 在走近提示 ▼ 的上方
    ctx.globalAlpha = 1;
  }

  const target = busy ? null : nearest();
  if (target) {
    const x = (target.x + (target.w || 0) / 2) * T;
    const y = target.who ? target.y * T - 1.8 * T : (target.y + (target.h || 0)) * T + 16;
    text('▼', x, y, 16, '#fff'); // 感叹号留给"有剧情"，走近提示用小三角
  }
  ctx.restore();

  $('act').hidden = !target;
  if (target) $('act').textContent = target.who ? '说话' : target.to ? '进入' : '查看';
  // 对话和过场时小地图让位；大地图打开时它被盖住，不用画
  $('mini').hidden = $('hud').hidden || !$('dialog').hidden || atlasOpen;
  if (!$('mini').hidden) drawMini($('mini'), state.loc, false);
  if (atlasOpen) drawMini($('atlasCanvas'), atlasPlaces[atlasSel].map, true);
  $('stick').hidden = busy || !matchMedia('(pointer: coarse)').matches;
}

// ---------- 小地图和大地图 ----------
// 画一张地图的平面图：物件、出口、人物，以及（如果主角在这张图里）主角。
function drawMini(cv, mapName, big) {
  const m = MAPS[mapName];
  const g = cv.getContext('2d');
  const ratio = window.devicePixelRatio || 1;
  const W = cv.clientWidth, H = cv.clientHeight;
  if (cv.width !== Math.round(W * ratio) || cv.height !== Math.round(H * ratio)) {
    cv.width = Math.round(W * ratio);
    cv.height = Math.round(H * ratio);
  }
  g.setTransform(ratio, 0, 0, ratio, 0, 0);
  g.clearRect(0, 0, W, H);
  const pad = big ? 24 : 8;
  const s = Math.min((W - pad * 2) / m.w, (H - pad * 2) / m.h);
  const ox = (W - m.w * s) / 2, oy = (H - m.h * s) / 2;
  g.fillStyle = m.floor[0];
  g.fillRect(ox, oy, m.w * s, m.h * s);
  for (const o of m.objects) {
    g.fillStyle = o.to ? '#ffd166' : 'rgba(40, 30, 60, .6)';
    g.fillRect(ox + o.x * s, oy + o.y * s, Math.max(o.w * s, 2), Math.max(o.h * s, 2));
    if (big && o.to) {
      g.font = 'bold 12px system-ui, sans-serif';
      g.textAlign = 'center';
      g.fillStyle = '#2a2238';
      g.fillText(o.label, ox + (o.x + o.w / 2) * s, oy + (o.y + o.h / 2) * s + 4);
    }
  }
  g.strokeStyle = 'rgba(255, 255, 255, .85)';
  g.lineWidth = 2;
  g.strokeRect(ox, oy, m.w * s, m.h * s);
  const dot = (x, y, color, r) => {
    g.beginPath();
    g.arc(ox + x * s, oy + y * s, r, 0, Math.PI * 2);
    g.fillStyle = color;
    g.fill();
    g.strokeStyle = '#fff';
    g.lineWidth = 1.5;
    g.stroke();
  };
  for (const p of peopleAt(mapName)) {
    dot(p.x, p.y, LOOKS[p.who].shirt, big ? 7 : 4);
    if (big) {
      g.font = 'bold 13px system-ui, sans-serif';
      g.textAlign = 'center';
      g.lineWidth = 3;
      g.strokeStyle = 'rgba(0, 0, 0, .7)';
      g.strokeText(NAMES[p.who], ox + p.x * s, oy + p.y * s - 12);
      g.fillStyle = '#fff';
      g.fillText(NAMES[p.who], ox + p.x * s, oy + p.y * s - 12);
    }
  }
  if (mapName === state.loc) {
    const pulse = (Math.sin(performance.now() / 220) + 1) / 2;
    g.beginPath();
    g.arc(ox + player.x * s, oy + player.y * s, (big ? 9 : 6) + pulse * 5, 0, Math.PI * 2);
    g.fillStyle = `rgba(77, 124, 193, ${0.35 - pulse * 0.25})`;
    g.fill();
    dot(player.x, player.y, LOOKS.me.shirt, big ? 7 : 4.5);
  }
}

let atlasOpen = false, atlasPlaces = [], atlasSel = 0, traveling = false;

function openAtlas() {
  if (busy || atlasOpen) return;
  busy = true;
  stick.x = stick.y = 0;
  keys.clear();
  atlasPlaces = PLACES.filter((p) => p.open(timeCtx()));
  atlasSel = Math.max(0, atlasPlaces.findIndex((p) => p.map === state.loc));
  $('atlasInfo').textContent = `${WEEK[state.day % 7]} · ${SLOT_NAMES[state.slot]}`;
  $('atlasList').replaceChildren(...atlasPlaces.map((p, i) => {
    const row = document.createElement('div');
    row.className = 'row';
    row.style.setProperty('--i', i);
    const name = Object.assign(document.createElement('span'), { className: 'name', textContent: p.label });
    row.append(name);
    for (const who of peopleAt(p.map).map((x) => x.who)) {
      const chip = Object.assign(document.createElement('span'), { className: 'chip', textContent: NAMES[who] });
      chip.style.setProperty('--c', LOOKS[who].shirt);
      row.append(chip);
    }
    if (p.map === state.loc) row.append(Object.assign(document.createElement('span'), { className: 'here', textContent: '现在在这里' }));
    row.onclick = () => travel(p.map);
    row.onmouseenter = () => selectAtlas(i);
    return row;
  }));
  atlasOpen = true;
  $('atlas').hidden = false;
  selectAtlas(atlasSel);
}

function selectAtlas(i) {
  atlasSel = i;
  [...$('atlasList').children].forEach((row, j) => row.classList.toggle('sel', j === i));
  $('atlasTitle').textContent = atlasPlaces[i].label;
}

function closeAtlas() {
  atlasOpen = false;
  $('atlas').hidden = true;
  busy = false;
}

// 一道斜向色块划过屏幕，划到一半时换地图。不消耗时间。
async function travel(mapName) {
  if (traveling) return;
  if (mapName === state.loc) return closeAtlas();
  traveling = true;
  $('wipe').classList.add('go');
  await sleep(320);
  atlasOpen = false;
  $('atlas').hidden = true;
  enter(mapName);
  save();
  await sleep(380);
  $('wipe').classList.remove('go');
  traveling = false;
  busy = false;
}

function atlasKey(key, e) {
  if (traveling) return;
  if (key === 'arrowdown' || key === 's') selectAtlas((atlasSel + 1) % atlasPlaces.length);
  else if (key === 'arrowup' || key === 'w') selectAtlas((atlasSel + atlasPlaces.length - 1) % atlasPlaces.length);
  else if (key === 'enter' || key === ' ' || key === 'e') { if (!e.repeat) travel(atlasPlaces[atlasSel].map); }
  else if (key === 'm' || key === 'escape') closeAtlas();
}

// ---------- 输入 ----------
addEventListener('keydown', (e) => {
  const key = e.key.toLowerCase();
  if (atlasOpen) {
    if (e.ctrlKey || e.metaKey || e.altKey) return; // 刷新、切换地址栏等交给浏览器
    if (['arrowdown', 'arrowup', 's', 'w', 'enter', ' ', 'e', 'm', 'escape'].includes(key)) {
      e.preventDefault();
      atlasKey(key, e);
    }
    return;
  }
  if (key === ' ' || key === 'enter' || key === 'e') {
    if (e.target.tagName === 'BUTTON') return; // 交给按钮自己处理
    e.preventDefault();
    if (e.repeat) return;
    if (advance) advance();
    else if (!busy) interact();
  } else if (key === 'm') {
    if (!e.repeat) openAtlas();
  } else if (key === 't') {
    if (!e.repeat) menu();
  } else keys.add(key);
});
addEventListener('keyup', (e) => keys.delete(e.key.toLowerCase()));
addEventListener('blur', () => keys.clear());
$('dialog').addEventListener('click', () => advance && advance());
$('act').addEventListener('click', () => { $('act').blur(); if (!busy) interact(); });
$('menu').addEventListener('click', () => { $('menu').blur(); menu(); });
$('mini').addEventListener('click', openAtlas);
$('atlasClose').addEventListener('click', () => { if (!traveling) closeAtlas(); });
$('atlasMap').addEventListener('click', (e) => { if (e.target !== $('atlasCanvas') && !traveling) closeAtlas(); });

function moveStick(e) {
  const box = $('stick').getBoundingClientRect();
  let x = (e.clientX - box.left - box.width / 2) / 44;
  let y = (e.clientY - box.top - box.height / 2) / 44;
  const length = Math.hypot(x, y);
  if (length > 1) { x /= length; y /= length; }
  Object.assign(stick, { x, y });
  $('knob').style.transform = `translate(${x * 38}px, ${y * 38}px)`;
}
function releaseStick() {
  Object.assign(stick, { x: 0, y: 0, id: null });
  $('knob').style.transform = '';
}
$('stick').addEventListener('pointerdown', (e) => {
  stick.id = e.pointerId;
  $('stick').setPointerCapture(e.pointerId);
  moveStick(e);
});
$('stick').addEventListener('pointermove', (e) => { if (e.pointerId === stick.id) moveStick(e); });
$('stick').addEventListener('pointerup', releaseStick);
$('stick').addEventListener('pointercancel', releaseStick);

// ---------- 启动 ----------
addEventListener('resize', resize);
resize();
let last = performance.now();
function frame(now) {
  update(Math.min((now - last) / 1000, 0.05));
  last = now;
  if (busy) releaseStick();
  draw();
  requestAnimationFrame(frame);
}
title();
requestAnimationFrame(frame);
