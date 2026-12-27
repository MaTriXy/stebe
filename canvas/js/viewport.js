import { $, mobile, escape } from './ui.js'
import { device, inspect } from './device.js'
import { bounds, branchColumns, routePath } from './storyboard.js'

const stage = $('#stage'), world = $('#world'), phones = $('#phones')
const points = new Map()
let tx = 0, ty = 0, scale = 1, dragged = false
let drawnRoutes = []

function move(x,y,z) {
  tx = x
  ty = y
  scale = z
  world.style.transform = `translate3d(${x}px,${y}px,0) scale(${z})`
  world.style.setProperty('--canvas-zoom', z)
  world.classList.toggle('tiny', z < (world.classList.contains('columns') ? .032 : .05))
  world.classList.toggle('dense', z < .135)
  world.classList.toggle('compact', z < .19)
}

function routes(extent, routes) {
  const edges = $('#edges')
  drawnRoutes = routes
  if (!routes.length) {
    edges.replaceChildren()
    $('#labels').replaceChildren()
    return
  }
  const {left, top, right, bottom} = extent
  const w = right-left+100, h = bottom-top+100
  edges.setAttribute('viewBox', [left-50,top-50,w,h].join(' '))
  edges.setAttribute('width',w)
  edges.setAttribute('height',h)
  edges.style.left = left-50+'px'
  edges.style.top = top-50+'px'
  edges.innerHTML = routes.map(r =>
    `<path class="${r.direction==='down'?'':'primary'}" d="${routePath(r.points)}"/>`).join('')
  const at = ([x,y], extra = '') => `style="left:${x}px;top:${y}px;${extra}"`
  $('#labels').innerHTML = routes.map(r => `<span>
    <span class="tip ${r.direction}" ${at(r.points.at(-1))}></span>
    <span class="actionLabel ${r.direction}" ${at(r.tag,'--span:'+r.span+'px')}>${escape(r.text)}</span></span>`).join('')
}

export function trace(screen) {
  const related = new Set([screen?.index])
  drawnRoutes.forEach(({a,b},i) => {
    const active = a === screen || b === screen
    $('#edges').children[i].classList.toggle('active',active)
    $('#labels').children[i].classList.toggle('active',active)
  })
  for (const link of [...screen?.outgoing || [], ...screen?.incoming || []]) {
    related.add(link.source.index)
    related.add(link.target.index)
  }
  for (const el of document.querySelectorAll('#outline [data-screen], .phone')) {
    el.classList.toggle('related', related.has(+el.dataset.screen))
  }
}

function phone(s, current, entry, redline, frame = s) {
  // Only keep the active device when resizing or toggling the inspector.
  // Caching nodes by screen pins every previously inspected scroll capture.
  let node = current && phones.querySelector('.phone.current')
  if (!node || node.frame !== frame || node.scrolls !== frame.scrolls) {
    node = document.createElement('article')
    node.frame = frame
    node.scrolls = frame.scrolls
    node.dataset.screen = s.index
    node.tabIndex = 0
    node.title = s.title
    node.setAttribute('aria-label',s.title)
    node.innerHTML = `${entry ? '<span class="origin">→ Start</span>' : ''}
      <div class="caption"><span>${escape(s.title)}</span><i class="partial" title="Unverified measurements"></i></div>
      ${device(frame,current)}<div class="callouts"></div>`
  }
  const style = `left:${s.x}px;top:${s.y}px;width:${s.width+20}px;height:${s.height+20}px;--size:${s.size}`
  node.style.cssText = style
  node.className = current ? 'phone current' : 'phone'
  node.querySelector('.partial').hidden = !(redline && s.incomplete)
  node.querySelector('.callouts').replaceChildren()
  return node
}

function comparison(screens, width, height) {
  const dx = Math.max(...screens.map(s => s.width))+90
  const dy = Math.max(...screens.map(s => s.height))+176
  const columns = Math.max(1, Math.min(screens.length, Math.round(Math.sqrt(screens.length*width*dy/(height*dx)))))
  return screens.map((s,i) => ({...s, size:1, x:i%columns*dx, y:Math.floor(i/columns)*dy,
    w:s.width+20, h:s.height+20}))
}

