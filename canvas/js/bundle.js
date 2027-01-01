import {
  decodeApplicationScreenGraph, decodeRenderedScreenElementBoxes, decodeLayoutAuditReport, decodeScreenGeometryIndex,
} from './protobuf_bundle_decoder.js'

async function request(url, signal) {
  const params = new URL(url, document.baseURI).searchParams
  const versioned = params.has('h') || params.has('v') || params.has('b')
  const response = await fetch(url, { signal, cache: versioned ? 'default' : 'no-cache' })
  if (response.status === 404 || response.headers.get('content-type')?.includes('text/html')) return null
  if (!response.ok) throw Error('Could not load ' + url + ' (' + response.status + ')')
  return response
}

export async function discoverApps() {
  const response = await request('./apps.json')
  const manifest = await response?.json()
  return manifest?.apps?.length || manifest?.live ? manifest : null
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

const SCREEN_DIMENSIONS = ['screenSiteId', 'stateId', 'deviceProfileId', 'appearance', 'dynamicTypeSize', 'scenarioId']
const screenKey = ref => JSON.stringify(SCREEN_DIMENSIONS.map(k => ref?.[k] || ''))
const matchesRecord = (record, ref) => SCREEN_DIMENSIONS.every(k => !record[k] || record[k] === ref[k])

async function readGraphAt(root, signal) {
  const jsonRes = await request(new URL('canvas_graph.json', root), signal)
  if (jsonRes) {
    return {
      graph: await jsonRes.json(),
      layoutFailed: jsonRes.headers.get('X-Stebe-Build-Status') === 'failed-layout',
    }
  }
  const response = await request(new URL('application_screen_graph.pb', root), signal)
  if (!response) return null
  return {
    graph: decodeApplicationScreenGraph(await response.arrayBuffer()),
    layoutFailed: response.headers.get('X-Stebe-Build-Status') === 'failed-layout',
  }
}

function makeAsset(graph, root) {
  return (path, relativeTo = root) => {
    if (!path) return ''
    const url = new URL(path, relativeTo)
    if (!url.href.startsWith(root.href)) throw Error('Asset outside application bundle')
    if (!url.searchParams.has('h') && !url.searchParams.has('v') && !url.searchParams.has('b') && graph.buildId) {
      url.searchParams.set('v', graph.buildId)
    }
    return url.href
  }
}

function camelCaseKey(k) {
  return k.replace(/_([a-z0-9])/g, (_, ch) => ch.toUpperCase())
}

function normalizeJsonKeys(value) {
  if (Array.isArray(value)) return value.map(normalizeJsonKeys)
  if (!value || typeof value !== 'object') return value
  const out = {}
  for (const [k, v] of Object.entries(value)) {
    out[camelCaseKey(k)] = normalizeJsonKeys(v)
  }
  return out
}

async function jsonNormalized(url, signal) {
  const response = await request(url, signal)
  if (!response) return null
  return normalizeJsonKeys(await response.json())
}

async function measurementJson(url, signal) {
  try {
    return await jsonNormalized(url, signal)
  } catch (error) {
    if (signal.aborted) throw error
    console.warn(error)
    return null
  }
}

export async function loadBundle(basePath, preference, signal, params = new URLSearchParams(), live = false, hasRecordings = true) {
  let root = directory(basePath || (live ? './artifacts' : '.'))
  let loaded = await readGraphAt(root, signal)
  if (!loaded?.graph && !basePath && !live) {
    root = directory('./artifacts')
    loaded = await readGraphAt(root, signal)
    live = true
  }
  const graph = loaded?.graph
  const layoutFailed = loaded?.layoutFailed || false
  const observed = hasRecordings ? await jsonNormalized(new URL('review.json', root), signal) : null
  if (observed && (observed.version !== 1 || !Array.isArray(observed.journeys))) {
    throw Error('Unsupported recording format.')
  }
  if (!graph && !observed) throw Error('No compiled screen graph or recordings found.')
  const hasTree = !!graph?.screenSites?.length
  if (!hasTree || ['recordings','coverage'].includes(params.get('view'))) {
    return { graph, observed, hasTree, root, nativeReview: true }
  }
  const asset = makeAsset(graph, root)
  const appearances = new Set(graph.renderedFragments.map(f => f.appearance))
  const appearance = graph.lockedAppearance ||
    (appearances.has(preference) ? preference : appearances.has('light') ? 'light' : [...appearances][0])
  const captures = graph.renderedFragments.filter(f => f.appearance === appearance)
  const rendered = new Set(captures.map(f => f.scenarioId).filter(Boolean))
  const worlds = [...new Set([...graph.availableScenarioIds.filter(id => rendered.has(id)), ...rendered])]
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
      screens.push({
        site, ref, device, state, title: title.filter(Boolean).join(' · '),
        image: asset(ref.referencePngPath), thumbnail: asset(ref.thumbnailPngPath),
      })
    }
  }
  const dimensions = ['screenSiteId', 'stateId', 'deviceProfileId', 'appearance', 'dynamicTypeSize', 'scenarioId']
  const matches = (record, ref) => dimensions.every(k => !record[k] || record[k] === ref[k])
  const geometry = new Map()
  const key = ref => JSON.stringify(dimensions.map(k => ref[k]))
  async function indexedBoxes(ref) {
    const path = ref.geometryIndexPbPath
    if (!path) return
    if (!geometry.has(path)) {
      geometry.set(path, measurement(asset(path), decodeScreenGeometryIndex, signal)
        .then(index => new Map(index?.screens.map(boxes => [key(boxes), boxes]))))
    }
    return (await geometry.get(path)).get(key(ref))
  }
  async function loadScreen(screen, full = false) {
    const { ref, device } = screen
    const boxPath = ref.elementBoxesJsonPath || ref.elementBoxesPbPath
    // The exporter emits sibling filenames inside element_boxes and
    // bundle-relative paths in the graph.
    screen.asset = path => asset(path, path.includes('/') ? root : (boxPath ? asset(boxPath) : root))
    if (ref.elementBoxesJsonPath) {
      const boxes = await measurementJson(asset(ref.elementBoxesJsonPath), signal)
      if (boxes && (ref.screenSiteId ? matches(ref, boxes) : boxes.appearance === ref.appearance)) screen.boxes = boxes
    } else if (ref.elementBoxesPbPath) {
      const boxes = (full ? null : await indexedBoxes(ref)) ??
        await measurement(asset(ref.elementBoxesPbPath), decodeRenderedScreenElementBoxes, signal)
      if (boxes && (ref.screenSiteId ? matches(ref, boxes) : boxes.appearance === ref.appearance)) screen.boxes = boxes
    }
    screen.width = screen.boxes?.logicalWidthPt || device?.logicalWidthPt || screen.width || 402
    screen.height = screen.boxes?.logicalHeightPt || device?.logicalHeightPt || screen.height || 874
    screen.scrolls = screen.boxes?.scrollRegions?.filter(r => r.viewportFramePt && r.maxOffsetYPt > 0 &&
      (r.fullContentPngPath || r.offsetFrames?.some(f => f.framePngPath))) || []
  }
  const queue = screens.values()
  const workers = Array.from({length:4}, async () => {
    for (const screen of queue) await loadScreen(screen)
  })
  const auditPromise = graph.layoutAuditJsonPath
    ? measurementJson(asset(graph.layoutAuditJsonPath), signal)
    : measurement(asset(graph.layoutAuditPbPath || 'layout_audit.pb'), decodeLayoutAuditReport, signal)
  const [audit] = await Promise.all([
    auditPromise,
    ...workers,
  ])
  const outdated = audit?.buildId && graph.buildId && audit.buildId !== graph.buildId
  const measurements = new Map()
  if (audit && !outdated) {
    for (const record of audit.screens) {
      if (record.appearance !== appearance) continue
      measurements.set(JSON.stringify([record.screenSiteId, record.stateId]), record)
      const targets = screens.filter(s => matches(record, s.ref))
      if (targets.length === 1) targets[0].audit = record
    }
  }
  return {
    graph, observed, screens, loadScreen, asset, appearance, live, worlds, world, locked: !!graph.lockedAppearance || appearances.size < 2,
    measurements, layoutFailed, errorCount: outdated ? 0 : audit?.errorCount || 0,
    auditError: outdated ? 'Audit is from a different build.' : !audit ? 'Layout audit unavailable.' : '',
  }
}

