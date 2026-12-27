import { $, button, count, escape, mobile } from './ui.js'
import { device } from './device.js'

export function journeyMenu(model, current) {
  if (!model.journeys.length) return ''
  const paths = [], tests = []
  model.journeys.forEach((j,i) => {
    const rows = j.isTest ? tests : paths
    rows.push(`<button class="journeyChoice" data-journey="${i}" aria-pressed="${current===j}">
      <span>${escape(j.title)}</span><small>${count(j.stops.length,'step')}</small></button>`)
  })
  const main = paths.length ? '<div class="outlineTitle">Journeys</div>'+paths.join('') : ''
  const checks = tests.length ? `<details class="testCases"${current?.isTest || !paths.length ? ' open' : ''}>
    <summary>Test cases (${tests.length})</summary>${tests.join('')}</details>` : ''
  return '<div class="journeyList">'+main+checks+'</div>'
}

function stepTitle({title, summary}) {
  return escape(title) + (summary ? `<span class="stateSummary">${escape(summary)}</span>` : '')
}

export function stepList(journey) {
  if (!journey) return ''
  return '<div class="stepList">' + journey.stops.map((s,i) =>
    `<button data-visit="${i}" class="stepRow"><b>${i+1}</b><span>${stepTitle(s)}</span>
      <small>${escape(s.label)}</small></button>`).join('') + '</div>'
}

function markStep(index) {
  document.querySelectorAll('.waypoint').forEach((point,i) =>
    point.setAttribute('aria-current', i === index ? 'step' : 'false'))
}

export function revealStep(index, animate = false) {
  markStep(index)
  const behavior = animate && !matchMedia('(prefers-reduced-motion: reduce)').matches ? 'smooth' : 'instant'
  $(`.frameStep[data-visit="${index}"]`)?.scrollIntoView({block:'nearest', inline:'start', behavior})
  $(`.waypoint[data-visit="${index}"]`).scrollIntoView({block:'nearest', inline:'nearest', behavior})
}

function caption(stop,i) {
  return `<div class="stepTitle"><small>${escape(stop.label)}</small>${i+1} · ${stepTitle(stop)}</div>`
}

function frames(stops) {
  const stage = $('#stage')
  const narrow = mobile()
  const padding = narrow ? 18 : 32
  const gap = narrow ? 30 : 90
  const space = stage.clientWidth - 2*padding
  // Fit a whole number of phones. Long journeys scroll instead of shrinking every capture.
  const minimum = narrow ? 145 : 175
  const columns = Math.min(stops.length, Math.max(1, Math.floor((space+gap)/(minimum+gap))))
  const available = (space-gap*(columns-1))/columns
  const width = Math.min(available, Math.max(110,(stage.clientHeight-(narrow?160:235))*.47),365)
  const length = gap-(narrow?8:20)
  const cards = stops.map((stop,i) => {
    const {frame,label,title} = stop
    const arrow = i ? `<div class="bridge"><span>${escape(label)}</span>
      <svg width="${length}" height="16" viewBox="0 0 ${length} 16" aria-hidden="true">
        <path d="M1 8 H${length-2} l-6 -5 m6 5 l-6 5"/></svg></div>` : ''
    const scale = width/((frame?.width || 402)+20)
    return arrow + caption(stop,i) + `<button class="frameStep" data-visit="${i}" aria-label="Step ${i+1}, ${escape(title)}"
      style="height:${scale*((frame?.height || 874)+20)}px;--imageScale:${scale}">${device(frame)}</button>`
  })
  return `<div class="strip" style="--inset:${padding}px;--extent:${width}px;--bridge:${gap}px">
    <div class="sequenceRow">${cards.join('')}</div></div>`
}

export function sequence(state) {
  const {journey, focus, step} = state
  const panel = $('#sequence')
  panel.hidden = !journey
  $('#world').hidden = !!journey && !focus
  $('#stage').classList.toggle('journey',!!journey)
  if (!journey) return panel.replaceChildren()
  panel.classList.toggle('reading',!!focus)
  const {stops, title} = journey
  const labels = stops.map((s,i) =>
    `<button data-visit="${i}" class="waypoint" aria-label="Step ${i+1}, ${escape(s.title)}">
      <b>${i+1}</b><span>${escape(s.title)}</span></button>`)
  panel.innerHTML = `<div class="journeyHead"><button data-do="close">App Tree</button><span> / </span>
    <strong>${escape(title)}</strong>${button('close','Back to tree','close')}</div>
    <div class="trail">${labels.join('<span aria-hidden="true">→</span>')}</div>
    ${focus ? caption(stops[step],step) : frames(stops)}`
  const trail = panel.querySelector('.trail')
  if (trail.scrollWidth > trail.clientWidth) trail.classList.add('numbers')
  const strip = panel.querySelector('.strip')
  if (strip) strip.onscrollend = () => {
    const bounds = strip.getBoundingClientRect()
    const visible = [...strip.querySelectorAll('.frameStep')].filter(card => {
      const rect = card.getBoundingClientRect()
      return rect.left >= bounds.left && rect.right <= bounds.right
    })
    if (visible.length && !visible.some(card => +card.dataset.visit === state.step)) {
      state.step = +visible[0].dataset.visit
      markStep(state.step)
    }
  }
  revealStep(step)
}
