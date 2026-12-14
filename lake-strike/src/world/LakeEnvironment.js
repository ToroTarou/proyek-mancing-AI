import * as THREE from 'three';
import { FISHING_ZONES } from './FishingZones.js';

/**
 * Stylized low-poly golden-hour lake environment:
 * - Animated reflective water plane (gentle sine waves)
 * - 3 visual hotspots: Lily Pads (left), Sunken Log (center-right), Deep Drop-off (far center)
 * - Distant rolling shoreline & pine tree silhouettes
 * - Aim guide line & target ring on the water surface
 */
export class LakeEnvironment {
  constructor(scene) {
    this.scene = scene;
    this.time = 0;

    this._createWater();
    this._createDeepDropoffVisual();
    this._createLilyPads();
    this._createSunkenLog();
    this._createShorelineAndPines();
    this._createAimIndicator();
  }

  _createWater() {
    const width = 220;
    const depth = 220;
    const segs = 56;
    const geo = new THREE.PlaneGeometry(width, depth, segs, segs);
    geo.rotateX(-Math.PI / 2);

    // Store base positions for smooth vertex animation
    const pos = geo.attributes.position;
    this.waterBaseY = new Float32Array(pos.count);
    for (let i = 0; i < pos.count; i++) {
      this.waterBaseY[i] = pos.getY(i);
    }

    const mat = new THREE.MeshStandardMaterial({
      color: '#1b6b7a',
      roughness: 0.15,
      metalness: 0.22,
      transparent: true,
      opacity: 0.9,
      flatShading: true,
    });

    this.waterMesh = new THREE.Mesh(geo, mat);
    this.waterMesh.receiveShadow = true;
    this.scene.add(this.waterMesh);

    // Dark lakebed below the semi-transparent water so underwater fish silhouettes read cleanly
    const bedGeo = new THREE.PlaneGeometry(220, 220);
    bedGeo.rotateX(-Math.PI / 2);
    const bedMat = new THREE.MeshBasicMaterial({ color: '#0b2b36' });
    const bed = new THREE.Mesh(bedGeo, bedMat);
    bed.position.y = -2.2;
    this.scene.add(bed);
  }

  _createDeepDropoffVisual() {
    const deepZone = FISHING_ZONES.find((z) => z.id === 'deep_dropoff');
    const geo = new THREE.CircleGeometry(deepZone.radius * 0.92, 24);
    geo.rotateX(-Math.PI / 2);
    const mat = new THREE.MeshBasicMaterial({
      color: '#072230',
      transparent: true,
      opacity: 0.42,
      depthWrite: false,
    });
    const disc = new THREE.Mesh(geo, mat);
    disc.position.set(deepZone.center.x, 0.015, deepZone.center.z);
    this.scene.add(disc);
  }

  _createLilyPads() {
    const zone = FISHING_ZONES.find((z) => z.id === 'lily_pads');
    this.lilyPads = [];

    const padMat = new THREE.MeshStandardMaterial({
      color: '#3f8f4d',
      roughness: 0.72,
      flatShading: true,
    });
    const padAltMat = new THREE.MeshStandardMaterial({
      color: '#2e7540',
      roughness: 0.75,
      flatShading: true,
    });
    const flowerMat = new THREE.MeshStandardMaterial({
      color: '#ffd1dc',
      roughness: 0.5,
      flatShading: true,
    });

    const padCount = 24;
    for (let i = 0; i < padCount; i++) {
      const angle = (i / padCount) * Math.PI * 2 + (i % 3) * 0.4;
      const dist = 1.2 + ((i * 1.73) % 1) * (zone.radius - 1.8);
      const x = zone.center.x + Math.cos(angle) * dist;
      const z = zone.center.z + Math.sin(angle) * dist * 0.85;
      const radius = 0.42 + ((i * 0.37) % 0.42);

      // Pac-man notch circle for authentic lily pad silhouette
      const padGeo = new THREE.CylinderGeometry(radius, radius * 0.95, 0.05, 10, 1, false, 0.25, Math.PI * 1.85);
      const pad = new THREE.Mesh(padGeo, i % 2 === 0 ? padMat : padAltMat);
      pad.position.set(x, 0.04, z);
      pad.rotation.y = i * 1.1;
      pad.receiveShadow = true;

      // Occasional lotus blossom
      if (i % 5 === 0) {
        const flowerGeo = new THREE.DodecahedronGeometry(0.14, 0);
        const flower = new THREE.Mesh(flowerGeo, flowerMat);
        flower.position.set(0.05, 0.1, 0);
        pad.add(flower);
      }

      this.scene.add(pad);
      this.lilyPads.push({ mesh: pad, phase: i * 0.6 });
    }
  }