// Patch only the screens whose content hash changed, keeping camera and selection state in the app.
export async function patchBundle(model, basePath, changedScreens, signal) {
  if (!model?.graph) return null
  const root = directory(basePath || (model.live ? './artifacts' : '.'))
  const loaded = await readGraphAt(root, signal)
  const graph = loaded?.graph
  if (!graph?.screenSites?.length) return null
  const asset = makeAsset(graph, root)
  const changed = new Set(changedScreens || [])
  const nextFragments = new Map(graph.renderedFragments.map(f => [screenKey(f), f]))
  const oldFragments = new Map((model.graph.renderedFragments || []).map(f => [screenKey(f), f]))
  const sites = new Map(graph.screenSites.map(s => [s.screenSiteId, s]))
  const updated = []
  for (const screen of model.screens) {
    const key = screenKey(screen.ref)
    const nextRef = nextFragments.get(key)
    if (!nextRef) continue
    const oldRef = oldFragments.get(key) || screen.ref
    const imageChanged = (nextRef.contentHash || '') !== (oldRef?.contentHash || '') ||
      nextRef.referencePngPath !== oldRef?.referencePngPath ||
      nextRef.thumbnailPngPath !== oldRef?.thumbnailPngPath
    const boxChanged = nextRef.elementBoxesJsonPath !== oldRef?.elementBoxesJsonPath ||
      nextRef.elementBoxesPbPath !== oldRef?.elementBoxesPbPath
    screen.ref = nextRef
    const site = sites.get(nextRef.screenSiteId)
    if (site) screen.site = site
    screen.image = asset(nextRef.referencePngPath)
    screen.thumbnail = asset(nextRef.thumbnailPngPath)
    const boxPath = nextRef.elementBoxesJsonPath || nextRef.elementBoxesPbPath
    screen.asset = path => asset(path, path.includes('/') ? root : (boxPath ? asset(boxPath) : root))
    if (changed.has(nextRef.screenSiteId) || imageChanged || boxChanged) updated.push(screen)
  }
  for (const screen of updated) {
    const { ref, device } = screen
    if (ref.elementBoxesJsonPath) {
      const boxes = await measurementJson(asset(ref.elementBoxesJsonPath), signal)
      if (boxes && (ref.screenSiteId ? matchesRecord(ref, boxes) : boxes.appearance === ref.appearance)) screen.boxes = boxes
    } else if (ref.elementBoxesPbPath) {
      const boxes = await measurement(asset(ref.elementBoxesPbPath), decodeRenderedScreenElementBoxes, signal)
      if (boxes && (ref.screenSiteId ? matchesRecord(ref, boxes) : boxes.appearance === ref.appearance)) screen.boxes = boxes
    }
    screen.width = screen.boxes?.logicalWidthPt || device?.logicalWidthPt || screen.width || 402
    screen.height = screen.boxes?.logicalHeightPt || device?.logicalHeightPt || screen.height || 874
    screen.scrolls = screen.boxes?.scrollRegions?.filter(r => r.viewportFramePt && r.maxOffsetYPt > 0 &&
      (r.fullContentPngPath || r.offsetFrames?.some(f => f.framePngPath))) || []
  }
  model.graph = graph
  model.layoutFailed = loaded?.layoutFailed || false
  const audit = graph.layoutAuditJsonPath
    ? await measurementJson(asset(graph.layoutAuditJsonPath), signal)
    : await measurement(asset(graph.layoutAuditPbPath || 'layout_audit.pb'), decodeLayoutAuditReport, signal)
  const outdated = audit?.buildId && graph.buildId && audit.buildId !== graph.buildId
  const measurements = new Map()
  for (const screen of model.screens) screen.audit = undefined
  if (audit && !outdated) {
    for (const record of audit.screens) {
      if (record.appearance !== model.appearance) continue
      measurements.set(JSON.stringify([record.screenSiteId, record.stateId]), record)
      const targets = model.screens.filter(s => matchesRecord(record, s.ref))
      if (targets.length === 1) targets[0].audit = record
    }
  }
  model.measurements = measurements
  model.errorCount = outdated ? 0 : audit?.errorCount || 0
  model.auditError = outdated ? 'Audit is from a different build.' : !audit ? 'Layout audit unavailable.' : ''
  return { updated, graph }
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
    return captures.find(c => (c.appearance || 'light').toLowerCase() === appearance && c.renderedPngPath)
  }
  if (fallbackPath && appearance === 'light') return {renderedPngPath:fallbackPath}
}

