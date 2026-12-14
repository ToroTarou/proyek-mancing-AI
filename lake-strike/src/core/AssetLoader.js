import * as THREE from 'three';
import { GLTFLoader } from 'three/examples/jsm/loaders/GLTFLoader.js';

/**
 * Hybrid AssetLoader:
 * - Tries to load drop-in GLB files from `/models/<name>.glb`.
 * - Auto-centers and auto-scales external GLBs via THREE.Box3() so Tripo/Blender models fit cleanly.
 * - Falls back seamlessly to low-poly procedural meshes when a `.glb` is not present.
 */
export class AssetLoader {
  constructor() {
    this.gltfLoader = new GLTFLoader();
    this._glbCache = new Map();
  }

  /**
   * Attempts to fetch and parse `/models/<name>.glb` and normalize it to `targetLength`.
   * Returns a cloned THREE.Group if available, or null if the file is missing/invalid.
   */
  async _loadNormalizedGLB(name, targetLength = 1.0, options = {}) {
    const cacheKey = `${name}:${targetLength}:${Boolean(options.groundAtZero)}`;

    if (this._glbCache.has(cacheKey)) {
      const cached = this._glbCache.get(cacheKey);
      return cached ? cached.clone(true) : null;
    }

    const url = `/models/${name}.glb`;
    try {
      const response = await fetch(url, { method: 'GET' });
      const contentType = response.headers.get('content-type') || '';
      if (!response.ok || contentType.includes('text/html')) {
        this._glbCache.set(cacheKey, null);
        return null;
      }

      const buffer = await response.arrayBuffer();
      if (!buffer || buffer.byteLength < 12) {
        this._glbCache.set(cacheKey, null);
        return null;
      }

      const gltf = await this.gltfLoader.parseAsync(buffer, '');
      const rawScene = gltf.scene || gltf.scenes?.[0];
      if (!rawScene) {
        this._glbCache.set(cacheKey, null);
        return null;
      }

      const wrapper = new THREE.Group();
      wrapper.name = `glb_${name}`;

      // Enable shadows on all meshes inside GLB
      rawScene.traverse((obj) => {
        if (obj.isMesh) {
          obj.castShadow = true;
          obj.receiveShadow = true;
        }
      });

      // Compute bounding box and normalize
      const box = new THREE.Box3().setFromObject(rawScene);
      const size = new THREE.Vector3();
      const center = new THREE.Vector3();
      box.getSize(size);
      box.getCenter(center);

      const maxDim = Math.max(size.x, size.y, size.z, 0.0001);
      const scale = targetLength / maxDim;

      rawScene.scale.setScalar(scale);
      rawScene.position.set(
        -center.x * scale,
        options.groundAtZero ? -box.min.y * scale : -center.y * scale,
        -center.z * scale
      );

      wrapper.add(rawScene);
      wrapper.userData.isGLB = true;
      wrapper.userData.hasAnimations = Boolean(gltf.animations && gltf.animations.length > 0);
      wrapper.userData.animations = gltf.animations || [];

      this._glbCache.set(cacheKey, wrapper);
      return wrapper.clone(true);
    } catch {
      this._glbCache.set(cacheKey, null);
      return null;
    }
  }

  async loadBass(accentColor = '#3f6e37', isTrophy = false) {
    const glb = await this._loadNormalizedGLB('bass', 1.0);
    if (glb) return glb;
    return this.createProceduralBass(accentColor, isTrophy);
  }

  async loadBoat() {
    const glb = await this._loadNormalizedGLB('boat', 4.8, { groundAtZero: true });
    if (glb) return glb;
    return this.createProceduralBoat();
  }

  async loadLure(type = 'popper') {
    const glb = await this._loadNormalizedGLB('lure', 0.42);
    if (glb) return glb;
    return this.createProceduralLure(type);
  }

  async loadRodHandle() {
    const glb = await this._loadNormalizedGLB('rod', 1.2);
    if (glb) return glb;
    return this.createProceduralRodHandle();
  }

