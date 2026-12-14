import * as THREE from 'three';

/**
 * Manages the fishing lure:
 * - Parabolic cast flight from rod tip to target water point
 * - Topwater Popper (floats, strong surface twitch) vs Crankbait (shallow dive)
 * - Retrieve movement toward the boat
 */
export class Lure {
  constructor(scene, assetLoader) {
    this.scene = scene;
    this.assetLoader = assetLoader;

    this.type = 'popper'; // 'popper' | 'crankbait'
    this.root = new THREE.Group();
    this.scene.add(this.root);

    this.position = this.root.position;
    this.inFlight = false;
    this.inWater = false;

    // Flight state
    this.flightStart = new THREE.Vector3();
    this.flightEnd = new THREE.Vector3();
    this.flightElapsed = 0;
    this.flightDuration = 0.85;
    this.flightPeakY = 4.5;

    // Retrieve state
    this.twitchBoost = 0;
    this.bobPhase = 0;
  }

  async init(type = 'popper') {
    await this.setType(type);
  }

  async setType(type) {
    this.type = type;
    while (this.root.children.length > 0) {
      this.root.remove(this.root.children[0]);
    }
    const mesh = await this.assetLoader.loadLure(type);
    this.root.add(mesh);
  }

  attachToRodTip(tipPos) {
    this.inFlight = false;
    this.inWater = false;
    this.root.visible = true;
    this.position.set(tipPos.x, tipPos.y - 0.35, tipPos.z);
    this.root.rotation.set(0, 0, 0);
  }

  cast(startPos, targetPos) {
    this.inFlight = true;
    this.inWater = false;
    this.root.visible = true;
    this.flightStart.copy(startPos);
    this.flightEnd.copy(targetPos);
    this.flightEnd.y = 0.06;

    const dist = startPos.distanceTo(targetPos);
    this.flightDuration = Math.max(0.55, Math.min(1.15, dist * 0.036));
    this.flightPeakY = Math.max(2.6, Math.min(6.8, dist * 0.22));
    this.flightElapsed = 0;
  }

  triggerTwitch() {
    this.twitchBoost = 1.0;
  }

  hide() {
    this.root.visible = false;
  }

  show() {
    this.root.visible = true;
  }

  /**
   * Updates parabolic cast flight; returns true on the frame the lure splashes into the water.
   */
  updateFlight(dt) {
    if (!this.inFlight) return false;

    this.flightElapsed += dt;
    const t = Math.min(1, this.flightElapsed / this.flightDuration);

    this.position.lerpVectors(this.flightStart, this.flightEnd, t);
    const arc = 4 * t * (1 - t) * this.flightPeakY;
    this.position.y += arc;

    this.root.rotation.x = (0.5 - t) * 1.4;

    if (t >= 1) {
      this.inFlight = false;
      this.inWater = true;
      this.position.copy(this.flightEnd);
      this.root.rotation.set(0, 0, 0);
      return true;
    }
    return false;
  }

  /**
   * Moves lure toward boat during RETRIEVE.
   * Returns current distance to boat bow (z = -1.0).
   */
  updateRetrieve(dt, isReeling, boatTargetPos, waveHeight = 0) {
    this.bobPhase += dt * 4.2;

    if (this.twitchBoost > 0) {
      this.twitchBoost = Math.max(0, this.twitchBoost - dt * 2.8);
    }

    const toBoat = new THREE.Vector3().subVectors(boatTargetPos, this.position);
    toBoat.y = 0;
    const dist = toBoat.length();

    if (dist > 0.01) {
      toBoat.normalize();
      const baseSpeed = isReeling ? 3.4 : 0.0;
      const twitchSpeed = this.twitchBoost * 2.6;
      const move = (baseSpeed + twitchSpeed) * dt;
      this.position.x += toBoat.x * move;
      this.position.z += toBoat.z * move;

      // Orient lure toward boat
      const angle = Math.atan2(toBoat.x, toBoat.z);
      this.root.rotation.y = angle + Math.sin(this.bobPhase * 2.2) * (isReeling ? 0.25 : 0.05);
    }

    // Popper floats on surface; Crankbait dives slightly when reeled
    if (this.type === 'crankbait') {
      const targetY = isReeling ? -0.32 : 0.02;
      this.position.y += (targetY + waveHeight - this.position.y) * Math.min(1, dt * 6);
    } else {
      const hop = this.twitchBoost * 0.14;
      this.position.y = 0.05 + waveHeight + Math.sin(this.bobPhase) * 0.03 + hop;
    }

    return dist;
  }
}
