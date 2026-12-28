import { resolveScreen } from './bundle.js'

const transition = kind => 'NAVIGATION_TRANSITION_KIND_' + kind
const sideRoute = edge => edge.isCycleBackEdge || edge.transitionKind === transition('DISMISS') ||
  edge.transitionKind === transition('TAB_SWITCH')

// Captures describe what's visible in a sample. The graph describes the app,
// including destinations without captures and controls absent in this sample.
export function storyboard({ graph, screens, world }) {
  const regions = graph.regions.flatMap(r => r.rootScreenSiteIds)
  const entry = resolveScreen(screens, graph.entryScreenSiteId) ||
    resolveScreen(screens, regions[0]) || screens[0]
  const roots = [...new Set([entry, ...regions.map(id => resolveScreen(screens, id)).filter(Boolean)])]
  const definitions = new Map()
  for (const [index, screen] of screens.entries()) {
    const name = screen.site.swiftTypeName || screen.site.screenSiteId
    if (!definitions.has(name)) definitions.set(name, [])
    const uses = definitions.get(name)
    uses.push(screen)
    Object.assign(screen, {index, uses, incoming: [], outgoing: [], children: []})
    if (!screen.image) {
      // Offer the captured sample explicitly. Never show another sample's
      // picture or controls as if this visit had a measurement.
      screen.samples = entry.site.stackedStates.filter(state => state.scenarioId !== world &&
        graph.renderedFragments.some(f => f.screenSiteId === screen.site.screenSiteId &&
          f.scenarioId === state.scenarioId && f.appearance === screen.ref.appearance && f.referencePngPath))
    }
  }
  function endpoint(id, stateId) {
    return resolveScreen(screens, id, stateId, world) || screens.find(s => s.site.screenSiteId === id && !s.image)
  }
  for (const edge of graph.transitionEdges) {
    if (world && edge.scenarioId && edge.scenarioId !== world) continue
    const source = endpoint(edge.sourceScreenSiteId, edge.sourceStateId)
    const target = endpoint(edge.targetScreenSiteId, edge.targetStateId)
    if (!source || !target || source === target) continue
    const link = {source, target, edge}
    target.incoming.push(link)
    source.outgoing.push(link)
  }

  // Draw one parent per site. Keep secondary callers and return edges for
  // navigation without running wires across unrelated branches.
  const queue = [...roots]
  const seen = new Set(queue)
  const previews = []
  for (let i = 0; i < screens.length; i++) {
    if (!queue[i]) {
      const detached = screens.find(s => !seen.has(s))
      previews.push(detached)
      queue.push(detached)
      seen.add(detached)
    }
    const parent = queue[i]
    parent.root = parent.parent?.root || parent
    parent.outgoing.sort((a,b) => Number(a.edge.unavailableInSample) - Number(b.edge.unavailableInSample))
    for (const {target, edge} of parent.outgoing) {
      if (seen.has(target) || sideRoute(edge)) continue
      seen.add(target)
      queue.push(target)
      parent.children.push(target)
      target.parent = parent
      target.link = edge
    }
    const kind = parent.link?.transitionKind
    const pkind = parent.site.presentationKind
    parent.role = !parent.parent ? 'root' :
      pkind === 'transient_state' || pkind === 'mode_state' ? 'state' :
      [transition('SHEET'), transition('POPOVER')].includes(kind) ? 'modal' :
      [transition('WITHIN_SCREEN_STATE_CHANGE'), transition('REPLACE')].includes(kind) ? 'state' : 'destination'
  }
  for (const s of queue.reverse()) {
    s.states = s.children.filter(c => c.role === 'state').flatMap(c => [c,...c.states])
    s.path = s.parent ? s.root.title + ' › ' + s.title : s.title
    s.unvisited = s.site.unverifiedSites.find(u => u.unverifiedKind === 'missing_preview' && u.stateId === world)
  }
  const order = [...roots,...previews].flatMap(branch)
  // Deduplicate shared modal sheets across tabs and callers by declared sheet type.
  // Keep every caller selectable via the sheet's caller picker or "Show each use".
  const shared = []
  const leafSheet = s => s.image && !s.children.length && s.role === 'modal' && s.site.presentationKind === 'modal_sheet'
  for (const screen of order) {
    if (!leafSheet(screen) || screen.group) continue
    const uses = screen.uses.filter(s => leafSheet(s))
    if (uses.length < 2 || new Set(uses.map(s => s.parent)).size < 2) continue
    for (const s of uses) s.group = uses
    shared.push(screen)
  }
  return {entry, roots, previews, order, shared}
}

export function branch(root) {
  return [root, ...root.children.flatMap(branch)]
}

