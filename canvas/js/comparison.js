import { $, escape, icon, mobile } from './ui.js'
import { device, inspect } from './device.js'
import { fitBounds, move } from './viewport.js'
import { visits } from './journey.js'

const sides = ['before', 'after']
const sideName = side => side === 'before' ? 'Before' : 'After'
const paired = step => step.before && step.after
const named = step => paired(step) && step.after.checkpoint
const visible = (s, appearance) => s?.captures.some(c => c.appearance === appearance)
const showRoute = path => path.kind !== 'screen' && !path.keyframes.length
const visitName = s => s.checkpoint?.title || (s.interaction === 'edit' ? s.stateSummary : s.humanLabel) || s.stateSummary

export function loadComparison(model) {
  const diff = model.graph.comparison
  if (!diff?.paths.length) return null
  const paths = diff.paths.map(p => {
    const matches = p.steps.filter(s => paired(s) && sides.every(side => visible(s[side],model.appearance)))
    const keyframes = matches.filter(named)
    const stops = keyframes.length ? keyframes : matches.filter(s => !s.after.delayMs && !s.before.delayMs)
    const reason = p.reason || (!matches.length ? !p.beforeSummary && !p.steps.some(s => s.before) ? 'Added in this revision' :
      !p.steps.some(s => s.after) ? 'Removed in this revision' : 'No matching views in this appearance' : '')
    const sample = model.tree.entry.site.stackedStates.find(s => s.scenarioId === p.world)?.displayTitle
    return {...p, stops, reason, keyframes, sample:sample || p.world}
  })
  const featured = paths.filter(p => p.kind === 'journey' && p.keyframes.length)
  return {...diff, paths, featured, available:true}
}

function pathMenu(diff, active) {
  const groups = new Map()
  for (const [i,p] of diff.paths.entries()) {
    const group = p.kind === 'test' ? 'Test cases' : p.reason ? 'Separate routes' :
      p.kind === 'screen' ? 'Screens' : p.keyframes.length ? 'Review' : 'Other journeys'
    if (!groups.has(group)) groups.set(group, [])
    const suffix = p.world !== 'preview' ? ' · ' + p.sample : ''
    groups.get(group).push(new Option(p.title + suffix, i, p === active).outerHTML)
  }
  return ['Review','Other journeys','Screens','Separate routes','Test cases'].map(g => groups.has(g)
    ? '<optgroup label="'+g+'">'+groups.get(g).join('')+'</optgroup>' : '').join('')
}

// The compiler pairs visits. The two routes retain their own intervening
// actions, including visits that have no equivalent on the other side.
function route(path,side) {
  const steps = path.steps.filter(p => p[side])
  // Use the same settled frame as the journey player after a timed transition.
  const stops = steps.map(pair => ({pair,delayMs:pair[side].delayMs,label:pair[side].humanLabel}))
  return visits({journey:{stops}})
}

// Shared stops line up across both routes. A skipped action leaves a
// longer connecting arrow instead of shifting every later comparison.
function columnsFor(path,rows) {
  const next = {before:0,after:0}
  const columns = new Map()
  for (const pair of path.steps) {
    const here = rows.filter(r => r.steps.some(step => step.pair === pair))
    if (!here.length) continue
    const col = Math.max(...here.map(r => next[r.side]))
    columns.set(pair,col)
    for (const row of here) next[row.side] = col+1
  }
  return columns
}

