// Surface textures. Barrier faces and the concrete floor come from photos of the venue.
import * as T from '../vendor/three.module.min.js';

export const TEX = {};
const LIST = { asphalt: 'asphalt.jpg', asphaltN: 'asphalt-n.jpg', concrete: 'concrete.jpg', concreteN: 'concrete-n.jpg', clothN: 'cloth-n.jpg', grass: 'grass.jpg', yellow: 'barrier-yellow.jpg', black: 'barrier-black.jpg', trees: 'trees.webp', tuft: 'tuft.webp' };
export async function loadTextures(progress = () => {}) {
  const L = new T.TextureLoader(), keys = Object.keys(LIST); let n = 0;
  await Promise.all(keys.map((k) => L.loadAsync(new URL('../tex/' + LIST[k], import.meta.url).href).then((t) => { if (!/N$/.test(k)) t.colorSpace = T.SRGBColorSpace; t.wrapS = t.wrapT = ['trees', 'tuft', 'yellow', 'black'].includes(k) ? T.ClampToEdgeWrapping : T.RepeatWrapping; t.anisotropy = 8; TEX[k] = t; }).catch(() => {}).finally(() => progress(++n / keys.length))));
}
// Textures above are shared by every track, so clearing a venue must not free them.
export const shared = (t) => Object.values(TEX).includes(t);
