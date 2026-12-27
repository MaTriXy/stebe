import { $, button, count, escape, icon, mobile } from './ui.js'
import { discoverApps, journeys, loadBundle } from './bundle.js'
import { branch, storyboard } from './storyboard.js'
import { overview } from './overview.js'
import { gallery, indexInspections, redline } from './inspection.js'
import { journeyMenu, sequence, stepList, revealStep } from './journey.js'
import { clearCanvas, drawCanvas, rememberOverview, trace, zoomBy } from './viewport.js'
import { observePreviews } from './device.js'

const app = $('#app'), panel = $('#panel'), outline = $('#outline'), notice = $('#notice')
const query = new URLSearchParams(location.search)
let catalog, model, pending, events, live
let railOpen = true, preference = query.get('theme') || 'light'
const initial = () => ({mode:'', focus:null, journey:null, step:0, selected:null, component:null, sheet:''})
let state = initial()

function desk(dark) {
  document.documentElement.classList.toggle('dark',dark)
  $('#desk').innerHTML = icon(dark?'sun':'moon')
}

function locationState() {
  const params = new URLSearchParams()
  if (app.value) params.set('app',app.value)
  if (model.world && model.world !== model.worlds[0]) params.set('sample',model.world)
  if (state.branch) params.set('tab',state.branch[0].site.screenSiteId)
  if (state.fit) params.set('fit','all')
  if (state.journey) params.set('journey',state.journey.id)
  if (state.focus) {
    params.set('screen',state.focus.site.screenSiteId)
    if (state.focus.ref.stateId) params.set('state',state.focus.ref.stateId)
    if (state.journey) params.set('step',state.step)
  }
  if (state.mode) params.set('view',state.mode)
  if (state.selected) params.set('issue',state.selected.number)
  if (state.component) params.set('component',state.component.name)
  if (model.appearance === 'dark') params.set('theme','dark')
  if (document.documentElement.classList.contains('dark')) params.set('desk','dark')
  const search = params.size ? '?'+params : ''
  if (location.search !== search) history.replaceState(null,'',location.pathname+search)
}

function restore(params) {
  state = initial()
  const root = [...model.tree.roots,...model.tree.previews].find(s => s.site.screenSiteId === params.get('tab'))
  if (root) state.branch = branch(root)
  state.fit = params.has('fit')
  const targets = params.get('view') === 'redline' ? model.inspections : model.screens
  state.focus = targets.find(s => s.site.screenSiteId === params.get('screen') &&
    (!params.has('state') || s.ref.stateId === params.get('state')))
  const journey = model.journeys.find(j => j.id === params.get('journey'))
  if (journey) {
    state.journey = journey
    const index = Number(params.get('step'))
    state.step = journey.stops[index] ? index : 0
    state.focus = params.has('step') ? journey.stops[state.step].screen : null
  } else if (params.get('view') === 'components') {
    state.mode = 'components'
    state.component = model.components.find(c => c.name === params.get('component')) || model.components[0]
    if (!state.component?.instances.has(state.focus)) state.focus = null
    state.sheet = mobile() ? 'inspector' : ''
  } else if (params.get('view') === 'redline') {
    state.mode = 'redline'
    state.selected = model.issues[Number(params.get('issue'))-1]
    state.focus = state.selected?.screen || state.focus || model.issues[0]?.screen || model.incomplete[0] || model.tree.entry
  }
}

function showBuildStatus() {
  const bar = $('#buildStatus')
  const failed = model?.layoutFailed || model?.errorCount
  const parts = []
  if (live?.buildError) parts.push('Rebuild failed. Showing the previous build.')
  else if (live?.rebuilding) parts.push('Rebuilding…')
  if (failed) {
    parts.push('Build failed layout checks')
    if (model.errorCount) parts.push(count(model.errorCount,'error') + ' across all captures')
  }
  bar.textContent = parts.join(' · ')
  bar.classList.toggle('pending', !failed && !live?.buildError)
  bar.hidden = !parts.length
}

function watch() {
  events = new EventSource('./api/events')
  for (const name of ['connected','build_started','build_updated','build_failed']) {
    events.addEventListener(name, event => {
      live = JSON.parse(event.data)
      showBuildStatus()
      if (live.buildId && live.buildId !== model?.graph.buildId) load()
    })
  }
}