function focusVisit(path,pair,side) {
  if (path.kind === 'screen') return {}
  const shot = pair[side]
  const steps = path.steps.filter(p => p[side])
  const at = steps.indexOf(pair)
  const next = steps[at+1]?.[side]
  if (named(pair)) {
    // At a result, keep the same record in view on both devices, even
    // when it is below the fold. A record outline is never a tap target.
    if (!next || shot.recordId && shot.screenSiteId === shot.targetScreenSiteId) {
      const recent = path.steps.slice(0,path.steps.indexOf(pair)+1).reverse()
      const last = key => recent.find(p => p[key]?.recordId)?.[key].recordId
      const recordId = last('after')
      return {summary:next ? shot.humanLabel : path[side+'Summary'],
        action:recordId && recordId === last('before') ? {recordId,result:true,align:true} : null}
    }
    // Describe the actions up to the subject of the edit, not an
    // unrelated subsequent action on another record.
    const actions = []
    for (const p of steps.slice(at+1)) {
      const step = p[side]
      if (step.delayMs || step.interaction === 'tab') break
      actions.push(step.humanLabel)
      if (step.recordId || named(p) || actions.length === 2) break
    }
    const other = side === 'before' ? 'after' : 'before'
    const sibling = path.steps.slice(path.steps.indexOf(pair)+1).find(p => p[other])?.[other]
    return {summary:actions.join(' → ') || next.humanLabel,
      action:{...next,align:!!next.recordId && next.recordId===sibling?.recordId}}
  }
  const action = next?.controlId || next?.recordId ? next :
    shot.recordId && shot.screenSiteId === shot.targetScreenSiteId ? {recordId:shot.recordId,result:true} : null
  return {summary:next?.humanLabel || path[side+'Summary'],action}
}

