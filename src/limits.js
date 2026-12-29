// What a perfect driver can get out of the tyres. Kept a touch under the raw
// physics so that the perfect lap is one a person could really drive.
export const G = 9.81;
export function tyreLimit(sp, f = 1) {
  const mu = sp.mu * f, L = sp.la + sp.lb, front = sp.muF * mu * G, rear = sp.muR * mu * G, lat = Math.min(front, rear);
  return { lat: lat * 0.95, stop: sp.brake * mu * G * 0.95, traction: rear * (sp.la / L) * 0.95, vmax: sp.vmax - 0.12 };
}
