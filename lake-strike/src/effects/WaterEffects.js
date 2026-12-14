import * as THREE from 'three';

/**
 * Object-pooled water surface ripples (expanding translucent rings)
 * and splash particles (droplets with gravity).
 */
export class WaterEffects {
  constructor(scene) {
    this.scene = scene;

    this.ripples = [];
    this.particles = [];

    this._initRipplePool(28);
    this._initParticlePool(72);
  }

  _initRipplePool(count) {
    const geo = new THREE.RingGeometry(0.18, 0.28, 22);
    geo.rotateX(-Math.PI / 2);

    for (let i = 0; i < count; i++) {
      const mat = new THREE.MeshBasicMaterial({
        color: '#e8fbff',
        transparent: true,
        opacity: 0,
        side: THREE.DoubleSide,
        depthWrite: false,
      });
      const mesh = new THREE.Mesh(geo, mat);
      mesh.visible = false;
      this.scene.add(mesh);

      this.ripples.push({
        mesh,
        active: false,
        age: 0,
        duration: 1.0,
        maxScale: 4.0,
      });
    }
  }

  _initParticlePool(count) {
    const geo = new THREE.BoxGeometry(0.11, 0.11, 0.11);
    const mat = new THREE.MeshBasicMaterial({
      color: '#e8f9ff',
      transparent: true,
      opacity: 0.9,
    });

    for (let i = 0; i < count; i++) {
      const mesh = new THREE.Mesh(geo, mat.clone());
      mesh.visible = false;
      this.scene.add(mesh);

      this.particles.push({
        mesh,
        active: false,
        age: 0,
        duration: 0.6,
        velocity: new THREE.Vector3(),
      });
    }
  }

  spawnRipple(x, z, maxScale = 4.0, duration = 1.05) {
    const slot = this.ripples.find((r) => !r.active);
    if (!slot) return;

    slot.active = true;
    slot.age = 0;
    slot.duration = duration;
    slot.maxScale = maxScale;

    slot.mesh.position.set(x, 0.06, z);
    slot.mesh.scale.setScalar(0.4);
    slot.mesh.material.opacity = 0.72;
    slot.mesh.visible = true;
  }

  spawnSplash(x, z, intensity = 1.0) {
    // Emit 2 concentric ripples
    this.spawnRipple(x, z, 3.2 * intensity, 0.9);
    this.spawnRipple(x, z, 5.2 * intensity, 1.35);

    const count = Math.min(22, Math.round(10 * intensity));
    let spawned = 0;

    for (const p of this.particles) {
      if (p.active) continue;

      p.active = true;
      p.age = 0;
      p.duration = 0.45 + Math.random() * 0.35;

      const angle = Math.random() * Math.PI * 2;
      const speed = (1.1 + Math.random() * 2.2) * Math.sqrt(intensity);
      p.velocity.set(
        Math.cos(angle) * speed,
        (2.8 + Math.random() * 2.8) * Math.sqrt(intensity),
        Math.sin(angle) * speed
      );

      p.mesh.position.set(x, 0.12, z);
      const scale = (0.7 + Math.random() * 0.8) * Math.min(1.5, intensity);
      p.mesh.scale.setScalar(scale);
      p.mesh.material.opacity = 0.92;
      p.mesh.visible = true;

      spawned++;
      if (spawned >= count) break;
    }
  }

  update(dt) {
    // Update ripples
    for (const r of this.ripples) {
      if (!r.active) continue;
      r.age += dt;
      const t = r.age / r.duration;
      if (t >= 1) {
        r.active = false;
        r.mesh.visible = false;
        continue;
      }
      const scale = THREE.MathUtils.lerp(0.45, r.maxScale, 1 - Math.pow(1 - t, 2));
      r.mesh.scale.setScalar(scale);
      r.mesh.material.opacity = (1 - t) * 0.7;
    }

    // Update splash droplets
    const gravity = 11.5;
    for (const p of this.particles) {
      if (!p.active) continue;
      p.age += dt;
      const t = p.age / p.duration;
      if (t >= 1 || p.mesh.position.y < -0.1) {
        p.active = false;
        p.mesh.visible = false;
        continue;
      }

      p.velocity.y -= gravity * dt;
      p.mesh.position.addScaledVector(p.velocity, dt);
      p.mesh.rotation.x += dt * 5;
      p.mesh.rotation.y += dt * 4;
      p.mesh.material.opacity = (1 - t) * 0.9;
    }
  }
}
