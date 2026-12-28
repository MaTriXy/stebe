import { count, escape, mobile } from './ui.js'

// The result of an action is the last capture before the next input.
// Keep source indices so opening a timed transition never renumbers deep links.
export function visits({journey, timing}) {
  if (timing) return journey.stops
  const actions = []
  for (const stop of journey.stops) {
    if (!stop.delayMs) actions.push(stop)
    else {
      const previous = actions.pop()
      actions.push({...stop, label:previous.label, elapsed:stop.delayMs + (previous.elapsed || 0)})
    }
  }
  return actions
}

export function journeyMenu(model, current) {
  if (!model.journeys.length) return ''
  const paths = [], tests = []
  model.journeys.forEach((j,i) => {
    const rows = j.isTest ? tests : paths
    rows.push(`<button class="journeyChoice" data-journey="${i}" aria-pressed="${current===j}">
      <span>${escape(j.title)}</span><small>${count(visits({journey:j}).length,'step')}</small></button>`)
  })
  const main = paths.length ? '<div class="outlineTitle">Journeys</div>'+paths.join('') : ''
  const checks = tests.length ? `<details class="testCases"${current?.isTest || !paths.length ? ' open' : ''}>
    <summary>Test cases (${tests.length})</summary>${tests.join('')}</details>` : ''
  return '<div class="journeyList">'+main+checks+'</div>'
}

export function stepList({journey, step, timing}) {
  if (!journey) return ''
  return `<div class="stepList"><div class="outlineTitle">${escape(journey.title)}</div>` +
    visits({journey,timing}).map((s,i) => `<button data-visit="${s.index}" class="stepRow" aria-current="${s.index===step?'step':'false'}">
      <b>${i+1}</b><span>${escape(s.label)}<small>${escape(s.title)}${s.elapsed?' · '+s.elapsed+' ms':''}</small></span></button>`).join('') + '</div>'
}

// A visit has its own capture, even when it returns to the same site.
// Lay the path above the tree so both stay accessible at any zoom.
export function layVisits({nodes, routes}, state) {
  const stops = visits(state)
  const dx = Math.max(...stops.map(s => s.frame.width)) + 230
  const dy = Math.max(...stops.map(s => s.frame.height)) + (mobile()?610:440)
  const columns = Math.min(stops.length, Math.max(2, Math.ceil(Math.sqrt(stops.length * (mobile() ? .85 : 2.3)))))
  if (state.path) return stops.map((s,i) => ({...s,i}))
  const start = nodes.find(n => n.screen === stops[0].screen) || nodes[0]
  const x = start.x + start.w/2 - dx*(columns-1)/2
  const y = -dy*Math.ceil(stops.length/columns) - 900
  const path = []
  for (const [i,stop] of stops.entries()) {
    const row = Math.floor(i/columns), col = i%columns
    const cx = x + (row%2 ? columns-1-col : col)*dx
    const w = stop.frame.width+20, h = stop.frame.height+20
    const node = {...stop, i, size:1, x:cx - w/2, y:y + row*dy, w, h}
    const prev = path.at(-1)
    if (prev) {
      const right = prev.x < node.x
      const cy = prev.y + prev.h/2
      routes.push({a:prev.screen, b:node.screen, visit:i, points:!col ?
        [[cx,prev.y+prev.h+20],[cx,node.y-315]] : right ?
        [[prev.x+prev.w+24,cy],[node.x-34,cy]] : [[prev.x-24,cy],[node.x+w+34,cy]]})
    }
    path.push(node)
  }
  nodes.push(...path)
  return path
}
