import type { FormatOptions } from '@perses-dev/components';
import type { CalculationType, PanelProps } from '@perses-dev/plugin-system';
import type { TimeSeriesData } from '@perses-dev/spec';

export type WorldMapProps = PanelProps<WorldMapOptions, TimeSeriesData>;

export type WorldMapMode = 'value' | 'refused-share';

export interface WorldMapOptions {
  label?: string;
  calculation: CalculationType;
  format?: FormatOptions;
  mode?: WorldMapMode;
  color?: string;
  refusedColor?: string;
}

export const DEFAULT_LABEL = 'country';
export const DEFAULT_MODE: WorldMapMode = 'value';
export const DEFAULT_COLOR = '#1e88e5';
export const DEFAULT_REFUSED_COLOR = '#e53935';
