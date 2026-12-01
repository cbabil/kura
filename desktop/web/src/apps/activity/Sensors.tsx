/** Activity Monitor › Sensors (ADR-039): every temperature sensor the device has, by name. */
import type { Sensor } from '../../api'
import { useI18n, type I18n } from '../../i18n'
import { DataTable, Notice, ViewBody, type Column } from '../parts'
import type { ViewProps } from './views'

function columns({ t }: I18n): Column<Sensor>[] {
  return [
    { label: t('activity.col.sensor'), cell: (s) => s.name },
    { label: t('activity.col.temp'), numeric: true, cell: (s) => `${s.tempC.toFixed(1)} °C` },
  ]
}

export function SensorsView({ stats }: ViewProps) {
  const i18n = useI18n()
  if (stats.sensors.length === 0) return <Notice>{i18n.t('activity.sensors.none')}</Notice>
  return (
    <ViewBody>
      <DataTable label={i18n.t('activity.sensors')} rows={stats.sensors} columns={columns(i18n)} rowKey={(s) => s.name} />
    </ViewBody>
  )
}
