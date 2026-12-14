import * as THREE from 'three';

/**
 * Bass fish entity covering:
 * 1. Underwater dark silhouette stalking the lure during RETRIEVE
 * 2. Full 3D fish model (GLB or procedural fallback) with universal swim sway
 * 3. Fight AI cycling between PULLING/DIVE (Red), JUMP (Orange), and TIRED (Green)
 * 4. Catch Reveal turntable showcase
 */
export class BassFish {
  constructor(scene, assetLoader) {
    this.scene = scene;
    this.assetLoader = assetLoader;

    this.root = new THREE.Group();
    this.root.visible = false;
    this.scene.add(this.root);

    this.modelContainer = new THREE.Group();
    this.root.add(this.modelContainer);

    this._createUnderwaterSilhouette();

    this.fishData = null;
    this.aiState = 'TIRED'; // 'PULLING' | 'JUMP' | 'TIRED'
    this.aiTimer = 2.0;
    this.swimTime = 0;

    // Movement & jump physics
    this.position = this.root.position;
    this.lateralDir = 1;
    this.jumpProgress = 0;
    this.jumpDuration = 1.05;
    this.jumpHeight = 2.4;
    this.isAirborne = false;

    // Stalking state
    this.stalkActive = false;
    this.stalkProgress = 0;
    this.stalkStart = new THREE.Vector3();
  }

  _createUnderwaterSilhouette() {
    const group = new THREE.Group();
    const mat = new THREE.MeshBasicMaterial({
      color: '#061a22',
      transparent: true,
      opacity: 0.72,
    });

    const bodyGeo = new THREE.SphereGeometry(0.24, 8, 6);
    bodyGeo.scale(0.55, 0.45, 2.2);
    const body = new THREE.Mesh(bodyGeo, mat);
    group.add(body);

    const tailGeo = new THREE.ConeGeometry(0.18, 0.34, 4);
    tailGeo.rotateX(Math.PI / 2);
    tailGeo.scale(0.25, 1.0, 1.0);
    const tail = new THREE.Mesh(tailGeo, mat);
    tail.position.set(0, 0, -0.58);
    group.add(tail);

    group.visible = false;
    this.silhouette = group;
    this.scene.add(this.silhouette);
  }

  startStalking(lurePos, fishData) {
    this.fishData = fishData;
    this.stalkActive = true;
    this.stalkProgress = 0;

    const angle = Math.random() * Math.PI * 2;
    const dist = 4.5 + Math.random() * 2.5;
    this.stalkStart.set(
      lurePos.x + Math.cos(angle) * dist,
      -0.32,
      lurePos.z + Math.sin(angle) * dist
    );
    this.silhouette.position.copy(this.stalkStart);
    this.silhouette.scale.setScalar(fishData.scaleFactor * 0.95);
    this.silhouette.visible = true;
  }

  /**
   * Moves dark silhouette toward lure. Returns true when fish reaches lure to trigger STRIKE!
   */
  updateStalking(dt, lurePos, attractionSpeed = 1.0) {
    if (!this.stalkActive) return false;

    this.swimTime += dt;
    const toLure = new THREE.Vector3(
      lurePos.x - this.silhouette.position.x,
      0,
      lurePos.z - this.silhouette.position.z
    );
    const dist = toLure.length();

    if (dist < 0.65) {
      this.stalkActive = false;
      return true;
    }

    toLure.normalize();
    const speed = (1.6 + attractionSpeed * 1.4) * dt;
    this.silhouette.position.x += toLure.x * speed;
    this.silhouette.position.z += toLure.z * speed;
    this.silhouette.position.y = -0.28 + Math.sin(this.swimTime * 5) * 0.04;

    const yaw = Math.atan2(toLure.x, toLure.z);
    this.silhouette.rotation.y = yaw + Math.sin(this.swimTime * 11) * 0.14;
    return false;
  }

