import * as THREE from 'three';

/**
 * Manages the Three.js WebGLRenderer, golden-hour lighting, sky dome,
 * atmospheric fog, and smooth state-driven camera transitions + shake.
 */
export class SceneManager {
  constructor(container) {
    this.container = container;

    this.scene = new THREE.Scene();
    this.scene.background = new THREE.Color('#d89365');
    this.scene.fog = new THREE.FogExp2('#c98d68', 0.0115);

    this.camera = new THREE.PerspectiveCamera(
      52,
      window.innerWidth / window.innerHeight,
      0.1,
      260
    );
    this.camera.position.set(0, 3.2, 6.4);

    this.renderer = new THREE.WebGLRenderer({
      antialias: true,
      powerPreference: 'high-performance',
    });
    this.renderer.setSize(window.innerWidth, window.innerHeight);
    this.renderer.setPixelRatio(Math.min(window.devicePixelRatio || 1, 2));
    this.renderer.shadowMap.enabled = true;
    this.renderer.shadowMap.type = THREE.PCFSoftShadowMap;
    this.renderer.toneMapping = THREE.ACESFilmicToneMapping;
    this.renderer.toneMappingExposure = 1.08;
    container.appendChild(this.renderer.domElement);

    // Camera transition state
    this.camTargetPos = new THREE.Vector3(0, 3.0, 5.2);
    this.camTargetLook = new THREE.Vector3(0, 0.5, -14);
    this.currentLook = new THREE.Vector3(0, 0.5, -14);
    this.camLerpSpeed = 4.2;

    // Camera shake state
    this.shakeIntensity = 0;
    this.shakeDecay = 2.8;
    this.shakeOffset = new THREE.Vector3();

    this._setupLighting();
    this._setupSkyDome();

    this._onResize = this.handleResize.bind(this);
    window.addEventListener('resize', this._onResize);
  }

  _setupLighting() {
    // Warm golden-hour sky & cool lake bounce
    const hemiLight = new THREE.HemisphereLight('#ffe0b5', '#1d4d5c', 0.95);
    this.scene.add(hemiLight);

    // Low golden sun directional light
    this.sunLight = new THREE.DirectionalLight('#ffbe78', 2.4);
    this.sunLight.position.set(-28, 18, -48);
    this.sunLight.castShadow = true;
    this.sunLight.shadow.mapSize.width = 1024;
    this.sunLight.shadow.mapSize.height = 1024;
    this.sunLight.shadow.camera.near = 2;
    this.sunLight.shadow.camera.far = 110;
    const d = 28;
    this.sunLight.shadow.camera.left = -d;
    this.sunLight.shadow.camera.right = d;
    this.sunLight.shadow.camera.top = d;
    this.sunLight.shadow.camera.bottom = -d;
    this.sunLight.shadow.bias = -0.0005;
    this.scene.add(this.sunLight);

    // Soft rim fill from behind the boat so the rod & caught fish pop
    const fillLight = new THREE.DirectionalLight('#7ec8e3', 0.6);
    fillLight.position.set(12, 10, 18);
    this.scene.add(fillLight);

    // Glowing sun disc on the horizon
    const sunGeo = new THREE.SphereGeometry(5.5, 16, 12);
    const sunMat = new THREE.MeshBasicMaterial({
      color: '#ffe4a8',
      fog: false,
    });
    const sunDisc = new THREE.Mesh(sunGeo, sunMat);
    sunDisc.position.set(-42, 22, -135);
    this.scene.add(sunDisc);
  }

  _setupSkyDome() {
    const skyGeo = new THREE.SphereGeometry(180, 24, 16);
    const skyMat = new THREE.ShaderMaterial({
      side: THREE.BackSide,
      depthWrite: false,
      fog: false,
      uniforms: {
        topColor: { value: new THREE.Color('#27476e') },
        midColor: { value: new THREE.Color('#c96b59') },
        horizonColor: { value: new THREE.Color('#f7b572') },
      },
      vertexShader: `
        varying vec3 vWorldPos;
        void main() {
          vec4 worldPos = modelMatrix * vec4(position, 1.0);
          vWorldPos = worldPos.xyz;
          gl_Position = projectionMatrix * viewMatrix * worldPos;
        }
      `,
      fragmentShader: `
        uniform vec3 topColor;
        uniform vec3 midColor;
        uniform vec3 horizonColor;
        varying vec3 vWorldPos;
        void main() {
          float h = normalize(vWorldPos).y;
          vec3 col = mix(horizonColor, midColor, smoothstep(0.0, 0.24, max(h, 0.0)));
          col = mix(col, topColor, smoothstep(0.22, 0.72, max(h, 0.0)));
          gl_FragColor = vec4(col, 1.0);
        }
      `,
    });
    const skyDome = new THREE.Mesh(skyGeo, skyMat);
    this.scene.add(skyDome);
  }

  setCameraTarget(position, lookAt, lerpSpeed = 4.2) {
    this.camTargetPos.copy(position);
    this.camTargetLook.copy(lookAt);
    this.camLerpSpeed = lerpSpeed;
  }

  addShake(intensity = 0.28) {
    this.shakeIntensity = Math.min(0.65, Math.max(this.shakeIntensity, intensity));
  }

  update(dt) {
    const alpha = 1 - Math.exp(-this.camLerpSpeed * dt);
    this.camera.position.lerp(this.camTargetPos, alpha);
    this.currentLook.lerp(this.camTargetLook, alpha);

    if (this.shakeIntensity > 0.001) {
      this.shakeOffset.set(
        (Math.random() - 0.5) * 2 * this.shakeIntensity,
        (Math.random() - 0.5) * 2 * this.shakeIntensity,
        (Math.random() - 0.5) * this.shakeIntensity
      );
      this.camera.position.add(this.shakeOffset);
      this.shakeIntensity = Math.max(0, this.shakeIntensity - this.shakeDecay * dt);
    }

    this.camera.lookAt(this.currentLook);
  }

  render() {
    this.renderer.render(this.scene, this.camera);
  }

  handleResize() {
    const w = window.innerWidth;
    const h = window.innerHeight;
    this.camera.aspect = w / h;
    this.camera.updateProjectionMatrix();
    this.renderer.setSize(w, h);
  }

  dispose() {
    window.removeEventListener('resize', this._onResize);
    this.renderer.dispose();
  }
}
