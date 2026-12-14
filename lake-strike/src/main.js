import * as THREE from 'three';
import { SceneManager } from './core/SceneManager.js';
import { InputManager } from './core/InputManager.js';
import { AssetLoader } from './core/AssetLoader.js';
import { LakeEnvironment } from './world/LakeEnvironment.js';
import { getZoneAtPosition, rollFishForZone } from './world/FishingZones.js';
import { BoatAndRod } from './entities/BoatAndRod.js';
import { Lure } from './entities/Lure.js';
import { BassFish } from './entities/BassFish.js';
import { WaterEffects } from './effects/WaterEffects.js';
import { AudioManager } from './effects/AudioManager.js';
import { TrophyStorage } from './ui/TrophyStorage.js';
import { UIManager } from './ui/UIManager.js';

const STATES = {
  TITLE: 'TITLE',
  IDLE_AIM: 'IDLE_AIM',
  CASTING: 'CASTING',
  CAST_FLIGHT: 'CAST_FLIGHT',
  RETRIEVE: 'RETRIEVE',
  STRIKE_WINDOW: 'STRIKE_WINDOW',
  FIGHT: 'FIGHT',
  CATCH_REVEAL: 'CATCH_REVEAL',
  RESULT_PAUSE: 'RESULT_PAUSE',
};

const MAX_AIM_RAD = Math.PI / 4; // -45° to +45°
const MIN_CAST_DIST = 8;
const MAX_CAST_DIST = 32;
const STRIKE_DURATION = 0.9;
const CATCH_DISTANCE = 2.5;

class LakeStrikeGame {
  constructor() {
    this.container = document.getElementById('canvas-container');
    this.sceneManager = new SceneManager(this.container);
    this.input = new InputManager(this.sceneManager.renderer.domElement);
    this.assetLoader = new AssetLoader();

    this.lake = new LakeEnvironment(this.sceneManager.scene);
    this.waterEffects = new WaterEffects(this.sceneManager.scene);
    this.boatAndRod = new BoatAndRod(this.sceneManager.scene, this.assetLoader);
    this.lure = new Lure(this.sceneManager.scene, this.assetLoader);
    this.bass = new BassFish(this.sceneManager.scene, this.assetLoader);

    this.audio = new AudioManager();
    this.trophyStorage = new TrophyStorage();
    this.ui = new UIManager(this.trophyStorage, {
      onStartGame: () => this.startGame(),
      onKeepCatch: () => this.enterState(STATES.IDLE_AIM),
      onToggleMute: () => {
        this.audio.init();
        return this.audio.toggleMute();
      },
      onSelectLure: (type) => this.switchLure(type),
    });

    this.input.onFirstInteraction(() => this.audio.init());

    // FSM & Gameplay Variables
    this.state = STATES.TITLE;
    this.elapsed = 0;
    this.aimAngle = 0;
    this.castPower = 0;
    this.castPowerDir = 1;
    this.activeZone = getZoneAtPosition(0, -18);

    // Retrieve & Strike variables
    this.attractionScore = 0;
    this.biteThreshold = 2.8;
    this.pendingFish = null;
    this.strikeTimer = 0;
    this.rippleCooldown = 0;

    // Fight variables
    this.tension = 30;
    this.maxTensionTimer = 0;
    this.zeroTensionTimer = 0;
    this.resultPauseTimer = 0;

    this.boatBowPos = new THREE.Vector3(0, 0.2, -1.0);
    this.tempVec = new THREE.Vector3();
    this.clock = new THREE.Clock();
  }

  async init() {
    await Promise.all([this.boatAndRod.init(), this.lure.init('popper')]);
    this.ui.setLureActive('popper');
    this.enterState(STATES.TITLE);
    this._loop();
  }

  startGame() {
    this.audio.init();
    this.enterState(STATES.IDLE_AIM);
  }

  async switchLure(type) {
    if (this.state !== STATES.IDLE_AIM) return;
    await this.lure.setType(type);
    this.ui.setLureActive(type);
  }

