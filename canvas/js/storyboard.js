import { resolveScreen } from './bundle.js'

const transition = kind => 'NAVIGATION_TRANSITION_KIND_' + kind

// A spanning forest keeps the overview legible. Retain all incoming/outgoing
// edges for inspection, even when a destination has several callers.
export function storyboard({ graph, screens, world }) {
  const regions = graph.regions.flatMap(r => r.rootScreenSiteIds)
  const entry = resolveScreen(screens, graph.entryScreenSiteId) ||
    resolveScreen(screens, regions[0]) ||
    screens.find(s => ['root_tab', 'root_screen'].includes(s.site.presentationKind)) || screens[0]
  for (const [index, screen] of screens.entries()) {
    Object.assign(screen, {index, incoming: [], outgoing: [], children: []})
  }
  for (const edge of graph.transitionEdges) {
    if (edge.unavailableInSample || (world && edge.scenarioId && edge.scenarioId !== world)) continue
    const source = resolveScreen(screens, edge.sourceScreenSiteId, edge.sourceStateId, edge.scenarioId)
    const target = resolveScreen(screens, edge.targetScreenSiteId, edge.targetStateId, edge.scenarioId)
    if (!source || !target || source === target) continue
    const link = {source, target, edge}
    target.incoming.push(link)
    source.outgoing.push(link)
  }
  const roots = new Set([entry, ...regions.map(id => resolveScreen(screens, id)).filter(Boolean)])
  const previews = []
  const visited = new Set(roots)
  const queue = [...roots]
  for (let i = 0; i < screens.length; i++) {
    if (!queue[i]) {
      const detached = screens.find(s => !visited.has(s))
      // These previews have no parent heading to disambiguate e.g. two
      // recipe sheets belonging to different tabs.
      const tab = graph.regions.find(r => r.regionKind === 'main_tab' && r.regionId === detached.site.regionId)
      if (tab?.displayTitle) detached.previewTitle = tab.displayTitle + ' · ' + detached.title
      previews.push(detached)
      queue.push(detached)
      visited.add(detached)
    }
    const parent = queue[i]
    for (const {target, edge} of parent.outgoing) {
      // Resuming another tab never makes its parked screen a child of this one.
      if (visited.has(target) || edge.isCycleBackEdge || edge.transitionKind === transition('DISMISS') ||
        edge.transitionKind === transition('TAB_SWITCH')) continue
      visited.add(target)
      queue.push(target)
      parent.children.push(target)
      target.link = edge
    }
  }
  // Give shared leaf sheets a real caller below the entry whenever possible.
  // Balance them across sibling branches, without adding synthetic edges.
  for (const sheet of [...entry.children]) {
    if (sheet.children.length || ![transition('SHEET'), transition('POPOVER')].includes(sheet.link.transitionKind)) continue
    const callers = sheet.incoming.filter(({source,edge}) => entry.children.includes(source) &&
      source.link.transitionKind === transition('PUSH') && !edge.isCycleBackEdge &&
      edge.transitionKind === sheet.link.transitionKind)
    if (!callers.length) continue
    const {source,edge} = callers.sort((a,b) => a.source.children.length - b.source.children.length)[0]
    entry.children.splice(entry.children.indexOf(sheet),1)
    source.children.push(sheet)
    sheet.link = edge
  }
  for (const s of queue) {
    const kind = s.link?.transitionKind
    if (s === entry) s.role = 'entry'
    else if (['modal_sheet', 'modal_surface'].includes(s.site.presentationKind) ||
      [transition('SHEET'), transition('POPOVER')].includes(kind)) s.role = 'modal'
    else if ([transition('WITHIN_SCREEN_STATE_CHANGE'), transition('REPLACE')].includes(kind) ||
      s.site.presentationKind === 'root_screen' && s.link) s.role = 'state'
    else s.role = 'destination'
    s.size = s === entry ? 1.14 : .82
    s.w = (s.width + 20) * s.size
    s.h = (s.height + 20) * s.size
  }
  const outline = []
  function list(s, level) {
    outline.push({screen:s, level})
    const groups = [
      ['destination', 'Navigation'], ['modal', 'Sheets & alerts'], ['state', 'States'],
    ]
    for (const [role, label] of groups) {
      const children = s.children.filter(c => c.role === role)
      if (!children.length) continue
      if (level === 0) outline.push({label})
      for (const c of children) list(c, level + 1)
    }
  }
  for (const root of roots) list(root,0)
  if (previews.length) outline.push({label:'Other previews'})
  for (const root of previews) list(root,0)
  // A detached preview should never turn a single flow into a tab gallery.
  const home = roots.size === 1 && (entry.children.length || !previews.length) ? branch(entry) : null
  return {entry, roots:[...roots], previews, home, outline, ...layout([...roots, ...previews], screens)}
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

// On a portrait display a wide fork has room for its siblings down the
// page. Give each generation a column, preserving the same parents and order.
export function branchColumns(screens, width, height) {
  const rows = new Map(), routes = []
  const leaves = screens.filter(s => !s.children.length).length
  const row = Math.max(1280, ...screens.map(s => s.h + 270))
  const pitch = Math.max(1300, row*leaves*width/(Math.max(1,height)*screens[0].depth))
  let next = 0
  function place(s, x) {
    const children = s.children.map(c => place(c, x + pitch))
    const cy = children.length ? (children[0].cy + children.at(-1).cy)/2 : next++ * row
    const node = {...s, x:x-s.w/2, y:cy-s.h/2, cy}
    rows.set(s,node)
    for (const [index, child] of children.entries()) {
      const start = x+s.w/2+40, fork = x+pitch/2, end = child.x-88
      routes.push({
        // Keep the original screen identities for route filtering and hover.
        a:s, b:s.children[index], text:child.link.humanLabel || child.link.actionName,
        direction:'right', span:end-fork, tag:[(fork+end)/2,child.cy-70],
        points:[[start,cy],[fork,cy],[fork,child.cy],[end,child.cy]],
      })
    }
    return node
  }
  place(screens[0],0)
  return {screens:screens.map(s => rows.get(s)), routes, pitch}
}

function layout(roots, screens) {
  const routes = []
  const pitch = Math.max(804, ...screens.map(s => s.w + 310))
  const row = Math.max(1390, ...screens.map(s => s.h + 500))
  function place(s, cx, cy) {
    Object.assign(s, {cx, cy, x:cx - s.w / 2, y:cy - s.h / 2})
  }
  function connect(a, b) {
    const horizontal = a.cy === b.cy
    const right = a.cx < b.cx
    const start = right ? a.x + a.w + 40 : a.x - 40
    const end = right ? b.x - 62 : b.x + b.w + 62
    const fork = b.cy - row / 2 + 5
    const stop = b.y - 218
    routes.push({
      a, b, text:b.link.humanLabel || b.link.actionName,
      span:horizontal ? Math.abs(end-start)-16 : pitch-26,
      direction:horizontal ? right ? 'right' : 'left' : 'down',
      tag:horizontal ? [(start + end) / 2, a.cy - 87] : [b.cx, (fork + stop) / 2],
      points:horizontal ? [[start,a.cy],[end,b.cy]] :
        [[a.cx,a.y + a.h + 30],[a.cx,fork],[b.cx,fork],[b.cx,stop]],
    })
  }
  // Allocate each subtree its own horizontal interval before drawing a fork.
  const span = children => children.reduce((sum, c) => sum + c.span, 0)
  function measure(s) {
    s.children.forEach(measure)
    s.depth = 1 + Math.max(0, ...s.children.map(c => c.depth))
    s.span = Math.max(pitch, span(s.children))
  }
  function branch(owner, children, level = 1) {
    let x = owner.cx - span(children) / 2
    for (const c of children) {
      place(c, x + c.span / 2, owner.cy + level*row)
      connect(owner, c)
      branch(c, c.children)
      x += c.span
    }
  }
  let y = 0
  for (const root of roots) {
    measure(root)
    const bank = root.children.filter(c => c.role === 'destination')
    if (bank.length >= 3) {
      place(root, 0, y)
      // Keep short state chains and local sheets beside the hub. Shared
      // destinations and branching subtrees retain their own space below.
      const below = [...bank]
      const sides = new Set()
      for (const c of root.children.filter(c => !bank.includes(c))) {
        const sign = c.role === 'state' ? 1 : -1
        if (sides.has(sign) || c.span > pitch) {
          below.push(c)
          continue
        }
        sides.add(sign)
        let parent = root
        for (let n = c; n; n = n.children[0]) {
          place(n, parent.cx + sign * 1180, y)
          connect(parent, n)
          parent = n
        }
      }
      branch(root, below)
    } else {
      let x = 0, previous
      for (let s = root; s;) {
        const forward = s.children.filter(c => c.role !== 'state')
        const next = forward.sort((a,b) => b.depth - a.depth)[0]
        const secondary = s.children.filter(c => c !== next)
        // Two branches leave an unobstructed central channel for a second
        // bank of alerts. Reserve both rows before placing the next column.
        const alerts = secondary.filter(c => c.link.transitionKind === transition('POPOVER'))
        const pair = secondary.filter(c => !alerts.includes(c))
        const split = alerts.length >= 2 && pair.length === 2 && pair.every(c => !c.children.length)
        const width = Math.max(1260, split ? Math.max(span(pair),span(alerts)) : span(secondary))
        place(s, x + width / 2, y)
        if (s !== root) connect(previous, s)
        if (split) {
          branch(s, pair)
          branch(s, alerts, 2)
        } else branch(s, secondary)
        x += width
        previous = s
        s = next
      }
    }
    y = Math.max(...screens.filter(s => s.cy !== undefined).map(s => s.cy)) + row + 180
  }
  return {routes, extent:bounds(screens)}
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
