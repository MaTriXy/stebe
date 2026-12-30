import { $, mobile, escape, count } from './ui.js'
import { actionTarget, device, inspect } from './device.js'
import { bounds, layout, routePath } from './storyboard.js'
import { layVisits } from './journey.js'
import { renderScreenReviewOverlay } from './review.js'

const stage = $('#stage'), world = $('#world'), phones = $('#phones')
const points = new Map()
let tx = 0, ty = 0, scale = 1, dragged = false
let drawnRoutes = []

export function move(x,y,z) {
  tx = x
  ty = y
  scale = z
  world.style.transform = `translate3d(${x}px,${y}px,0) scale(${z})`
  world.style.setProperty('--canvas-zoom', z)
  world.classList.toggle('tiny', z < .062)
  world.classList.toggle('small', z < .115)
  world.classList.toggle('narrow', z < .22)
  world.classList.toggle('compact', z < .28)
}

export function fitBounds({left,top,right,bottom}, {padding=32,header=padding,maxZoom=1}={}) {
  const w = stage.clientWidth, h = stage.clientHeight
  const z = Math.max(.001,Math.min(maxZoom,(w-2*padding)/(right-left),(h-header-padding)/(bottom-top)))
  move((w-(left+right)*z)/2,(h+header-padding-(top+bottom)*z)/2,z)
}

export function camera() {
  return {w:stage.clientWidth,h:stage.clientHeight,position:[tx,ty,scale]}
}

function routes({left,top,right,bottom}, routes, path) {
  const edges = $('#edges')
  drawnRoutes = routes
  const w = right-left+100, h = bottom-top+100
  edges.setAttribute('viewBox', [left-50,top-50,w,h].join(' '))
  edges.setAttribute('width',w)
  edges.setAttribute('height',h)
  edges.style.left = left-50+'px'
  edges.style.top = top-50+'px'
  edges.innerHTML = routes.map(r => {
    const active = r.visit !== undefined || path.some((s,i) => s.screen === r.b && path[i-1]?.screen === r.a)
    return `<path class="${active?'path':''} ${r.edge?.unavailableInSample?'unavailable':''}" d="${routePath(r.points)}"/>`
  }).join('')
  $('#labels').innerHTML = routes.map(r => {
    const [x,y] = r.points.at(-1), [px] = r.points.at(-2)
    const direction = x === px ? 'down' : x > px ? 'right' : 'left'
    return `<span class="tip ${direction} ${r.visit!==undefined?'path':''}" style="left:${x}px;top:${y}px"></span>`
  }).join('')
}

export function trace(screen) {
  const related = new Set((screen?.group || screen?.uses)?.map(s => s.index))
  for (const use of screen?.group || []) related.add(use.parent.index)
  drawnRoutes.forEach(({a,b},i) => {
    const active = a === screen || b === screen
    $('#edges').children[i].classList.toggle('active',active)
    $('#labels').children[i].classList.toggle('active',active)
  })
  for (const el of document.querySelectorAll('#outline [data-screen], .phone')) {
    el.classList.toggle('related', related.has(+el.dataset.screen))
  }
}

