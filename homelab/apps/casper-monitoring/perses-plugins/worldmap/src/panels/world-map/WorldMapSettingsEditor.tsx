import {
  FormatControls,
  OptionsEditorColumn,
  OptionsEditorControl,
  OptionsEditorGrid,
  OptionsEditorGroup,
  SettingsAutocomplete,
} from '@perses-dev/components';
import type { FormatOptions } from '@perses-dev/components';
import { CalculationSelector } from '@perses-dev/plugin-system';
import type { CalculationType, OptionsEditorProps } from '@perses-dev/plugin-system';
import type { ReactElement } from 'react';
import { useCallback } from 'react';

import { DEFAULT_MODE } from './world-map-types';
import type { WorldMapMode, WorldMapOptions } from './world-map-types';

const NO_FORMAT: FormatOptions = {};

interface ModeOption {
  id: WorldMapMode;
  label: string;
  description: string;
}

const MODES: ModeOption[] = [
  { id: 'value', label: 'Value', description: 'Colour each country by the sum of every query.' },
  {
    id: 'refused-share',
    label: 'Refused share',
    description:
      'The first query counts accepted requests and the second refused ones; blue to red by the refused share.',
  },
];

export function WorldMapSettingsEditor(props: OptionsEditorProps<WorldMapOptions>): ReactElement {
  const { onChange, value } = props;
  const handleFormatChange = useCallback((format: FormatOptions) => onChange({ ...value, format }), [onChange, value]);
  const handleCalculationChange = useCallback(
    (calculation: CalculationType) => onChange({ ...value, calculation }),
    [onChange, value],
  );
  const handleModeChange = useCallback(
    (_: unknown, option: ModeOption) => onChange({ ...value, mode: option.id }),
    [onChange, value],
  );
  const mode = MODES.find((m) => m.id === (value.mode ?? DEFAULT_MODE)) ?? MODES[0];
  return (
    <OptionsEditorGrid>
      <OptionsEditorColumn>
        <OptionsEditorGroup title="Misc">
          <OptionsEditorControl
            label="Mode"
            control={<SettingsAutocomplete value={mode} options={MODES} onChange={handleModeChange} disableClearable />}
          />
          <FormatControls value={value.format ?? NO_FORMAT} onChange={handleFormatChange} />
          <CalculationSelector value={value.calculation} onChange={handleCalculationChange} />
        </OptionsEditorGroup>
      </OptionsEditorColumn>
    </OptionsEditorGrid>
  );
}
