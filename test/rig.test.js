import test from 'node:test';
import assert from 'node:assert/strict';
import * as T from '../vendor/three.module.min.js';
import { DriverRig, fitCockpit, LIMITS } from '../src/driver-rig.js';
import { AGES } from '../src/physics.js';

function rigFor(size) {
  const fit = fitCockpit(1.76 * size), group = new T.Group(), spin = new T.Group(), til = 0.46, nodes = [-1, 1].map((s) => { const n = new T.Object3D(); n.position.set(s * 0.15, 0, 0); spin.add(n); return n; });
  group.position.copy(fit.wheel); group.quaternion.setFromRotationMatrix(new T.Matrix4().makeBasis(new T.Vector3(0, 0, 1), new T.Vector3(Math.sin(til), Math.cos(til), 0), new T.Vector3(-Math.cos(til), Math.sin(til), 0))); group.add(spin);
  return { fit, spin, group, rig: new DriverRig({ fit, wheel: { group, spin, nodes } }) };
}
// Full-lock flicks, pedal stabs and hard G in every direction, for every age group.
function* rides() { for (const a of AGES) { const r = rigFor(a.size); for (let i = 0; i < 1200; i++) { const t = i / 60, steer = 1.27 * Math.sin(t * 2.1) * (i % 400 > 200 ? 1 : 0.4), o = { wheel: steer, lat: 22 * Math.sin(t * 2.1 - 0.2), acc: 13 * Math.sin(t * 3.7), throttle: Math.max(0, Math.sin(t * 5)), brake: Math.max(0, -Math.sin(t * 5)), look: 0.7 * Math.sin(t * 2.1 + 0.3), bump: Math.sin(t * 60) }; r.spin.rotation.z = -steer; r.spin.updateMatrix(); r.rig.update(1 / 60, o); yield { age: a.id, t, steer, r, i: r.rig.info }; } } }

test('hands stay on the rim and heels stay on the pivots through every movement', () => { let h = 0, f = 0; for (const { i } of rides()) { h = Math.max(h, i.handGapL, i.handGapR); f = Math.max(f, i.heelGapL, i.heelGapR); } console.log('worst hand gap', (h * 1000).toFixed(2), 'mm, heel gap', (f * 1000).toFixed(2), 'mm'); assert.ok(h < 0.002 && f < 0.002); });
test('hinges never hyperextend and every joint respects its limit', () => {
  const R = {}; for (const { i, age, t } of rides()) for (const k of ['elbow', 'knee', 'ankle']) for (const s of 'LR') { const v = i[k + s], [a, b] = LIMITS[k]; (R[k] ??= [999, -999]); R[k][0] = Math.min(R[k][0], v); R[k][1] = Math.max(R[k][1], v); assert.ok(v >= a - 0.01 && v <= b + 0.01, `${age} ${k}${s} ${v.toFixed(1)} at ${t.toFixed(1)}`); assert.ok(i['wrist' + s] <= LIMITS.wrist + 0.01); }
  console.log('ranges used', JSON.stringify(R, (k, v) => (typeof v === 'number' ? +v.toFixed(1) : v)));
});
test('elbows stay clear of the ribs and point down', () => { let m = 9; for (const { i } of rides()) m = Math.min(m, i.ribGapL, i.ribGapR); console.log('least elbow to rib clearance', (m * 1000).toFixed(0), 'mm'); assert.ok(m > 0.03); const r = rigFor(1); assert.ok(r.rig.info.elbowDropL > 0.1); });
test('pelvis stays anchored while the torso and head lean with the load', () => {
  let p = 0; for (const { i } of rides()) p = Math.max(p, i.hips); assert.ok(p < 0.0065, 'hips ' + p); const run = (o) => { const r = rigFor(1); for (let n = 0; n < 240; n++) r.rig.update(1 / 60, o); return r.rig; };
  const right = run({ lat: 12 }), brake = run({ acc: -9 }), go = run({ acc: 7 }); assert.ok(right.b.Head.at.z < -0.03, 'right-hander throws the head left'); assert.ok(brake.info.spine.pitch < -4 && brake.b.Head.at.x > go.b.Head.at.x + 0.03, 'braking pitches forward'); assert.ok(run({ look: 0.6 }).info.head.yaw > 15 && run({ look: -0.6 }).info.head.yaw < -15, 'gaze follows the apex');
});
test('pedals follow the inputs and bones never stretch', () => {
  const r = rigFor(1), len = () => ['ClavicleL,UpperArmL', 'UpperArmL,ForeArmL', 'ForeArmL,HandL', 'ThighR,ShankR', 'ShankR,FootR', 'Lumbar,Thorax'].map((k) => { const [a, b] = k.split(','); return r.rig.b[a].at.distanceTo(r.rig.b[b].at); }), L0 = len(), y0 = r.rig.ball[1].y; for (let n = 0; n < 60; n++) r.rig.update(1 / 60, { throttle: 1 }); assert.ok(y0 - r.rig.ball[1].y > 0.02, 'right foot presses'); for (let n = 0; n < 60; n++) r.rig.update(1 / 60, { brake: 1, lat: 20 }); len().forEach((v, i) => assert.ok(Math.abs(v - L0[i]) < 1e-4, 'length ' + i));
});
