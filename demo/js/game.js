const $ = (id) => document.getElementById(id);
const canvas = $('screen');
const ctx = canvas.getContext('2d');
const SAVE_KEY = 'graduation30.save';
const SPEED = 4.2; // 格/秒
const LOOKS = {
  me: { shirt: '#4d7cc1', hair: '#2b2030' },
  xiaoman: { shirt: '#f2849e', hair: '#5a3526' },
  zhouye: { shirt: '#67b26f', hair: '#1f1a14' },
};
const COMPANIONS = { xiaoman: ['xiaoman'], zhouye: ['zhouye'], both: ['xiaoman', 'zhouye'], alone: [] };

let state;          // 会被存档的部分
let map, player, others = [], trail = [];
let busy = true;    // 对话或过场中，角色不能动
const keys = new Set();
const stick = { x: 0, y: 0, id: null };

const newState = () => ({ day: 0, phase: 'school', heart: 0, gain: 0, company: null, talked: [], seen: false });
const save = () => localStorage.setItem(SAVE_KEY, JSON.stringify(state));
function load() {
  try { return JSON.parse(localStorage.getItem(SAVE_KEY)); } catch { return null; }
}

// ---------- 场景 ----------
function enter(name) {
  map = MAPS[name];
  player = { who: 'me', ...map.spawn };
  others = Object.entries(map.people).map(([who, p]) => ({ who, ...p }));
  if (state.phase === 'mall') {
    others = COMPANIONS[state.company].map((who, i) => ({ who, x: player.x - 1 - i, y: player.y, follow: true }));
  }
  trail = [];
  updateHud();
}

