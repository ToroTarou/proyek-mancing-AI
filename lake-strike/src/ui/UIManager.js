import { SPECIES_CATALOG } from '../world/FishingZones.js';

/**
 * Coordinates all HTML overlay screens, gameplay HUD states,
 * Tension Gauge, Catch Reveal card, and Trophy Log modal.
 */
export class UIManager {
  constructor(trophyStorage, callbacks = {}) {
    this.trophyStorage = trophyStorage;
    this.callbacks = callbacks;

    this.el = {
      titleScreen: document.getElementById('title-screen'),
      gameplayHud: document.getElementById('gameplay-hud'),
      zoneBadge: document.getElementById('zone-badge'),
      zoneDot: document.getElementById('zone-dot'),
      zoneName: document.getElementById('zone-name'),
      trophyCount: document.getElementById('trophy-count'),
      btnStart: document.getElementById('btn-start'),
      btnTrophy: document.getElementById('btn-trophy'),
      btnMute: document.getElementById('btn-mute'),
      muteIcon: document.getElementById('mute-icon'),

      lureSelector: document.getElementById('lure-selector'),
      lurePopper: document.getElementById('lure-popper'),
      lureCrankbait: document.getElementById('lure-crankbait'),

      powerPanel: document.getElementById('power-panel'),
      powerFill: document.getElementById('power-fill'),
      powerValue: document.getElementById('power-value'),

      promptPill: document.getElementById('prompt-pill'),
      promptText: document.getElementById('prompt-text'),

      distanceChip: document.getElementById('distance-chip'),
      distanceValue: document.getElementById('distance-value'),

      strikeBanner: document.getElementById('strike-banner'),
      strikeTimerFill: document.getElementById('strike-timer-fill'),

      fightHud: document.getElementById('fight-hud'),
      fishStateBadge: document.getElementById('fish-state-badge'),
      fightDistance: document.getElementById('fight-distance'),
      tensionFill: document.getElementById('tension-fill'),
      tensionNeedle: document.getElementById('tension-needle'),
      tensionHint: document.getElementById('tension-hint'),

      toastBanner: document.getElementById('toast-banner'),
      toastTitle: document.getElementById('toast-title'),
      toastSub: document.getElementById('toast-sub'),

      catchModal: document.getElementById('catch-modal'),
      catchTier: document.getElementById('catch-tier'),
      catchNewRecord: document.getElementById('catch-new-record'),
      catchSpecies: document.getElementById('catch-species'),
      catchZone: document.getElementById('catch-zone'),
      catchWeight: document.getElementById('catch-weight'),
      catchWeightLbs: document.getElementById('catch-weight-lbs'),
      catchLength: document.getElementById('catch-length'),
      catchBest: document.getElementById('catch-best'),
      btnKeep: document.getElementById('btn-keep'),

      trophyModal: document.getElementById('trophy-modal'),
      trophySummary: document.getElementById('trophy-summary'),
      trophyList: document.getElementById('trophy-list'),
      btnCloseTrophy: document.getElementById('btn-close-trophy'),
      btnDoneTrophy: document.getElementById('btn-done-trophy'),
      btnResetTrophy: document.getElementById('btn-reset-trophy'),
    };

    this._bindEvents();
    this.refreshTrophyCount();
  }

  _bindEvents() {
    this.el.btnStart.addEventListener('click', () => {
      this.callbacks.onStartGame?.();
    });

    this.el.btnKeep.addEventListener('click', () => {
      this.callbacks.onKeepCatch?.();
    });

    this.el.btnMute.addEventListener('click', () => {
      const muted = this.callbacks.onToggleMute?.();
      this.el.muteIcon.textContent = muted ? '🔇' : '🔊';
    });

    this.el.btnTrophy.addEventListener('click', () => this.openTrophyModal());
    this.el.btnCloseTrophy.addEventListener('click', () => this.closeTrophyModal());
    this.el.btnDoneTrophy.addEventListener('click', () => this.closeTrophyModal());

    this.el.btnResetTrophy.addEventListener('click', () => {
      this.trophyStorage.reset();
      this.refreshTrophyCount();
      this.renderTrophyList();
    });

    this.el.lurePopper.addEventListener('click', () => this.callbacks.onSelectLure?.('popper'));
    this.el.lureCrankbait.addEventListener('click', () =>
      this.callbacks.onSelectLure?.('crankbait')
    );
  }

  setLureActive(lureType) {
    this.el.lurePopper.classList.toggle('active', lureType === 'popper');
    this.el.lureCrankbait.classList.toggle('active', lureType === 'crankbait');
  }

  updateZone(zone) {
    this.el.zoneName.textContent = `${zone.name} • ${zone.subtitle}`;
    this.el.zoneDot.style.background = zone.color;
    this.el.zoneDot.style.color = zone.color;
  }

