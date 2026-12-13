// Node-тесты чистой математики полёта: node --test test/js/fly_math.test.mjs
import { test } from 'node:test';
import assert from 'node:assert/strict';
import {
  clampPitch, normalizeYaw, forwardVector, rightVector, moveWish,
  speedMultiplier, adjustBaseSpeed, accelerate, lookAngles, sampleCameraPath,
} from '../../assets/web3d/fly_math.js';

const close = (a, b, eps = 1e-9) => Math.abs(a - b) < eps;

test('clampPitch ограничивает ±89', () => {
  assert.equal(clampPitch(120), 89);
  assert.equal(clampPitch(-120), -89);
  assert.equal(clampPitch(30), 30);
});

test('normalizeYaw приводит к [0,360)', () => {
  assert.equal(normalizeYaw(-90), 270);
  assert.equal(normalizeYaw(370), 10);
  assert.equal(normalizeYaw(360), 0);
});

test('forwardVector horizon игнорирует pitch, view учитывает', () => {
  const h = forwardVector(90, 45, 'horizon'); // план +Y
  assert.ok(close(h.x, 0) && close(h.z, 1) && h.y === 0);
  const v = forwardVector(0, 90, 'view'); // восточная, pitch 90 вниз
  assert.ok(close(v.y, -1));
  const v2 = forwardVector(90, 0, 'view');
  assert.ok(close(v2.z, 1) && close(v2.y, 0));
});

test('rightVector перпендикулярен горизонтальному взгляду', () => {
  const r = rightVector(0); // взгляд +X: вправо = +Z (план вниз)
  assert.ok(close(r.x, 0) && close(r.z, 1));
  const r90 = rightVector(90); // взгляд +Z: вправо = -X
  assert.ok(close(r90.x, -1) && close(r90.z, 0));
});

test('moveWish: WASD по горизонту не зависит от pitch; Space/Shift — мировая вертикаль', () => {
  const fwd = moveWish({ yawDeg: 0, pitchDeg: 60, mode: 'horizon', forward: true });
  assert.ok(close(fwd.x, 1) && close(fwd.y, 0) && close(fwd.z, 0));
  const up = moveWish({ yawDeg: 0, pitchDeg: 60, mode: 'view', up: true });
  assert.deepEqual(up, { x: 0, y: 1, z: 0 });
  const strafe = moveWish({ yawDeg: 0, pitchDeg: 0, mode: 'horizon', right: true });
  assert.ok(close(strafe.z, 1));
  const none = moveWish({ yawDeg: 0, pitchDeg: 0, mode: 'horizon' });
  assert.deepEqual(none, { x: 0, y: 0, z: 0 });
  const diag = moveWish({ yawDeg: 0, pitchDeg: 0, mode: 'horizon', forward: true, right: true });
  assert.ok(close(Math.hypot(diag.x, diag.y, diag.z), 1)); // нормирован
});

test('speedMultiplier и adjustBaseSpeed с клампами', () => {
  assert.equal(speedMultiplier({}), 1);
  assert.equal(speedMultiplier({ ctrl: true }), 3);
  assert.equal(speedMultiplier({ alt: true }), 0.3);
  assert.ok(close(speedMultiplier({ ctrl: true, alt: true }), 0.9));
  assert.ok(adjustBaseSpeed(6, -100) > 6); // колесо вверх — быстрее
  assert.equal(adjustBaseSpeed(29, -100000), 30); // кламп сверху
  assert.equal(adjustBaseSpeed(0.6, 100000), 0.5); // кламп снизу
});

test('accelerate: монотонно приближается, без overshoot; dt<=0 без изменений', () => {
  const v0 = { x: 0, y: 0, z: 0 };
  const desired = { x: 10, y: 0, z: 0 };
  let v = v0;
  for (let i = 0; i < 200; i++) v = accelerate(v, desired, 1 / 60, 10);
  assert.ok(v.x < 10 && v.x > 9.9);
  assert.deepEqual(accelerate(v0, desired, 0), v0);
  const one = accelerate(v0, desired, 1 / 60, 10);
  assert.ok(one.x > 0 && one.x < 10);
});