async function load(params = new URLSearchParams(location.search)) {
  pending?.abort()
  const controller = pending = new AbortController()
  const entry = catalog?.apps.find(a => a.id === app.value)
  notice.hidden = false
  notice.textContent = 'Loading screens…'
  $('#appMenu b').textContent = entry?.name || ''
  try {
    const next = await loadBundle(entry?.basePath,preference,controller.signal,params,catalog?.live)
    if (controller.signal.aborted) return
    next.tree = storyboard(next)
    next.order = next.tree.outline.filter(r => r.screen).map(r => r.screen)
    next.journeys = journeys(next)
    indexInspections(next)
    model = next
    showBuildStatus()
    const title = entry?.name || model.graph.appDisplayName || model.graph.appIdentifier
    const name = $('#appMenu b')
    name.textContent = title
    const backend = model.graph.renderBackend
    if (backend === 'stebe_lang_native_catalyst' || backend === 'stebe_lang_native_simulator') {
      const source = document.createElement('small')
      source.textContent = backend === 'stebe_lang_native_catalyst' ? 'Mac preview' : 'iOS Simulator'
      name.append(source)
    }
    document.title = title + ' · Stebe'
    const night = model.appearance === 'dark'
    document.body.classList.toggle('night',night)
    $('#appearance span').textContent = night ? 'Dark' : 'Light'
    $('#appearance').disabled = model.locked
    $('#appearance').title = model.locked ? 'Single appearance' : 'Change app appearance (D)'
    notice.hidden = true
    restore(params)
    draw()
  } catch (error) {
    if (!controller.signal.aborted) fail(error)
  } finally {
    if (!events && (catalog?.live || model?.live)) watch()
  }
}

function outlineRows() {
  return model.tree.outline.map(({screen:s,level,label}) => {
    if (!s) return `<div class="sectionName">${escape(label)}</div>`
    const callers = [...new Set(s.incoming.map(l => l.source.title))]
    const trace = callers.length ? 'From '+callers.join(', ') : s.title
    const active = state.focus === s || state.component?.instances.has(s)
    const onPath = state.journey?.stops.some(stop => stop.screen === s)
    const extras = [
      callers.length > 1 && s.role==='modal' ? callers.length+' screens' : '',
      s.scrolls.length ? 'Scroll' : '',
    ].filter(Boolean).join(' · ')
    return `<button class="outlineItem ${s.role} ${onPath?'onPath':''}" data-screen="${s.index}"
        style="--level:${Math.min(level,6)}" title="${escape(trace)}" aria-current="${!!active}">
      <span>${escape(s.previewTitle || s.title)}</span>${extras?'<small>'+extras+'</small>':''}
      ${s.issues.length ? '<i class="findingDot"></i>' : ''}</button>`
  }).join('')
}

function renderOutline() {
  outline.hidden = mobile() || !railOpen
  $('#screensToggle').setAttribute('aria-expanded',!outline.hidden)
  if (outline.hidden) return outline.replaceChildren()
  const scroll = outline.scrollTop
  outline.innerHTML = journeyMenu(model,state.journey) +
    `<div class="outlineTitle">Screens <span>${model.screens.length}</span></div>` + outlineRows()
  outline.scrollTop = scroll
  if (state.focus) outline.querySelector('[aria-current=true]')?.scrollIntoView({block:'nearest'})
}

function renderPanel() {
  const {mode, sheet, journey, focus, component, selected} = state
  panel.hidden = !mode && !mobile()
  if (panel.hidden) return panel.replaceChildren()
  panel.classList.toggle('expanded', !!sheet)
  const audit = mode === 'redline'
  const title = audit ? 'Redline' : mode ? 'Components' : focus?.title || journey?.title || 'App Tree'
  const auditSummary = model.auditError || selected?.measuredValue || count(model.issues.length,'finding') + ' in this view'
  const detail = audit ? [auditSummary, model.incomplete.length ? 'Unverified' : ''].filter(Boolean).join(' · ') : component?.name
  const heading = mode ? 'inspector' : journey ? 'journeys' : 'screens'
  const toggle = (id,name) => `<button class="${id}Switch" data-do="${id}" aria-expanded="${sheet===id}">${name}</button>`
  let html = ''
  if (mobile()) {
    html = `<div class="bar">${toggle('screens','Screens ('+model.screens.length+')')}
      ${!mode && model.journeys.length ? toggle('journeys','Journeys') : ''}
      <button class="label" data-do="${heading}"><strong>${escape(title)}</strong><small>${escape(detail || '')}</small></button>
      ${button('back','Previous screen','prev')}${button('next','Next screen','next')}
      ${mode ? button(sheet?'down':'up','Toggle inspector','inspector') : ''}</div>`
  } else html = `<div class="panelTitle"><strong>${title}</strong>${button('close','Close','close')}</div>`
  if (sheet || !mobile()) {
    const body = sheet === 'journeys' ? stepList(journey)+journeyMenu(model,journey) :
      sheet === 'screens' ? outlineRows() : audit ? redline(model,selected) : gallery(model,component)
    html += '<div class="contents">'+body+'</div>'
  }
  const scroll = panel.querySelector('.contents')?.scrollTop || 0
  panel.innerHTML = html
  const contents = panel.querySelector('.contents')
  if (contents) {
    contents.scrollTop = scroll
    contents.querySelector('.measurement,.sample.active,[aria-current=true]')?.scrollIntoView({block:'nearest'})
  }
}