export function bounds(screens) {
  return {
    left: Math.min(...screens.map(s => s.x)), right: Math.max(...screens.map(s => s.x + s.w)),
    top: Math.min(...screens.map(s => s.y)), bottom: Math.max(...screens.map(s => s.y + s.h)),
  }
}

// Tabs share a baseline. Each branch owns its whole horizontal interval.
// A fork with many leaves can run down a central spine between pairs
// instead of multiplying the width of every tab by its total leaf count.
export function layout(tree, state, spacing, columns, portrait) {
  const roots = [...tree.roots, ...tree.previews]
  const groupSheets = !state.branch && !state.component && !state.journey && !state.allUses
  const nodes = [], routes = []
  const pitch = Math.max(spacing, ...tree.order.map(s => s.width + 280))
  const gap = 418
  const width = row => row.reduce((sum,c) => sum+c.slot,0)
  function measure(screen) {
    const size = screen.parent ? 1 : roots.length === 1 ? 1.72 : 2.45
    const w = (screen.width+20)*size, h = (!screen.image && screen.parent ? 290 : screen.height+20)*size
    const folded = groupSheets && screen.children.length > 1 && screen.children.every(c =>
      c.unvisited && !c.image && !c.children.length && c !== state.focus)
    const children = folded ? [] : screen.children.filter(c => !(groupSheets && c.group) &&
      (c.role !== 'state' || state.expanded.has(screen)))
    const subtrees = children.map(measure)
    const leaves = subtrees.filter(c => !c.rows.length)
    const forks = subtrees.filter(c => c.rows.length)
    const rows = []
    while (leaves.length + forks.length > columns && leaves.length >= 2) {
      // Keep the centre line free until the final row.
      rows.push(leaves.splice(0,Math.min(columns,leaves.length - leaves.length%2)))
    }
    if (leaves.length + forks.length) rows.push([...leaves,...forks])
    // When just one sibling continues, its children have the whole row below.
    const continuation = forks.length === 1 && forks[0].span > pitch ? forks[0] : null
    if (continuation) continuation.slot = pitch
    const span = Math.max(w+200, pitch, continuation?.span || 0, ...rows.map(width))
    return {screen, size, w, h, slot:span, span, rows, continuation, folded, title:screen.title, frame:screen}
  }
  function place(node, cx, y, spine = cx) {
    node.x = cx - node.w/2
    node.y = y
    nodes.push(node)
    let top = y + node.h
    for (const row of node.rows) {
      let x = spine - width(row)/2
      const fork = top + gap*.29
      for (const child of row) {
        const to = x + child.slot/2
        place(child, to, top + gap, node.continuation === child ? spine : to)
        const edge = child.screen.link
        routes.push({a:node.screen, b:child.screen, edge, points:[
          [cx,y+node.h+14], [cx,y+node.h+gap*.29], [spine,y+node.h+gap*.29], [spine,fork], [to,fork], [to,child.y-192],
        ]})
        x += child.slot
      }
      top += gap + Math.max(...row.map(c => c.h))
    }
  }
  let x = 0
  for (const root of roots) {
    const node = measure(root)
    place(node, x + node.span/2, 0)
    x += node.span + 130
  }
  if (groupSheets) {
    const app = bounds(nodes)
    const perRow = Math.max(1,Math.floor((app.right-app.left)/(pitch*2)))
    for (const [i,screen] of tree.shared.entries()) {
      // The selected caller owns the capture and its measurements. Redline
      // must never draw one caller's findings over another caller's image.
      const node = measure(screen.group.includes(state.focus) ? state.focus : screen)
      node.common = true
      if (portrait) {
        const row = Math.floor(i/perRow)
        const length = Math.min(tree.shared.length - row*perRow,perRow)
        const mid = (app.left+app.right)/2
        place(node,mid+(i%perRow-(length-1)/2)*pitch*2, app.bottom+1450+row*(node.h+1160))
      } else place(node, x + pitch*.5, i * (node.h+gap))
    }
  }
  return {nodes, routes}
}

export function routePath(points) {
  const pts = points.filter(([x,y],i) => !i || x !== points[i-1][0] || y !== points[i-1][1])
  let d = 'M' + pts[0].join(' ')
  for (let i = 1; i < pts.length - 1; i++) {
    const [x,y] = pts[i]
    const near = ([a,b]) => [x + Math.sign(a-x)*Math.min(38,Math.abs(a-x)/2),
      y + Math.sign(b-y)*Math.min(38,Math.abs(b-y)/2)].join(' ')
    d += ' L' + near(pts[i-1]) + ' Q' + x + ' ' + y + ' ' + near(pts[i+1])
  }
  return d + ' L' + pts.at(-1).join(' ')
}