  setState(state) {
    const isTitle = state === 'TITLE';
    this.el.titleScreen.classList.toggle('hidden', !isTitle);
    this.el.gameplayHud.classList.toggle('hidden', isTitle);
    this.el.zoneBadge.classList.toggle('hidden', isTitle);

    this.el.lureSelector.classList.toggle('hidden', state !== 'IDLE_AIM');
    this.el.powerPanel.classList.toggle('hidden', state !== 'IDLE_AIM' && state !== 'CASTING');
    this.el.distanceChip.classList.toggle(
      'hidden',
      state !== 'RETRIEVE' && state !== 'STRIKE_WINDOW'
    );
    this.el.strikeBanner.classList.toggle('hidden', state !== 'STRIKE_WINDOW');
    this.el.fightHud.classList.toggle('hidden', state !== 'FIGHT');
    this.el.catchModal.classList.toggle('hidden', state !== 'CATCH_REVEAL');

    if (state !== 'RESULT_PAUSE') {
      this.el.toastBanner.classList.add('hidden');
    }

    if (state === 'IDLE_AIM') {
      this.el.promptPill.classList.remove('hidden');
      this.el.promptText.textContent = 'A/D or Move to Aim • Hold SPACE / CLICK to Cast';
      this.updatePowerMeter(0);
    } else if (state === 'CASTING') {
      this.el.promptPill.classList.remove('hidden');
      this.el.promptText.textContent = 'Release to Cast!';
    } else if (state === 'RETRIEVE') {
      this.el.promptPill.classList.remove('hidden');
      this.el.promptText.textContent = 'TAP TO TWITCH / HOLD TO REEL';
    } else {
      this.el.promptPill.classList.add('hidden');
    }
  }

  updatePowerMeter(power01) {
    const pct = Math.round(Math.max(0, Math.min(1, power01)) * 100);
    this.el.powerFill.style.height = `${pct}%`;
    this.el.powerValue.textContent = `${pct}%`;
  }

  updateRetrieveDistance(meters) {
    this.el.distanceValue.textContent = `${meters.toFixed(1)} m`;
  }

  updateStrikeTimer(remainingRatio) {
    const pct = Math.max(0, Math.min(1, remainingRatio)) * 100;
    this.el.strikeTimerFill.style.width = `${pct}%`;
  }

  updateFightHUD(tension, fishAIState, distanceMeters) {
    const clamped = Math.max(0, Math.min(100, tension));
    this.el.tensionFill.style.width = `${clamped}%`;
    this.el.tensionNeedle.style.left = `${clamped}%`;
    this.el.fightDistance.textContent = `${distanceMeters.toFixed(1)} m`;

    const badge = this.el.fishStateBadge;
    badge.classList.remove('state-pull', 'state-jump', 'state-tired');

    if (fishAIState === 'PULLING') {
      badge.textContent = 'HOLD OFF!';
      badge.classList.add('state-pull');
      this.el.tensionHint.textContent = 'BASS DIVING — EASE OFF!';
    } else if (fishAIState === 'JUMP') {
      badge.textContent = 'JUMP!';
      badge.classList.add('state-jump');
      this.el.tensionHint.textContent = 'AIRBORNE — RELEASE LINE!';
    } else {
      badge.textContent = 'REEL IN!';
      badge.classList.add('state-tired');
      this.el.tensionHint.textContent = 'HOLD TO REEL IN!';
    }
  }

  showToast(title, subtitle) {
    this.el.toastTitle.textContent = title;
    this.el.toastSub.textContent = subtitle;
    this.el.toastBanner.classList.remove('hidden');
  }

  showCatchReveal(fishData, recordResult) {
    this.el.catchTier.textContent = fishData.species.tier;
    this.el.catchNewRecord.classList.toggle('hidden', !recordResult.isNewRecord);
    this.el.catchSpecies.textContent = fishData.species.name;
    this.el.catchZone.textContent = `Caught at ${fishData.zoneName}`;
    this.el.catchWeight.textContent = `${fishData.weightKg.toFixed(2)} kg`;
    this.el.catchWeightLbs.textContent = `${fishData.weightLbs.toFixed(2)} lbs`;
    this.el.catchLength.textContent = `${fishData.lengthCm} cm`;
    this.el.catchBest.textContent = `Best: ${recordResult.bestWeightKg.toFixed(2)} kg`;
    this.refreshTrophyCount();
  }

  refreshTrophyCount() {
    this.el.trophyCount.textContent = String(this.trophyStorage.getTotalCaught());
  }

  openTrophyModal() {
    this.renderTrophyList();
    this.el.trophyModal.classList.remove('hidden');
  }

  closeTrophyModal() {
    this.el.trophyModal.classList.add('hidden');
  }

  isModalOpen() {
    return !this.el.trophyModal.classList.contains('hidden');
  }

  renderTrophyList() {
    this.el.trophySummary.textContent = `Total Bass Caught: ${this.trophyStorage.getTotalCaught()}`;
    this.el.trophyList.innerHTML = '';

    for (const species of Object.values(SPECIES_CATALOG)) {
      const rec = this.trophyStorage.getSpeciesRecord(species.id);
      const row = document.createElement('div');
      row.className = `trophy-row${rec ? '' : ' uncaught'}`;

      const recordHtml = rec
        ? `<strong>${rec.bestWeightKg.toFixed(2)} kg</strong><small>${rec.bestLengthCm} cm • Caught ${rec.count}x</small>`
        : `<strong>—</strong><small>Not caught yet</small>`;

      row.innerHTML = `
        <div class="trophy-row-left">
          <span class="trophy-swatch" style="background:${species.color}"></span>
          <div>
            <div class="trophy-name">${species.name}</div>
            <div class="trophy-meta">${species.tier} • ${species.minWeight}–${species.maxWeight} kg</div>
          </div>
        </div>
        <div class="trophy-record">${recordHtml}</div>
      `;
      this.el.trophyList.appendChild(row);
    }
  }
}