function controls(model,view,set) {
  const {path, pair, side, overview, playing} = view
  const diff = model.comparison
  const container = $('#context')
  const visit = pair?.after || pair?.before
  const current = path.stops.indexOf(pair)
  const heading = overview ? path.title :
    path.kind === 'screen' ? path.title : visitName(visit)
  const canCompare = path.stops.length > 0
  const hasRoute = (!overview || canCompare) && (path.kind !== 'screen' || path.steps.length > 1)
  const showSteps = current >= 0 && path.stops.length > 1 && !overview
  const destination = step => model.screens.find(s => s.site.screenSiteId === step.after.targetScreenSiteId)?.title
  const two = path.keyframes.length === 2 && showSteps
  const adjacent = two && destination(path.stops[1-current])
  const featured = !mobile() && container.clientWidth > 960 && diff.featured.length <= 3 ? diff.featured : []
  const focus = container.contains(document.activeElement) && document.activeElement.id
  const buttons = adjacent ? `
    <div class="compareSteps">
      <button id="compareJump">${current ? icon('back') : ''}${escape(adjacent)}${current ? '' : icon('next')}</button>
    </div>` : showSteps ? `
    <div class="compareSteps">
      <button id="comparePrev" aria-label="Previous view" ${current <= 0 ? 'disabled' : ''}>${icon('back')}</button>
      <label class="choice"><b>${current+1} of ${path.stops.length}</b>
        <select id="compareVisit" aria-label="View">${path.stops.map((p,i) =>
          new Option(visitName(p.after), i, p === pair).outerHTML).join('')}</select>
      </label>
      <button id="compareNext" aria-label="Next view" ${current === path.stops.length-1 ? 'disabled' : ''}>${icon('next')}</button>
      <button id="comparePlay">${playing?'Pause':'Play'}</button>
    </div>` : ''
  container.innerHTML = `<div class="compareControls">
    ${featured.map(p => `<button data-review="${diff.paths.indexOf(p)}" aria-pressed="${p===path}">${escape(p.title)}</button>`).join('')}
    <label class="choice"><b>${featured.includes(path)?'More':escape(path.title)}</b>
      <select id="comparePath" aria-label="Choose a journey or screen">${pathMenu(diff,path)}</select>
    </label>
    ${!path.reason ? '<span class="compareScope">Same sample and device</span>' : ''}
    ${hasRoute ? `<button id="routeMode" aria-pressed="${overview}">${overview?'Compare views':'Full journey'}</button>` : ''}
    <button id="compareInfo" aria-expanded="${!!view.info}">Details</button>
    </div>
    <div class="comparisonHeading"><h2>${escape(heading)}</h2>
      ${path.reason ? `<span>${escape(path.reason)}</span>` : ''}
      ${buttons}
      ${!overview && paired(pair) && mobile() ? `<div class="compareSides">${['Both','Before','After'].map((name,i) =>
        `<button data-side="${i}" aria-pressed="${side===i}">${name}</button>`).join('')}</div>` : ''}
    </div>`
  const choose = index => {
    const path = diff.paths[index]
    set({path,pair:null,overview:showRoute(path) || path.steps.length > 1 && !path.stops.length,side:0,info:false})
  }
  $('#comparePath').onchange = e => choose(e.target.value)
  for (const b of container.querySelectorAll('[data-review]')) b.onclick = () => choose(b.dataset.review)
  if ($('#routeMode')) $('#routeMode').onclick = () => set({overview:!overview, pair:overview && current < 0 ? path.stops[0] : pair})
  if ($('#compareJump')) $('#compareJump').onclick = () => view.cycle(current ? -1 : 1)
  for (const b of container.querySelectorAll('[data-side]')) b.onclick = () => set({side:Number(b.dataset.side)})
  $('#compareInfo').onclick = () => set({info:!view.info})
  if ($('#compareNext')) {
    $('#comparePrev').onclick = () => view.cycle(-1)
    $('#compareNext').onclick = () => view.cycle(1)
    $('#compareVisit').onchange = e => set({pair:path.stops[e.target.value]})
    $('#comparePlay').onclick = () => set({playing:!playing,pair:current===path.stops.length-1 ? path.stops[0] : pair})
  }
  if (focus) document.getElementById(focus)?.focus({preventScroll:true})
  const panel = $('#panel')
  panel.classList.add('compareNotes')
  panel.hidden = !view.info
  if (!view.info) return
  const checks = path.steps.map((p,i) => {
    const rows = sides.map(k => p[k]?.verifiedConditions.length ? `
      <b>${sideName(k)}</b>${p[k].verifiedConditions.map(c => '<code>'+escape(c)+'</code>').join('')}` : '').join('')
    return rows ? `<div class="visitEvidence"><button data-check="${i}">${escape(visitName(p.after||p.before))}${icon('next')}</button>${rows}</div>` : ''
  }).join('')
  panel.innerHTML = `<div class="compareHeading"><b>${escape(path.title)}</b>
    <button aria-label="Close details">${icon('close')}</button></div><div class="compareBody">
    <p>${escape(diff.inputs)}</p>
    ${checks ? '<h3>Checked on this route</h3>'+checks : ''}
    <details><summary>Build diagnostics</summary>${diff.changes.map(c => '<p>'+escape(c)+'</p>').join('')}</details>
    </div>`
  panel.querySelector('button').onclick = () => set({info:false})
  for (const b of panel.querySelectorAll('[data-check]')) b.onclick = () =>
    set({pair:path.steps[b.dataset.check],side:0,info:false,overview:false})
}

function frame(model, path, step, side) {
  const capture = step.captures.find(c => c.appearance === model.appearance)
  if (!capture) return
  const prior = side === 'before'
  const asset = name => {
    if (!name || !name.startsWith('renders/') || name.split('/').length !== 2) return ''
    return model.asset(prior ? 'renders/before/' + name.substring(8) : name)
  }
  const profile = model.graph.deviceProfiles[0]
  return {
    title:path.title, site:{screenSiteId:step.targetScreenSiteId},
    image:asset(capture.renderedPngPath), thumbnail:asset(capture.thumbnailPngPath),
    ref:{...capture, elementBoxesPbPath:prior && capture.elementBoxesPbPath ? 'renders/before/' + capture.elementBoxesPbPath.substring(8) : capture.elementBoxesPbPath},
    device:profile, width:profile?.logicalWidthPt || 402, height:profile?.logicalHeightPt || 874, scrolls:[],
  }
}


