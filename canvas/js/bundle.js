import {
  decodeApplicationScreenGraph, decodeRenderedScreenElementBoxes, decodeLayoutAuditReport,
} from './protobuf_bundle_decoder.js'

async function request(url, signal) {
  const response = await fetch(url, { signal, cache: 'no-cache' })
  if (response.status === 404 || response.headers.get('content-type')?.includes('text/html')) return null
  if (!response.ok) throw Error('Could not load ' + url + ' (' + response.status + ')')
  return response
}

export async function discoverApps() {
  const response = await request('./apps.json')
  const manifest = await response?.json()
  return manifest?.apps?.length ? manifest : null
}

async function binary(url, decode, signal) {
  const response = await request(url, signal)
  return response && decode(await response.arrayBuffer())
}

// Missing or corrupt optional measurements must leave the tree inspectable.
async function measurement(url, decode, signal) {
  try {
    return await binary(url, decode, signal)
  } catch (error) {
    if (signal.aborted) throw error
    console.warn(error)
    return null
  }
}

function directory(path) {
  const url = new URL(path.endsWith('/') ? path : path + '/', document.baseURI)
  if (url.origin !== location.origin) throw Error('Expected a local application bundle')
  return url
}

export async function loadBundle(basePath, preference, signal, params = new URLSearchParams()) {
  let root = directory(basePath || '.')
  const readGraph = () => binary(new URL('application_screen_graph.pb', root), decodeApplicationScreenGraph, signal)
  let graph = await readGraph()
  let live = false
  if (!graph && !basePath) {
    root = directory('./artifacts')
    graph = await readGraph()
    live = true
  }
  if (!graph?.screenSites.length) throw Error('No compiled screen graph found.')
  const asset = (path, relativeTo = root) => {
    if (!path) return ''
    const url = new URL(path, relativeTo)
    if (!url.href.startsWith(root.href)) throw Error('Asset outside application bundle')
    if (graph.buildId) url.searchParams.set('b', graph.buildId)
    return url.href
  }
  const appearances = new Set(graph.renderedFragments.map(f => f.appearance))
  const appearance = graph.lockedAppearance ||
    (appearances.has(preference) ? preference : appearances.has('light') ? 'light' : [...appearances][0])
  const captures = graph.renderedFragments.filter(f => f.appearance === appearance)
  const worlds = [...new Set(captures.map(f => f.scenarioId).filter(Boolean))]
  const requested = graph.journeys.find(j => j.journeyId === params.get('journey'))?.worldName ||
    params.get('sample') || params.get('state')
  const world = worlds.includes(requested) ? requested : worlds[0]
  const refs = captures.filter(f => !f.scenarioId || f.scenarioId === world)
  const screens = []
  for (const site of graph.screenSites) {
    const variants = refs.filter(f => f.screenSiteId === site.screenSiteId)
    // Keep an explicit gap in the tree if a declared screen has no capture.
    if (!variants.length) variants.push({ screenSiteId: site.screenSiteId, appearance })
    for (const ref of variants) {
      const device = graph.deviceProfiles.find(d => d.profileId === ref.deviceProfileId)
      const state = site.stackedStates.find(s => s.stateId === ref.stateId)
      const tab = graph.regions.find(r => r.regionKind === 'main_tab' && r.rootScreenSiteIds.includes(site.screenSiteId))
      const title = [tab?.displayTitle || site.displayTitle || site.screenSiteId]
      if (variants.length > 1) {
        if (variants.some(v => v.stateId !== ref.stateId)) title.push(state?.displayTitle || ref.stateId)
        if (variants.some(v => v.deviceProfileId !== ref.deviceProfileId)) title.push(device?.displayName || ref.deviceProfileId)
        if (variants.some(v => v.dynamicTypeSize !== ref.dynamicTypeSize)) title.push(ref.dynamicTypeSize)
      }
      // The exporter emits sibling filenames inside element_boxes.pb and
      // bundle-relative paths in the graph.
      const captureAsset = path => asset(path, path.includes('/') ? root : asset(ref.elementBoxesPbPath))
      screens.push({
        site, ref, device, state, title: title.filter(Boolean).join(' · '), asset:captureAsset,
        image: asset(ref.referencePngPath),
      })
    }
  }
  const dimensions = ['screenSiteId', 'stateId', 'deviceProfileId', 'appearance', 'dynamicTypeSize', 'scenarioId']
  const matches = (record, ref) => dimensions.every(k => !record[k] || record[k] === ref[k])
  async function loadScreen(screen) {
    const { ref, device } = screen
    if (ref.elementBoxesPbPath) {
      const boxes = await measurement(asset(ref.elementBoxesPbPath), decodeRenderedScreenElementBoxes, signal)
      if (boxes && (ref.screenSiteId ? matches(boxes, ref) : boxes.appearance === ref.appearance)) screen.boxes = boxes
    }
    screen.width = screen.boxes?.logicalWidthPt || device?.logicalWidthPt || 402
    screen.height = screen.boxes?.logicalHeightPt || device?.logicalHeightPt || 874
    screen.scrolls = screen.boxes?.scrollRegions.filter(r => r.viewportFramePt && r.maxOffsetYPt > 0 &&
      (r.fullContentPngPath || r.offsetFrames.some(f => f.framePngPath))) || []
  }
  // Journey captures have their own scroll heights and fixed bars. A step
  // that added or removed rows must never borrow the initial geometry.
  const steps = new Map()
  for (const j of graph.journeys) {
    if (world && j.worldName && j.worldName !== world) continue
    for (const ref of [j.startCaptures, ...j.steps.map(s => s.captures)].flat()) {
      if (ref?.appearance !== appearance || !ref.elementBoxesPbPath) continue
      steps.set(ref.renderedPngPath, { ref, asset: path => asset(path, asset(ref.elementBoxesPbPath)) })
    }
  }
  const queue = [...screens, ...steps.values()].values()
  const workers = Array.from({length:4}, async () => {
    for (const screen of queue) await loadScreen(screen)
  })
  const [audit] = await Promise.all([
    measurement(asset(graph.layoutAuditPbPath || 'layout_audit.pb'), decodeLayoutAuditReport, signal),
    ...workers,
  ])
  const outdated = audit?.buildId && graph.buildId && audit.buildId !== graph.buildId
  if (audit && !outdated) {
    for (const record of audit.screens) {
      if (record.appearance !== appearance) continue
      const targets = screens.filter(s => matches(record, s.ref))
      if (targets.length === 1) targets[0].audit = record
    }
  }
  return {
    graph, screens, steps, asset, appearance, live, worlds, world, locked: !!graph.lockedAppearance || appearances.size < 2,
    auditError: outdated ? 'Audit is from a different build.' : !audit ? 'Layout audit unavailable.' : '',
  }
}