  /**
   * Low-poly procedural Bass fish (~1.0 unit long along Z, facing +Z or -Z).
   * Head points toward +Z, tail at -Z so lookAt works naturally.
   */
  createProceduralBass(accentColor = '#3f6e37', isTrophy = false) {
    const group = new THREE.Group();
    group.name = 'procedural_bass';
    group.userData.isGLB = false;
    group.userData.hasAnimations = false;

    const bodyMat = new THREE.MeshStandardMaterial({
      color: accentColor,
      roughness: isTrophy ? 0.25 : 0.42,
      metalness: isTrophy ? 0.35 : 0.08,
      flatShading: true,
    });

    const bellyMat = new THREE.MeshStandardMaterial({
      color: isTrophy ? '#f4e3a1' : '#d9e0c5',
      roughness: 0.5,
      flatShading: true,
    });

    const stripeMat = new THREE.MeshStandardMaterial({
      color: '#1b2b18',
      roughness: 0.6,
      flatShading: true,
    });

    const finMat = new THREE.MeshStandardMaterial({
      color: isTrophy ? '#d9a441' : '#4f6d43',
      roughness: 0.55,
      flatShading: true,
    });

    // Main fusiform body
    const bodyGeo = new THREE.SphereGeometry(0.22, 9, 7);
    bodyGeo.scale(0.62, 0.92, 2.05);
    const body = new THREE.Mesh(bodyGeo, bodyMat);
    body.castShadow = true;
    body.receiveShadow = true;
    group.add(body);

    // Lighter belly
    const bellyGeo = new THREE.SphereGeometry(0.19, 8, 6);
    bellyGeo.scale(0.55, 0.52, 1.72);
    const belly = new THREE.Mesh(bellyGeo, bellyMat);
    belly.position.set(0, -0.09, 0.02);
    group.add(belly);

    // Lateral dark stripe on both sides
    const stripeGeo = new THREE.BoxGeometry(0.27, 0.045, 0.56);
    const stripe = new THREE.Mesh(stripeGeo, stripeMat);
    stripe.position.set(0, 0.02, 0.0);
    group.add(stripe);

    // Dorsal fin
    const dorsalGeo = new THREE.ConeGeometry(0.11, 0.24, 4);
    dorsalGeo.scale(0.25, 1, 2.0);
    const dorsal = new THREE.Mesh(dorsalGeo, finMat);
    dorsal.position.set(0, 0.21, -0.04);
    dorsal.rotation.x = -0.3;
    group.add(dorsal);

    // Tail group (animated in BassFish.js)
    const tailPivot = new THREE.Group();
    tailPivot.position.set(0, 0, -0.38);

    const tailGeo = new THREE.ConeGeometry(0.18, 0.28, 4);
    tailGeo.scale(0.18, 1.15, 1.0);
    tailGeo.rotateX(Math.PI / 2);
    const tail = new THREE.Mesh(tailGeo, finMat);
    tail.position.set(0, 0, -0.1);
    tail.castShadow = true;
    tailPivot.add(tail);
    group.add(tailPivot);
    group.userData.tailPivot = tailPivot;

    // Pectoral fins
    const pecGeo = new THREE.ConeGeometry(0.07, 0.16, 4);
    pecGeo.scale(0.2, 1, 0.7);
    const leftFin = new THREE.Mesh(pecGeo, finMat);
    leftFin.position.set(0.13, -0.05, 0.12);
    leftFin.rotation.set(0.3, 0, -0.9);
    group.add(leftFin);

    const rightFin = leftFin.clone();
    rightFin.position.x = -0.13;
    rightFin.rotation.z = 0.9;
    group.add(rightFin);

    // Eyes
    const eyeWhiteMat = new THREE.MeshBasicMaterial({ color: '#f4e04d' });
    const pupilMat = new THREE.MeshBasicMaterial({ color: '#111111' });
    const eyeGeo = new THREE.SphereGeometry(0.036, 6, 6);
    const pupilGeo = new THREE.SphereGeometry(0.02, 6, 6);

    for (const side of [-1, 1]) {
      const eye = new THREE.Mesh(eyeGeo, eyeWhiteMat);
      eye.position.set(side * 0.1, 0.055, 0.3);
      group.add(eye);

      const pupil = new THREE.Mesh(pupilGeo, pupilMat);
      pupil.position.set(side * 0.118, 0.055, 0.318);
      group.add(pupil);
    }

    return group;
  }