  hideSilhouette() {
    this.stalkActive = false;
    this.silhouette.visible = false;
  }

  async spawnForFight(fishData, startPos) {
    this.fishData = fishData;
    this.hideSilhouette();

    // Set position & fight state synchronously before awaiting async GLB check
    this.root.position.set(startPos.x, -0.22, startPos.z);
    this.root.rotation.set(0, 0, 0);
    this.root.visible = true;

    this.lateralDir = Math.random() < 0.5 ? -1 : 1;
    this.isAirborne = false;
    this.aiState = 'PULLING';
    this.aiTimer = 1.8 + Math.random() * 0.9;

    while (this.modelContainer.children.length > 0) {
      this.modelContainer.remove(this.modelContainer.children[0]);
    }

    const mesh = await this.assetLoader.loadBass(
      fishData.species.color,
      fishData.species.isTrophy
    );
    mesh.scale.setScalar(fishData.scaleFactor);
    this.modelContainer.add(mesh);
    this.activeMesh = mesh;
  }

  _pickNextAIState() {
    const species = this.fishData.species;
    this.lateralDir = Math.random() < 0.5 ? -1 : 1;

    if (this.aiState === 'PULLING' || this.aiState === 'JUMP') {
      // After intense exertion, give the player a fair TIRED window
      this.aiState = 'TIRED';
      this.aiTimer = 2.0 + Math.random() * 1.0;
      return;
    }

    // From TIRED, transition to either JUMP or PULLING
    if (Math.random() < species.jumpChance) {
      this.aiState = 'JUMP';
      this.jumpProgress = 0;
      this.jumpDuration = 1.0 + Math.random() * 0.25;
      this.jumpHeight = 1.9 + Math.random() * 0.9;
      this.isAirborne = true;
      this.aiTimer = this.jumpDuration;
    } else {
      this.aiState = 'PULLING';
      this.aiTimer = 1.6 + Math.random() * 1.4;
    }
  }

