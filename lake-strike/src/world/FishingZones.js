/**
 * Defines the 3 lake fishing zones and the 4 Bass species with weight ranges,
 * visual accent colors, behavioral traits, and lure affinity.
 */

export const SPECIES_CATALOG = {
  spotted: {
    id: 'spotted',
    name: 'Spotted Bass',
    tier: 'COMMON',
    minWeight: 0.8,
    maxWeight: 2.2,
    color: '#7fa846',
    isTrophy: false,
    description: 'Frequent biter with light, energetic runs.',
    pullStrength: 0.82,
    jumpChance: 0.28,
    stamina: 0.85,
  },
  smallmouth: {
    id: 'smallmouth',
    name: 'Smallmouth Bass',
    tier: 'UNCOMMON',
    minWeight: 1.2,
    maxWeight: 3.5,
    color: '#9c7344',
    isTrophy: false,
    description: 'Agile bronze fighter known for acrobatic leaps.',
    pullStrength: 1.0,
    jumpChance: 0.48,
    stamina: 1.0,
  },
  largemouth: {
    id: 'largemouth',
    name: 'Largemouth Bass',
    tier: 'RARE',
    minWeight: 1.8,
    maxWeight: 5.5,
    color: '#3a6b35',
    isTrophy: false,
    description: 'Heavy ambush predator with powerful dives.',
    pullStrength: 1.22,
    jumpChance: 0.3,
    stamina: 1.2,
  },
  trophy: {
    id: 'trophy',
    name: 'Trophy Largemouth Bass',
    tier: 'TROPHY',
    minWeight: 5.6,
    maxWeight: 9.0,
    color: '#238c5a',
    isTrophy: true,
    description: 'Legendary emerald giant with golden shimmer and immense stamina.',
    pullStrength: 1.48,
    jumpChance: 0.38,
    stamina: 1.5,
  },
};

export const FISHING_ZONES = [
  {
    id: 'lily_pads',
    name: 'Lily Pads',
    subtitle: 'Shallow • Left Cove',
    color: '#4cd97b',
    center: { x: -10.5, z: -15.5 },
    radius: 8.5,
    preferredLure: 'popper',
    biteRateMultiplier: 1.22,
    speciesWeights: [
      { id: 'largemouth', weight: 52 },
      { id: 'spotted', weight: 34 },
      { id: 'smallmouth', weight: 10 },
      { id: 'trophy', weight: 4 },
    ],
  },
  {
    id: 'sunken_log',
    name: 'Sunken Log',
    subtitle: 'Mid-Depth • Right Timber',
    color: '#e3a65b',
    center: { x: 9.5, z: -17.5 },
    radius: 8.5,
    preferredLure: 'crankbait',
    biteRateMultiplier: 1.15,
    speciesWeights: [
      { id: 'smallmouth', weight: 46 },
      { id: 'spotted', weight: 34 },
      { id: 'largemouth', weight: 16 },
      { id: 'trophy', weight: 4 },
    ],
  },
  {
    id: 'deep_dropoff',
    name: 'Deep Drop-off',
    subtitle: 'Deep Water • Far Channel',
    color: '#4ea8de',
    center: { x: 0.0, z: -27.5 },
    radius: 10.5,
    preferredLure: 'crankbait',
    biteRateMultiplier: 0.88,
    speciesWeights: [
      { id: 'trophy', weight: 24 },
      { id: 'largemouth', weight: 36 },
      { id: 'smallmouth', weight: 25 },
      { id: 'spotted', weight: 15 },
    ],
  },
];

export const OPEN_WATER_ZONE = {
  id: 'open_water',
  name: 'Open Lake',
  subtitle: 'Mid-Channel',
  color: '#6ec4c7',
  preferredLure: 'popper',
  biteRateMultiplier: 0.92,
  speciesWeights: [
    { id: 'spotted', weight: 48 },
    { id: 'smallmouth', weight: 28 },
    { id: 'largemouth', weight: 20 },
    { id: 'trophy', weight: 4 },
  ],
};

export function getZoneAtPosition(x, z) {
  let closestZone = null;
  let bestDist = Infinity;

  for (const zone of FISHING_ZONES) {
    const dx = x - zone.center.x;
    const dz = z - zone.center.z;
    const dist = Math.hypot(dx, dz);
    if (dist <= zone.radius && dist < bestDist) {
      bestDist = dist;
      closestZone = zone;
    }
  }

  return closestZone || OPEN_WATER_ZONE;
}

/**
 * Rolls a random bass instance for the given zone and active lure type.
 */
export function rollFishForZone(zone, lureType = 'popper') {
  const weights = zone.speciesWeights.map((entry) => {
    let w = entry.weight;
    // Matching lure boosts rarer fish slightly
    if (zone.preferredLure === lureType && (entry.id === 'largemouth' || entry.id === 'trophy')) {
      w *= 1.28;
    }
    return { id: entry.id, weight: w };
  });

  const total = weights.reduce((acc, item) => acc + item.weight, 0);
  let r = Math.random() * total;
  let chosenId = weights[0].id;

  for (const item of weights) {
    r -= item.weight;
    if (r <= 0) {
      chosenId = item.id;
      break;
    }
  }

  const species = SPECIES_CATALOG[chosenId];
  // Slight curve toward mid-weight so huge specimens feel exciting
  const t = Math.pow(Math.random(), 1.15);
  const weightKg = Number(
    (species.minWeight + (species.maxWeight - species.minWeight) * t).toFixed(2)
  );
  const lengthCm = Math.round(28 + Math.pow(weightKg, 0.58) * 16.5);

  return {
    species,
    speciesId: species.id,
    zoneName: zone.name,
    weightKg,
    weightLbs: Number((weightKg * 2.20462).toFixed(2)),
    lengthCm,
    // Scale factor relative to 1.0 unit base bass length
    scaleFactor: 0.72 + (weightKg / 9.0) * 1.18,
  };
}