function draw() {
  if (!model) return
  $('#tree').setAttribute('aria-pressed',!state.mode && !state.journey)
  $('#audit').setAttribute('aria-pressed',state.mode==='redline')
  $('#gallery').setAttribute('aria-pressed',state.mode==='components')
  renderOutline()
  renderPanel()
  sequence(state)
  if (overview(model,state) || (state.journey && !state.focus)) clearCanvas()
  else {
    drawCanvas(model,state)
    const frame = state.journey?.stops[state.step].frame || state.focus
    if (frame?.prepare) {
      frame.prepare().then(() => {
        if (state.focus && (state.journey?.stops[state.step].frame || state.focus) === frame) drawCanvas(model,state)
      }).catch(error => {
        if (error.name !== 'AbortError') fail(error)
      })
      frame.prepare = null
    }
  }
  observePreviews()
  state.restoreOverview = false
  locationState()
}

function reset(fit = false) {
  const restoreOverview = !!state.journey && !fit
  state = initial()
  state.restoreOverview = restoreOverview
  draw()
}

function chooseIssue(issue) {
  state = {...initial(),mode:'redline',selected:issue,focus:issue.screen,center:true}
  if (mobile()) state.sheet = 'inspector'
  draw()
}

function toggle(mode) {
  if (!model) return
  if (state.mode === mode) return reset()
  const step = state.journey?.stops[state.step].frame
  const focus = state.journey ? step?.audit && step : state.focus
  state = {...initial(),mode}
  if (mode === 'redline') {
    state.focus = focus || model.issues[0]?.screen || model.incomplete[0] || model.tree.entry
    state.selected = state.focus?.issues[0]
  } else {
    state.component = model.components[0]
    if (mobile()) state.sheet = 'inspector'
  }
  draw()
}

function visit(i, zoom = true) {
  const {journey} = state
  if (!zoom && !state.focus) {
    state.step = i
    return revealStep(i, true)
  }
  const screen = journey.stops[i].screen
  state.focus = state.focus && state.step === i ? null : screen
  state.step = i
  state.sheet = ''
  draw()
}

function selectScreen(screen) {
  if (state.component?.instances.has(screen)) {
    state.focus = screen
    state.sheet = ''
    return draw()
  }
  const audit = state.mode === 'redline'
  state = {...initial(),focus:screen}
  if (audit) state.mode = 'redline'
  draw()
}

function cycle(delta) {
  const {journey, focus} = state
  if (state.component) {
    const matches = [...state.component.instances.keys()]
    const index = focus ? matches.indexOf(focus) : mobile() ? 0 : delta > 0 ? -1 : 0
    state.focus = matches[(index+delta+matches.length)%matches.length]
    state.sheet = ''
    return draw()
  }
  const order = state.mode === 'redline' ? model.inspections : model.order
  const n = journey ? journey.stops.length : order.length
  const index = journey ? state.step : focus ? order.indexOf(focus) : delta > 0 ? -1 : 0
  const next = (index+delta+n)%n
  if (journey) visit(next, false)
  else selectScreen(order[next])
}

document.querySelector('main').onclick = event => {
  if (!model) return
  const target = event.target.closest('[data-issue],button,.phone')
  if (!target) {
    if (event.target.closest('#world')) reset()
    return
  }
  const d = target.dataset
  if (d.do === 'home') return reset(true)
  if (d.branch !== undefined) {
    state = {...initial(),branch:branch(model.screens[d.branch])}
    return draw()
  }
  if (d.issue !== undefined) return chooseIssue(model.issues[+d.issue-1])
  if (d.screen !== undefined) {
    const screen = model.inspections[d.screen]
    if (target.matches('.phone.current')) return
    return selectScreen(screen)
  }
  if (d.journey !== undefined) {
    const next = model.journeys[d.journey]
    if (model.worlds.includes(next.world) && next.world !== model.world) {
      return load(new URLSearchParams({journey:next.id}))
    }
    if (!state.journey && !state.mode && !state.focus && !state.branch && !state.fit) rememberOverview(model.tree)
    state = {...initial(),journey:model.journeys[d.journey]}
  } else if (d.component !== undefined) {
    state = {...initial(),mode:'components',component:model.components[d.component]}
  } else if (d.visit !== undefined) return visit(+d.visit, !target.matches('.waypoint'))
  else if (d.do === 'prev' || d.do === 'next') return cycle(d.do === 'prev'?-1:1)
  else if (d.do === 'close') return reset()
  else if (d.do) state.sheet = state.sheet === d.do ? '' : d.do
  draw()
}