  /**
   * Updates bass fight AI & 3D animation.
   * Returns events: { jumpedNow, landedSplash, distanceToBoat }
   */
  updateFight(dt, isReeling, boatTargetPos) {
    this.swimTime += dt;
    let jumpedNow = false;
    let landedSplash = false;

    const prevState = this.aiState;
    this.aiTimer -= dt;
    if (this.aiTimer <= 0) {
      this._pickNextAIState();
      if (this.aiState === 'JUMP' && prevState !== 'JUMP') {
        jumpedNow = true;
      }
    }

    const toBoat = new THREE.Vector3().subVectors(boatTargetPos, this.position);
    toBoat.y = 0;
    const dist = Math.max(0.01, toBoat.length());
    toBoat.divideScalar(dist);

    // Perpendicular lateral axis
    const lateral = new THREE.Vector3(-toBoat.z, 0, toBoat.x);
    const strength = this.fishData.species.pullStrength;

    let radialSpeed = 0; // positive = toward boat, negative = away from boat
    let lateralSpeed = 0;

    if (this.aiState === 'PULLING') {
      radialSpeed = isReeling ? -0.55 * strength : -2.25 * strength;
      lateralSpeed = this.lateralDir * 3.1 * strength;
      this.position.y += (-0.36 - this.position.y) * Math.min(1, dt * 6);
      this.isAirborne = false;
    } else if (this.aiState === 'JUMP') {
      this.jumpProgress = Math.min(1, this.jumpProgress + dt / this.jumpDuration);
      const parabola = 4 * this.jumpProgress * (1 - this.jumpProgress);
      this.position.y = -0.15 + parabola * this.jumpHeight;
      radialSpeed = isReeling ? 0.6 : -0.6;
      lateralSpeed = this.lateralDir * 1.5;

      if (this.jumpProgress >= 1 && this.isAirborne) {
        this.isAirborne = false;
        landedSplash = true;
      }
    } else {
      // TIRED / REEL IN
      radialSpeed = isReeling ? 4.4 / Math.sqrt(strength) : -0.35;
      lateralSpeed = this.lateralDir * 0.7;
      this.position.y += (-0.16 - this.position.y) * Math.min(1, dt * 6);
      this.isAirborne = false;
    }

    this.position.x += (toBoat.x * radialSpeed + lateral.x * lateralSpeed) * dt;
    this.position.z += (toBoat.z * radialSpeed + lateral.z * lateralSpeed) * dt;

    // Keep fish within playable lake bounds
    this.position.x = THREE.MathUtils.clamp(this.position.x, -26, 26);
    this.position.z = THREE.MathUtils.clamp(this.position.z, -38, -1.2);

    // Orient fish along movement direction
    const moveX = toBoat.x * radialSpeed + lateral.x * lateralSpeed;
    const moveZ = toBoat.z * radialSpeed + lateral.z * lateralSpeed;
    if (Math.hypot(moveX, moveZ) > 0.05) {
      const targetYaw = Math.atan2(moveX, moveZ);
      this.root.rotation.y = targetYaw;
    }

    // Universal procedural swim animation (works for both GLB and procedural mesh)
    if (this.aiState === 'JUMP') {
      this.modelContainer.rotation.z = Math.sin(this.jumpProgress * Math.PI * 3) * 0.85;
      this.modelContainer.rotation.x = (0.5 - this.jumpProgress) * 1.25;
      this.modelContainer.rotation.y = Math.sin(this.swimTime * 22) * 0.28;
    } else {
      const swayFreq = this.aiState === 'PULLING' ? 16 : 7;
      const swayAmp = this.aiState === 'PULLING' ? 0.24 : 0.1;
      this.modelContainer.rotation.y = Math.sin(this.swimTime * swayFreq) * swayAmp;
      this.modelContainer.rotation.z *= 0.9;
      this.modelContainer.rotation.x *= 0.9;
    }

    // Animate procedural tail fin if available
    const tailPivot = this.activeMesh?.userData?.tailPivot;
    if (tailPivot) {
      const tailFreq = this.aiState === 'TIRED' ? 9 : 22;
      tailPivot.rotation.y = Math.sin(this.swimTime * tailFreq) * 0.45;
    }

    const newDist = Math.hypot(
      boatTargetPos.x - this.position.x,
      boatTargetPos.z - this.position.z
    );

    return {
      jumpedNow,
      landedSplash,
      distanceToBoat: newDist,
    };
  }

  /**
   * Positions the caught bass in front of the camera for CATCH_REVEAL turntable.
   */
  positionForReveal(camera, resetRotation = true) {
    this.root.visible = true;
    const forward = new THREE.Vector3(0, 0, -1).applyQuaternion(camera.quaternion);
    const right = new THREE.Vector3(1, 0, 0).applyQuaternion(camera.quaternion);
    const up = new THREE.Vector3(0, 1, 0).applyQuaternion(camera.quaternion);

    // Place slightly left-of-center so the Catch Card on the right never blocks the fish
    this.root.position
      .copy(camera.position)
      .addScaledVector(forward, 2.5)
      .addScaledVector(right, -0.45)
      .addScaledVector(up, -0.05);

    if (resetRotation) {
      this.modelContainer.rotation.set(0, 0, 0);
      this.root.rotation.set(0.08, Math.PI * 0.35, 0);
    }
  }

  updateReveal(dt) {
    this.swimTime += dt;
    this.root.rotation.y += dt * 0.75;
    this.modelContainer.rotation.y = Math.sin(this.swimTime * 4) * 0.08;
    const tailPivot = this.activeMesh?.userData?.tailPivot;
    if (tailPivot) {
      tailPivot.rotation.y = Math.sin(this.swimTime * 6) * 0.22;
    }
  }

  hide() {
    this.root.visible = false;
    this.hideSilhouette();
  }
}
