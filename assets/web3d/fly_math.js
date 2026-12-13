// Чистая математика полёта камеры (Шаг 4): без three.js, тестируется node --test.
// Соглашения: yaw — градусы в плане, 0 = +X, рост по часовой (план: x вправо, y вниз экрана
// = three z); pitch — градусы, положительное значение = наклон вниз. Векторы — {x,y,z} three (y вверх).

export function clampPitch(pitchDeg) {
  return Math.max(-89, Math.min(89, pitchDeg));
}

export function normalizeYaw(yawDeg) {
  return ((yawDeg % 360) + 360) % 360;
}

// Направление взгляда для pitch: view — с учётом pitch, horizon — только yaw.
export function forwardVector(yawDeg, pitchDeg, mode) {
  const yaw = (yawDeg * Math.PI) / 180;
  const pitch = (pitchDeg * Math.PI) / 180;
  if (mode === 'view') {
    return {
      x: Math.cos(yaw) * Math.cos(pitch),
      y: -Math.sin(pitch),
      z: Math.sin(yaw) * Math.cos(pitch),
    };
  }
  return { x: Math.cos(yaw), y: 0, z: Math.sin(yaw) };
}

// Вектор вправо на экране при горизонтальном взгляде (кросс с мировой вертикалью).
export function rightVector(yawDeg) {
  const yaw = (yawDeg * Math.PI) / 180;
  return { x: -Math.sin(yaw), y: 0, z: Math.cos(yaw) };
}

// Желаемое направление движения по клавишам; up/down — всегда по мировой оси Y.
export function moveWish({ yawDeg, pitchDeg, mode, forward, back, left, right, up, down }) {
  const f = forwardVector(yawDeg, pitchDeg, mode);
  const r = rightVector(yawDeg);
  const v = { x: 0, y: 0, z: 0 };
  if (forward) { v.x += f.x; v.y += f.y; v.z += f.z; }
  if (back) { v.x -= f.x; v.y -= f.y; v.z -= f.z; }
  if (right) { v.x += r.x; v.y += r.y; v.z += r.z; }
  if (left) { v.x -= r.x; v.y -= r.y; v.z -= r.z; }
  if (up) v.y += 1;
  if (down) v.y -= 1;
  const len = Math.hypot(v.x, v.y, v.z);
  if (len < 1e-9) return { x: 0, y: 0, z: 0 };
  return { x: v.x / len, y: v.y / len, z: v.z / len };
}

export function speedMultiplier({ ctrl = false, alt = false } = {}) {
  return (ctrl ? 3 : 1) * (alt ? 0.3 : 1);
}

export function adjustBaseSpeed(baseSpeed, deltaY) {
  const next = baseSpeed * Math.exp(-deltaY * 0.001);
  return Math.max(0.5, Math.min(30, next));
}

// Плавный разгон/торможение: экспоненциальное сближение скорости с желаемой.
export function accelerate(vel, desired, dt, responsiveness = 10) {
  if (dt <= 0) return { ...vel };
  const k = 1 - Math.exp(-dt * responsiveness);
  return {
    x: vel.x + (desired.x - vel.x) * k,
    y: vel.y + (desired.y - vel.y) * k,
    z: vel.z + (desired.z - vel.z) * k,
  };
}

// Дельты поворота от движения мыши (градусы): мышь вправо — поворот вправо
// (yaw растёт, план по часовой), мышь вверх (dy<0) — взгляд вверх (pitch вниз
// уменьшается), если инверсия Y выключена.
export function lookAngles(dx, dy, sensitivity = 1, invertY = false) {
  const perPx = 0.14 * sensitivity; // градусы на пиксель
  return {
    dYaw: dx * perPx,
    dPitch: (invertY ? -dy : dy) * perPx,
  };
}

// ── Траектория камеры кадра (Шаг 5): зеркало Dart sampleCameraPath ──────────
// Точки: {time,x,y,height,yaw,tilt,focalLength,segmentMode?} в конвенции модели
// камеры (yaw как в Camera.rotation). Режим отрезка — из стартовой точки.
function _shortDelta(from, to) {
  let d = normalizeYaw(to - from);
  return d > 180 ? d - 360 : d;
}

