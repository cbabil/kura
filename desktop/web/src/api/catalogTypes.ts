/**
 * The JSON contract of the App Catalog (ADR-032): the apps Kura ships as
 * fixed templates, what is installed of each, and the job that installs,
 * updates or removes one (kura-desktop-core's catalog.rs).
 */
import type { Job } from './appTypes'

/** The kinds of app the catalog sorts by, in the order its filter shows them. */
export const CATEGORIES = ['media', 'photos', 'files', 'documents', 'home', 'network', 'tools'] as const
export type Category = (typeof CATEGORIES)[number]

/** One app of the catalog. */
export interface CatalogApp {
  id: string
  name: string
  /** The version this Kura installs. */
  version: string
  /** The port proposed for its page. */
  port: number
  /** Ports it also needs, which cannot be chosen. */
  fixedPorts: number[]
  shared: string[]
  homepage: string
  category: Category
  /** The memory it needs to run well, in MiB; 0 when its facts do not say. */
  memoryMb: number
  /** It is reached over HTTPS only: its own port is kept off the network (ADR-045). */
  httpsOnly?: boolean
  /** The user of the first sign-in Kura makes for it (ADR-043), when it makes one. */
  signIn?: { user: string }
  /** The port chosen, the version installed and whether a first sign-in of Kura's can be shown, or null. */
  /** `tlsPort`: the port Kura's proxy answers for it over HTTPS (ADR-045), when it has one. */
  installed: { port: number; version: string; hasSignIn: boolean; tlsPort?: number } | null
}

/** POST /api/catalog/sign-in (administrators, with their own password): what an app started with. */
export interface AppSignIn {
  user: string
  password: string
}

/** GET /api/catalog (administrators). */
export interface Catalog {
  apps: CatalogApp[]
  /** The last installation, update or removal, if one ran since the server started. */
  job: Job | null
}

/** POST /api/catalog. Only the port can be chosen; the rest is the template's. */
export type AppChange =
  | { what: 'install'; id: string; port: number }
  | { what: 'update'; id: string }
  /** `data` also deletes what the app kept. */
  | { what: 'remove'; id: string; data: boolean }
