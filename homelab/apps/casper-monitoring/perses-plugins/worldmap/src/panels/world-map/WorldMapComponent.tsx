import type { FormatOptions } from '@perses-dev/components';
import { formatValue, useChartsTheme } from '@perses-dev/components';
import { geoNaturalEarth1, geoPath } from 'd3-geo';
import type { ReactElement } from 'react';
import { useMemo } from 'react';

import type { CountryShare } from './world-map-data';
import {
  countryShares,
  countryValues,
  featureKey,
  fillOpacity,
  mixColor,
  refusedShare,
  shareTotal,
  WORLD,
} from './world-map-data';
import { DEFAULT_COLOR, DEFAULT_LABEL, DEFAULT_MODE, DEFAULT_REFUSED_COLOR } from './world-map-types';
import type { WorldMapProps } from './world-map-types';

const NOT_DRAWN_HEIGHT = 20;
const PERCENT: FormatOptions = { unit: 'percent-decimal', decimalPlaces: 1 };

interface Fill {
  color: string;
  opacity: number;
  text: string;
}

function shareText(share: CountryShare, format: FormatOptions | undefined): string {
  return `${formatValue(share.accepted, format)} accepted, ${formatValue(share.refused, format)} refused (${formatValue(refusedShare(share), PERCENT)} refused)`;
}

export function WorldMapComponent(props: WorldMapProps): ReactElement | null {
  const { spec, queryResults, contentDimensions } = props;
  const padding = useChartsTheme().container.padding.default;
  const label = spec.label || DEFAULT_LABEL;
  const mode = spec.mode || DEFAULT_MODE;
  const color = spec.color || DEFAULT_COLOR;
  const refusedColor = spec.refusedColor || DEFAULT_REFUSED_COLOR;

  const { fills, notDrawn } = useMemo(() => {
    const byKey = new Map<string, Fill>();
    if (mode === 'refused-share') {
      const shares = countryShares(queryResults[0]?.data, queryResults[1]?.data, label, spec.calculation);
      for (const [key, share] of shares.byKey) {
        byKey.set(key, {
          color: mixColor(color, refusedColor, refusedShare(share)),
          opacity: fillOpacity(shareTotal(share), shares.max),
          text: shareText(share, spec.format),
        });
      }
      const unshaped = [...shares.notDrawn]
        .toSorted((a, b) => shareTotal(b[1]) - shareTotal(a[1]))
        .map(([code, share]) => `${code} ${shareText(share, spec.format)}`);
      return { fills: byKey, notDrawn: unshaped };
    }
    const values = countryValues(
      queryResults.map((r) => r.data),
      label,
      spec.calculation,
    );
    for (const [key, value] of values.byKey) {
      byKey.set(key, { color, opacity: fillOpacity(value, values.max), text: formatValue(value, spec.format) });
    }
    const unshaped = [...values.notDrawn]
      .toSorted((a, b) => b[1] - a[1])
      .map(([code, value]) => `${code} ${formatValue(value, spec.format)}`);
    return { fills: byKey, notDrawn: unshaped };
  }, [queryResults, label, mode, color, refusedColor, spec]);

  if (contentDimensions === undefined) return null;

  const width = Math.max(contentDimensions.width - padding * 2, 0);
  const height = Math.max(contentDimensions.height - padding * 2 - (notDrawn.length ? NOT_DRAWN_HEIGHT : 0), 0);
  const projection = geoNaturalEarth1().fitSize([width, height], WORLD);
  const path = geoPath(projection);

  return (
    <div style={{ padding }}>
      <svg width={width} height={height} aria-label="World map">
        {WORLD.features.map((f, i) => {
          const key = featureKey(f);
          const fill = fills.get(key);
          const d = path(f);
          if (!d) return null;
          return (
            <path
              key={i}
              d={d}
              data-country={key}
              fill={fill === undefined ? 'currentColor' : fill.color}
              fillOpacity={fill === undefined ? 0.08 : fill.opacity}
              stroke="currentColor"
              strokeOpacity={0.25}
              strokeWidth={0.5}
            >
              <title>{fill === undefined ? f.properties.name : `${f.properties.name}: ${fill.text}`}</title>
            </path>
          );
        })}
      </svg>
      {notDrawn.length > 0 && (
        <div style={{ height: NOT_DRAWN_HEIGHT, fontSize: 12, lineHeight: `${NOT_DRAWN_HEIGHT}px`, opacity: 0.8 }}>
          Not drawn: {notDrawn.join(', ')}
        </div>
      )}
    </div>
  );
}
