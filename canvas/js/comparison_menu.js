import { $, escape } from './ui.js'

export function pathMenu(diff, active) {
  const featured = [], journeys = [], separate = [], tests = [], screens = new Map()
  const fold = (label,rows) => rows.length ? `<details><summary>${escape(label)}</summary>${rows.join('')}</details>` : ''
  for (const [i,p] of diff.paths.entries()) {
    if (p.kind === 'screen' && !screens.has(p.world)) screens.set(p.world,[])
    const group = p.kind === 'test' ? tests : p.kind === 'screen' ? screens.get(p.world) :
      p.reason ? separate : p.keyframes.length ? featured : journeys
    const sub = p.kind === 'screen' ? p.reason : p.world !== 'preview' ? p.sample : ''
    group.push(`<button data-review="${i}" aria-pressed="${p===active}">${escape(p.title)}${sub?'<small>'+escape(sub)+'</small>':''}</button>`)
  }
  const groups = [...screens.entries()].map(([world,rows]) =>
    fold(diff.paths.find(p=>p.world===world).sample,rows))
  return `<div id="reviewMenu" popover role="dialog" aria-label="Choose a journey or screen">
    ${featured.concat(journeys).join('')}${fold('All screens',groups)}${fold('Other journeys',separate)}${fold('Test cases',tests)}
  </div>`
}

export function bindPathMenu(container,choose) {
  $('#reviewMenu').onbeforetoggle = e => {
    if (e.newState !== 'open') return
    const r = $('#comparePath').getBoundingClientRect()
    const menu = e.target
    menu.style.top = r.bottom+'px'
    menu.style.left = Math.max(10, Math.min(r.left,innerWidth-360))+'px'
    menu.style.maxHeight = Math.max(120, innerHeight-r.bottom-20)+'px'
  }
  for (const b of container.querySelectorAll('[data-review]')) b.onclick = () => choose(b.dataset.review)
}
