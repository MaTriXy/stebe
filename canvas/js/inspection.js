import { count, escape } from './ui.js'
import { crop, badge, unobscured } from './device.js'

// Technical summaries can include binding IDs, scroll offsets and source
// locations. Keep those in the details, not the list of decisions.
function titleForFinding(f) {
  const kind = {
    NARROW_TEXT_COLUMN:'Narrow text', LOW_VISIBLE_CONTRAST:'Faint text', SMALL_HIT_TARGET:'Small control', SMALL_ACCESSIBILITY_FRAME:'Small accessibility frame',
    E_CAPTURE_BLIND:'Incomplete capture', E_MISSING_EXPECTED_TEXT:'Expected text missing',
    MISSING_COMPONENT_ATTRIBUTION:'Component not measured', UNATTRIBUTED_TEXT_PLACEHOLDER:'Unidentified text',
    RAIL_DRIFT:'Off grid', CONTROL_RAIL_DRIFT:'Misaligned actions', ICON_TEXT_MISALIGNED:'Icon and label misaligned', ICON_OFF_FIRST_LINE:'Icon off first line',
    TEXT_TRUNCATED:'Truncated text', TEXT_CLIPPED:'Clipped text', TEXT_OVERLAP:'Text overlaps',
    EXCESSIVE_RAILS:'Inconsistent alignment', WRAPPED_BADGE:'Wrapped badge', DIVIDER_OFF_RAIL:'Misaligned divider',
    BAR_OVERLAP:'Bar overlaps content', LAYOUT_JUMP:'Layout jump', E_MISSING_CAPTURE:'Missing capture',
  }[f.code] || f.code.replaceAll('_',' ').toLowerCase()
  return f.humanLabel ? kind + ' · ' + f.humanLabel : kind
}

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
    for (const {frame,index} of journey.stops) {
      if (!frame?.audit || frame.index !== undefined) continue
      frame.visit = {journey,index}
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
      const issue = {...finding, title:titleForFinding(finding), screen, number:issues.length+1,
        warn:finding.severity === 'AUDIT_SEVERITY_WARNING'}
      screen.issues.push(issue)
      issues.push(issue)
    }
  }
  // Group identical measurements without claiming a common cause.
  const groups = new Map()
  for (const f of issues) {
    const key = JSON.stringify([f.severity,f.code,f.controlId,f.title,f.affectedComponentName,f.measuredValue,f.expectedValue])
    if (!groups.has(key)) groups.set(key,[])
    groups.get(key).push(f)
  }
  model.observations = [...groups.values()].sort((a,b) => b.length-a.length)
  model.issues = issues
  model.components = [...components.values()].filter(c => c.total || c.sites.size)
    .sort((a,b) => Number(!!b.total) - Number(!!a.total))
  // A declared site without a preview is a gap in exploration, not an
  // incomplete measurement. Keep a reported capture failure in Redline.
  model.previewGaps = inspections.filter(s => !s.image && !s.audit)
  model.incomplete = inspections.filter(s => s.incomplete && (s.image || s.audit))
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
      ${thumbnail || (c.total?'<small>Preview unavailable</small>':'')}
      <span><strong>${escape(c.name)}</strong><small>${count(c.total,'rendered instance')} on ${count(c.instances.size,'capture')}</small>${uses}</span></button>`
    if (c === selected) {
      const callers = model.order.filter(s => c.instances.has(s) || c.sites.has(s.site.screenSiteId))
      html += '<div class="uses">' + callers.map(s => `<button data-screen="${s.index}">${escape(s.path)}
        <small>${c.instances.has(s)?count(c.instances.get(s).length,'instance'):'Declared only'}</small></button>`).join('') + '</div>'
    }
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

export function redline(model, selected, focus) {
  let html = programWarnings(model.graph?.presentationWarnings)
  if (model.auditError) return html + `<div class="coverage"><i class="partial"></i> Unverified measurements</div><p>${escape(model.auditError)}</p>`
  const {issues,incomplete,previewGaps} = model
  const errors = issues.filter(f => f.severity === 'AUDIT_SEVERITY_ERROR').length
  const warnings = issues.filter(f => f.warn).length
  const measured = model.inspections.length - previewGaps.length - incomplete.length
  html += `<p>In this view · ${count(errors,'error')} · ${count(warnings,'warning')}<br>${count(measured,'capture')} measured in full</p>`
  function finding(f, label, active = false) {
    const description = [f.warn?'Warning':'Error',f.measuredValue].filter(Boolean).join(' · ')
    const sample = f.screen === focus && f.code === 'SMALL_HIT_TARGET' && !f.humanLabel ? crop(f.screen,f) : ''
    return `<button class="finding ${active?'active':''}" data-issue="${f.number}">${badge(f)}
      <span><strong>${escape(label)}</strong>
      <small>${escape(description)}</small>${sample}</span></button>
      ${active ? `<section class="measurement">
        <div>Measured<b>${escape(f.measuredValue || 'Unavailable')}</b></div>
        <div>Expected<b>${escape(f.expectedValue || 'Unavailable')}</b></div>
        ${f.code === 'SMALL_HIT_TARGET' ? '<p>The actual hit area is unverified.</p>' : ''}
        <p>${escape(f.suggestedFix)}</p>
        <details><summary>Compiler detail</summary><p>${escape(f.summary || f.code)}</p></details>
      </section>` : ''}`
  }
  if (focus) {
    html += `<h3>${escape(focus.path || focus.title)}</h3>`
    if (previewGaps.includes(focus)) html += `<p>${escape(focus.unvisited?.reason || 'No preview in this sample.')}</p>`
    else if (focus.incomplete) html += `<p>${escape(focus.audit?.coverageNote || focus.coverage)}</p>`
    for (const f of focus.issues || []) html += finding(f,f.title,selected === f)
    if (!focus.issues?.length && !focus.incomplete) html += '<p>No findings in this capture.</p>'
  }
  if (issues.length) html += '<h3>All measurements</h3>'
  for (const group of model.observations) {
    const first = group[0]
    const message = escape(first.title)
    const example = group.find(f => f.screen.boxes && !f.scrollStepIndex && unobscured(f.screen,f))
    const sample = example && !first.humanLabel && first.code === 'SMALL_HIT_TARGET' ? crop(example.screen,example) : ''
    const info = [first.measuredValue,count(group.length,'occurrence')].filter(Boolean).join(' · ')
    html += `<details class="observation"><summary>${message}<small>${escape(info)}</small>${sample}</summary>`
    for (const f of group) html += finding(f,f.screen.path || f.screen.title)
    html += '</details>'
  }
  for (const [label,sites] of [
    ['Unverified measurements',incomplete],
    ['Not visited in this sample',previewGaps.filter(s => s.unvisited)],
    ['No preview in this sample',previewGaps.filter(s => !s.unvisited)],
  ]) {
    if (!sites.length) continue
    html += `<details class="observation"><summary>${label} (${sites.length})</summary>`
    for (const s of sites) html += `<button data-screen="${s.index}">${escape(s.path || s.title)}</button>`
    html += '</details>'
  }
  return html
}
