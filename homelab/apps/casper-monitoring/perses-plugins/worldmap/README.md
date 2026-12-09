# WorldMap

A Perses panel plugin that colours each country by a query's value. It reads the label named in `label` (default `country`) of every series of a time-series query as an ISO 3166-1 alpha-2 code, reduces each series with `calculation`, and sums the series per country. Shapes come from `world-atlas`'s 1:50m countries, bundled into the plugin. Codes without a shape are listed under the map as Not drawn.

It has two modes, set by `mode`:

- `value` (the default): every query's series are summed per country, and the country is filled with `color` (default `#1e88e5`), more opaque the larger its value against the largest.
- `refused-share`: the panel's first query counts accepted requests and its second refused ones. Each country's colour runs from `color` (default blue, `#1e88e5`) at no refusals to `refusedColor` (default red, `#e53935`) at all refused, by its refused share, and its opacity follows its total against the largest total, so one refused request out of one is a faint red and thousands are a strong one. The tooltip shows accepted, refused and the share. Blue to red rather than green to red, so colour-blind viewers can tell them apart.

```yaml
plugin:
  kind: WorldMap
  spec:
    label: country
    calculation: sum
    format:
      unit: decimal
      decimalPlaces: 0
    color: '#1e88e5'
```

```yaml
plugin:
  kind: WorldMap
  spec:
    label: country
    calculation: sum
    mode: refused-share
    color: '#1e88e5'
    refusedColor: '#e53935'
queries:
  - # accepted, per country
  - # refused, per country
```

## Build and check

Needs Node.js 24 and npm 11, `percli` from the Perses release the monitoring stack pins (`docker-compose.yml`), and `cue` at the language version in `cue.mod/module.cue`, on `PATH`.

```bash
npm ci
npm run lint
npm run format:check
npm run type-check
npm test
percli plugin test-schemas
percli plugin build
```

`percli plugin build` writes `Worldmap-<version>.tar.gz`, the archive Perses loads from its plugin archive dir. Do not commit it: the `Perses plugins` workflow builds it on the pull request and commits it to `../../config/perses/plugins/`, which the monitoring stack mounts.
