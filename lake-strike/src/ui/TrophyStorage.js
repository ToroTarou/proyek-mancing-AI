const STORAGE_KEY = 'lake_strike_trophy_log_v1';

/**
 * Persists caught bass species, personal-best weights, and total catch counts in localStorage.
 */
export class TrophyStorage {
  constructor() {
    this.data = this._load();
  }

  _createEmpty() {
    return {
      totalCaught: 0,
      species: {},
    };
  }

  _load() {
    try {
      const raw = window.localStorage.getItem(STORAGE_KEY);
      if (!raw) return this._createEmpty();
      const parsed = JSON.parse(raw);
      return {
        totalCaught: Number(parsed.totalCaught) || 0,
        species: parsed.species && typeof parsed.species === 'object' ? parsed.species : {},
      };
    } catch {
      return this._createEmpty();
    }
  }

  _save() {
    try {
      window.localStorage.setItem(STORAGE_KEY, JSON.stringify(this.data));
    } catch {
      // Ignore quota / privacy mode storage errors
    }
  }

  /**
   * Records a caught fish and returns `{ isNewRecord, bestWeightKg }`.
   */
  recordCatch(fishData) {
    this.data.totalCaught += 1;

    const id = fishData.speciesId;
    const prev = this.data.species[id];
    const isNewRecord = !prev || fishData.weightKg > prev.bestWeightKg;

    this.data.species[id] = {
      count: (prev?.count || 0) + 1,
      bestWeightKg: isNewRecord ? fishData.weightKg : prev.bestWeightKg,
      bestLengthCm: isNewRecord ? fishData.lengthCm : Math.max(prev.bestLengthCm || 0, fishData.lengthCm),
      lastCaughtAt: Date.now(),
    };

    this._save();
    return {
      isNewRecord,
      bestWeightKg: this.data.species[id].bestWeightKg,
    };
  }

  getTotalCaught() {
    return this.data.totalCaught;
  }

  getSpeciesRecord(speciesId) {
    return this.data.species[speciesId] || null;
  }

  reset() {
    this.data = this._createEmpty();
    this._save();
  }
}
