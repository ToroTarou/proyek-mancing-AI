import * as THREE from 'three';

/**
 * Manages the bobbing fishing boat, dynamically bending fishing rod
 * (CatmullRomCurve3 + TubeGeometry), and 3D fishing line connecting
 * the rod tip to the lure or hooked bass.
 */
export class BoatAndRod {
  constructor(scene, assetLoader) {
    this.scene = scene;
    this.assetLoader = assetLoader;

    this.boatRoot = new THREE.Group();
    this.boatRoot.position.set(0, 0, 1.5);
    this.scene.add(this.boatRoot);

    this.rodPivot = new THREE.Group();
    // Mounted near front-right of the boat deck
    this.rodPivot.position.set(0.32, 1.15, -0.45);
    this.boatRoot.add(this.rodPivot);

    this.rodTipLocal = new THREE.Vector3(0, 1.65, -2.85);
    this.rodTipWorld = new THREE.Vector3();
    this.currentBend = 0;
    this.targetBend = 0;
    this.castWhip = 0;
    this.aimAngle = 0;
    this.time = 0;

    this._createRodGeometry();
    this._createFishingLine();
  }

  async init() {
    const [boatMesh, rodHandle] = await Promise.all([
      this.assetLoader.loadBoat(),
      this.assetLoader.loadRodHandle(),
    ]);

    this.boatMesh = boatMesh;
    this.boatRoot.add(boatMesh);

    this.rodHandle = rodHandle;
    this.rodPivot.add(rodHandle);
  }

  _createRodGeometry() {
    this.rodMat = new THREE.MeshStandardMaterial({
      color: '#2a333c',
      roughness: 0.35,
      metalness: 0.4,
    });

    this.rodCurvePoints = [
      new THREE.Vector3(0, 0, 0),
      new THREE.Vector3(0, 0.55, -0.95),
      new THREE.Vector3(0, 1.12, -1.95),
      new THREE.Vector3(0, 1.62, -2.85),
    ];

    const curve = new THREE.CatmullRomCurve3(this.rodCurvePoints);
    const geo = new THREE.TubeGeometry(curve, 14, 0.024, 6, false);
    this.rodMesh = new THREE.Mesh(geo, this.rodMat);
    this.rodMesh.castShadow = true;
    this.rodPivot.add(this.rodMesh);

    // Bright tip eyelet for readability
    const tipGeo = new THREE.SphereGeometry(0.036, 6, 6);
    const tipMat = new THREE.MeshBasicMaterial({ color: '#ff8a5c' });
    this.tipMarker = new THREE.Mesh(tipGeo, tipMat);
    this.rodPivot.add(this.tipMarker);
  }

  _createFishingLine() {
    this.lineSegments = 16;
    const positions = new Float32Array((this.lineSegments + 1) * 3);
    const lineGeo = new THREE.BufferGeometry();
    lineGeo.setAttribute('position', new THREE.BufferAttribute(positions, 3));

    const lineMat = new THREE.LineBasicMaterial({
      color: '#eaf7ff',
      transparent: true,
      opacity: 0.72,
    });

    this.fishingLine = new THREE.Line(lineGeo, lineMat);
    this.fishingLine.frustumCulled = false;
    this.scene.add(this.fishingLine);
  }

  setAimAngle(radians) {
    this.aimAngle = radians;
  }

  setTensionBend(tensionNormalized) {
    this.targetBend = Math.max(0, Math.min(1.15, tensionNormalized));
  }

  triggerCastWhip() {
    this.castWhip = 1.0;
  }

  getRodTipWorldPosition(out = new THREE.Vector3()) {
    this.rodPivot.updateMatrixWorld(true);
    out.copy(this.rodTipLocal);
    this.rodPivot.localToWorld(out);
    return out;
  }

  update(dt, lineTargetPos = null, lineTension = 0) {
    this.time += dt;

    // Gentle boat bobbing on lake water
    this.boatRoot.position.y = Math.sin(this.time * 1.5) * 0.06;
    this.boatRoot.rotation.z = Math.sin(this.time * 1.15) * 0.025;
    this.boatRoot.rotation.x = Math.cos(this.time * 0.95) * 0.018;

    // Smooth rod yaw toward aim/fish
    const yawAlpha = 1 - Math.exp(-8 * dt);
    this.rodPivot.rotation.y += (-this.aimAngle - this.rodPivot.rotation.y) * yawAlpha;

    // Cast whip decay
    if (this.castWhip > 0) {
      this.castWhip = Math.max(0, this.castWhip - dt * 3.8);
    }

    // Smooth rod bend proportional to tension + whip
    const bendAlpha = 1 - Math.exp(-10 * dt);
    this.currentBend += (this.targetBend - this.currentBend) * bendAlpha;

    const bend = this.currentBend;
    const whipOffset = Math.sin(this.castWhip * Math.PI) * 0.45;

    // Update 4-point CatmullRomCurve3 so rod tip flexes downward/forward under load
    this.rodCurvePoints[0].set(0, 0, 0);
    this.rodCurvePoints[1].set(0, 0.55 - bend * 0.08, -0.95);
    this.rodCurvePoints[2].set(0, 1.12 - bend * 0.42 - whipOffset * 0.25, -1.95 + bend * 0.08);
    this.rodCurvePoints[3].set(0, 1.62 - bend * 1.18 - whipOffset * 0.55, -2.85 + bend * 0.32);
    this.rodTipLocal.copy(this.rodCurvePoints[3]);

    const newCurve = new THREE.CatmullRomCurve3(this.rodCurvePoints);
    const oldGeo = this.rodMesh.geometry;
    this.rodMesh.geometry = new THREE.TubeGeometry(newCurve, 14, 0.022, 6, false);
    oldGeo.dispose();

    this.tipMarker.position.copy(this.rodTipLocal);

    // Update 3D fishing line from rod tip to target (lure or fish)
    if (lineTargetPos) {
      this.fishingLine.visible = true;
      this.getRodTipWorldPosition(this.rodTipWorld);

      const posAttr = this.fishingLine.geometry.attributes.position;
      const dist = this.rodTipWorld.distanceTo(lineTargetPos);
      // Slack sag decreases smoothly to 0 as tension rises
      const slackFactor = Math.max(0, 1 - lineTension / 45);
      const maxSag = Math.min(1.6, dist * 0.075) * slackFactor;

      for (let i = 0; i <= this.lineSegments; i++) {
        const t = i / this.lineSegments;
        const x = THREE.MathUtils.lerp(this.rodTipWorld.x, lineTargetPos.x, t);
        const z = THREE.MathUtils.lerp(this.rodTipWorld.z, lineTargetPos.z, t);
        const baseY = THREE.MathUtils.lerp(this.rodTipWorld.y, lineTargetPos.y, t);
        const sag = Math.sin(t * Math.PI) * maxSag;
        const y = Math.max(0.03, baseY - sag);
        posAttr.setXYZ(i, x, y, z);
      }
      posAttr.needsUpdate = true;
    } else {
      this.fishingLine.visible = false;
    }
  }
}
