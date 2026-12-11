/**
 * The marks of the catalog's apps (from simple-icons, CC0), each on its own
 * colour. Named imports, so only these are in the bundle; an app without
 * one shows what it is given instead.
 */
import type { ReactNode } from 'react'
import {
  siAdguard, siAudiobookshelf, siFreshrss, siGitea, siGrafana, siHomeassistant, siImmich, siJellyfin, siMealie,
  siNextcloud, siNtfy, siPaperlessngx, siSyncthing, siUptimekuma, siVaultwarden, siVikunja,
} from 'simple-icons'

const MARKS: Record<string, { path: string; hex: string }> = {
  'adguard-home': siAdguard, audiobookshelf: siAudiobookshelf, freshrss: siFreshrss, gitea: siGitea, grafana: siGrafana,
  'home-assistant': siHomeassistant, immich: siImmich, jellyfin: siJellyfin, mealie: siMealie,
  ntfy: siNtfy, 'paperless-ngx': siPaperlessngx, syncthing: siSyncthing, 'uptime-kuma': siUptimekuma, vikunja: siVikunja,
  nextcloud: siNextcloud, vaultwarden: siVaultwarden,
}

/** The colour of a mark on a light tile: the light theme's text. */
const DARK = '#111827'
/** From this brightness of its colour (0 to 1) a mark is drawn dark, not white. */
const LIGHT = 0.6

/** How bright a colour looks, from its six hex digits. */
export function brightness(hex: string): number {
  const [r, g, b] = [0, 2, 4].map((at) => parseInt(hex.slice(at, at + 2), 16) / 255)
  return 0.2126 * r + 0.7152 * g + 0.0722 * b
}

export default function CatalogMark({ id, size, fallback }: { id: string; size: number; fallback: ReactNode }) {
  if (!Object.hasOwn(MARKS, id)) return fallback
  const { path, hex } = MARKS[id]
  return (
    <span aria-hidden style={{ display: 'grid', placeItems: 'center', width: size, height: size, flexShrink: 0, borderRadius: size * 0.24, background: `#${hex}` }}>
      <svg viewBox="0 0 24 24" width={size * 0.58} height={size * 0.58} fill={brightness(hex) > LIGHT ? DARK : '#fff'}><path d={path} /></svg>
    </span>
  )
}