export function journeys({graph, screens, asset, appearance, loadScreen, measurements}) {
  const mode = (appearance || 'light').toLowerCase()
  return graph.journeys.map(j => {
    const stops = []
    function add(site, state, label, ref, hasDedicatedCapture, summary = '', delayMs = 0) {
      const match = resolveScreen(screens, site, state, j.worldName)
      // A captured state need not have a preview. Borrow only the site's device geometry.
      const screen = match || resolveScreen(screens, site)
      const title = screen?.title || [site, state].filter(Boolean).join(' · ')
      // Fetch each visit's geometry when revealing or inspecting its content.
      // A self-transition can change the row to reveal.
      let frame = screen
      if (!match || (hasDedicatedCapture && (!ref || ref.renderedPngPath !== screen?.ref.referencePngPath))) {
        const audit = measurements?.get(JSON.stringify([ref?.screenSiteId, j.worldName]))
        const width = screen?.width || 402, height = screen?.height || 874
        frame = {
          site: {screenSiteId: ref?.screenSiteId || site}, ref: {...ref, stateId:j.worldName}, audit,
          title: (j.displayTitle || j.journeyId) + ' · ' + (stops.length + 1) + ' · ' + title,
          image: asset(ref?.renderedPngPath), thumbnail: asset(ref?.thumbnailPngPath),
          device: screen?.device, width, height, scrolls: [],
        }
        if (ref?.elementBoxesPbPath) frame.prepare = () => loadScreen(frame)
      }
      const next = j.steps[stops.length]
      const previous = j.steps[stops.length-1]
      // When the next action leaves the tab, keep the result of the last
      // in-place edit in view. This is record context, never a button.
      const subject = previous?.recordId && previous.screenSiteId === site &&
        previous.targetScreenSiteId === site && !next?.controlId ? {recordId:previous.recordId, result:true} : null
      if (next?.controlId && frame.ref.elementBoxesPbPath && !frame.boxes?.elements.length) {
        frame.prepare = () => loadScreen(frame,true)
      }
      stops.push({screen, frame, title, label, summary, delayMs, next, subject, index:stops.length})
    }
    const startHasCapture = Boolean(j.startCaptures?.length || j.startRenderedPngPath)
    const start = pickJourneyCapture(j.startCaptures, j.startRenderedPngPath, mode)
    add(j.startScreenSiteId || j.steps[0]?.screenSiteId, j.steps[0]?.stateId, 'Start', start, startHasCapture)
    for (const [i, step] of j.steps.entries()) {
      const stepHasCapture = Boolean(step.captures?.length || step.renderedPngPath)
      const capture = pickJourneyCapture(step.captures, step.renderedPngPath, mode)
      add(step.targetScreenSiteId, step.targetStateId || j.steps[i + 1]?.stateId,
        step.humanLabel || step.actionName, capture, stepHasCapture, step.stateSummary, step.delayMs)
    }
    return { id: j.journeyId, title: j.displayTitle || j.journeyId, world:j.worldName, isTest:j.isTest, stops }
  })
}
