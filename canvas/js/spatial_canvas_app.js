import { bindActionPreview } from './action_preview.js'
import { showNativeReview } from './native_review.js'
import { locationState, restore } from './navigation.js'
import { $, button, count, escape, icon, mobile } from './ui.js'
import { discoverApps, journeys, loadBundle, patchBundle } from './bundle.js'
import { storyboard } from './storyboard.js'
import { context, outlineRows, renderAppHeader } from './overview.js'
import { gallery, indexInspections, redline } from './inspection.js'
import { journeyMenu, journeyPosition, stepList, visits } from './journey.js'
import { clearCanvas, drawCanvas, camera, trace, zoomBy } from './viewport.js'
import { observePreviews } from './device.js'
import {
  apiCreateComment, apiDeleteComment, apiResolveComment, apiSaveCopy, apiUnlockCopy,
  commentsPanel, copyPanel, hitTestScreen, loadReviewState,
} from './review.js'

const app = $('#app'), panel = $('#panel'), outline = $('#outline'), notice = $('#notice')
const profile = $('#profile')
const query = new URLSearchParams(location.search)
let catalog, model, pending, events, live
let changesRev = 0, changesTimer = null, changesBusy = false
let railOpen = true, preference = query.get('theme') || 'light'
const initial = () => ({mode:'', expanded:new Set(), focus:null, journey:null, step:0, selected:null, component:null, sheet:''})
let state = initial(), previous
const review = {
  live: false, comments: [], copy: [], filter: 'open',
  draft: null, draftText: '', selectedCommentId: '',
  selectedCopyKey: '', copySearch: '', copyDrafts: {}, status: '', error: '',
}

function updateReviewHeader() {
  const show = !!review.live && !catalog?.readOnly
  $('#commentsBtn').hidden = !show
  $('#copyBtn').hidden = !show
  const openCount = (review.comments || []).filter(c => c.status !== 'resolved').length
  const badge = $('#commentBadge')
  badge.textContent = openCount ? String(openCount) : ''
  badge.hidden = !openCount
}