export function drawCanvas(model, state) {
  const {tree, screens} = model
  const {focus, component, selected, journey, mode} = state
  const redline = mode === 'redline'
  const matches = component ? [...component.instances.keys()] : []
  const branch = state.branch || (!mode && !state.fit && tree.home)
  const group = focus ? [focus] : matches.length ? (mobile() ? matches.slice(0,1) : matches) : branch || screens
  const single = group.length === 1
  const subset = !!(focus || matches.length || redline)
  stage.classList.toggle('subset', subset)
  stage.classList.toggle('isolate', single)
  stage.classList.toggle('start', mobile() && single && !mode && group[0] === tree.entry)
  const w = stage.clientWidth, h = stage.clientHeight
  const portrait = mobile() ? innerWidth < innerHeight : w < h
  const columns = branch && !single && portrait ? branchColumns(group,w,h-94) : null
  world.classList.toggle('columns', !!columns)
  if (columns) world.style.setProperty('--pitch',columns.pitch+'px')
  const visible = columns?.screens || (subset && !single ? comparison(group,w,h) : group)
  const extent = bounds(visible)
  const {left, right, top, bottom} = extent
  const reserve = journey ? $('#sequence').offsetHeight : 0
  const margin = (redline && single) || columns ? 86 : mobile() ? (single ? 24 : 18) : 74
  const header = journey ? 10 : single ? 59 : mobile() ? 66 : 85
  const z = Math.max(.001, Math.min(1.05/group[0].size, (w-margin)/(right-left),
    (h-reserve-header-28)/(bottom-top)))
  if (state.restoreOverview && tree.camera?.w === w && tree.camera.h === h) {
    move(...tree.camera.position)
  } else move((w-(left+right)*z)/2, (h+reserve+header-28-(top+bottom)*z)/2, z)
  const links = columns?.routes || tree.routes
  routes(extent, single || subset ? [] : links.filter(({a,b}) => group.includes(a) && group.includes(b)))
  phones.replaceChildren(...visible.map((s,i) => phone(s,single,group[i] === tree.entry,redline,
    journey?.stops[state.step].frame || group[i])))
  for (const child of phones.children) {
    const screen = model.inspections[child.dataset.screen]
    inspect(child, journey?.stops[state.step].frame || screen,
      {redline, component, current:single, selected:selected?.screen === screen ? selected : null})
  }
  // An explicit selection centres the measured element after native scrolling.
  // Leave the numbered callout on screen even in a narrow inspector.
  const mark = phones.querySelector('rect.active')
  if (state.center && mark) {
    const r = mark.getBoundingClientRect(), viewport = stage.getBoundingClientRect()
    const dx = viewport.left + w/2 - r.left - r.width/2
    const limit = Math.max(0,(w-(right-left)*z)/2 - 36)
    const dy = viewport.top + h/2 - r.top - r.height/2
    move(tx + Math.max(-limit,Math.min(limit,dx)),ty + dy,z)
  }
}

export function clearCanvas() {
  phones.replaceChildren()
  routes(null, [])
}

function zoom(next,x,y,dx=0,dy=0) {
  next = Math.max(.001,Math.min(3,next))
  move(x+dx-(x-tx)*next/scale, y+dy-(y-ty)*next/scale, next)
}

export function rememberOverview(tree) {
  tree.camera = {w:stage.clientWidth,h:stage.clientHeight,position:[tx,ty,scale]}
}

export function zoomBy(factor) {
  zoom(scale*factor,stage.clientWidth/2,stage.clientHeight/2)
}

let activeScroller = null

stage.onwheel = e => {
  if (e.target.closest('#sequence,#overview')) return
  const rect = stage.getBoundingClientRect()
  if (e.ctrlKey || e.metaKey) {
    e.preventDefault()
    zoom(scale*Math.exp(-e.deltaY*.008),e.clientX-rect.left,e.clientY-rect.top)
    return
  }
  e.preventDefault()
  const port = e.target.closest('.scroller') || e.target.closest('.phone.current')?.querySelector('.scroller')
  if (port?._setScroll) port._setScroll((port._scrollY || 0) + e.deltaY)
  else move(tx-e.deltaX,ty-e.deltaY,scale)
}
stage.onpointerdown = e => {
  if (e.target.closest('#sequence,#overview,button') || e.button !== 0) {
    if (!points.size) dragged = false
    return
  }
  if (!points.size) {
    dragged = false
    const port = e.target.closest('.scroller')
    activeScroller = port?.closest('.phone.current') ? port : null
  } else {
    activeScroller = null
    dragged = true
  }
  points.set(e.pointerId, {x:e.clientX, y:e.clientY})
}
window.addEventListener('pointermove', e => {
  const last = points.get(e.pointerId)
  if (!last) return
  const dx = e.clientX-last.x, dy = e.clientY-last.y
  if (!dragged && Math.hypot(dx,dy) < 5) return
  dragged = true
  points.set(e.pointerId,{x:e.clientX,y:e.clientY})
  if (points.size === 1) {
    if (activeScroller?._setScroll) {
      const phone = activeScroller.closest('.phone')
      const factor = phone ? (phone.getBoundingClientRect().height / phone.offsetHeight) || scale : scale
      activeScroller._setScroll((activeScroller._scrollY || 0) - dy / factor)
      return
    }
    return move(tx+dx,ty+dy,scale)
  }
  activeScroller = null
  const other = [...points].find(([id]) => id !== e.pointerId)[1]
  const before = Math.hypot(last.x-other.x,last.y-other.y)
  const r = stage.getBoundingClientRect()
  if (before > 8) zoom(scale*Math.hypot(e.clientX-other.x,e.clientY-other.y)/before,
    (last.x+other.x)/2-r.left,(last.y+other.y)/2-r.top,dx/2,dy/2)
})
for (const event of ['pointerup','pointercancel']) window.addEventListener(event,e => {
  points.delete(e.pointerId)
  if (!points.size) activeScroller = null
})
stage.addEventListener('click', e => {
  if (dragged && e.detail) e.stopPropagation()
}, true)