function phone(model,path,pair,side) {
  const shot = pair[side]
  const {summary='',action} = focusVisit(path,pair,side)
  const el = document.createElement('article')
  el.className = 'phone current comparisonPhone ' + side
  const screen = frame(model,path,shot,side)
  const title = sideName(side)
  el.setAttribute('aria-label', [title,summary].filter(Boolean).join(' · '))
  el.innerHTML = `<div class="revision"><b>${title}</b><span>${escape(summary)}</span></div><div class="pairDevice"></div>`
  const slot = el.querySelector('.pairDevice')
  if (!screen) {
    slot.innerHTML = `<div class="missing">No ${escape(model.appearance)} capture</div>`
    return el
  }
  slot.innerHTML = device(screen,true)
  if (screen.ref.elementBoxesPbPath) model.loadScreen(screen,true).then(() => {
    if (!el.isConnected) return
    const profile = model.graph.deviceProfiles[0]
    if (screen.boxes?.deviceProfileId && screen.boxes.deviceProfileId !== profile?.profileId) screen.device = null
    slot.innerHTML = device(screen,true)
    if (profile && (screen.width !== profile.logicalWidthPt || screen.height !== profile.logicalHeightPt)) {
      const ratio = Math.min((profile.logicalWidthPt+20)/(screen.width+20), (profile.logicalHeightPt+20)/(screen.height+20))
      const rendered = slot.querySelector('.device')
      rendered.style.transformOrigin = 'top left'
      rendered.style.transform = 'scale('+ratio+')'
    }
    inspect(el,screen,{current:true, action})
  }).catch(error => {
    if (error.name !== 'AbortError' && el.isConnected) el.querySelector('.revision span').textContent = 'Geometry unavailable'
  })
  return el
}

function routeSheet(model,path,set,width,height) {
  const rows = sides.map(side => ({side,steps:route(path,side)})).filter(r=>r.steps.length)
  const portrait = mobile(), pitch = width+(portrait?48:146), nodes = []
  const columns = columnsFor(path,rows)
  const length = Math.max(...columns.values())+1
  const zoom = Math.min(.72,($('#stage').clientWidth-84)/(length*pitch-146))
  const rowHeight = height+(portrait ? 225 : Math.max(305,92/Math.max(.02,zoom)))
  for (const [row,{side,steps}] of rows.entries()) {
    const heading = document.createElement('div')
    heading.className = 'routeHeading'
    heading.style.cssText = portrait ? `left:${row*pitch}px` : `top:${row*rowHeight}px`
    heading.innerHTML = `<b>${sideName(side)}</b><span>${escape(path[side+'Summary'])}</span>`
    nodes.push(heading)
    for (const [i,{pair,label}] of steps.entries()) {
      const shot = pair[side], screen = frame(model,path,shot,side)
      const title = label || shot.stateSummary
      const col = columns.get(pair)
      const el = document.createElement('article')
      el.className = 'phone routePhone ' + side
      el.style.cssText = `left:${(portrait?row:col)*pitch}px;top:${(portrait?col:row)*rowHeight}px;width:${width}px;height:${height}px;--size:1`
      el.innerHTML = device(screen) + `<span class="routeCaption">${i+1} · ${escape(title)}</span>`
      if (i) {
        const distance = col-columns.get(steps[i-1].pair)
        const size = portrait ? 'height:'+(rowHeight*distance-height-138) : 'width:'+(pitch*distance-width-54)
        el.insertAdjacentHTML('beforeend', `<span class="${portrait?'routeDown':'routeArrow'}" style="${size}px"></span>`)
      }
      el.tabIndex = 0
      el.setAttribute('role','button')
      el.setAttribute('aria-label',sideName(side)+' · '+title)
      el.onclick = () => set({overview:false,pair,side:0})
      nodes.push(el)
    }
  }
  $('#phones').replaceChildren(...nodes)
  if (portrait) {
    const scale = Math.min(.65,($('#stage').clientWidth-24)/(rows.length*pitch-48))
    move(($('#stage').clientWidth-(rows.length*pitch-48)*scale)/2,66,scale)
  } else fitBounds({left:0,top:0,right:length*pitch-146,bottom:(rows.length-1)*rowHeight+height},
    {padding:42,header:54,maxZoom:.72})
}

