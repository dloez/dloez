import { formatValue, useChartsTheme } from '@perses-dev/components';
import { geoNaturalEarth1, geoPath } from 'd3-geo';
import type { ReactElement } from 'react';
import { useMemo } from 'react';

import { countryValues, featureKey, fillOpacity, WORLD } from './world-map-data';
import { DEFAULT_COLOR, DEFAULT_LABEL } from './world-map-types';
import type { WorldMapProps } from './world-map-types';

const NOT_DRAWN_HEIGHT = 20;

export function WorldMapComponent(props: WorldMapProps): ReactElement | null {
  const { spec, queryResults, contentDimensions } = props;
  const padding = useChartsTheme().container.padding.default;
  const label = spec.label || DEFAULT_LABEL;
  const color = spec.color || DEFAULT_COLOR;

  const values = useMemo(
    () =>
      countryValues(
        queryResults.map((r) => r.data),
        label,
        spec.calculation,
      ),
    [queryResults, label, spec.calculation],
  );

  if (contentDimensions === undefined) return null;

  const notDrawn = [...values.notDrawn].toSorted((a, b) => b[1] - a[1]);
  const width = Math.max(contentDimensions.width - padding * 2, 0);
  const height = Math.max(contentDimensions.height - padding * 2 - (notDrawn.length ? NOT_DRAWN_HEIGHT : 0), 0);
  const projection = geoNaturalEarth1().fitSize([width, height], WORLD);
  const path = geoPath(projection);

  return (
    <div style={{ padding }}>
      <svg width={width} height={height} aria-label="World map">
        {WORLD.features.map((f, i) => {
          const key = featureKey(f);
          const value = values.byKey.get(key);
          const d = path(f);
          if (!d) return null;
          return (
            <path
              key={i}
              d={d}
              data-country={key}
              fill={value === undefined ? 'currentColor' : color}
              fillOpacity={value === undefined ? 0.08 : fillOpacity(value, values.max)}
              stroke="currentColor"
              strokeOpacity={0.25}
              strokeWidth={0.5}
            >
              <title>
                {value === undefined ? f.properties.name : `${f.properties.name}: ${formatValue(value, spec.format)}`}
              </title>
            </path>
          );
        })}
      </svg>
      {notDrawn.length > 0 && (
        <div style={{ height: NOT_DRAWN_HEIGHT, fontSize: 12, lineHeight: `${NOT_DRAWN_HEIGHT}px`, opacity: 0.8 }}>
          Not drawn: {notDrawn.map(([code, value]) => `${code} ${formatValue(value, spec.format)}`).join(', ')}
        </div>
      )}
    </div>
  );
}
