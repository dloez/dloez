import type { PanelPlugin } from '@perses-dev/plugin-system';

import type { WorldMapOptions, WorldMapProps } from './world-map-types';
import { WorldMapComponent } from './WorldMapComponent';
import { WorldMapSettingsEditor } from './WorldMapSettingsEditor';

export const WorldMap: PanelPlugin<WorldMapOptions, WorldMapProps> = {
  PanelComponent: WorldMapComponent,
  panelOptionsEditorComponents: [{ label: 'Settings', content: WorldMapSettingsEditor }],
  supportedQueryTypes: ['TimeSeriesQuery'],
  createInitialOptions: () => ({ calculation: 'sum' }),
};
