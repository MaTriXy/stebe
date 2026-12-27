import { count, escape } from './ui.js'
import { crop, badge, unobscured } from './device.js'

export function indexInspections(model) {
  const components = new Map(), issues = []
  function component(name) {
    if (!components.has(name)) components.set(name, {name, instances:new Map(), sites:new Set(), total:0})
    return components.get(name)
  }
  for (const record of model.graph.reusableComponents) {
    const group = component(record.componentName)
    for (const id of record.usedInScreenSiteIds) group.sites.add(id)
  }
  for (const screen of model.screens) {
    // The same instance can be observed at several successive offsets.
    const seen = new Map()
    for (const instance of screen.boxes?.componentInstances || []) {
      if (instance.instanceId) {
        const key = JSON.stringify([instance.componentName, instance.instanceId, instance.recordId])
        const previous = seen.get(key)
        if (previous) {
          if (!unobscured(screen,previous) && unobscured(screen,instance)) {
            const list = component(instance.componentName).instances.get(screen)
            list[list.indexOf(previous)] = instance
            seen.set(key,instance)
          }
          continue
        }
        seen.set(key,instance)
      }
      const group = component(instance.componentName)
      if (!group.instances.has(screen)) group.instances.set(screen, [])
      group.instances.get(screen).push(instance)
      group.total++
    }
  }
  // Inspect dedicated journey captures without adding snapshots to the tree.
  // Some steps reuse a screen's actual capture and already have its findings.
  const inspections = [...model.screens]
  for (const journey of model.journeys) {
    if (model.worlds.includes(journey.world) && journey.world !== model.world) continue
    for (const {frame} of journey.stops) {
      if (!frame?.audit || frame.index !== undefined) continue
      frame.index = inspections.length
      inspections.push(frame)
    }
  }
  model.inspections = inspections
  for (const screen of inspections) {
    const status = screen.audit?.coverageStatus
    screen.incomplete = status !== 'MEASUREMENT_COVERAGE_STATUS_COMPLETE'
    screen.coverage = status === 'MEASUREMENT_COVERAGE_STATUS_BLIND' ? 'Blind capture' :
      status === 'MEASUREMENT_COVERAGE_STATUS_INCOMPLETE' ? 'Incomplete' : 'Unverified'
    screen.issues = []
    for (const finding of screen.audit?.findings || []) {
      const issue = {...finding, screen, number:issues.length+1, warn:finding.severity === 'AUDIT_SEVERITY_WARNING'}
      screen.issues.push(issue)
      issues.push(issue)
    }
  }
  model.issues = issues
  model.components = [...components.values()].filter(c => c.total)
  model.incomplete = inspections.filter(s => s.incomplete)
}

export function gallery(model, selected) {
  const missing = model.screens.filter(s => !s.boxes).length
  let html = missing ? `<p>Instance measurements unavailable for ${count(missing,'screen')}.</p>` : ''
  if (!model.components.length) return html + '<p>No rendered component bounds in this appearance.</p>'
  for (const [i,c] of model.components.entries()) {
    let thumbnail = ''
    // Prefer a complete instance in a native preview, even if the first
    // use of the component was halfway down a long scrolling screen.
    const candidates = [...c.instances].flatMap(([screen,items]) => items.map(item => ({
      screen, item, rank: unobscured(screen,item) ? (item.scrollStepIndex ? 1 : 0) : 2,
    })))
    for (const {screen,item} of candidates.sort((a,b) => a.rank-b.rank)) {
      thumbnail = crop(screen,item)
      if (thumbnail) break
    }
    const uses = c.sites.size ? `<small>Declared on ${count(c.sites.size,'screen')}</small>` : ''
    html += `<button class="sample ${c === selected?'active':''}" data-component="${i}" aria-pressed="${c===selected}">
      ${thumbnail || '<small>Preview unavailable</small>'}
      <span><strong>${escape(c.name)}</strong><small>${count(c.total,'rendered instance')} on ${count(c.instances.size,'capture')}</small>${uses}</span></button>`
  }
  return html
}

function programWarnings(warnings) {
  if (!warnings?.length) return ''
  return `<section class="programWarnings"><h3>Compiler warnings</h3>` + warnings.map(w => {
    const loc = w.sourceLocation
    const at = loc?.relativeFilePath ? `${loc.relativeFilePath} · line ${loc.startLine}` : w.code
    return `<details><summary>${escape(w.title)}</summary>
      <p>${escape(w.detail)}</p><p>${escape(w.suggestedFix)}</p><small>${escape(at)}</small></details>`
  }).join('') + '</section>'
}

export function redline(model, selected) {
  let html = programWarnings(model.graph?.presentationWarnings)
  if (model.auditError) return html + `<div class="coverage"><i class="partial"></i> Unverified measurements</div><p>${escape(model.auditError)}</p>`
  const {issues,incomplete} = model
  const errors = issues.filter(f => f.severity === 'AUDIT_SEVERITY_ERROR').length
  const warnings = issues.filter(f => f.warn).length
  if (incomplete.length) html += `<div class="coverage"><i class="partial"></i> Unverified measurements on ${count(incomplete.length,'screen')}</div>`
  if (issues.length || !incomplete.length) html += `<p>In this view · ${count(errors,'error')} · ${count(warnings,'warning')}</p>`
  for (const screen of model.inspections) {
    if (!screen.issues.length && !screen.incomplete) continue
    html += `<h3><button data-screen="${screen.index}">${escape(screen.title)}</button></h3>`
    if (screen.incomplete) {
      html += `<p>${screen.coverage}${screen.audit?.coverageNote ? ' · '+escape(screen.audit.coverageNote) : ''}</p>`
    }
    for (const f of screen.issues) {
      const active = selected === f
      html += `<button class="finding ${active?'active':''}" data-issue="${f.number}">${badge(f)}
        <span><strong>${escape(f.summary || f.code)}</strong>
        <small>${f.warn?'Warning':'Error'} · ${escape(f.affectedComponentName || f.affectedNodeId || f.code)}</small></span></button>`
      if (active) html += `<section class="measurement">
        <div>Measured<b>${escape(f.measuredValue || 'Unavailable')}</b></div>
        <div>Expected<b>${escape(f.expectedValue || 'Unavailable')}</b></div>
        <p>${escape(f.suggestedFix)}</p></section>`
    }
  }
  return html
}