test('lookAngles: мышь вправо — yaw+, вверх — pitch меньше; инверсия меняет знак pitch', () => {
  const a = lookAngles(100, -50, 1, false);
  assert.ok(a.dYaw > 0);
  assert.ok(a.dPitch < 0);
  const inv = lookAngles(100, -50, 1, true);
  assert.ok(inv.dPitch > 0);
  const fast = lookAngles(100, 0, 2, false);
  assert.ok(Math.abs(fast.dYaw) > Math.abs(a.dYaw));
});

// ── Траектория камеры (Шаг 5) ───────────────────────────────────────────────
const traj = [
  { time: 0, x: 0, y: 0, height: 1.5, yaw: 350, tilt: 0, focalLength: 24 },
  { time: 2, x: 2, y: 0, height: 1.5, yaw: 10, tilt: 0, focalLength: 24 },
  { time: 5, x: 4, y: 3, height: 2.5, yaw: 80, tilt: 20, focalLength: 85 },
];

test('sampleCameraPath проходит через точки и yaw кратчайшей дугой', () => {
  assert.deepEqual(sampleCameraPath([], 1), null);
  const mid = sampleCameraPath(traj, 1);
  assert.ok(close(mid.x, 1, 0.1)); // CR с будущим влиянием: ~1.05 в середине
  assert.ok(close(mid.yaw, 358, 2.5)); // кратчайшая дуга с влиянием следующей точки
  const twoYaw = sampleCameraPath([traj[0], traj[1]], 1);
  assert.ok(close(twoYaw.yaw, 0, 1e-9)); // 350→10 ровно через 0 на двух точках
  const at = sampleCameraPath(traj, 5);
  assert.ok(close(at.x, 4) && close(at.y, 3) && close(at.focalLength, 85));
});

test('sampleCameraPath: скорость непрерывна в стыке (правая/левая производные)', () => {
  const e = 0.001;
  const left = (sampleCameraPath(traj, 2).x - sampleCameraPath(traj, 2 - e).x) / e;
  const right = (sampleCameraPath(traj, 2 + e).x - sampleCameraPath(traj, 2).x) / e;
  assert.ok(Math.abs(left - right) < 0.05, `left=${left} right=${right}`);
});

test('sampleCameraPath: одна точка статична; совпадающие точки и одинаковое время', () => {
  const one = sampleCameraPath([traj[0]], 99);
  assert.ok(close(one.x, 0));
  const dup = [
    { time: 0, x: 0, y: 0, height: 1, yaw: 0, tilt: 0, focalLength: 35 },
    { time: 0, x: 5, y: 0, height: 1, yaw: 0, tilt: 0, focalLength: 35 },
    { time: 2, x: 5, y: 0, height: 1, yaw: 0, tilt: 0, focalLength: 35 },
  ];
  assert.ok(close(sampleCameraPath(dup, 0).x, 5)); // при одинаковом времени — последняя
  assert.ok(close(sampleCameraPath(dup, 1).x, 5));
});

test('sampleCameraPath: linear и easeEnds режимы отрезка', () => {
  const linear = traj.map((p, i) => i === 0 ? { ...p, segmentMode: 'linear' } : p);
  assert.ok(close(sampleCameraPath(linear, 1).x, 1));
  const ease = traj.map((p, i) => i === 0 ? { ...p, segmentMode: 'easeEnds' } : p);
  assert.ok(close(sampleCameraPath(ease, 1).x, 1)); // smoothstep(0.5)=0.5
  assert.ok(close(sampleCameraPath(ease, 0.5).x, 2 * (0.25 * 0.25 * (3 - 0.5)), 0.01));
});