  enterState(nextState) {
    this.state = nextState;
    this.ui.setState(nextState);

    if (nextState === STATES.TITLE) {
      this.bass.hide();
      this.lake.setAimIndicator(false);
    } else if (nextState === STATES.IDLE_AIM) {
      this.bass.hide();
      this.lure.show();
      this.tension = 0;
      this.castPower = 0;
      this.castPowerDir = 1;
      this.boatAndRod.setTensionBend(0);
    } else if (nextState === STATES.CASTING) {
      this.castPower = 0.08;
      this.castPowerDir = 1;
    } else if (nextState === STATES.CAST_FLIGHT) {
      this.lake.setAimIndicator(false);
      const dist = THREE.MathUtils.lerp(MIN_CAST_DIST, MAX_CAST_DIST, this.castPower);
      const targetX = Math.sin(this.aimAngle) * dist;
      const targetZ = -1.0 - Math.cos(this.aimAngle) * dist;
      const tipPos = this.boatAndRod.getRodTipWorldPosition(this.tempVec);

      this.lure.cast(tipPos, new THREE.Vector3(targetX, 0.06, targetZ));
      this.boatAndRod.triggerCastWhip();
      this.audio.playCastWhoosh();
    } else if (nextState === STATES.RETRIEVE) {
      this.activeZone = getZoneAtPosition(this.lure.position.x, this.lure.position.z);
      this.ui.updateZone(this.activeZone);

      this.attractionScore = 0;
      const lureBonus = this.activeZone.preferredLure === this.lure.type ? 0.78 : 1.0;
      this.biteThreshold =
        (2.1 + Math.random() * 1.9) * lureBonus / this.activeZone.biteRateMultiplier;
      this.pendingFish = null;
      this.rippleCooldown = 0.3;
    } else if (nextState === STATES.STRIKE_WINDOW) {
      this.strikeTimer = STRIKE_DURATION;
      this.waterEffects.spawnSplash(this.lure.position.x, this.lure.position.z, 1.35);
      this.audio.playSplash(1.3);
      this.audio.playStrikeAlert();
      this.sceneManager.addShake(0.2);
    } else if (nextState === STATES.FIGHT) {
      this.lure.hide();
      this.tension = 36;
      this.maxTensionTimer = 0;
      this.zeroTensionTimer = 0;
      this.bass.spawnForFight(this.pendingFish, this.lure.position);
      this.waterEffects.spawnSplash(this.lure.position.x, this.lure.position.z, 1.45);
      this.audio.playSplash(1.4);
      this.sceneManager.addShake(0.24);
    } else if (nextState === STATES.CATCH_REVEAL) {
      this.boatAndRod.setTensionBend(0);
      this.audio.playCatchFanfare();
      const recordResult = this.trophyStorage.recordCatch(this.pendingFish);
      this.ui.showCatchReveal(this.pendingFish, recordResult);
      this.bass.positionForReveal(this.sceneManager.camera);
    } else if (nextState === STATES.RESULT_PAUSE) {
      this.bass.hide();
      this.lure.hide();
      this.boatAndRod.setTensionBend(0);
      this.resultPauseTimer = 1.65;
      this.audio.playFailCue();
    }
  }

  _triggerFailure(title, subtitle) {
    this.ui.showToast(title, subtitle);
    this.enterState(STATES.RESULT_PAUSE);
  }

  _updateAimControls(dt) {
    const lureReq = this.input.consumeLureSwitch();
    if (lureReq) this.switchLure(lureReq);

    const keyAxis = this.input.getKeyboardAimAxis();
    if (keyAxis !== 0) {
      this.aimAngle = THREE.MathUtils.clamp(
        this.aimAngle + keyAxis * dt * 1.5,
        -MAX_AIM_RAD,
        MAX_AIM_RAD
      );
    } else if (this.input.pointerAimNormalized !== null) {
      const targetAngle = this.input.pointerAimNormalized * MAX_AIM_RAD;
      this.aimAngle += (targetAngle - this.aimAngle) * Math.min(1, dt * 10);
    }

    const previewDist =
      this.state === STATES.CASTING
        ? THREE.MathUtils.lerp(MIN_CAST_DIST, MAX_CAST_DIST, this.castPower)
        : 18;
    const targetX = Math.sin(this.aimAngle) * previewDist;
    const targetZ = -1.0 - Math.cos(this.aimAngle) * previewDist;

    this.lake.setAimIndicator(true, 0, -2.0, targetX, targetZ, this.elapsed);

    const previewZone = getZoneAtPosition(targetX, targetZ);
    if (previewZone.id !== this.activeZone.id) {
      this.activeZone = previewZone;
      this.ui.updateZone(previewZone);
    } else {
      this.ui.updateZone(previewZone);
    }

    this.boatAndRod.setAimAngle(this.aimAngle);
  }