function updateHud() {
  const day = DAYS[state.day];
  $('day').textContent = `距离毕业 ${day.left} 天 · ${map.name}`;
  $('heart').textContent = `♥ 心动值 ${state.heart}`;
  const spot = MAPS.mall.objects.find((o) => o.id === day.spot).label;
  let goal;
  if (state.phase === 'mall') goal = state.seen ? '想回家时走到出口' : `去${spot}看看`;
  else {
    const rest = ['zhouye', 'xiaoman'].filter((w) => !state.talked.includes(w));
    goal = rest.length ? `和${rest.map((w) => NAMES[w]).join('、')}说说话` : '放学了，去门口';
  }
  $('goal').textContent = goal;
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

function addHeart(n) {
  state.heart += n;
  state.gain += n;
  updateHud();
}

async function play(script) {
  for (const step of script) {
    if (Array.isArray(step)) await showLine(step[0], step[1]);
    else if (step.choose) {
      const picked = await showLine('', '要怎么做？', step.choose);
      if (picked.heart) addHeart(picked.heart);
      await play(picked.then);
    } else if (step.heart) addHeart(step.heart);
  }
}

async function scene(script) {
  busy = true;
  stick.x = stick.y = 0;
  keys.clear();
  await play(script);
  $('dialog').hidden = true;
  busy = false;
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

async function startDay() {
  Object.assign(state, { phase: 'school', gain: 0, company: null, talked: [], seen: false });
  save();
  enter('classroom');
  await card(`距离毕业 ${DAYS[state.day].left} 天`, [], [['继续', 1]]);
  await scene(DAYS[state.day].intro);
}

async function leaveSchool() {
  busy = true;
  const company = await card('放学了', ['今天和谁去商场？'], [
    [`叫上${NAMES.xiaoman}`, 'xiaoman'],
    [`叫上${NAMES.zhouye}`, 'zhouye'],
    ['三个人一起', 'both'],
    ['自己去', 'alone'],
  ]);
  Object.assign(state, { phase: 'mall', company });
  save();
  enter('mall');
  busy = false;
}

async function goHome() {
  const lines = [state.gain ? `心动值 +${state.gain}` : '心动值没有变化'];
  await card('回家了', lines, [['睡觉', 1]]);
  state.day += 1;
  if (state.day < DAYS.length) return startDay();
  localStorage.removeItem(SAVE_KEY);
  await card('试玩版结束', ['剩下的 27 天，还在写。', `最终心动值 ${state.heart}`], [['回到标题', 1]]);
  title();
}

async function title() {
  state = newState();
  const old = load();
  enter('classroom');
  const buttons = [['开始游戏', false]];
  if (old && DAYS[old.day]) buttons.unshift(['继续上次', true]);
  const resume = await card('毕业前三十天', ['试玩版'], buttons);
  if (!resume) return startDay();
  state = old;
  enter(state.phase === 'mall' ? 'mall' : 'classroom');
  busy = false;
}

// ---------- 互动 ----------
function distanceTo(o) {
  const dx = Math.max(o.x - player.x, 0, player.x - (o.x + (o.w || 0)));
  const dy = Math.max(o.y - player.y, 0, player.y - (o.y + (o.h || 0)));
  return Math.hypot(dx, dy);
}

function nearest() {
  const targets = [
    ...others.filter((o) => !o.follow),
    ...map.objects.filter((o) => o.id),
  ];
  let best = null, bestDistance = 0.9;
  for (const t of targets) {
    const d = distanceTo(t);
    if (d < bestDistance) { best = t; bestDistance = d; }
  }
  return best;
}

async function interact() {
  const target = nearest();
  if (!target) return;
  const day = DAYS[state.day];

  if (target.who) {
    const again = state.talked.includes(target.who);
    await scene(again ? [[target.who, target.who === 'zhouye' ? '还不去？等我替你去啊。' : '卷子！别忘了。']] : day[target.who]);
    if (!again) { state.talked.push(target.who); save(); updateHud(); }
  } else if (target.id === 'door') {
    if (state.talked.length < 2) await scene([['', '还没和他们说上话，再待一会儿。']]);
    else await leaveSchool();
  } else if (target.id === 'exit') {
    if (!state.seen) await scene([['', '来都来了，再逛逛。']]);
    else await goHome();
  } else if (state.phase === 'mall' && target.id === day.spot && !state.seen) {
    // 事件播完才存档，中途关掉网页就从事件开头重来
    await scene(day.outing[state.company]);
    state.seen = true;
    save();
    updateHud();
  } else if (FLAVOR[target.id]) {
    await scene(FLAVOR[target.id]);
  }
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
  const before = { x: player.x, y: player.y };
  if (!blocked(player.x + dx * step, player.y)) player.x += dx * step;
  if (!blocked(player.x, player.y + dy * step)) player.y += dy * step;
  if (player.x === before.x && player.y === before.y) return;

  // 按走过的距离记脚印（每 0.1 格一个），跟随间距才不受帧率影响
  if (trail.length && Math.hypot(before.x - trail[0].x, before.y - trail[0].y) < 0.1) return;
  trail.unshift(before);
  trail.length = Math.min(trail.length, 40);
  others.filter((o) => o.follow).forEach((o, i) => {
    const point = trail[(i + 1) * 16];
    if (point) Object.assign(o, point);
  });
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
  if (p.who === 'xiaoman') {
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

  const target = busy ? null : nearest();
  if (target) {
    const x = (target.x + (target.w || 0) / 2) * T;
    const y = target.who ? target.y * T - 1.8 * T : (target.y + (target.h || 0)) * T + 16;
    text('!', x, y, 22, '#ffd166');
  }
  ctx.restore();

  $('act').hidden = !target;
  if (target) $('act').textContent = target.who ? '说话' : '查看';
  $('stick').hidden = busy || !matchMedia('(pointer: coarse)').matches;
}

// ---------- 输入 ----------
addEventListener('keydown', (e) => {
  const key = e.key.toLowerCase();
  if (key === ' ' || key === 'enter' || key === 'e') {
    if (e.target.tagName === 'BUTTON') return; // 交给按钮自己处理
    e.preventDefault();
    if (e.repeat) return;
    if (advance) advance();
    else if (!busy) interact();
  } else keys.add(key);
});
addEventListener('keyup', (e) => keys.delete(e.key.toLowerCase()));
addEventListener('blur', () => keys.clear());
$('dialog').addEventListener('click', () => advance && advance());
$('act').addEventListener('click', () => { $('act').blur(); if (!busy) interact(); });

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