function phone(node, current, entry, path, state) {
  const {screen:s, frame, i, title, size} = node
  const visit = i !== undefined
  const attention = node.subject || node.next
  const reveal = !current && visit && !state.mode && !mobile() && attention?.recordId &&
    actionTarget(frame,attention)?.scrollStepIndex
  let el = current && phones.querySelector('.phone.current')
  if (!el || el.frame !== frame || el.scrolls !== frame.scrolls) {
    el = document.createElement('article')
    el.frame = frame
    el.scrolls = frame.scrolls
    el.tabIndex = 0
    el.innerHTML = `<div class="caption"></div>${device(frame,current || reveal)}<div class="callouts"></div>`
    if (!frame.image && !visit) {
      const gap = el.querySelector('.missing')
      const example = s.uses.find(use => use.image && use.link?.actionName === s.link?.actionName)
      const status = s.samples?.length ? 'In another sample' : s.unvisited ? 'Not visited' : 'No preview'
      const reason = s.unvisited?.reason || 'This state has no preview in the selected sample.'
      gap.innerHTML = current ? `<strong>${status}</strong><span>${escape(reason)}</span>
        ${(s.samples || []).map(v=>`<button data-sample="${escape(v.scenarioId)}">View with ${escape(v.displayTitle)} →</button>`).join('')}
        ${example ? `<button data-screen="${example.index}">See ${escape(example.path)} →</button>` : ''}` : status
    }
  }
  el.action = (reveal || current) && !state.mode ? attention : null
  const numbers = visit ? [i+1] : path.filter(n => n.screen === s).map(n => n.i+1)
  const shared = state.component?.sites.has(s?.site.screenSiteId)
  const match = state.component?.instances.has(s)
  const muted = state.component ? !match && !shared : state.region ?
    s !== state.region && !state.region.states.includes(s) : path.length && !numbers.length
  el.className = ['phone',current && 'current',s?.role,visit && 'visit',node.common && 'common',numbers.length && 'onPath',
    state.region?.states.includes(s) && 'match',s === entry && !visit && 'entry',muted && 'muted',match && 'match',!frame.image && 'gap'].filter(Boolean).join(' ')
  el.style.cssText = `left:${node.x}px;top:${node.y}px;width:${node.w/size}px;height:${node.h/size}px;--size:${size}`
  if (visit) el.dataset.visit = node.index
  else if (numbers.length) el.dataset.visit = path[numbers[0]-1].index
  else delete el.dataset.visit
  if (s) el.dataset.screen = s.index
  const action = s?.link?.humanLabel || s?.link?.actionName
  const subtitle = visit ? [title !== node.label && title, node.elapsed && node.elapsed+' ms'].filter(Boolean).join(' · ') :
    node.common ? '' :
    shared && !match ? 'Declared only' :
    s.state?.stateGroup === 'journey' && s.image ? 'Via ' + s.state.displayTitle :
    s.link?.unavailableInSample ? 'Unavailable at start' :
    action && action.toLowerCase() !== title.toLowerCase() ? action : ''
  const caption = visit ? node.label : title
  const heading = [numbers.join(', '),caption,subtitle, !frame.image ? 'No capture' : ''].filter(Boolean).join(' · ')
  el.title = heading
  el.setAttribute('aria-label',heading)
  const badge = numbers.length ? `<b>${numbers.length>2 ? numbers[0]+' +'+(numbers.length-1) : numbers.join(', ')}</b>` : s===entry ? '<b>Start</b>' : ''
  const toggle = !visit && s.role!=='state' && s.states.length ? `<button data-states="${s.index}" aria-expanded="${state.expanded.has(s)}">${count(s.states.length,'state')}</button>` : ''
  const next = visit && current && !state.mode && node.next
  const callers = node.common && !current ? `<label class="choice callerChoice"><b>${count(s.group.length,'tab')}</b>
    <select aria-label="${escape(title)} callers">
      <option selected disabled>Open from…</option>
      ${s.group.map(use => {
        const findings = state.mode === 'redline' && use.issues.length ? ' · '+count(use.issues.length,'finding') : ''
        return new Option(use.root.title+findings,use.index).outerHTML
      }).join('')}
    </select></label>` : ''
  el.querySelector('.caption').innerHTML = `<div>${badge}<span>${escape(caption)}</span>${toggle}</div>
    ${callers}
    ${subtitle ? '<small>'+escape(subtitle)+'</small>' : ''}
    ${next ? `<button data-do="next">Next · ${escape(next.humanLabel || next.actionName)} →</button>` : ''}`
  el.querySelector('.unvisited')?.remove()
  if (node.folded) el.insertAdjacentHTML('beforeend',`<button class="unvisited"
    data-branch="${s.root.index}" title="${escape(s.children.map(c => c.title).join(', '))}">
    ${count(s.children.length,'route')} ›</button>`)
  el.querySelector('.callouts').replaceChildren()
  return el
}

