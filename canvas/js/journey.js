import { $, button, count, escape, mobile } from './ui.js'
import { device } from './device.js'

export function journeyMenu(model, current) {
  if (!model.journeys.length) return ''
  const rows = model.journeys.map((j,i) =>
    `<button class="journeyChoice" data-journey="${i}" aria-pressed="${current===j}">
      <span>${escape(j.title)}</span><small>${count(j.stops.length,'step')}</small></button>`).join('')
  return '<div class="journeyList"><div class="outlineTitle">Journeys</div>'+rows+'</div>'
}

export function stepList(journey) {
  if (!journey) return ''
  return '<div class="stepList">' + journey.stops.map((s,i) =>
    `<button data-visit="${i}" class="stepRow"><b>${i+1}</b><span>${escape(s.title)}</span>
      <small>${escape(s.label)}</small></button>`).join('') + '</div>'
}

export function sequence({journey, focus, step}) {
  const panel = $('#sequence')
  panel.hidden = !journey
  $('#world').hidden = !!journey && !focus
  $('#stage').classList.toggle('journey',!!journey)
  if (!journey) return panel.replaceChildren()
  panel.classList.toggle('reading',!!focus)
  const {stops, title} = journey
  const w = $('#stage').clientWidth, h = $('#stage').clientHeight
  const gap = mobile() ? 30 : Math.max(75,Math.min(126,w/(stops.length*3.1)))
  const available = (w-(mobile()?28:72)-gap*(stops.length-1))/stops.length
  const width = Math.max(mobile()?72:120,Math.min(365,available,(h-(mobile()?94:185))*.47))
  panel.style.setProperty('--extent',width+'px')
  panel.style.setProperty('--bridge',gap+'px')
  const labels = stops.map((s,i) =>
    `<button data-visit="${i}" class="waypoint" aria-current="${focus && i===step?'step':'false'}">
      <b>${i+1}</b><span>${escape(s.title)}<small>${escape(s.label)}</small></span></button>`)
  const cards = focus ? [] : stops.map(({screen,label,title},i) => {
    const length = gap-(mobile()?8:20)
    const arrow = i ? `<div class="bridge"><span>${escape(label)}</span>
      <svg width="${length}" height="16" viewBox="0 0 ${length} 16" aria-hidden="true">
        <path d="M1 8 H${length-2} l-6 -5 m6 5 l-6 5"/></svg></div>` : ''
    const scale = width/((screen?.width || 402)+20)
    return arrow + `<button class="frameStep" data-visit="${i}" aria-label="Step ${i+1}, ${escape(title)}"
      style="height:${scale*((screen?.height || 874)+20)}px;--imageScale:${scale}">${device(screen)}</button>`
  })
  panel.innerHTML = `<div class="journeyHead"><button data-do="close">App Tree</button><span> / </span>
    <strong>${escape(title)}</strong>${button('close','Back to tree','close')}</div>
    <div class="strip"><div class="trail">${labels.join('<span aria-hidden="true">→</span>')}</div>
    <div class="sequenceRow">${cards.join('')}</div></div>`
  if (focus) panel.querySelector('[aria-current=step]')?.scrollIntoView({block:'nearest',inline:'nearest'})
}