// A journey is an ordered list of transitions, including returns and self-loops.
// Resolve full site and state IDs. Never substitute a different state for a missing one.
export function resolveScreen(screens, siteId, stateId, world) {
  let options = screens.filter(s => s.site.screenSiteId === siteId && (!stateId || s.ref.stateId === stateId))
  const candidates = options.filter(s => world && s.ref.scenarioId === world)
  if (candidates.length || (world && !stateId && options.some(s => s.ref.scenarioId))) options = candidates
  return options.find(s => s.state?.isDefaultState) || options[0]
}

function pickJourneyCapture(captures, fallbackPath, appearance) {
  if (captures?.length) {
    const exact = captures.find(c => (c.appearance || 'light').toLowerCase() === appearance && c.renderedPngPath)
    return exact ? exact.renderedPngPath : ''
  }
  return appearance === 'light' ? (fallbackPath || '') : ''
}

export function journeys({graph, screens, steps, asset, appearance}) {
  const mode = (appearance || 'light').toLowerCase()
  return graph.journeys.map(j => {
    const stops = []
    function add(site, state, label, path, hasDedicatedCapture, summary = '') {
      const match = resolveScreen(screens, site, state, j.worldName)
      // A captured state need not have a preview. Borrow only the site's device geometry.
      const screen = match || (path ? resolveScreen(screens, site) : undefined)
      const title = match?.title || screen?.site.displayTitle || [site, state].filter(Boolean).join(' · ')
      const frame = path ? {
        image: asset(path), device: screen?.device, width: screen?.width || 402, height: screen?.height || 874,
        ...steps?.get(path),
      } : hasDedicatedCapture ? {
        image: '', device: screen?.device, width: screen?.width || 402, height: screen?.height || 874,
      } : screen
      stops.push({screen, frame, title, label, summary})
    }
    const startHasCapture = Boolean(j.startCaptures?.length || j.startRenderedPngPath)
    const startPath = pickJourneyCapture(j.startCaptures, j.startRenderedPngPath, mode)
    add(j.startScreenSiteId || j.steps[0]?.screenSiteId, j.steps[0]?.stateId, 'Start', startPath, startHasCapture)
    for (const [i, step] of j.steps.entries()) {
      const stepHasCapture = Boolean(step.captures?.length || step.renderedPngPath)
      const stepPath = pickJourneyCapture(step.captures, step.renderedPngPath, mode)
      add(step.targetScreenSiteId, step.targetStateId || j.steps[i + 1]?.stateId,
        step.humanLabel || step.actionName, stepPath, stepHasCapture, step.stateSummary)
    }
    return { id: j.journeyId, title: j.displayTitle || j.journeyId, world:j.worldName, stops }
  })
}
