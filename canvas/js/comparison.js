import { $, escape, icon, mobile } from './ui.js'
import { device, inspect } from './device.js'
import { fitBounds } from './viewport.js'

export function loadComparison(model) {
  const diff = model.graph.comparison
  if (!diff?.paths.length) return null
  return { ...diff, available:true }
}

const kinds = [['journey','Journeys'], ['screen','Screens'], ['test','Test cases']]
const sides = ['before','after']

function pathMenu(paths, selected, all) {
  return kinds.map(([kind,label]) => {
    const options = paths.map((p,i) => {
      if (p.kind !== kind || (!all && p !== selected && p.kind !== 'journey')) return ''
      const world = p.world !== 'preview' ? ' · ' + p.world : ''
      return `<option value="${i}" ${p === selected?'selected':''}>${escape(p.title + world)}</option>`
    }).join('')
    return options && `<optgroup label="${label}">${options}</optgroup>`
  }).join('') + `<option value="more">${all?'Show journeys':'All screens and tests'}…</option>`
}

function comparedVisits(view) {
  const path = view.path
  if (view.allVisits || !path.outcome || !path.steps.some(p => !p.before || !p.after)) return path.steps
  const aligned = path.steps.filter(p => p.before && p.after)
  if (aligned.at(-1) !== path.steps.at(-1)) aligned.push(path.outcome)
  return aligned
}

function showChanges(diff, path, view, set) {
  const panel = $('#panel')
  panel.classList.add('compareNotes')
  panel.hidden = !view.info
  if (!view.info) return
  const rows = path.steps.filter(p => p.before && p.after && p.before.humanLabel !== p.after.humanLabel)
  // Keep each assertion on the visit where the runner checked it. In
  // particular "remove" and "undo" can both be true in the same journey.
  const checks = path.steps.map((pair,index) => {
    const groups = sides.map(side => {
      const step = pair[side]
      if (!step?.verifiedConditions.length) return ''
      return `<div class="visitChecks"><small>${side === 'before' ? 'Before' : 'After'}</small>
        ${step.verifiedConditions.map(check => `<code>${escape(check)}</code>`).join('')}</div>`
    }).join('')
    if (!groups) return ''
    return `<div class="visitEvidence"><button data-check="${index}">${escape(titleOf(pair))} ${icon('next')}</button>${groups}</div>`
  }).join('')
  const outcome = path.beforeSummary || path.afterSummary ? `
    <div class="compareResult"><b>Before</b>${escape(path.beforeSummary || 'No earlier journey')}</div>
    <div class="compareResult"><b>After</b>${escape(path.afterSummary || 'No longer captured')}</div>` : ''
  panel.innerHTML = `<div class="compareHeading"><b>${escape(path.title)}</b>
    <button aria-label="Close changes">${icon('close')}</button></div>
    <div class="compareBody">
      ${outcome}
      ${rows.map(p=>`<p>${escape(p.before.humanLabel)} <span>→</span> <b>${escape(p.after.humanLabel)}</b></p>`).join('')}
      <p class="comparisonScope">${escape(diff.inputs)}</p>
      ${checks?`<details class="checkedVisits"><summary>What the build verified</summary>${checks}</details>`:''}
      <h3>Across the app</h3>
      ${diff.changes.map(c => `<p>${escape(c)}</p>`).join('')}
      <p class="comparisonScope">Task results cover compiled actions on sample data. Physical taps need separate verification.</p>
    </div>`
  panel.querySelector('button').onclick = () => set({info:false})
  for (const link of panel.querySelectorAll('[data-check]')) link.onclick = () => {
    const index = Number(link.dataset.check)
    const paired = comparedVisits(view).indexOf(path.steps[index])
    set(paired < 0 ? {allVisits:true, index, info:false} : {index:paired, info:false})
  }
}

// The compiler pairs visits. A missing side is a change to the path, not
// permission to borrow the picture from a neighbouring visit.
function pairAt(path, index, side) {
  if (index === -1) return {step:path.outcome[side]}
  const step = path.steps[index][side]
  const following = path.steps.slice(index + 1).find(p => p[side])
  const next = following?.[side]
  // Position both views on the same recorded subject when the older
  // bundle has geometry but no input identity. Never fabricate a button.
  const subject = next && !next.interaction && following.after?.recordId
    ? following.after.recordId
    : !next?.controlId && step?.screenSiteId === step?.targetScreenSiteId && step?.recordId
  const context = subject ? {recordId:subject} : null
  return {step, next, context}
}

