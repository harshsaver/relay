import { readFileSync } from 'node:fs'
import { fileURLToPath } from 'node:url'
import { sha256 } from './util.ts'

export type Outcome = 'pass' | 'unknown_field' | 'missing_field' | 'payload_mismatch' | 'error'

export type Scope = { write: string[]; allowProduction: boolean; maxSeconds: number }

export type Fixture = {
  ticket: string
  sdk: string
  path: string
  line: number
  source: string
  scope: Scope
  cases: { input: Record<string, unknown>; expected: Outcome }[]
}

export type PlanStep = {
  key: 'fix' | 'review' | 'approve'
  text: string
  labels: Record<string, string>
  needs?: { key: string }[]
  for: string
}

const repoFile = (path: string) => fileURLToPath(new URL(`../../${path}`, import.meta.url))

/** The synthetic T-17 fixture. Until recipient-key enrollment and portable envelopes exist, it's the only artifact the API takes. */
export const T17: Fixture = JSON.parse(readFileSync(repoFile('examples/t17.json'), 'utf8'))

/** The fix → review → approve plan, as the repository documents it. */
export const PLAN: PlanStep[] = JSON.parse(readFileSync(repoFile('examples/board-plan.json'), 'utf8'))

/** The text the review must capture. */
export const EXPECTED_TEXT = 'Hello'

/** The pinned source revision: the digest of the example as the sender ran it. */
export const revisionOf = (source: string) => sha256(source)

/**
 * The digest of a candidate: the source revision it was made from and the file it ends with.
 * The reviewer recomputes it from the pinned source and the diff, so a candidate that changed
 * after the fix step gets a different digest.
 */
export const candidateDigest = (sourceRevision: string, path: string, content: string) =>
  sha256(`relay-candidate-v1\0${sourceRevision}\0${path}\0${content}`)
