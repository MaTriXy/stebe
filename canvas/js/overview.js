import { journeyPosition } from './journey.js'
import { $, button, count, escape, icon, mobile } from './ui.js'

export function renderAppHeader({graph, profile, appearance, locked}, entry) {
  $('#profileMenu').hidden = !profile
  if (profile) {
    $('#profileMenu span').textContent = profile.device
    $('#profileMenu small').textContent = profile.textSize
  }
  const title = entry?.name || graph.appDisplayName || graph.appIdentifier
  const name = $('#appMenu b')
  name.textContent = title
  const backend = graph.renderBackend
  if (backend === 'stebe_lang_native_catalyst' || backend === 'stebe_lang_native_simulator') {
    const source = document.createElement('small')
    source.textContent = backend === 'stebe_lang_native_catalyst' ? 'Mac preview' : 'iOS Simulator'
    name.append(source)
  }
  document.title = title + ' · Stebe'
  const night = appearance === 'dark'
  document.body.classList.toggle('night',night)
  $('#appearance span').textContent = night ? 'Dark' : 'Light'
  $('#appearance').disabled = locked
  $('#appearance').title = locked ? 'Single appearance' : 'Change app appearance (D)'
}

function choice(id, title, label, options) {
  return `<label class="choice"><b>${escape(label)}</b>
    <select aria-label="${escape(title)}" id="${id}">${options}</select></label>`
}

function samplePicker(model, journey) {
  const {device:profile, ref} = model.tree.entry
  const size = (model.graph.dynamicTypePresets || []).find(p => p.presetId === ref.dynamicTypeSize)
  const detail = [profile?.displayName, size?.presetId !== 'default' && size?.displayName].filter(Boolean)
  const device = model.profile ? '' : `<span class="profile">${escape(detail.join(' · '))}</span>`
  if (journey) return device
  if (model.worlds.length < 2) return device
  const worldLabel = id => model.tree.entry.site.stackedStates.find(s => s.scenarioId === id)?.displayTitle || id
  const options = model.worlds.map(id => new Option(worldLabel(id), id, id === model.world).outerHTML)
  return device + choice('sample','Sample data',worldLabel(model.world),options.join(''))
}

function routes(screen) {
  const groups = []
  function add(name, rows) {
    if (!rows.length) return
    groups.push(`<optgroup label="${escape(name)}">${[...new Set(rows)].join('')}</optgroup>`)
  }
  const link = (screen, title) => new Option(title, screen.index).outerHTML
  const label = edge => edge.humanLabel || edge.actionName
  const outgoing = screen.outgoing
  const to = ({target,edge}) => link(target, label(edge) === target.title ? target.title : label(edge)+' → '+target.title)
  add('Destinations', outgoing.filter(l => !l.edge.unavailableInSample).map(to))
  add('Unavailable at start', outgoing.filter(l => l.edge.unavailableInSample).map(to))
  add('From', screen.incoming.map(({source}) => link(source,source.path)))
  if (!groups.length) return ''
  return choice('routes','Routes','Routes','<option value="" disabled selected>Routes</option>'+groups.join(''))
}

export function context(model, state) {
  const {focus, branch, journey, component} = state
  const root = focus?.root || branch || state.region?.root
  let label = ''
  if (journey) {
    const {steps, index} = journeyPosition(state)
    const options = steps.map((s,i) => new Option(`${i+1} · ${s.label} → ${s.title}`, s.index, i === index).outerHTML)
    label = `<button data-do="closeJourney" aria-label="Close journey">${icon('close')}</button>
      <strong>${escape(journey.title)}</strong>
      ${choice('visit','Journey step',`${index+1} / ${steps.length}`, options.join(''))}
      ${journey.stops.some(s => s.delayMs) ? `<button data-do="timing" aria-pressed="${!!state.timing}">Timing</button>` : ''}
      <button data-do="path">${state.path?'Steps':'In tree'}</button>`
  } else if (component) {
    const options = model.components.map((c,i) => new Option(c.name,i,c===component).outerHTML)
    label = choice('components','Choose component',component.name,options.join('')) +
      `<span>${count(component.instances.size,'capture')}</span>`
  } else if (root) {
    label = `<button data-do="home">${icon('back')}Tree</button>
      <button data-branch="${root.index}">${escape(root.title)}</button>`
    if (focus) {
      label += routes(focus)
      const callers = focus.group || focus.uses
      if (callers.length > 1) {
        const uses = callers.map(s => new Option(s.path,s.index,s===focus).outerHTML)
        label += choice('uses','Uses of '+focus.site.swiftTypeName,count(uses.length,'use'),uses.join(''))
      }
    }
  } else {
    const {roots, order} = model.tree
    const parts = []
    const tabs = roots.filter(s => s.site.presentationKind === 'root_tab')
    if (tabs.length) parts.push(count(tabs.length,'tab'))
    const screens = order.filter(s => s.role === 'destination' || s.role === 'root' && !tabs.includes(s))
    if (screens.length) parts.push(count(screens.length,'screen'))
    const states = order.filter(s => s.role === 'state')
    const modals = order.filter(s => s.role === 'modal')
    const sheets = new Set(modals.filter(s => s.site.presentationKind === 'modal_sheet').map(s => s.site.swiftTypeName || s.site.screenSiteId))
    const alerts = modals.filter(s => s.site.presentationKind !== 'modal_sheet')
    if (sheets.size) parts.push(count(sheets.size,'sheet'))
    if (alerts.length) parts.push(count(alerts.length,'alert'))
    if (states.length) parts.push(count(states.length,'state'))
    label = `<strong>${parts.join(' · ') || count(order.length,'screen')}</strong>`
    if (model.tree.shared.length) {
      label += `<button data-do="allUses">${state.allUses?'Group sheets':'Show each use'}</button>`
    }
  }
  const controls = !mobile() && (focus || journey || component) ?
    button('back','Previous','prev')+button('next','Next','next') : ''
  $('#context').innerHTML = `<div class="location">${label}</div>${controls}${samplePicker(model,journey)}`
}

export function outlineRows(model,state) {
  const {focus, component, journey, mode} = state
  const active = s => focus === s || component?.instances.has(s)
  const onPath = s => journey?.stops.some(stop => stop.screen === s)
  function row(s, level) {
    const related = component?.sites.has(s.site.screenSiteId)
    const hint = s.unvisited ? 'Not visited' : !s.image ? 'No preview' : mode === 'redline' && s.issues.length ? s.issues.length :
      related && !component.instances.has(s) ? 'Declared' : s.role === 'state' ? 'State' : ''
    return `<button class="outlineItem ${s.role} ${onPath(s)?'onPath':''}" data-screen="${s.index}"
        style="--level:${Math.min(level,6)}" title="${escape(s.path)}" aria-current="${!!active(s)}">
      <span>${escape(s.title)}</span>${hint?'<small>'+hint+'</small>':''}</button>`
  }
  function list(s,level) {
    return row(s,level) + s.children.map(c => list(c,level+1)).join('')
  }
  const {roots,previews,order} = model.tree
  return [...roots,...previews].map(s => {
    if (!s.children.length) return row(s,0)
    const open = roots.length === 1 || focus?.root === s || state.branch === s || state.region?.root === s || order.some(c => c.root === s && active(c))
    return `<details class="branch" data-root="${s.index}" ${open?'open':''}>
      <summary>${escape(s.title)}</summary>
      <button class="frameBranch" data-branch="${s.index}">Fit branch</button>${list(s,0)}</details>`
  }).join('')
}