function initialPair(path,q) {
  const capture = q.get('compareCapture')
  if (capture) return path.stops.find(s => s.after.checkpoint?.key === capture)
  if (q.has('compareStep')) {
    const pair = path.steps[Number(q.get('compareStep'))]
    // Old links used ordinal positions across different builds. Only
    // restore one if it still identifies a comparable moment.
    if (q.has('compareWorld') || path.stops.includes(pair)) return pair
  }
  return path.stops[0]
}

export function renderComparison(model,state,draw) {
  const diff = model.comparison, q = state.compareParams
  const selected = diff.paths.find(p=>p.name===q.get('comparePath') && (!q.has('compareWorld') || p.world===q.get('compareWorld')))
  const first = selected || diff.featured[0] || diff.paths.find(p=>p.kind==='journey' && p.stops.length) ||
    diff.paths.find(p=>p.kind!=='test' && p.stops.length) || diff.paths[0]
  const view = state.compare ||= {path:first,pair:initialPair(first,q),side:Number(q.get('compareSide'))||0,
    overview:q.has('compareAll') || (!q.has('compareStep') && showRoute(first)),playing:false}
  const {path} = view
  const pair = view.pair ||= path.stops[0] || path.steps[0]
  const index = path.stops.indexOf(pair)
  if (!path.stops.length && !q.has('compareStep') && path.steps.length > 1) view.overview = true
  const set = patch => {
    Object.assign(view,{playing:false},patch)
    if (patch.pair && !patch.overview) q.set('compareStep',view.path.steps.indexOf(patch.pair))
    if (patch.path) q.delete('compareStep')
    draw()
  }
  view.cycle = n => {
    const next = path.stops[index+n]
    if (next) set({pair:next,overview:false})
  }
  clearTimeout(view.timer)
  controls(model,view,set)
  for (const k of [...q.keys()]) if (k.startsWith('compare')) q.delete(k)
  q.set('compare','1')
  q.set('comparePath',path.name)
  q.set('compareWorld',path.world)
  if (view.overview) q.set('compareAll','1')
  else if (named(pair)) q.set('compareCapture',pair.after.checkpoint.key)
  else q.set('compareStep',path.steps.indexOf(pair))
  if (view.side) q.set('compareSide',view.side)
  const profile = model.graph.deviceProfiles[0]
  const width = (profile?.logicalWidthPt || 402)+20
  const height = (profile?.logicalHeightPt || 874)+20
  if (view.overview) return routeSheet(model,path,set,width,height)
  const available = sides.filter(side => pair[side])
  const shown = mobile() && view.side && pair[sides[view.side-1]] ? [sides[view.side-1]] : available
  const gap = mobile() ? 32 : 82
  const phones = shown.map((side,i) => {
    const el = phone(model,path,pair,side)
    if (mobile() && available.length === 2 && !view.side) {
      el.onclick = () => set({side:sides.indexOf(side)+1})
    }
    el.style.cssText = `left:${i*(width+gap)}px;top:0;width:${width}px;height:${height}px;--size:1`
    return el
  })
  $('#phones').replaceChildren(...phones)
  fitBounds({left:0,top:0,right:(width+gap)*shown.length-gap,bottom:height},
    {padding:mobile()?12:24,header:mobile()?74:82,maxZoom:1.15})
  if (view.playing && index+1<path.stops.length) {
    const control = $('#comparePlay')
    view.timer = setTimeout(() => {
      if (control?.isConnected && !document.hidden) set({pair:path.stops[index+1],playing:index+2<path.stops.length})
      else view.playing = false
    },2400)
  }
}