function frameView({nodes}, path, tree, state) {
  const {branch, component, journey, fit, mode} = state
  const whole = nodes.filter(n => n.i === undefined)
  const active = nodes.find(n => n.current)
  const padding = mobile() ? 16 : 32
  const header = journey && active ? 104 : mobile() ? 60 : 78
  if (state.camera?.w === stage.clientWidth && state.camera?.h === stage.clientHeight) {
    return move(...state.camera.position)
  }
  if (active && !fit && !state.path) {
    return fitBounds(bounds([active]),{padding:mode==='redline'?38:padding,header,maxZoom:1.04/active.size})
  }
  if (journey && !state.path) {
    return fitBounds(bounds(path),{padding,header,maxZoom:.94})
  }
  if (component) {
    const matches = whole.filter(n => component.instances.has(n.screen) || component.sites.has(n.screen.site.screenSiteId))
    if (matches.length) return fitBounds(bounds(matches),{padding,header})
  }
  const group = branch ? whole.filter(n => n.screen.root === branch) : whole
  if (state.path && !fit) {
    const relevant = group.filter(n => path.some(p => p.screen === n.screen || p.screen?.root === n.screen))
    if (relevant.length) return fitBounds(bounds(relevant),{padding,header})
  }
  if (fit || branch || state.path) return fitBounds(bounds(group),{padding,header:54})
  if (state.region) {
    const neighbours = group.filter(n => state.region.states.includes(n.screen))
    if (neighbours.length) return fitBounds(bounds(neighbours),{padding,header,maxZoom:.72})
  }
  const roots = mobile() ? [tree.entry] : tree.roots
  const first = whole.filter(n => roots.includes(n.screen))
  const region = bounds(first)
  const children = whole.filter(n => roots.includes(n.screen.parent))
  if (children.length) {
    const visibleChildren = children.slice(0, 4)
    const childBounds = bounds(visibleChildren)
    region.left = Math.min(region.left, childBounds.left)
    region.right = Math.max(region.right, childBounds.right)
    region.bottom = Math.min(Math.max(region.bottom, childBounds.bottom), region.top + 1650)
  }
  const w = stage.clientWidth, h = stage.clientHeight
  const fitZ = Math.min(.48, (w-2*padding)/(region.right-region.left), (h-60-padding)/(region.bottom-region.top))
  const z = Math.max(.24, fitZ)
  move(Math.max(padding, (w-(region.left+region.right)*z)/2), Math.min(64, (h+60-padding-(region.top+region.bottom)*z)/2), z)
}

export function drawCanvas(model, state, review = null) {
  const {tree} = model
  const redline = state.mode === 'redline'
  // At Fit scale use spare width for legible labels between the siblings.
  const columns = mobile() ? 2 : Math.max(2, 2*Math.floor(6/tree.roots.length))
  let spacing = 720
  let scene = layout(tree,state,spacing,columns,mobile())
  if (!mobile() && (tree.roots.length === 1 || state.fit || state.path || state.component)) {
    const {left,right,top,bottom} = bounds(scene.nodes)
    const stretch = (bottom-top)*stage.clientWidth/((right-left)*stage.clientHeight)
    if (stretch > 1) {
      spacing *= Math.min(stretch,2.4)
      scene = layout(tree,state,spacing,columns,false)
    }
  }
  world.style.setProperty('--pitch',spacing+'px')
  const path = state.journey ? layVisits(scene,state) : []
  const {nodes} = scene
  for (const node of nodes) {
    node.current = state.journey ? !state.path && node.index === state.step && !!state.focus :
      node.screen === state.focus
  }
  frameView(scene,path,tree,state)
  routes(bounds(nodes),scene.routes,path)
  phones.replaceChildren(...nodes.map(n => phone(n,n.current,tree.entry,path,state)))
  for (const el of phones.children) {
    const current = el.classList.contains('current')
    if (review) renderScreenReviewOverlay(el, el.frame, state, review)
    if (!current && !el.action && !redline && !state.component) continue
    inspect(el, el.frame, {redline, component:state.component, current,
      action:el.action,
      selected:state.selected?.screen === el.frame ? state.selected : null})
  }
}

export function clearCanvas() {
  phones.replaceChildren()
  $('#edges').replaceChildren()
  $('#labels').replaceChildren()
  drawnRoutes = []
}

function zoom(next,x,y,dx=0,dy=0) {
  next = Math.max(.001,Math.min(3,next))
  move(x+dx-(x-tx)*next/scale, y+dy-(y-ty)*next/scale, next)
}

export function zoomBy(factor) {
  zoom(scale*factor,stage.clientWidth/2,stage.clientHeight/2)
}

let activeScroller = null

stage.onwheel = e => {
  const rect = stage.getBoundingClientRect()
  if (e.ctrlKey || e.metaKey) {
    e.preventDefault()
    zoom(scale*Math.exp(-e.deltaY*.008),e.clientX-rect.left,e.clientY-rect.top)
    return
  }
  e.preventDefault()
  const port = e.target.closest('.phone.current .scroller')
  if (port?._setScroll && Math.abs(e.deltaY)>Math.abs(e.deltaX)) port._setScroll((port._scrollY || 0) + e.deltaY)
  else move(tx-e.deltaX,ty-e.deltaY,scale)
}
// Safari reports trackpad magnification as a gesture rather than ctrl-wheel.
let gestureScale
stage.addEventListener('gesturestart', e => {
  e.preventDefault()
  gestureScale = scale
})
stage.addEventListener('gesturechange', e => {
  e.preventDefault()
  if (points.size) return
  const r = stage.getBoundingClientRect()
  zoom(gestureScale*e.scale,e.clientX-r.left,e.clientY-r.top)
})
stage.onpointerdown = e => {
  if (e.target.closest('button,select,input,textarea,.pin,.copyTarget') || e.button !== 0) {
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