  _createSunkenLog() {
    const zone = FISHING_ZONES.find((z) => z.id === 'sunken_log');
    const woodMat = new THREE.MeshStandardMaterial({
      color: '#5c3f28',
      roughness: 0.88,
      flatShading: true,
    });
    const mossMat = new THREE.MeshStandardMaterial({
      color: '#4e7a3c',
      roughness: 0.85,
      flatShading: true,
    });

    const logGroup = new THREE.Group();
    logGroup.position.set(zone.center.x, 0.05, zone.center.z);
    logGroup.rotation.y = -0.45;

    // Main fallen trunk partially submerged
    const trunkGeo = new THREE.CylinderGeometry(0.42, 0.58, 7.2, 7);
    trunkGeo.rotateZ(Math.PI / 2 - 0.12);
    const trunk = new THREE.Mesh(trunkGeo, woodMat);
    trunk.position.set(0, 0.18, 0);
    trunk.castShadow = true;
    trunk.receiveShadow = true;
    logGroup.add(trunk);

    // Jutting branch
    const branchGeo = new THREE.CylinderGeometry(0.12, 0.22, 2.5, 6);
    const branch = new THREE.Mesh(branchGeo, woodMat);
    branch.position.set(1.2, 0.95, 0.35);
    branch.rotation.set(0.32, 0.2, -0.52);
    branch.castShadow = true;
    logGroup.add(branch);

    // Second stubby branch
    const stubGeo = new THREE.CylinderGeometry(0.1, 0.18, 1.6, 5);
    const stub = new THREE.Mesh(stubGeo, woodMat);
    stub.position.set(-1.3, 0.6, -0.2);
    stub.rotation.set(-0.25, 0, 0.5);
    stub.castShadow = true;
    logGroup.add(stub);

    // Moss patch on log
    const mossGeo = new THREE.DodecahedronGeometry(0.36, 0);
    mossGeo.scale(1.8, 0.45, 1.0);
    const moss = new THREE.Mesh(mossGeo, mossMat);
    moss.position.set(-0.2, 0.52, 0.05);
    logGroup.add(moss);

    this.scene.add(logGroup);
  }