export function prepareCameraPath(points) {
  const sorted = [...(points || [])].sort((a, b) => a.time - b.time);
  const pts = [];
  for (const p of sorted) {
    if (pts.length && Math.abs(p.time - pts[pts.length - 1].time) < 1e-9) {
      pts[pts.length - 1] = p;
    } else {
      pts.push(p);
    }
  }
  const yawU = [];
  for (let i = 0; i < pts.length; i++) {
    yawU.push(i === 0 ? pts[i].yaw : yawU[i - 1] + _shortDelta(pts[i - 1].yaw, pts[i].yaw));
  }
  return { pts, yawU };
}

function _tangents(v, t) {
  const n = v.length;
  if (n < 2) return v.map(() => 0);
  const m = new Array(n).fill(0);
  for (let i = 0; i < n; i++) {
    if (i === 0) m[i] = (v[1] - v[0]) / (t[1] - t[0]);
    else if (i === n - 1) m[i] = (v[n - 1] - v[n - 2]) / (t[n - 1] - t[n - 2]);
    else m[i] = (v[i + 1] - v[i - 1]) / (t[i + 1] - t[i - 1]);
  }
  return m;
}

function _hermite(p0, p1, m0, m1, dt, u) {
  const u2 = u * u, u3 = u2 * u;
  const h00 = 2 * u3 - 3 * u2 + 1;
  const h10 = u3 - 2 * u2 + u;
  const h01 = -2 * u3 + 3 * u2;
  const h11 = u3 - u2;
  return h00 * p0 + h10 * dt * m0 + h01 * p1 + h11 * dt * m1;
}

export function sampleCameraPath(points, t) {
  if (!points || !points.length) return null;
  const { pts, yawU } = prepareCameraPath(points);
  const poseAt = (i) => ({
    x: pts[i].x, y: pts[i].y, height: pts[i].height,
    yaw: normalizeYaw(yawU[i]), tilt: pts[i].tilt || 0,
    focalLength: pts[i].focalLength,
  });
  if (pts.length === 1 || t <= pts[0].time) return poseAt(0);
  if (t >= pts[pts.length - 1].time) return poseAt(pts.length - 1);

  let i = 0;
  while (i < pts.length - 2 && t > pts[i + 1].time) i++;
  const a = pts[i], b = pts[i + 1];
  const dt = b.time - a.time;
  const u = dt <= 0 ? 1 : Math.min(1, Math.max(0, (t - a.time) / dt));
  const mode = a.segmentMode === 'linear' || a.segmentMode === 'easeEnds' ? a.segmentMode : 'smooth';

  const times = pts.map((e) => e.time);
  const tangentsFor = (get) => _tangents(pts.map(get), times);
  const fields = {
    x: tangentsFor((e) => e.x),
    y: tangentsFor((e) => e.y),
    height: tangentsFor((e) => e.height),
    tilt: tangentsFor((e) => e.tilt || 0),
    focalLength: tangentsFor((e) => e.focalLength),
    yawU: _tangents(yawU, times),
  };
  const interp = (va, vb, ma, mb) => {
    if (mode === 'linear') return va + (vb - va) * u;
    if (mode === 'easeEnds') {
      const k = u * u * (3 - 2 * u);
      return va + (vb - va) * k;
    }
    return _hermite(va, vb, ma, mb, dt, u);
  };
  return {
    x: interp(a.x, b.x, fields.x[i], fields.x[i + 1]),
    y: interp(a.y, b.y, fields.y[i], fields.y[i + 1]),
    height: interp(a.height, b.height, fields.height[i], fields.height[i + 1]),
    yaw: normalizeYaw(interp(yawU[i], yawU[i + 1], fields.yawU[i], fields.yawU[i + 1])),
    tilt: interp(a.tilt || 0, b.tilt || 0, fields.tilt[i], fields.tilt[i + 1]),
    focalLength: interp(a.focalLength, b.focalLength, fields.focalLength[i], fields.focalLength[i + 1]),
  };
}