function desk(dark) {
  document.documentElement.classList.toggle('dark',dark)
  $('#desk').innerHTML = icon(dark?'sun':'moon')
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

// Review APIs belong to the served project. An extra bundle can have
// completely different screens and copy keys.
function hasProjectReview() {
  return !catalog?.readOnly && !!(catalog?.live || model?.live) && !model?.basePath?.startsWith('./extra/')
}

function watch() {
  events = new EventSource('./api/events')
  for (const name of ['connected','build_started','build_updated','build_failed']) {
    events.addEventListener(name, event => {
      live = JSON.parse(event.data)
      showBuildStatus()
      // The build stream follows the project, even when viewing another device.
      const buildId = catalog?.profiles?.[0]?.buildId || model?.graph.buildId
      if (live.buildId && live.buildId !== buildId) start().catch(fail)
    })
  }
  if (!hasProjectReview()) return
  events.addEventListener('comments_updated', event => {
    try {
      review.comments = JSON.parse(event.data)
      updateReviewHeader()
      if (model) { renderPanel(); drawCanvas(model, {...state, camera: camera()}, review) }
    } catch {}
  })
  events.addEventListener('copy_updated', () => {
    loadReviewState(true).then(next => {
      review.copy = next.copy
      if (model && state.mode === 'copy') renderPanel()
    }).catch(() => {})
  })
}

function activeAppId() {
  return app?.value || 'current'
}

async function syncRevision(loadedBuildId) {
  try {
    const id = encodeURIComponent(activeAppId())
    const response = await fetch(`./api/changes?app=${id}&since=${Number.MAX_SAFE_INTEGER}`, { cache: 'no-store' })
    if (!response.ok) return
    const data = await response.json()
    if (typeof data.rev === 'number') changesRev = data.rev
    if (loadedBuildId && data.build_id && data.build_id !== loadedBuildId) {
      await reloadPreservingCamera()
    }
  } catch {}
}

async function applyScreenPatch(changedScreens) {
  if (!model) return
  const basePath = model.basePath || catalog?.apps.find(a => a.id === app.value)?.basePath || ''
  const result = await patchBundle(model, basePath, changedScreens, new AbortController().signal)
  if (!result) return
  const cam = camera()
  model.journeys = journeys(model)
  indexInspections(model)
  if (state.journey) state.journey = model.journeys.find(j => j.id === state.journey.id) || null
  if (state.component) state.component = model.components.find(c => c.name === state.component.name) || model.components[0] || null
  if (state.selected) state.selected = model.issues.find(i => i.number === state.selected.number) || null
  showBuildStatus()
  draw(cam)
}

async function reloadPreservingCamera() {
  if (!model) return
  const cam = camera()
  const saved = {...state, expanded: new Set(state.expanded)}
  await load(new URLSearchParams(location.search), { camera: cam, state: saved })
}

async function pollChanges() {
  if (!model || changesBusy || document.visibilityState !== 'visible') return
  if (!(catalog?.live || model?.live)) return
  changesBusy = true
  try {
    const id = encodeURIComponent(activeAppId())
    const response = await fetch(`./api/changes?app=${id}&since=${changesRev}`, { cache: 'no-store' })
    if (!response.ok) return
    const data = await response.json()
    if (typeof data.rev === 'number') changesRev = data.rev
    if (data.full_reload) await reloadPreservingCamera()
    else if (data.changed_screens?.length) await applyScreenPatch(data.changed_screens)
  } catch (error) {
    console.warn(error)
  } finally {
    changesBusy = false
  }
}

function startPolling() {
  if (changesTimer) return
  changesTimer = setInterval(() => { if (document.visibilityState === 'visible') pollChanges() }, 1500)
  document.addEventListener('visibilitychange', () => { if (document.visibilityState === 'visible') pollChanges() })
}

async function load(params = new URLSearchParams(location.search), options = {}) {
  pending?.abort()
  const controller = pending = new AbortController()
  const entry = catalog?.apps.find(a => a.id === app.value)
  const selected = catalog?.profiles?.find(p => p.id === profile.value)
  notice.hidden = false
  notice.textContent = 'Loading screens…'
  if (!selected) $('#appMenu b').textContent = entry?.name || ''
  try {
    const next = await loadBundle(selected?.basePath || entry?.basePath,preference,controller.signal,params,catalog?.live,selected ? true : entry?.hasRecordings)
    if (controller.signal.aborted) return
    if (next.nativeReview) {
      model = null
      showNativeReview(next, entry, catalog)
      return
    }
    $('#observations').hidden = !next.observed
    if (selected && next.graph.buildId !== selected.buildId) throw Error('Profile changed. Reload the preview.')
    next.profile = selected
    next.basePath = selected?.basePath || entry?.basePath || ''
    next.tree = storyboard(next)
    next.order = next.tree.order
    next.journeys = journeys(next)
    indexInspections(next)
    if (controller.signal.aborted) return
    model = next
    previous = null
    const rev = await loadReviewState(hasProjectReview())
    if (controller.signal.aborted) return
    review.live = rev.live && !catalog?.readOnly
    review.comments = rev.comments
    review.copy = rev.copy
    review.status = ''
    review.error = ''
    updateReviewHeader()
    renderAppHeader(model, entry)
    showBuildStatus()
    notice.hidden = true
    if (options.state) {
      state = options.state
      const focusSite = state.focus?.site?.screenSiteId
      const focusState = state.focus?.ref?.stateId
      if (focusSite) {
        state.focus = model.screens.find(s => s.site.screenSiteId === focusSite && (!focusState || s.ref.stateId === focusState)) ||
          model.screens.find(s => s.site.screenSiteId === focusSite) || null
      }
      if (state.branch) state.branch = model.screens.find(s => s.site.screenSiteId === state.branch.site.screenSiteId) || null
      if (state.region) state.region = model.screens.find(s => s.site.screenSiteId === state.region.site.screenSiteId) || null
      if (state.journey) state.journey = model.journeys.find(j => j.id === state.journey.id) || null
      if (state.component) state.component = model.components.find(c => c.name === state.component.name) || null
      if (state.selected) state.selected = model.issues.find(i => i.number === state.selected.number) || null
      const expandedSites = new Set([...options.state.expanded].map(s => s?.site?.screenSiteId).filter(Boolean))
      state.expanded = new Set(model.screens.filter(s => expandedSites.has(s.site?.screenSiteId)))
    } else {
      state = initial()
      restore(params,model,state,focusInspection)
    }
    draw(options.camera)
    bindActionPreview(model, state.focus, params)
    await syncRevision(model?.graph?.buildId || '')
    startPolling()
  } catch (error) {
    if (!controller.signal.aborted) fail(error)
  } finally {
    if (model && !events && (catalog?.live || model?.live)) watch()
  }
}

function renderOutline() {
  outline.hidden = mobile() || !railOpen
  $('#screensToggle').setAttribute('aria-expanded',!outline.hidden)
  if (outline.hidden) return outline.replaceChildren()
  const scroll = outline.scrollTop
  const open = [...outline.querySelectorAll('details[open]')].map(el => el.dataset.root)
  outline.innerHTML = stepList(state) + journeyMenu(model,state) +
    '<div class="outlineTitle">Screens</div>' + outlineRows(model,state)
  for (const el of outline.querySelectorAll('details')) {
    if (open.includes(el.dataset.root)) el.open = true
  }
  outline.scrollTop = scroll
  outline.querySelector('[aria-current=step],.outlineItem[aria-current=true]')?.scrollIntoView({block:'nearest'})
}

function renderPanel() {
  const {mode, sheet, journey, focus, component, selected} = state
  panel.hidden = !mode && !mobile()
  if (panel.hidden) return panel.replaceChildren()
  panel.classList.toggle('expanded', !!sheet)
  const audit = mode === 'redline'
  const isComments = mode === 'comments'
  const isCopy = mode === 'copy'
  const title = audit ? 'Redline' : isComments ? 'Comments' : isCopy ? 'Copy' : mode ? 'Components' : journey?.title || focus?.title || 'App Tree'
  const auditSummary = model.auditError || selected?.measuredValue || count(model.issues.length,'finding') + ' in this view'
  const openComments = (review.comments || []).filter(c => c.status !== 'resolved').length
  const detail = audit ? [auditSummary, model.incomplete.length ? 'Unverified' : ''].filter(Boolean).join(' · ') :
    isComments ? count(openComments, 'open comment') :
    isCopy ? count((review.copy || []).length, 'copy key') : component?.name
  const heading = mode ? 'inspector' : journey ? 'journeys' : 'screens'
  const toggle = (id,name) => `<button class="${id}Switch" data-do="${id}" aria-expanded="${sheet===id}">${name}</button>`
  let html = ''
  if (mobile()) {
    html = `<div class="bar">${toggle('screens','Screens')}
      ${!mode && model.journeys.length ? toggle('journeys','Journeys') : ''}
      ${mode ? `<button class="label" data-do="${heading}"><strong>${escape(title)}</strong><small>${escape(detail || '')}</small></button>` :
        '<button class="label" data-do="fit">Fit</button>'}
      ${button('back','Previous screen','prev')}${button('next','Next screen','next')}
      ${mode ? button(sheet?'down':'up','Toggle inspector','inspector') : ''}</div>`
  } else html = `<div class="panelTitle"><strong>${title}</strong>${button('close','Close','close')}</div>`
  if (sheet || !mobile()) {
    const body = sheet === 'journeys' ? stepList(state)+journeyMenu(model,state) :
      sheet === 'screens' ? outlineRows(model,state) :
      audit ? redline(model,selected,focus) :
      isComments ? commentsPanel(model,state,review) :
      isCopy ? copyPanel(model,state,review) : gallery(model,component)
    html += '<div class="contents">'+body+'</div>'
  }
  const scroll = panel.querySelector('.contents')?.scrollTop || 0
  panel.innerHTML = html
  const contents = panel.querySelector('.contents')
  if (contents) {
    contents.scrollTop = scroll
    const active = contents.querySelector('.commentComposer,.copyCard.active,.commentCard.active,.measurement,.sample.active,[aria-current=step],[aria-current=true]')
    active?.scrollIntoView({block:active.classList.contains('sample')?'start':'nearest'})
  }
}

function draw(cam) {
  if (!model) return
  $('#tree').setAttribute('aria-pressed',!state.mode && !state.journey)
  $('#audit').setAttribute('aria-pressed',state.mode==='redline')
  $('#gallery').setAttribute('aria-pressed',state.mode==='components')
  $('#commentsBtn').setAttribute('aria-pressed',state.mode==='comments')
  $('#copyBtn').setAttribute('aria-pressed',state.mode==='copy')
  $('#stage').classList.toggle('commentMode', state.mode === 'comments')
  $('#stage').classList.toggle('copyMode', state.mode === 'copy')
  $('#context').hidden = $('#world').hidden = false
  if (!state.statesInitialized) {
    for (const s of model.screens) if (s.states.length) state.expanded.add(s)
    state.statesInitialized = true
  }
  if (state.fit || state.branch || state.component || state.journey) {
    for (const s of model.screens) if (s.states.length) state.expanded.add(s)
  }
  for (let s = state.focus; s?.parent; s = s.parent) {
    if (s.role === 'state') state.expanded.add(s.parent)
  }
  renderOutline()
  renderPanel()
  context(model,state)
  drawCanvas(model,cam ? {...state, camera: cam} : state,review)
  prepareFrames()
  state.camera = null
  observePreviews()
  locationState(model,state,app)
}

function prepareFrames() {
  const {focus,journey} = state
  const frames = new Set([focus])
  if (journey && !mobile() && !state.mode && !state.path) {
    for (const stop of visits(state)) if (stop.next?.recordId || stop.subject) frames.add(stop.frame)
  }
  const pending = []
  for (const frame of frames) {
    if (!frame?.prepare) continue
    pending.push(frame.prepare())
    frame.prepare = null
  }
  if (!pending.length) return
  Promise.all(pending).then(() => {
    if (!model || (journey !== state.journey && !frames.has(state.focus))) return
    if (review.draft && state.focus?.site?.screenSiteId === review.draft.screenSiteId) {
      const enriched = hitTestScreen(state.focus, review.draft.xPt, review.draft.yPt, 0, review.copy)
      review.draft = { ...review.draft, ...enriched, screenTitle: state.focus.title, buildId: model.graph?.buildId || '' }
      const metaEl = panel.querySelector('.composerMeta small')
      if (metaEl) {
        const chips = [review.draft.componentName, review.draft.copyKey, review.draft.controlId ? 'control' : ''].filter(Boolean)
        metaEl.textContent = `(${review.draft.xPt}, ${review.draft.yPt})pt${chips.length ? ' · ' + chips.join(' · ') : ''}`
      }
    }
    if ((state.mode === 'redline' || state.mode === 'copy') && frames.has(state.focus)) renderPanel()
    drawCanvas(model,{...state,camera:camera()},review)
    observePreviews()
  }).catch(error => {
    if (error.name !== 'AbortError') fail(error)
  })
}

function reset() {
  state = initial()
  previous = null
  draw()
}

function focusInspection(frame) {
  const stop = frame.visit
  if (stop) {
    state.journey = stop.journey
    state.step = stop.index
    state.path = false
    if (!visits(state).some(s => s.index === state.step)) state.timing = true
  } else if (state.journey?.stops[state.step].frame !== frame) state.journey = null
  state.focus = frame
  state.fit = false
  state.sheet = ''
}

function toggle(mode) {
  if (!model) return
  if (state.mode === mode) {
    state.mode = ''
    state.selected = state.component = null
    state.sheet = ''
    review.draft = null
  } else if (mode === 'redline') {
    state.mode = mode
    state.component = null
    state.selected = state.focus?.issues?.[0]
    state.sheet = mobile() ? 'inspector' : ''
  } else if (mode === 'comments' || mode === 'copy') {
    state.mode = mode
    state.component = null
    state.selected = null
    review.error = ''
    if (mode === 'copy' && !state.focus) state.focus = model.tree.entry
    state.sheet = mobile() ? 'inspector' : ''
  } else {
    const component = model.components.find(c => c.instances.has(state.focus)) || model.components[0]
    const focus = component?.instances.has(state.focus) ? state.focus : null
    state = {...initial(),mode,component,focus,sheet:mobile()?'inspector':''}
  }
  draw()
}

function visit(index) {
  state.step = index
  state.focus = state.journey.stops[index].frame
  state.selected = null
  state.sheet = ''
  state.path = state.fit = false
  draw()
}

function selectScreen(screen) {
  if (state.mode === 'redline') {
    state.selected = null
    focusInspection(screen)
  } else if (state.mode === 'comments' || state.mode === 'copy') {
    state.focus = screen
    state.fit = false
  } else {
    const component = state.component
    const keep = component && (component.instances.has(screen) || component.sites.has(screen.site.screenSiteId))
    state = {...initial(),focus:screen,expanded:state.expanded}
    if (keep) Object.assign(state,{mode:'components',component})
  }
  draw()
}

function cycle(delta) {
  const {journey, focus, component} = state
  if (journey) {
    const {steps, index} = journeyPosition(state)
    return visit(steps[(index+delta+steps.length)%steps.length].index)
  }
  const order = component ? model.order.filter(s => component.instances.has(s) || component.sites.has(s.site.screenSiteId)) :
    state.mode === 'redline' ? model.inspections : model.order
  if (!order.length) return
  const index = focus ? order.indexOf(focus) : delta > 0 ? -1 : 0
  selectScreen(order[(index+delta+order.length)%order.length])
}

function openJourney(journey) {
  if (model.worlds.includes(journey.world) && journey.world !== model.world) {
    return load(new URLSearchParams({journey:journey.id}))
  }
  if (!state.journey) previous = {...state,camera:camera(),sheet:'',expanded:new Set(state.expanded)}
  state = {...initial(),journey,timing:state.journey===journey && state.timing}
  state.step = visits(state)[0].index
  if (mobile()) state.focus = journey.stops[state.step].frame
  draw()
}

function closeJourney() {
  state = previous || initial()
  previous = null
  draw()
}

document.querySelector('main').onclick = event => {
  if (!model) return
  if (event.target.closest('.choice,input,textarea')) return
  const target = event.target.closest('[data-copy-key],[data-copy-unlock],[data-comment-id],[data-comment-filter],[data-comment-resolve],[data-comment-delete],[data-issue],[data-do],button,.phone')
  if (!target) return
  const d = target.dataset
  if (d.copyKey) {
    review.selectedCopyKey = d.copyKey
    state.mode = 'copy'
    if (mobile()) state.sheet = 'inspector'
    draw()
    panel.querySelector(`[data-copy-input="${CSS.escape(d.copyKey)}"]`)?.focus()
    return
  }
  if (d.copyUnlock) {
    apiUnlockCopy(d.copyUnlock).then(async () => {
      const next = await loadReviewState(true)
      review.copy = next.copy
      review.status = `Unlocked ${d.copyUnlock}`
      review.error = ''
      draw()
    }).catch(err => { review.error = err.message; renderPanel() })
    return
  }
  if (d.commentFilter) {
    review.filter = d.commentFilter
    draw()
    return
  }
  if (d.commentResolve) {
    const want = d.resolved === 'true'
    apiResolveComment(d.commentResolve, want).then(async () => {
      const next = await loadReviewState(true)
      review.comments = next.comments
      review.error = ''
      updateReviewHeader()
      draw()
    }).catch(err => { review.error = err.message; renderPanel() })
    return
  }
  if (d.commentDelete) {
    apiDeleteComment(d.commentDelete).then(async () => {
      const next = await loadReviewState(true)
      review.comments = next.comments
      if (review.selectedCommentId === d.commentDelete) review.selectedCommentId = ''
      review.error = ''
      updateReviewHeader()
      draw()
    }).catch(err => { review.error = err.message; renderPanel() })
    return
  }
  if (d.commentId) {
    const found = (review.comments || []).find(c => c.id === d.commentId)
    if (found) {
      review.selectedCommentId = found.id
      state.mode = 'comments'
      if (found.status === 'resolved' && review.filter === 'open') review.filter = 'resolved'
      const screen = model.screens.find(s => s.site?.screenSiteId === found.screenSiteId)
      if (screen) state.focus = screen
      if (mobile()) state.sheet = 'inspector'
      draw()
    }
    return
  }
  if (d.do === 'cancelDraft') {
    review.draft = null
    review.draftText = ''
    draw()
    return
  }
  if (target.matches('.phone') && state.mode === 'comments' && review.live) {
    const display = target.querySelector('.display')
    if (display && event.target.closest('.display')) {
      const rect = display.getBoundingClientRect()
      const screen = target.frame
      if (rect.width > 0 && rect.height > 0 && screen?.site) {
        const xPt = ((event.clientX - rect.left) / rect.width) * screen.width
        const yPt = ((event.clientY - rect.top) / rect.height) * screen.height
        const scroller = target.querySelector('.scroller')
        const hit = hitTestScreen(screen, xPt, yPt, scroller?._scrollY || 0, review.copy)
        review.draft = { ...hit, screenTitle: screen.title, buildId: model.graph?.buildId || '' }
        review.draftText = ''
        review.error = ''
        state.focus = screen
        if (mobile()) state.sheet = 'inspector'
        draw()
        panel.querySelector('#commentInput')?.focus()
        return
      }
    }
  }
  if (d.sample && state.focus) {
    const params = new URLSearchParams(location.search)
    params.set('sample',d.sample)
    params.delete('state')
    params.delete('issue')
    return load(params)
  }
  if (d.do === 'fit') return $('#fit').click()
  if (d.do === 'home') return reset()
  if (d.do === 'allUses') {
    state.allUses = !state.allUses
    return draw()
  }
  if (d.branch !== undefined) {
    state = {...initial(),mode:state.mode==='redline'?'redline':'',allUses:state.allUses,branch:model.screens[d.branch]}
  } else if (d.states !== undefined) {
    const parent = model.screens[d.states]
    const expanded = state.expanded
    const close = expanded.has(parent)
    for (const screen of [parent,...parent.states]) {
      if (close) expanded.delete(screen)
      else expanded.add(screen)
    }
    state = {...initial(),mode:state.mode==='redline'?'redline':'',allUses:state.allUses,expanded,region:close?null:parent}
  } else if (d.issue !== undefined) {
    state.selected = model.issues[+d.issue-1]
    focusInspection(state.selected.screen)
    if (mobile()) state.sheet = 'inspector'
  } else if (d.visit !== undefined) {
    if (!target.matches('.current')) return visit(+d.visit)
    return
  } else if (d.screen !== undefined) {
    if (!target.matches('.phone.current')) return selectScreen(model.inspections[d.screen])
    return
  } else if (d.journey !== undefined) return openJourney(model.journeys[d.journey])
  else if (d.component !== undefined) {
    state = {...initial(),mode:'components',component:model.components[d.component]}
  } else if (d.do === 'prev' || d.do === 'next') return cycle(d.do === 'prev'?-1:1)
  else if (d.do === 'path') state.path = !state.path
  else if (d.do === 'timing') {
    state.timing = !state.timing
    const step = visits(state).find(s => s.index >= state.step)
    state.step = step.index
    if (state.focus) state.focus = step.frame
    state.selected = null
  } else if (d.do === 'closeJourney') return closeJourney()
  else if (d.do === 'close') return toggle(state.mode)
  else if (d.do) state.sheet = state.sheet === d.do ? '' : d.do
  else return
  draw()
}

function options(open) {
  $('header').classList.toggle('options',open)
  $('#more').setAttribute('aria-expanded',open)
}
$('#more').onclick = () => options(!$('header').classList.contains('options'))
document.addEventListener('click',e => { if (!e.target.closest('#more')) options(false) })
$('[data-do=out]').onclick = () => zoomBy(.8)
$('[data-do=in]').onclick = () => zoomBy(1.25)
$('#home').onclick = reset
$('#tree').onclick = reset
$('#fit').onclick = () => {
  if (!model) return
  state.fit = true
  state.focus = state.branch = state.selected = state.region = null
  state.sheet = ''
  draw()
}
$('#audit').onclick = () => toggle('redline')
$('#gallery').onclick = () => toggle('components')
$('#commentsBtn').onclick = () => toggle('comments')
$('#copyBtn').onclick = () => toggle('copy')

panel.addEventListener('input', e => {
  if (e.target.id === 'commentInput') review.draftText = e.target.value
  else if (e.target.id === 'copySearch') {
    review.copySearch = e.target.value
    const pos = e.target.selectionStart
    renderPanel()
    const next = panel.querySelector('#copySearch')
    if (next) { next.focus(); next.setSelectionRange(pos, pos) }
  } else if (e.target.dataset.copyInput) {
    review.copyDrafts[e.target.dataset.copyInput] = e.target.value
    const btn = e.target.closest('form')?.querySelector('button[type=submit]')
    if (btn) { btn.disabled = false; btn.textContent = 'Save & Lock' }
  }
})

panel.addEventListener('submit', e => {
  e.preventDefault()
  if (e.target.id === 'commentForm' && review.draft) {
    const body = (panel.querySelector('#commentInput')?.value || '').trim()
    if (!body) return
    apiCreateComment({ ...review.draft, body }).then(async created => {
      const next = await loadReviewState(true)
      review.comments = next.comments
      review.draft = null
      review.draftText = ''
      review.selectedCommentId = created.id
      review.error = ''
      updateReviewHeader()
      draw()
    }).catch(err => { review.error = err.message; renderPanel() })
    return
  }
  const copyKey = e.target.dataset.copyForm
  if (copyKey) {
    const input = e.target.querySelector('[data-copy-input]')
    if (!input) return
    const text = input.value
    apiSaveCopy(copyKey, text, true).then(async () => {
      delete review.copyDrafts[copyKey]
      const next = await loadReviewState(true)
      review.copy = next.copy
      review.selectedCopyKey = copyKey
      review.status = `Saved & locked ${copyKey} (rebuilding…)`
      review.error = ''
      draw()
    }).catch(err => { review.error = err.message; renderPanel() })
  }
})
$('#desk').onclick = () => { desk(!document.documentElement.classList.contains('dark')); if (model) locationState(model,state,app) }
function reloadPresentation() {
  const params = new URLSearchParams(location.search)
  params.delete('issue')
  load(params)
}
$('#appearance').onclick = () => {
  if (!model) return
  preference = model.appearance === 'dark' ? 'light' : 'dark'
  reloadPresentation()
}
$('#observations').onclick = () => {
  const params = new URLSearchParams(location.search)
  params.set('view','recordings')
  location.search = params
}
app.onchange = () => { location.search = new URLSearchParams({app: app.value}) }
profile.onchange = reloadPresentation
$('#context').onchange = e => {
  if (e.target.id === 'routes' || e.target.id === 'uses') return selectScreen(model.screens[e.target.value])
  if (e.target.id === 'components') {
    state = {...initial(),mode:'components',component:model.components[e.target.value]}
    return draw()
  }
  if (e.target.id === 'visit') return visit(+e.target.value)
  if (e.target.id !== 'sample') return
  const params = new URLSearchParams(location.search)
  params.set('sample',e.target.value)
  for (const param of ['state','step','journey','issue']) params.delete(param)
  load(params)
}
$('#screensToggle').onclick = () => { railOpen = !railOpen; draw() }
$('#phones').onchange = e => {
  if (e.target.closest('.callerChoice')) selectScreen(model.screens[e.target.value])
}
for (const el of [outline,$('#phones')]) {
  el.onmouseover = e => {
    if (!model || state.journey || state.mode || state.focus || mobile()) return
    trace(model.screens[e.target.closest('[data-screen]')?.dataset.screen])
  }
  el.onmouseleave = () => { if (model && !state.journey && !state.mode) trace(null) }
}
window.onkeydown = e => {
  if ($('#reviewMenu:popover-open')) return
  if (!model || e.altKey || e.ctrlKey || e.metaKey || e.target.matches('select,input,textarea')) return
  const key = e.key.toLowerCase()
  if (key === 'enter' && e.target.matches('.phone')) e.target.click()
  if (key === 'escape') return state.mode ? toggle(state.mode) : state.journey ? closeJourney() : reset()
  if (key === 'arrowright' || key === 'arrowleft') cycle(key === 'arrowleft'?-1:1)
  if (['+','=','-'].includes(key)) zoomBy(key === '-'?.8:1.25)
  const control = {f:'#fit', r:'#audit', c:'#gallery', d:'#appearance', m:'#commentsBtn', t:'#copyBtn'}[key]
  if (control && !$(control).hidden) $(control).click()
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
  for (const element of [$('#world'), panel, outline, $('#context')]) element.hidden = true
  clearCanvas()
  for (const element of [panel, outline, $('#context')]) element.replaceChildren()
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
  const params = new URLSearchParams(location.search)
  catalog = await discoverApps()
  app.disabled = !catalog || catalog.apps.length < 2
  if (catalog) {
    app.replaceChildren(...catalog.apps.map(a => new Option(a.name,a.id)))
    const id = params.get('app') || catalog.defaultAppId
    if (catalog.apps.some(a => a.id === id)) app.value = id
    const profiles = catalog.profiles || []
    profile.replaceChildren(...profiles.map(p => new Option(p.device+' · '+p.textSize,p.id)))
    if (profiles.some(p => p.id === params.get('profile'))) profile.value = params.get('profile')
  }
  await load(params)
}
desk(query.get('desk') === 'dark')
start().catch(fail)