  _createShorelineAndPines() {
    const hillMat = new THREE.MeshStandardMaterial({
      color: '#2e4a3d',
      roughness: 0.92,
      flatShading: true,
    });
    const farHillMat = new THREE.MeshStandardMaterial({
      color: '#3b4a59',
      roughness: 0.95,
      flatShading: true,
    });
    const pineMat = new THREE.MeshStandardMaterial({
      color: '#1f3a30',
      roughness: 0.9,
      flatShading: true,
    });
    const trunkMat = new THREE.MeshStandardMaterial({
      color: '#4a3525',
      roughness: 0.9,
      flatShading: true,
    });

    // Distant mountain/hill ring framing the lake
    for (let i = 0; i < 18; i++) {
      const angle = -Math.PI * 0.92 + (i / 17) * Math.PI * 0.84;
      const dist = 76 + (i % 3) * 14;
      const height = 10 + ((i * 7) % 14);
      const radius = 18 + ((i * 5) % 12);

      const hillGeo = new THREE.ConeGeometry(radius, height, 6);
      const hill = new THREE.Mesh(hillGeo, i % 2 === 0 ? hillMat : farHillMat);
      hill.position.set(Math.cos(angle) * dist, height * 0.42 - 1.5, Math.sin(angle) * dist - 8);
      hill.rotation.y = i * 0.7;
      this.scene.add(hill);
    }

    // Pine tree silhouettes along the far lake bank
    const pineCone1 = new THREE.ConeGeometry(1.6, 4.2, 6);
    const pineCone2 = new THREE.ConeGeometry(1.2, 3.2, 6);
    const trunkGeo = new THREE.CylinderGeometry(0.24, 0.32, 1.6, 5);

    for (let i = 0; i < 42; i++) {
      const angle = -Math.PI * 0.96 + (i / 41) * Math.PI * 0.92;
      const dist = 54 + ((i * 11) % 16);
      const scale = 0.85 + ((i * 0.29) % 0.85);

      const tree = new THREE.Group();
      const trunk = new THREE.Mesh(trunkGeo, trunkMat);
      trunk.position.y = 0.8;
      tree.add(trunk);

      const c1 = new THREE.Mesh(pineCone1, pineMat);
      c1.position.y = 3.2;
      tree.add(c1);

      const c2 = new THREE.Mesh(pineCone2, pineMat);
      c2.position.y = 5.1;
      tree.add(c2);

      tree.scale.setScalar(scale);
      tree.position.set(Math.cos(angle) * dist, -0.2, Math.sin(angle) * dist - 4);
      this.scene.add(tree);
    }
  }

  _createAimIndicator() {
    this.aimGroup = new THREE.Group();

    // Dashed/glowing direction line on water
    const lineGeo = new THREE.BufferGeometry().setFromPoints([
      new THREE.Vector3(0, 0.08, -3),
      new THREE.Vector3(0, 0.08, -20),
    ]);
    const lineMat = new THREE.LineBasicMaterial({
      color: '#ffe39b',
      transparent: true,
      opacity: 0.55,
    });
    this.aimLine = new THREE.Line(lineGeo, lineMat);
    this.aimGroup.add(this.aimLine);

    // Target reticle ring on water
    const ringGeo = new THREE.RingGeometry(0.65, 0.92, 24);
    ringGeo.rotateX(-Math.PI / 2);
    const ringMat = new THREE.MeshBasicMaterial({
      color: '#ffe39b',
      transparent: true,
      opacity: 0.78,
      side: THREE.DoubleSide,
      depthWrite: false,
    });
    this.aimRing = new THREE.Mesh(ringGeo, ringMat);
    this.aimRing.position.y = 0.08;
    this.aimGroup.add(this.aimRing);

    this.scene.add(this.aimGroup);
  }

  setAimIndicator(visible, originX, originZ, targetX, targetZ, pulse = 0) {
    this.aimGroup.visible = visible;
    if (!visible) return;

    const posAttr = this.aimLine.geometry.attributes.position;
    posAttr.setXYZ(0, originX, 0.1, originZ);
    posAttr.setXYZ(1, targetX, 0.1, targetZ);
    posAttr.needsUpdate = true;

    this.aimRing.position.set(targetX, 0.1, targetZ);
    const s = 1 + Math.sin(pulse * 5) * 0.1;
    this.aimRing.scale.set(s, s, s);
  }

  getWaveHeightAt(x, z) {
    return (
      Math.sin(x * 0.22 + this.time * 1.45) * 0.07 +
      Math.cos(z * 0.18 + this.time * 1.15) * 0.06
    );
  }

  update(dt) {
    this.time += dt;

    // Gentle animated sine-wave water vertices
    const pos = this.waterMesh.geometry.attributes.position;
    for (let i = 0; i < pos.count; i++) {
      const x = pos.getX(i);
      const z = pos.getZ(i);
      const y =
        this.waterBaseY[i] +
        Math.sin(x * 0.22 + this.time * 1.45) * 0.08 +
        Math.cos(z * 0.18 + this.time * 1.15) * 0.07;
      pos.setY(i, y);
    }
    pos.needsUpdate = true;

    // Subtle lily pad bobbing
    for (const pad of this.lilyPads) {
      pad.mesh.position.y = 0.04 + Math.sin(this.time * 1.6 + pad.phase) * 0.03;
    }
  }
}
