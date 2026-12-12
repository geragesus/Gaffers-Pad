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