  _updateState(dt) {
    const modalOpen = this.ui.isModalOpen();
    let lineTarget = null;
    let isReelingAudio = false;

    if (this.state === STATES.TITLE) {
      const orbitAngle = this.elapsed * 0.22;
      this.sceneManager.setCameraTarget(
        new THREE.Vector3(Math.sin(orbitAngle) * 9.5, 4.2, 1.5 + Math.cos(orbitAngle) * 9.5),
        new THREE.Vector3(0, 0.7, -2.5),
        3.0
      );
      this.boatAndRod.update(dt, null, 0);
      return;
    }

    if (this.state === STATES.IDLE_AIM) {
      if (!modalOpen) {
        this._updateAimControls(dt);
        if (this.input.actionJustPressed) {
          this.enterState(STATES.CASTING);
        }
      }

      const tip = this.boatAndRod.getRodTipWorldPosition(this.tempVec);
      this.lure.attachToRodTip(tip);
      lineTarget = this.lure.position;

      this.sceneManager.setCameraTarget(
        new THREE.Vector3(Math.sin(this.aimAngle) * -1.4, 3.15, 5.1),
        new THREE.Vector3(Math.sin(this.aimAngle) * 14, 0.35, -15),
        5.0
      );
    } else if (this.state === STATES.CASTING) {
      // Oscillate power meter smoothly up & down
      this.castPower += this.castPowerDir * dt * 1.35;
      if (this.castPower >= 1) {
        this.castPower = 1;
        this.castPowerDir = -1;
      } else if (this.castPower <= 0.08) {
        this.castPower = 0.08;
        this.castPowerDir = 1;
      }

      this.ui.updatePowerMeter(this.castPower);
      this.boatAndRod.setTensionBend(this.castPower * 0.32);

      const previewDist = THREE.MathUtils.lerp(MIN_CAST_DIST, MAX_CAST_DIST, this.castPower);
      const targetX = Math.sin(this.aimAngle) * previewDist;
      const targetZ = -1.0 - Math.cos(this.aimAngle) * previewDist;
      this.lake.setAimIndicator(true, 0, -2.0, targetX, targetZ, this.elapsed);

      const tip = this.boatAndRod.getRodTipWorldPosition(this.tempVec);
      this.lure.attachToRodTip(tip);
      lineTarget = this.lure.position;

      if (this.input.actionJustReleased || !this.input.isActionHeld) {
        this.enterState(STATES.CAST_FLIGHT);
      }
    } else if (this.state === STATES.CAST_FLIGHT) {
      const landed = this.lure.updateFlight(dt);
      lineTarget = this.lure.position;

      this.sceneManager.setCameraTarget(
        new THREE.Vector3(this.lure.position.x * 0.12, 3.5, 4.9),
        new THREE.Vector3(this.lure.position.x * 0.65, 0.4, this.lure.position.z * 0.75),
        4.5
      );

      if (landed) {
        this.waterEffects.spawnSplash(this.lure.position.x, this.lure.position.z, 0.95);
        this.audio.playSplash(0.9);
        this.enterState(STATES.RETRIEVE);
      }
    } else if (this.state === STATES.RETRIEVE) {
      const reeling = !modalOpen && this.input.isActionHeld;
      isReelingAudio = reeling;

      if (!modalOpen && this.input.actionJustPressed) {
        this.lure.triggerTwitch();
        this.waterEffects.spawnRipple(this.lure.position.x, this.lure.position.z, 3.2, 0.9);
        this.attractionScore += 0.55;
      }

      const waveY = this.lake.getWaveHeightAt(this.lure.position.x, this.lure.position.z);
      const dist = this.lure.updateRetrieve(dt, reeling, this.boatBowPos, waveY);
      this.ui.updateRetrieveDistance(dist);
      lineTarget = this.lure.position;

      // Keep rod pointed toward lure
      const lureAngle = Math.atan2(this.lure.position.x, -(this.lure.position.z + 1.0));
      this.boatAndRod.setAimAngle(THREE.MathUtils.clamp(lureAngle, -MAX_AIM_RAD * 1.2, MAX_AIM_RAD * 1.2));
      this.boatAndRod.setTensionBend(reeling ? 0.14 : 0.04);

      // Periodic ripples while moving lure
      this.rippleCooldown -= dt;
      if (reeling && this.rippleCooldown <= 0) {
        this.waterEffects.spawnRipple(this.lure.position.x, this.lure.position.z, 2.4, 0.85);
        this.rippleCooldown = 0.42;
      }

      // Build attraction when player works the lure (twitching or slow reeling)
      if (reeling) {
        this.attractionScore += dt * 0.85;
      } else {
        // Brief pause after twitch is also enticing for bass
        this.attractionScore += dt * 0.22;
      }

      // Spawn stalking underwater silhouette once attraction threshold is reached
      if (!this.pendingFish && this.attractionScore >= this.biteThreshold && dist > 4.5) {
        this.activeZone = getZoneAtPosition(this.lure.position.x, this.lure.position.z);
        this.pendingFish = rollFishForZone(this.activeZone, this.lure.type);
        this.bass.startStalking(this.lure.position, this.pendingFish);
      }

      if (this.pendingFish) {
        const struck = this.bass.updateStalking(dt, this.lure.position, reeling ? 1.25 : 0.85);
        if (struck) {
          this.enterState(STATES.STRIKE_WINDOW);
        }
      }

      // If lure reeled all the way back to the boat without a bite
      if (dist < 2.2) {
        this.bass.hideSilhouette();
        this.enterState(STATES.IDLE_AIM);
      }

      this.sceneManager.setCameraTarget(
        new THREE.Vector3(this.lure.position.x * 0.14, 3.25, 4.9),
        new THREE.Vector3(this.lure.position.x * 0.72, 0.15, this.lure.position.z * 0.82),
        4.2
      );
    } else if (this.state === STATES.STRIKE_WINDOW) {
      this.strikeTimer -= dt;
      this.ui.updateStrikeTimer(this.strikeTimer / STRIKE_DURATION);
      lineTarget = this.lure.position;

      // Shake lure violently on strike
      this.lure.position.y = -0.05 + Math.sin(this.elapsed * 40) * 0.12;
      this.boatAndRod.setTensionBend(0.45);

      if (!modalOpen && this.input.actionJustPressed) {
        this.enterState(STATES.FIGHT);
      } else if (this.strikeTimer <= 0) {
        this._triggerFailure('MISSED STRIKE!', 'The bass spit the hook. React faster!');
      }
    } else if (this.state === STATES.FIGHT) {
      const reeling = !modalOpen && this.input.isActionHeld;
      isReelingAudio = reeling;

      const fightRes = this.bass.updateFight(dt, reeling, this.boatBowPos);
      const ai = this.bass.aiState;
      const strength = this.pendingFish.species.pullStrength;

      if (fightRes.jumpedNow) {
        this.waterEffects.spawnSplash(this.bass.position.x, this.bass.position.z, 1.75);
        this.audio.playSplash(1.65);
        this.sceneManager.addShake(0.34);
      }
      if (fightRes.landedSplash) {
        this.waterEffects.spawnSplash(this.bass.position.x, this.bass.position.z, 1.5);
        this.audio.playSplash(1.4);
      }

      // Tension dynamics per GDD
      if (reeling) {
        if (ai === 'JUMP') {
          this.tension += 88 * strength * dt;
        } else if (ai === 'PULLING') {
          this.tension += 52 * strength * dt;
        } else {
          this.tension += 14 * dt;
        }
      } else {
        // Releasing drops tension quickly (-45/sec)
        const baseDrop = ai === 'PULLING' ? 30 : 45;
        this.tension -= baseDrop * dt;
      }

      this.tension = THREE.MathUtils.clamp(this.tension, 0, 100);

      // Line Snap check (> 0.4s at 100 tension)
      if (this.tension >= 99.5) {
        this.maxTensionTimer += dt;
        if (this.maxTensionTimer > 0.4) {
          this._triggerFailure('LINE SNAPPED!', 'Too much tension! Release when the bass dives or jumps.');
          return;
        }
      } else {
        this.maxTensionTimer = Math.max(0, this.maxTensionTimer - dt * 2);
      }

      // Slack Escape check (> 2.5s at 0 tension)
      if (this.tension <= 0.5) {
        this.zeroTensionTimer += dt;
        if (this.zeroTensionTimer > 2.5) {
          this._triggerFailure('BASS ESCAPED!', 'Line went too slack and the bass threw the hook.');
          return;
        }
      } else {
        this.zeroTensionTimer = Math.max(0, this.zeroTensionTimer - dt * 2);
      }

      // Ripples while bass thrashes near surface
      this.rippleCooldown -= dt;
      if (!this.bass.isAirborne && this.rippleCooldown <= 0) {
        this.waterEffects.spawnRipple(this.bass.position.x, this.bass.position.z, 3.6, 0.9);
        this.rippleCooldown = ai === 'PULLING' ? 0.25 : 0.48;
      }

      // Rod tracks fish & bends dynamically
      const fishAngle = Math.atan2(this.bass.position.x, -(this.bass.position.z + 1.0));
      this.boatAndRod.setAimAngle(THREE.MathUtils.clamp(fishAngle, -MAX_AIM_RAD * 1.35, MAX_AIM_RAD * 1.35));
      this.boatAndRod.setTensionBend(this.tension / 100);
      lineTarget = this.bass.position;

      this.ui.updateFightHUD(this.tension, ai, fightRes.distanceToBoat);

      // Dynamic fight camera
      this.sceneManager.setCameraTarget(
        new THREE.Vector3(this.bass.position.x * 0.16, 3.1, 4.7),
        new THREE.Vector3(
          this.bass.position.x * 0.78,
          Math.max(0.2, this.bass.position.y * 0.75),
          this.bass.position.z * 0.85
        ),
        5.2
      );

      // Catch condition: < 2.5 units from boat
      if (fightRes.distanceToBoat < CATCH_DISTANCE) {
        this.enterState(STATES.CATCH_REVEAL);
      }
    } else if (this.state === STATES.CATCH_REVEAL) {
      this.sceneManager.setCameraTarget(
        new THREE.Vector3(0, 2.7, 4.6),
        new THREE.Vector3(0, 1.5, -4.0),
        4.0
      );
      this.bass.positionForReveal(this.sceneManager.camera, false);
      this.bass.updateReveal(dt);

      if (!modalOpen && this.input.actionJustPressed) {
        this.enterState(STATES.IDLE_AIM);
      }
    } else if (this.state === STATES.RESULT_PAUSE) {
      this.resultPauseTimer -= dt;
      if (this.resultPauseTimer <= 0) {
        this.enterState(STATES.IDLE_AIM);
      }
    }

    this.boatAndRod.update(dt, lineTarget, this.tension);
    this.audio.updateContinuous(dt, isReelingAudio, this.state === STATES.FIGHT ? this.tension : 0);
  }

  _loop() {
    requestAnimationFrame(() => this._loop());

    const dt = Math.min(0.05, this.clock.getDelta());
    this.elapsed += dt;

    this.lake.update(dt);
    this.waterEffects.update(dt);
    this._updateState(dt);
    this.sceneManager.update(dt);
    this.sceneManager.render();
    this.input.endFrame();
  }
}

const game = new LakeStrikeGame();
game.init();
