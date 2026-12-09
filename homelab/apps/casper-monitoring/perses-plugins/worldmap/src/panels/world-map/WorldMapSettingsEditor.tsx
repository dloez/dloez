import { FormatControls, OptionsEditorColumn, OptionsEditorGrid, OptionsEditorGroup } from '@perses-dev/components';
import type { FormatOptions } from '@perses-dev/components';
import { CalculationSelector } from '@perses-dev/plugin-system';
import type { CalculationType, OptionsEditorProps } from '@perses-dev/plugin-system';
import type { ReactElement } from 'react';
import { useCallback } from 'react';

import type { WorldMapOptions } from './world-map-types';

const NO_FORMAT: FormatOptions = {};

export function WorldMapSettingsEditor(props: OptionsEditorProps<WorldMapOptions>): ReactElement {
  const { onChange, value } = props;
  const handleFormatChange = useCallback((format: FormatOptions) => onChange({ ...value, format }), [onChange, value]);
  const handleCalculationChange = useCallback(
    (calculation: CalculationType) => onChange({ ...value, calculation }),
    [onChange, value],
  );
  return (
    <OptionsEditorGrid>
      <OptionsEditorColumn>
        <OptionsEditorGroup title="Misc">
          <FormatControls value={value.format ?? NO_FORMAT} onChange={handleFormatChange} />
          <CalculationSelector value={value.calculation} onChange={handleCalculationChange} />
        </OptionsEditorGroup>
      </OptionsEditorColumn>
    </OptionsEditorGrid>
  );
}
