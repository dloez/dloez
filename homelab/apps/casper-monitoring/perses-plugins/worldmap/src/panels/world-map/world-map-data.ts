import { CalculationsMap } from '@perses-dev/plugin-system';
import type { CalculationType } from '@perses-dev/plugin-system';
import type { TimeSeriesData } from '@perses-dev/spec';
import type { Feature, FeatureCollection, Geometry } from 'geojson';
import { alpha2ToNumeric } from 'i18n-iso-countries';
import { feature } from 'topojson-client';
import type { GeometryCollection, Topology } from 'topojson-specification';
import countries50m from 'world-atlas/countries-50m.json';

export interface CountryProperties {
  name: string;
}

export type CountryFeature = Feature<Geometry, CountryProperties>;

const topology = countries50m as unknown as Topology<{ countries: GeometryCollection<CountryProperties> }>;

export const WORLD: FeatureCollection<Geometry, CountryProperties> = feature(topology, topology.objects.countries);

const UNNUMBERED: Record<string, string> = { XK: 'Kosovo' };

export function featureKey(f: CountryFeature): string {
  return f.id !== undefined ? String(f.id) : `name:${f.properties.name}`;
}

const KNOWN_KEYS = new Set(WORLD.features.map(featureKey));

export function countryKey(alpha2: string): string | undefined {
  const code = alpha2.toUpperCase();
  const name = UNNUMBERED[code];
  const key = name !== undefined ? `name:${name}` : alpha2ToNumeric(code);
  return key !== undefined && KNOWN_KEYS.has(key) ? key : undefined;
}

export interface CountryValues {
  byKey: Map<string, number>;
  notDrawn: Map<string, number>;
  max: number;
}

export function countryValues(results: TimeSeriesData[], label: string, calculation: CalculationType): CountryValues {
  const calculate = CalculationsMap[calculation];
  const byCode = new Map<string, number>();
  for (const data of results) {
    for (const series of data.series) {
      const code = series.labels?.[label];
      const value = calculate(series.values);
      if (!code || value === undefined || value === null || Number.isNaN(value)) continue;
      const upper = code.toUpperCase();
      byCode.set(upper, (byCode.get(upper) ?? 0) + value);
    }
  }
  const byKey = new Map<string, number>();
  const notDrawn = new Map<string, number>();
  let max = 0;
  for (const [code, value] of byCode) {
    const key = countryKey(code);
    if (key === undefined) {
      notDrawn.set(code, value);
      continue;
    }
    const total = (byKey.get(key) ?? 0) + value;
    byKey.set(key, total);
    max = Math.max(max, total);
  }
  return { byKey, notDrawn, max };
}

export interface CountryShare {
  accepted: number;
  refused: number;
}

export interface CountryShares {
  byKey: Map<string, CountryShare>;
  notDrawn: Map<string, CountryShare>;
  max: number;
}

function addShares(into: Map<string, CountryShare>, from: Map<string, number>, field: keyof CountryShare): void {
  for (const [key, value] of from) {
    const share = into.get(key) ?? { accepted: 0, refused: 0 };
    share[field] += value;
    into.set(key, share);
  }
}

export function countryShares(
  accepted: TimeSeriesData | undefined,
  refused: TimeSeriesData | undefined,
  label: string,
  calculation: CalculationType,
): CountryShares {
  const a = countryValues(accepted ? [accepted] : [], label, calculation);
  const r = countryValues(refused ? [refused] : [], label, calculation);
  const byKey = new Map<string, CountryShare>();
  const notDrawn = new Map<string, CountryShare>();
  addShares(byKey, a.byKey, 'accepted');
  addShares(byKey, r.byKey, 'refused');
  addShares(notDrawn, a.notDrawn, 'accepted');
  addShares(notDrawn, r.notDrawn, 'refused');
  let max = 0;
  for (const share of byKey.values()) max = Math.max(max, shareTotal(share));
  return { byKey, notDrawn, max };
}

export function shareTotal(share: CountryShare): number {
  return Math.max(share.accepted, 0) + Math.max(share.refused, 0);
}

export function refusedShare(share: CountryShare): number {
  const total = shareTotal(share);
  return total > 0 ? Math.max(share.refused, 0) / total : 0;
}

function parseHex(color: string): [number, number, number] | undefined {
  const m = /^#([0-9a-f]{3}|[0-9a-f]{6})$/i.exec(color);
  if (!m) return undefined;
  const hex = m[1]!.length === 3 ? [...m[1]!].map((c) => c + c).join('') : m[1]!;
  return [0, 2, 4].map((i) => parseInt(hex.slice(i, i + 2), 16)) as [number, number, number];
}

export function mixColor(from: string, to: string, t: number): string {
  const a = parseHex(from);
  const b = parseHex(to);
  if (!a || !b) return t < 0.5 ? from : to;
  const k = Math.min(Math.max(t, 0), 1);
  return `#${a
    .map((v, i) =>
      Math.round(v + (b[i]! - v) * k)
        .toString(16)
        .padStart(2, '0'),
    )
    .join('')}`;
}

export function fillOpacity(value: number, max: number): number {
  if (max <= 0) return 0.25;
  return 0.25 + 0.75 * Math.sqrt(Math.max(value, 0) / max);
}
