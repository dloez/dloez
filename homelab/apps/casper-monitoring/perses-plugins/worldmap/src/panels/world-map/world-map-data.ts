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

export function fillOpacity(value: number, max: number): number {
  if (max <= 0) return 0.25;
  return 0.25 + 0.75 * Math.sqrt(Math.max(value, 0) / max);
}
