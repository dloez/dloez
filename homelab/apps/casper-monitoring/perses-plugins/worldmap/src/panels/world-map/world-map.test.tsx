import { ChartsProvider, testChartsTheme } from '@perses-dev/components';
import type { TimeSeriesData } from '@perses-dev/spec';
import { render, screen } from '@testing-library/react';

import { countryKey, countryValues } from './world-map-data';
import type { WorldMapProps } from './world-map-types';
import { WorldMapComponent } from './WorldMapComponent';

function series(country: string, values: number[]): TimeSeriesData['series'][number] {
  return {
    name: `country=${country}`,
    labels: { country },
    values: values.map((v, i) => [i * 60_000, v] as [number, number]),
  };
}

describe('countryKey', () => {
  it.each(['ES', 'FR', 'NO', 'US', 'SG', 'HK', 'LU', 'MT', 'XK', 'es'])('draws %s', (code) => {
    expect(countryKey(code)).toBeDefined();
  });

  it('has no shape for an unknown code', () => {
    expect(countryKey('ZZ')).toBeUndefined();
  });
});

describe('countryValues', () => {
  it('sums each country and keeps the ones it cannot draw', () => {
    const data: TimeSeriesData = { series: [series('ES', [2, 3]), series('es', [1]), series('ZZ', [4])] };
    const values = countryValues([data], 'country', 'sum');
    expect(values.byKey.get(countryKey('ES')!)).toBe(6);
    expect(values.notDrawn.get('ZZ')).toBe(4);
    expect(values.max).toBe(6);
  });
});

describe('WorldMapComponent', () => {
  it('fills the countries with data and lists the rest', () => {
    const data: TimeSeriesData = { series: [series('ES', [5]), series('ZZ', [1])] };
    const props = {
      spec: { calculation: 'sum', color: '#ff0000' },
      contentDimensions: { width: 600, height: 300 },
      queryResults: [{ definition: { kind: 'TimeSeriesQuery', spec: {} }, data }],
    } as unknown as WorldMapProps;
    const { container } = render(
      <ChartsProvider chartsTheme={testChartsTheme}>
        <WorldMapComponent {...props} />
      </ChartsProvider>,
    );
    const spain = container.querySelector(`path[data-country="${countryKey('ES')}"]`);
    expect(spain).toHaveAttribute('fill', '#ff0000');
    const france = container.querySelector(`path[data-country="${countryKey('FR')}"]`);
    expect(france).toHaveAttribute('fill', 'currentColor');
    expect(screen.getByText(/Not drawn: ZZ 1/)).toBeInTheDocument();
  });
});
