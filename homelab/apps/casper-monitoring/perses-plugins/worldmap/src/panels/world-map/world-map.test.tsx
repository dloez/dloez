import { ChartsProvider, testChartsTheme } from '@perses-dev/components';
import type { TimeSeriesData } from '@perses-dev/spec';
import { render, screen } from '@testing-library/react';

import { countryKey, countryShares, countryValues, fillOpacity, mixColor } from './world-map-data';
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

describe('countryShares', () => {
  it('pairs accepted and refused per country and scales by the total', () => {
    const accepted: TimeSeriesData = { series: [series('ES', [8]), series('ZZ', [1])] };
    const refused: TimeSeriesData = { series: [series('ES', [2]), series('FR', [5])] };
    const shares = countryShares(accepted, refused, 'country', 'sum');
    expect(shares.byKey.get(countryKey('ES')!)).toEqual({ accepted: 8, refused: 2 });
    expect(shares.byKey.get(countryKey('FR')!)).toEqual({ accepted: 0, refused: 5 });
    expect(shares.notDrawn.get('ZZ')).toEqual({ accepted: 1, refused: 0 });
    expect(shares.max).toBe(10);
  });
});

describe('mixColor', () => {
  it('runs from one colour to the other', () => {
    expect(mixColor('#0000ff', '#ff0000', 0)).toBe('#0000ff');
    expect(mixColor('#0000ff', '#ff0000', 0.5)).toBe('#800080');
    expect(mixColor('#00f', '#f00', 1)).toBe('#ff0000');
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

  it('colours each country by its refused share and its total', () => {
    const accepted: TimeSeriesData = { series: [series('ES', [100]), series('FR', [1]), series('ZZ', [3])] };
    const refused: TimeSeriesData = { series: [series('FR', [1]), series('DE', [1]), series('ZZ', [1])] };
    const props = {
      spec: { calculation: 'sum', mode: 'refused-share', color: '#0000ff', refusedColor: '#ff0000' },
      contentDimensions: { width: 600, height: 300 },
      queryResults: [
        { definition: { kind: 'TimeSeriesQuery', spec: {} }, data: accepted },
        { definition: { kind: 'TimeSeriesQuery', spec: {} }, data: refused },
      ],
    } as unknown as WorldMapProps;
    const { container } = render(
      <ChartsProvider chartsTheme={testChartsTheme}>
        <WorldMapComponent {...props} />
      </ChartsProvider>,
    );
    const country = (code: string): Element | null =>
      container.querySelector(`path[data-country="${countryKey(code)}"]`);
    expect(country('ES')).toHaveAttribute('fill', '#0000ff');
    expect(country('FR')).toHaveAttribute('fill', '#800080');
    expect(country('DE')).toHaveAttribute('fill', '#ff0000');
    expect(country('ES')).toHaveAttribute('fill-opacity', String(fillOpacity(100, 100)));
    expect(country('DE')).toHaveAttribute('fill-opacity', String(fillOpacity(1, 100)));
    expect(country('FR')?.querySelector('title')).toHaveTextContent(/1 accepted, 1 refused \(50(\.0)?% refused\)/);
    expect(country('IT')).toHaveAttribute('fill', 'currentColor');
    expect(screen.getByText(/Not drawn: ZZ 3 accepted, 1 refused/)).toBeInTheDocument();
  });
});