function options(open) {
  $('header').classList.toggle('options',open)
  $('#more').setAttribute('aria-expanded',open)
}
$('#more').onclick = () => options(!$('header').classList.contains('options'))
document.addEventListener('click',e => { if (!e.target.closest('#more')) options(false) })
$('#home').onclick = $('#tree').onclick = () => reset(true)
$('#fit').onclick = () => {
  if (state.mode === 'redline') {
    state = {...initial(),mode:'redline'}
    draw()
  } else { state = {...initial(),fit:true}; draw() }
}
$('#audit').onclick = () => toggle('redline')
$('#gallery').onclick = () => toggle('components')
$('#desk').onclick = () => { desk(!document.documentElement.classList.contains('dark')); if (model) locationState() }
$('#appearance').onclick = () => {
  if (!model) return
  preference = model.appearance === 'dark' ? 'light' : 'dark'
  const params = new URLSearchParams(location.search)
  params.delete('issue')
  load(params)
}
app.onchange = () => load(new URLSearchParams())
$('#context').onchange = e => {
  const params = new URLSearchParams(location.search)
  params.set('sample',e.target.value)
  for (const param of ['state','step','journey','issue']) params.delete(param)
  load(params)
}
$('#screensToggle').onclick = () => { railOpen = !railOpen; draw() }
for (const el of [outline,$('#phones')]) {
  el.onmouseover = e => {
    if (!model || !$('#overview').hidden || state.journey || state.mode || state.focus || mobile()) return
    trace(model.screens[e.target.closest('[data-screen]')?.dataset.screen])
  }
  el.onmouseleave = () => { if (model && !state.journey && $('#overview').hidden) trace(null) }
}
window.onkeydown = e => {
  if (!model || e.altKey || e.ctrlKey || e.metaKey || e.target.matches('select')) return
  const key = e.key.toLowerCase()
  if (key === 'enter' && e.target.matches('.phone')) e.target.click()
  if (key === 'escape') reset()
  if (key === 'arrowright' || key === 'arrowleft') cycle(key === 'arrowleft'?-1:1)
  if (['+','=','-'].includes(key)) zoomBy(key === '-'?.8:1.25)
  const control = {f:'#fit', r:'#audit', c:'#gallery', d:'#appearance'}[key]
  if (control) $(control).click()
}
let resize
window.onresize = () => {
  cancelAnimationFrame(resize)
  resize = requestAnimationFrame(() => {
    if (!mobile()) state.sheet = ''
    draw()
  })
}
function fail(error) {
  console.error(error)
  notice.hidden = false
  notice.textContent = error.message
  for (const element of [$('#world'), $('#overview'), panel, outline, $('#sequence'), $('#context')]) element.hidden = true
  clearCanvas()
  for (const element of [$('#overview'), panel, outline, $('#sequence'), $('#context')]) element.replaceChildren()
  observePreviews()
  model = null
  showBuildStatus()
}

// Never leave annotations floating over a blank phone after a failed fetch.
document.addEventListener('error', event => {
  if (!(event.target instanceof HTMLImageElement)) return
  const frame = event.target.closest('.display,.specimen')
  if (!frame) return
  const missing = document.createElement('div')
  missing.className = 'missing'
  missing.textContent = 'Capture unavailable'
  frame.replaceChildren(missing)
  frame.closest('.phone')?.querySelector('.callouts').replaceChildren()
}, true)

async function start() {
  desk(query.get('desk') === 'dark')
  catalog = await discoverApps()
  app.disabled = !catalog || catalog.apps.length < 2
  if (catalog) {
    app.replaceChildren(...catalog.apps.map(a => new Option(a.name,a.id)))
    const id = query.get('app') || catalog.defaultAppId
    if (catalog.apps.some(a => a.id === id)) app.value = id
  }
  await load(query)
}
start().catch(fail)
