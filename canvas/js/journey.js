import { $, count, escape, mobile } from './ui.js'

// The result of an action is the last capture before the next input.
// Each visible step retains its capture index across timing changes.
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

export function journeyPosition(state) {
  const steps = visits(state)
  return {steps, index:steps.findIndex(s => s.index === state.step)}
}

export function journeyMenu(model, {journey:current, timing}) {
  if (!model.journeys.length) return ''
  const paths = [], tests = []
  model.journeys.forEach((j,i) => {
    const rows = j.isTest ? tests : paths
    rows.push(`<button class="journeyChoice" data-journey="${i}" aria-pressed="${current===j}">
      <span>${escape(j.title)}</span><small>${count(visits({journey:j,timing:current===j && timing}).length,'step')}</small></button>`)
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
  if (state.path) return stops.map((s,i) => ({...s,i}))
  const dx = Math.max(...stops.map(s => s.frame.width)) + 230
  const dy = Math.max(...stops.map(s => s.frame.height)) + (mobile()?610:440)
  const stage = $('#stage')
  const aspect = stage.clientWidth / stage.clientHeight
  const rows = Math.max(1, Math.round(Math.sqrt(stops.length * dx / (dy * aspect))))
  const columns = Math.max(1, Math.ceil(stops.length / rows))
  const start = nodes.find(n => n.screen === stops[0].screen) || nodes[0]
  const x = start.x + start.w/2 - dx*(columns-1)/2
  const y = -dy*Math.ceil(stops.length/columns) - 900
  const path = []
  for (const [i,stop] of stops.entries()) {
    const row = Math.floor(i/columns), col = i%columns
    const cx = x + col*dx
    const w = stop.frame.width+20, h = stop.frame.height+20
    const node = {...stop, i, size:1, x:cx - w/2, y:y + row*dy, w, h}
    const prev = path.at(-1)
    if (prev) {
      const cy = prev.y + prev.h/2
      const end = prev.x + prev.w/2, turn = prev.y + prev.h + 70
      routes.push({a:prev.screen, b:node.screen, visit:i, points:col ?
        [[prev.x+prev.w+24,cy],[node.x-34,cy]] :
        [[end,prev.y+prev.h+20],[end,turn],[cx,turn],[cx,node.y-290]]})
    }
    path.push(node)
  }
  nodes.push(...path)
  return path
}