  /**
   * Low-poly procedural fishing boat (wooden skiff / bass boat).
   */
  createProceduralBoat() {
    const group = new THREE.Group();
    group.name = 'procedural_boat';

    const hullMat = new THREE.MeshStandardMaterial({
      color: '#7a4b2a',
      roughness: 0.72,
      flatShading: true,
    });
    const trimMat = new THREE.MeshStandardMaterial({
      color: '#d9c5a0',
      roughness: 0.65,
      flatShading: true,
    });
    const deckMat = new THREE.MeshStandardMaterial({
      color: '#4e5d66',
      roughness: 0.8,
      flatShading: true,
    });
    const seatMat = new THREE.MeshStandardMaterial({
      color: '#a33b2e',
      roughness: 0.6,
      flatShading: true,
    });

    // Outer hull
    const hullGeo = new THREE.BoxGeometry(2.1, 0.72, 4.2);
    const hull = new THREE.Mesh(hullGeo, hullMat);
    hull.position.set(0, 0.25, 0.3);
    hull.castShadow = true;
    hull.receiveShadow = true;
    group.add(hull);

    // Tapered bow (pointing toward -Z into the lake)
    const bowGeo = new THREE.ConeGeometry(1.48, 1.5, 4);
    bowGeo.rotateY(Math.PI / 4);
    bowGeo.rotateX(-Math.PI / 2);
    bowGeo.scale(1.0, 0.48, 1.0);
    const bow = new THREE.Mesh(bowGeo, hullMat);
    bow.position.set(0, 0.25, -2.5);
    bow.castShadow = true;
    bow.receiveShadow = true;
    group.add(bow);

    // Inner deck floor
    const deckGeo = new THREE.BoxGeometry(1.82, 0.12, 3.85);
    const deck = new THREE.Mesh(deckGeo, deckMat);
    deck.position.set(0, 0.56, 0.22);
    deck.receiveShadow = true;
    group.add(deck);

    // Gunwale trim rails (left & right)
    const railGeo = new THREE.BoxGeometry(0.14, 0.16, 4.25);
    for (const side of [-1, 1]) {
      const rail = new THREE.Mesh(railGeo, trimMat);
      rail.position.set(side * 1.02, 0.65, 0.3);
      rail.castShadow = true;
      group.add(rail);
    }

    // Bench seat
    const benchGeo = new THREE.BoxGeometry(1.78, 0.14, 0.55);
    const bench = new THREE.Mesh(benchGeo, seatMat);
    bench.position.set(0, 0.72, 0.65);
    bench.castShadow = true;
    group.add(bench);

    // Small tackle box on the left deck
    const boxGeo = new THREE.BoxGeometry(0.55, 0.32, 0.36);
    const boxMat = new THREE.MeshStandardMaterial({
      color: '#c94c38',
      roughness: 0.45,
      flatShading: true,
    });
    const tackleBox = new THREE.Mesh(boxGeo, boxMat);
    tackleBox.position.set(-0.56, 0.76, -0.8);
    tackleBox.rotation.y = 0.25;
    tackleBox.castShadow = true;
    group.add(tackleBox);

    return group;
  }

  /**
   * Low-poly procedural Lure (Topwater Popper or Crankbait).
   */
  createProceduralLure(type = 'popper') {
    const group = new THREE.Group();
    group.name = `procedural_lure_${type}`;

    const isPopper = type === 'popper';
    const bodyMat = new THREE.MeshStandardMaterial({
      color: isPopper ? '#ff5e4d' : '#ffd24c',
      roughness: 0.25,
      metalness: 0.15,
      flatShading: true,
    });
    const accentMat = new THREE.MeshStandardMaterial({
      color: isPopper ? '#fff6e0' : '#2db6b3',
      roughness: 0.3,
      flatShading: true,
    });

    const bodyGeo = new THREE.CapsuleGeometry(0.08, 0.22, 4, 8);
    bodyGeo.rotateX(Math.PI / 2);
    const body = new THREE.Mesh(bodyGeo, bodyMat);
    body.castShadow = true;
    group.add(body);

    const stripeGeo = new THREE.SphereGeometry(0.085, 6, 6);
    stripeGeo.scale(1, 0.8, 0.9);
    const stripe = new THREE.Mesh(stripeGeo, accentMat);
    stripe.position.set(0, 0, -0.06);
    group.add(stripe);

    if (!isPopper) {
      // Diving lip for Crankbait
      const lipGeo = new THREE.BoxGeometry(0.14, 0.02, 0.14);
      const lipMat = new THREE.MeshStandardMaterial({
        color: '#c6f1ff',
        transparent: true,
        opacity: 0.72,
      });
      const lip = new THREE.Mesh(lipGeo, lipMat);
      lip.position.set(0, -0.05, 0.18);
      lip.rotation.x = 0.55;
      group.add(lip);
    } else {
      // Feather tuft at tail for Popper
      const tuftGeo = new THREE.ConeGeometry(0.06, 0.16, 5);
      tuftGeo.rotateX(-Math.PI / 2);
      const tuft = new THREE.Mesh(tuftGeo, accentMat);
      tuft.position.set(0, 0, -0.2);
      group.add(tuft);
    }

    return group;
  }

  /**
   * Procedural cork handle & reel housing for the fishing rod.
   */
  createProceduralRodHandle() {
    const group = new THREE.Group();
    group.name = 'procedural_rod_handle';

    const corkMat = new THREE.MeshStandardMaterial({
      color: '#c49a6c',
      roughness: 0.85,
      flatShading: true,
    });
    const reelMat = new THREE.MeshStandardMaterial({
      color: '#2c3640',
      roughness: 0.3,
      metalness: 0.65,
      flatShading: true,
    });

    const gripGeo = new THREE.CylinderGeometry(0.042, 0.048, 0.52, 8);
    gripGeo.rotateX(Math.PI / 2);
    const grip = new THREE.Mesh(gripGeo, corkMat);
    grip.position.set(0, 0, 0.12);
    group.add(grip);

    const reelGeo = new THREE.CylinderGeometry(0.075, 0.075, 0.12, 10);
    reelGeo.rotateZ(Math.PI / 2);
    const reel = new THREE.Mesh(reelGeo, reelMat);
    reel.position.set(0, -0.075, -0.06);
    group.add(reel);

    return group;
  }
}