function titleOf(pair) {
  const a = pair.before?.humanLabel, b = pair.after?.humanLabel
  if (!a) return b + ' · After only'
  if (!b) return a + ' · Before only'
  return a === b ? b : a + ' → ' + b
}

function controls(model, path, index, view, set) {
  const container = $('#context')
  const diff = model.comparison
  const visits = comparedVisits(view)
  const sequence = visits.length > 1
  const options = visits.map((p,i) =>
    `<option value="${i}" ${i === index?'selected':''}>${i+1} · ${escape(p === path.outcome ? 'Outcome' : titleOf(p))}</option>`).join('')
  const end = index === visits.length - 1
  const hasDetours = path.outcome && path.steps.some(p=>!p.before || !p.after)
  const controls = `<div class="compareControls">
    <label class="choice"><b>${escape(path.title)}</b>
      <select aria-label="Compare journey or screen" id="comparePath">${pathMenu(diff.paths,path,view.allPaths)}</select>
    </label>
    ${sequence?`<div class="compareSteps">
      <button id="comparePrev" aria-label="Previous step" ${index?'':'disabled'}>${icon('back')}</button>
      <label class="choice"><b>${index + 1} of ${visits.length}</b>
        <select id="compareVisit" aria-label="Step">${options}</select>
      </label>
      <button id="compareNext" aria-label="Next step" ${end?'disabled':''}>${icon('next')}</button>
      <button id="comparePlay" aria-label="${view.playing?'Pause':'Play'} journey">${view.playing?'Pause':'Play'}</button>
    </div>`:''}
    ${hasDetours?`<button id="compareDetours">${view.allVisits?'Paired steps':'All steps'}</button>`:''}
    <span class="compareScope">${escape(diff.inputs)}</span>
    <button id="compareInfo" aria-expanded="${!!view.info}">Changes</button>
    ${mobile()?`<div class="compareSides">${['Both','Before','After'].map((s,i) =>
      `<button data-side="${i}" aria-pressed="${i === view.side}">${s}</button>`).join('')}</div>`:''}
  </div>`
  const focused = container.contains(document.activeElement) ? document.activeElement.id : ''
  container.innerHTML = controls
  $('#comparePath').onchange = e => {
    if (e.target.value !== 'more') return set({path:diff.paths[e.target.value], index:0, allVisits:false})
    set({allPaths:!view.allPaths})
    try { $('#comparePath').showPicker() } catch { $('#comparePath').focus() }
  }
  if (hasDetours) $('#compareDetours').onclick = () => set({allVisits:!view.allVisits,index:0})
  showChanges(diff,path,view,set)
  $('#compareInfo').onclick = () => set({info:!view.info})
  for (const btn of container.querySelectorAll('[data-side]')) {
    btn.onclick = () => set({side:Number(btn.dataset.side)})
  }
  if (sequence) {
    $('#comparePrev').onclick = () => set({index:index-1})
    $('#compareNext').onclick = () => set({index:index+1})
    $('#compareVisit').onchange = e => set({index:Number(e.target.value)})
    $('#comparePlay').onclick = () => set({playing:!view.playing, index:end?0:index})
  }
  if (focused) document.getElementById(focused)?.focus({preventScroll:true})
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

function present(model, path, index, side) {
  const {step,next,context} = pairAt(path,index,side)
  const el = document.createElement('article')
  el.className = 'phone current comparisonPhone ' + side
  const screen = step && frame(model,path,step,side)
  const title = side === 'before' ? 'Before' : 'After'
  const action = index === -1 ? path[side+'Summary'] : path.kind === 'screen' ? path.title : !step ? '' :
    next ? 'Next · ' + next.humanLabel : 'End of journey'
  el.setAttribute('aria-label', [title,action].filter(Boolean).join(' · '))
  el.innerHTML = `<div class="revision"><b>${title}</b><span>${escape(action)}</span></div>
    <div class="pairDevice"></div>`
  const slot = el.querySelector('.pairDevice')
  const paint = () => {
    // Older builds don't carry the previous hardware profile. Preserve the
    // measured aspect ratio and don't draw a different model's cutout.
    if (screen.boxes?.deviceProfileId && screen.boxes.deviceProfileId !== screen.device?.profileId) {
      screen.device = model.graph.deviceProfiles.find(p => p.profileId === screen.boxes.deviceProfileId)
    }
    slot.innerHTML = device(screen,true)
    const profile = model.graph.deviceProfiles[0]
    if (profile && (screen.width !== profile.logicalWidthPt || screen.height !== profile.logicalHeightPt)) {
      const ratio = Math.min((profile.logicalWidthPt+20)/(screen.width+20), (profile.logicalHeightPt+20)/(screen.height+20))
      const rendered = slot.querySelector('.device')
      if (rendered) {
        rendered.style.transformOrigin = 'top left'
        rendered.style.transform = `scale(${ratio})`
      }
    }
    if (screen) inspect(el,screen,{current:true, action:context || next})
  }
  if (!screen) {
    slot.innerHTML = `<div class="missing">No ${escape(model.appearance || '')} capture</div>`
  } else {
    paint()
    if (screen?.ref.elementBoxesPbPath) model.loadScreen(screen,true).then(() => {
      if (el.isConnected) paint()
    }).catch(error => {
      if (error.name !== 'AbortError' && el.isConnected) el.querySelector('.revision span').textContent = 'Geometry unavailable'
    })
  }
  return el
}

export function renderComparison(model,state,draw) {
  const diff = model.comparison, query = state.compareParams
  const path = diff.paths.find(p => p.name === query.get('comparePath') &&
    (!query.has('compareWorld') || p.world === query.get('compareWorld'))) ||
    diff.paths.find(p => p.kind === 'journey' && p.steps.some(s => s.difference === 'Label changed')) ||
    diff.paths.find(p => p.kind === 'journey') || diff.paths[0]
  const view = state.compare ||= {path, index:Number(query.get('compareStep')), side:0, playing:false,allVisits:query.has('compareAll')}
  const visits = comparedVisits(view)
  const index = Number.isInteger(view.index) && view.index >= 0 && view.index < visits.length ? view.index : 0
  query.set('comparePath', view.path.name)
  query.set('compareWorld', view.path.world)
  query.set('compareStep', index)
  if (view.allVisits) query.set('compareAll','1')
  else query.delete('compareAll')
  const set = patch => {
    Object.assign(view, {playing:false}, patch)
    draw()
  }
  clearTimeout(view.timer)
  controls(model,view.path,index,view,set)
  const current = visits[index]
  const available = sides.filter(side => current[side])
  const shown = mobile() && view.side && current[sides[view.side-1]] ? [sides[view.side-1]] : available
  const phones = $('#phones')
  const profile = model.graph.deviceProfiles[0]
  const width = (profile?.logicalWidthPt || 402) + 20
  const height = (profile?.logicalHeightPt || 874) + 20
  const gap = mobile() ? 30 : 76
  phones.replaceChildren(...shown.map((side,i) => {
    const el = present(model,view.path,view.path.steps.indexOf(current),side)
    el.style.cssText = `left:${i*(width+gap)}px;top:0;width:${width}px;height:${height}px;--size:1`
    return el
  }))
  const bounds = {left:0,top:0,right:(width+gap)*shown.length-gap,bottom:height}
  fitBounds(bounds, {padding:mobile()?12:28, header:mobile()?78:80, maxZoom:1.15})
  const control = $('#comparePlay')
  if (view.playing && index+1 < visits.length) {
    const next = visits[index+1]
    const duration = next.after?.delayMs || next.before?.delayMs || 1800
    view.timer = setTimeout(() => {
      if (control?.isConnected && !document.hidden) set({index:index+1,playing:index+2<visits.length})
      else view.playing = false
    },duration)
  }
  view.cycle = n => {
    if (index+n >= 0 && index+n < visits.length) set({index:index+n})
  }
  const delta = current.difference
  if (delta && delta !== 'Earlier input unverified') {
    const note = document.createElement('span')
    note.className = 'stepDelta'
    note.textContent = delta
    $('.compareControls').append(note)
  }
}
